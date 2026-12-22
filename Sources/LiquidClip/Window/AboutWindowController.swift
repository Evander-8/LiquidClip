/**
 * [INPUT]: 依赖 AppKit NSPanel、SwiftUI、NativeGlassPanelHost/VisualEffectBlur 与 AboutView
 * [OUTPUT]: 提供独立液态玻璃关于窗口控制器 AboutWindowController（macOS 26+ 原生 NSGlassEffectView 宿主）
 * [POS]: 菜单栏「关于 LiquidClip」的专用单实例浮窗容器
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation
import AppKit
import SwiftUI

@MainActor
public final class AboutWindowController {
    public static let shared = AboutWindowController()
    private var panel: AboutPanel?
    
    private init() {}
    
    public func show() {
        if let existing = panel {
            existing.center()
            existing.invalidateShadow()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        
        let panelSize = NSSize(width: 430, height: 470)
        let panel = AboutPanel(contentRect: NSRect(origin: .zero, size: panelSize))
        panel.onEscape = { [weak self] in
            self?.close()
        }
        
        let rootView = AboutPanelContent(size: panelSize) { [weak self] in
            self?.close()
        }
        panel.contentView = NativeGlassPanelHost.makeContentView(for: rootView, size: panelSize, cornerRadius: 16)
        panel.center()
        panel.invalidateShadow()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.panel = panel
    }
    
    public func close() {
        panel?.orderOut(nil)
    }
}

private struct AboutPanelContent: View {
    @Environment(\.usesNativeWindowGlass) private var usesNativeWindowGlass
    let size: NSSize
    let onClose: () -> Void

    var body: some View {
        let base = AboutView(showsCloseButton: true, onClose: onClose)
            .padding(22)
            .frame(width: size.width, height: size.height)

        if usesNativeWindowGlass {
            base
        } else {
            base
                .background(VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.28), location: 0),
                                    .init(color: Color.white.opacity(0.08), location: 0.5),
                                    .init(color: Color.black.opacity(0.2), location: 1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        }
    }
}

private final class AboutPanel: NSPanel {
    var onEscape: (() -> Void)?
    
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .titled],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .floating
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = true
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }
    
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
