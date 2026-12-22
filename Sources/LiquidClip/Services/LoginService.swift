/**
 * [INPUT]: 依赖 ServiceManagement.SMAppService
 * [OUTPUT]: 提供开机自启管理器 LoginService，全面迁移至 SMAppService.mainApp 并移除已废弃的 LSSharedFileList 调用
 * [POS]: 系统登录项服务封装，由 AppSettings 与 GeneralSettingsTab 调用
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation
import ServiceManagement

/// Launch-at-login management backed purely by SMAppService (macOS 13–27+).
@MainActor
public enum LoginService {
    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public static var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Returns true when the requested state took effect.
    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Bool {
        if enabled {
            if SMAppService.mainApp.status == .enabled {
                return true
            }
            do {
                try SMAppService.mainApp.register()
                return SMAppService.mainApp.status == .enabled
            } catch {
                return false
            }
        } else {
            if SMAppService.mainApp.status == .notRegistered {
                return true
            }
            do {
                try SMAppService.mainApp.unregister()
                return SMAppService.mainApp.status != .enabled
            } catch {
                return SMAppService.mainApp.status != .enabled
            }
        }
    }

    public static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
