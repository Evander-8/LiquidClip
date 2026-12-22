import Foundation
import AppKit
import SwiftUI

@MainActor
public class AppDelegate: NSObject, NSApplicationDelegate {
    private var floatingPanel: FloatingPanel?
    private var menuBarController: MenuBarController?
    
    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as menu bar accessory app (no dock icon clutter)
        NSApp.setActivationPolicy(.accessory)
        
        // Setup Floating Window
        let panelSize = NSSize(width: 820, height: 540)
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: panelSize))
        let mainView = MainWindowView(
            onClose: { [weak panel] in
                panel?.hideImmediately()
            },
            registerKeyHandler: { [weak panel] handler in
                panel?.onKeyDown = handler
            }
        )
        panel.contentView = NativeGlassPanelHost.makeContentView(for: mainView, size: panelSize, cornerRadius: 16)
        self.floatingPanel = panel
        
        // Setup Menu Bar Status Item
        self.menuBarController = MenuBarController(floatingPanel: panel)
        
        // Start Clipboard Monitoring
        ClipboardMonitor.shared.startMonitoring()
        
        // Register Global HotKey (user-configurable, defaults to ⌘ + ⇧ + V)
        HotkeyManager.shared.onHotKeyTriggered = { [weak panel] in
            panel?.toggleVisibility()
        }
        HotkeyManager.shared.registerFromSettings()

        // One-shot GitHub Releases update check (non-blocking)
        UpdateChecker.shared.checkForUpdateOnce()
        
        print("LiquidClip launched successfully.")
    }
    
    public func applicationWillTerminate(_ notification: Notification) {
        ClipboardMonitor.shared.stopMonitoring()
        HotkeyManager.shared.unregister()
    }
}
