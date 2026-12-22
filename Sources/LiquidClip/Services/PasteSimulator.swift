/**
 * [INPUT]: 依赖 AppKit、CoreGraphics、ClipItem、AppSettings、ClipboardMonitor、StorageManager 与 SoundManager
 * [OUTPUT]: 提供全局单例 PasteSimulator，负责异步 PNG 剪贴板写入（含纯文本去格式）、模拟 ⌘V 自动粘贴及 macOS 14–27.3 权限文案/深链与修复
 * [POS]: 剪贴板输出执行器，被 FloatingPanel、MainWindowView 与 SettingsView 调用
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation
import AppKit
import CoreGraphics

@MainActor
public class PasteSimulator {
    public static let shared = PasteSimulator()

    public static var isMacOS27OrLater: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    public static var isMacOS27Point3OrLater: Bool {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3)
    }

    /// System Settings permission name adapted for macOS 26 / 27.0–27.2 / 27.3+.
    public static var permissionPaneTitle: String {
        if isMacOS27Point3OrLater {
            return "系统与应用保护覆盖 / 辅助功能"
        } else if isMacOS27OrLater {
            return "设备控制与数据访问"
        }
        return "辅助功能"
    }

    /// Actionable guidance footer tailored to macOS 27.3 scoped permissions.
    public static var permissionSettingsHint: String {
        if isMacOS27Point3OrLater {
            return "macOS 27.3+ 已拆分为「系统与应用保护覆盖」与「辅助功能」。如需在任意应用中自动粘贴，请在设置中允许所有应用；重新编译后若开关已亮但仍未生效，可点「修复授权」重置 TCC 记录。"
        } else if isMacOS27OrLater {
            return "macOS 27 中该权限位于「隐私与安全性 → 设备控制与数据访问」；重新编译后若开关已亮但仍未生效，可点「修复授权」重置 TCC 记录。"
        }
        return "本地重新编译或升级后若系统开关已亮但仍显示未授权，可点击「修复授权」一键重置 TCC 记录。"
    }
    
    public var previousApp: NSRunningApplication?
    
    private init() {}
    
    // Check whether the app has Accessibility permissions.
    // AXIsProcessTrusted() is a cheap local IPC call — always query live so the UI
    // reflects a grant made in System Settings immediately (no stale cache).
    public var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    // Kept for API compatibility; the status is now queried live.
    public func refreshAccessibilityStatus() {}

    // Repair a stale TCC grant: ad-hoc signed apps get their Accessibility entry
    // invalidated after every rebuild (CDHash changes) while the toggle in System
    // Settings still looks ON. Resetting the entry lets the user re-grant cleanly.
    public func repairAccessibilityTrust() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        let bundleID = Bundle.main.bundleIdentifier ?? "com.jack.LiquidClip"
        task.arguments = ["reset", "Accessibility", bundleID]
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            // tccutil reset failed; fall through and just re-prompt.
        }
        // Immediately raise the macOS prompt so the user can re-grant in one step.
        promptForAccessibility()
    }
    
    // Prompt macOS to show the accessibility permission dialog
    public func promptForAccessibility() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options)
    }
    
    // Open macOS Privacy & Security settings directly (prefers modern System Settings extension URL on macOS 13–27+)
    public func openAccessibilitySettings() {
        if let modernURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"),
           NSWorkspace.shared.open(modernURL) {
            return
        }
        if let legacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(legacyURL)
        }
    }
    
    // Record the currently active app before LiquidClip opens
    public func recordFrontmostApp() {
        let current = NSWorkspace.shared.frontmostApplication
        if let current = current, current.bundleIdentifier != Bundle.main.bundleIdentifier {
            self.previousApp = current
        }
    }
    
    // Copy item to system pasteboard (set plainTextOnly = true to strip HTML formatting)
    public func copyToPasteboard(item: ClipItem, plainTextOnly: Bool = false) {
        if item.type == .image {
            let pngData = item.imageFileName.flatMap { StorageManager.shared.loadImagePNGData(named: $0) }
            writeImageItemToPasteboard(item, pngData: pngData)
            return
        }

        ClipboardMonitor.shared.isSelfCopying = true
        let pb = NSPasteboard.general
        pb.clearContents()
        
        switch item.type {
        case .text, .color, .url:
            if let text = item.plainText {
                pb.setString(text, forType: .string)
            }
            if !plainTextOnly, let html = item.htmlText {
                pb.setString(html, forType: .html)
            }
            
        case .image:
            break
            
        case .file:
            if let paths = item.filePaths {
                let urls = paths.map { URL(fileURLWithPath: $0) as NSPasteboardWriting }
                pb.writeObjects(urls)
            }
            if item.isImageFile {
                if let first = item.filePaths?.first,
                   (first as NSString).pathExtension.lowercased() == "png",
                   let pngData = try? Data(contentsOf: URL(fileURLWithPath: first)) {
                    pb.setData(pngData, forType: .png)
                } else if let img = item.loadPrimaryImage(), let tiff = img.tiffRepresentation {
                    pb.setData(tiff, forType: .tiff)
                }
            }
        }
        
        // Synchronize changeCount so monitor doesn't wake up
        ClipboardMonitor.shared.syncChangeCount()
    }

    private func writeImageItemToPasteboard(_ item: ClipItem, pngData: Data?) {
        ClipboardMonitor.shared.isSelfCopying = true
        let pb = NSPasteboard.general
        pb.clearContents()

        var fileUrls: [NSPasteboardWriting] = []
        if let paths = item.filePaths {
            for p in paths {
                fileUrls.append(URL(fileURLWithPath: p) as NSPasteboardWriting)
            }
        }
        if !fileUrls.isEmpty {
            pb.writeObjects(fileUrls)
        }
        if let pngData = pngData {
            pb.setData(pngData, forType: .png)
        } else if let img = item.loadPrimaryImage(),
                  let tiff = img.tiffRepresentation {
            pb.setData(tiff, forType: .tiff)
        }

        ClipboardMonitor.shared.syncChangeCount()
    }
    
    // Perform paste action. Returns false when auto-paste is enabled but Accessibility is missing.
    @discardableResult
    public func paste(item: ClipItem, plainTextOnly: Bool = false, closeAction: () -> Void) -> Bool {
        let shouldAutoPaste = AppSettings.shared.autoPasteOnSelect
        let hasAccessibility = self.isAccessibilityTrusted
        let needsAccessibility = shouldAutoPaste && !hasAccessibility
        
        // 1. Instantly hide window FIRST (0ms latency, vanishes on the exact click frame!)
        closeAction()
        
        // 2. For stored PNG images, load PNG bytes off the main thread before writing to NSPasteboard
        if item.type == .image, let imageFileName = item.imageFileName {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let pngData = await StorageManager.shared.loadImagePNGDataAsync(named: imageFileName)
                self.writeImageItemToPasteboard(item, pngData: pngData)
                self.finishPasteAfterCopy(shouldAutoPaste: shouldAutoPaste, hasAccessibility: hasAccessibility)
            }
            return !needsAccessibility
        }
        
        // 3. Perform pasteboard copy, target activation, and simulated paste asynchronously
        // on the next runloop cycle. This ensures the window unmap is flushed to screen
        // with ZERO frame drops or Mach IPC delays!
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.copyToPasteboard(item: item, plainTextOnly: plainTextOnly)
            self.finishPasteAfterCopy(shouldAutoPaste: shouldAutoPaste, hasAccessibility: hasAccessibility)
        }
        
        return !needsAccessibility
    }

    private func finishPasteAfterCopy(shouldAutoPaste: Bool, hasAccessibility: Bool) {
        guard shouldAutoPaste else {
            SoundManager.shared.playCopy()
            return
        }
        
        let targetApp = self.previousApp
        
        // Reactivate target app (even without Accessibility so the user can press ⌘V immediately)
        if let target = targetApp, !target.isTerminated {
            target.activate()
        }
        
        // Simulate Command+V with minimal delay (35ms) after target app gains focus
        if hasAccessibility {
            SoundManager.shared.playPaste()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
                self.simulateCommandV()
            }
        } else {
            SoundManager.shared.playCopy()
        }
    }
    
    private func simulateCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKeyCode: CGKeyCode = 0x09
        
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
