/**
 * [INPUT]: 依赖 AppSettings、ClipboardMonitor（macOS 15.4+ 剪贴板访问状态）、SettingsComponents 与 ExcludedAppsSettingsSection
 * [OUTPUT]: 提供「隐私与安全」设置分栏视图 PrivacySettingsTab（剪贴板读取权限状态、密码管理器过滤、无痕隐私模式与忽略应用管理）
 * [POS]: SettingsView 的隐私与安全分类子页
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import SwiftUI

public struct PrivacySettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var clipboardMonitor = ClipboardMonitor.shared
    
    public init() {}
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if settings.privacyMode {
                HStack(spacing: 8) {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.purple)
                    Text("隐私模式已开启：新增文本与图片仅驻留内存、绝不写入磁盘或数据库，关闭或退出后自动清除。")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.primary.opacity(0.9))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.purple.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.purple.opacity(0.3), lineWidth: 0.6))
            }

            if #available(macOS 15.4, *) {
                pasteboardPrivacyCard
            }
            
            SettingsGroupCard(title: "隐私保护策略") {
                SettingsToggleRow(
                    icon: "key.fill",
                    iconColor: .yellow,
                    title: "自动忽略密码管理器内容",
                    subtitle: "识别 1Password、Bitwarden、KeePassXC 与苹果钥匙串等 Concealed 标记",
                    isOn: $settings.ignorePasswordManagers
                )
                
                SettingsRowDivider()
                
                SettingsToggleRow(
                    icon: "eye.slash.fill",
                    iconColor: .purple,
                    title: "会话级隐私模式 (不落盘)",
                    subtitle: "开启后新复制的内容仅保留在内存中；已有分组与历史不受影响",
                    isOn: $settings.privacyMode
                )
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text("应用黑名单")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
                
                ExcludedAppsSettingsSection()
            }
        }
        .onAppear {
            clipboardMonitor.refreshPasteboardAccess()
        }
    }

    @ViewBuilder
    private var pasteboardPrivacyCard: some View {
        let state = clipboardMonitor.pasteboardAccess
        let isDenied = state == .alwaysDeny
        let isAllowed = state == .alwaysAllow
        let badgeColor: Color = isAllowed ? .green : (isDenied ? .red : .blue)

        SettingsGroupCard(
            title: "系统剪贴板读取权限",
            footer: isAllowed ? nil : "在「隐私与安全性 → 剪贴板」中将 LiquidClip 设为「始终允许」，可避免后台采集弹窗或读取被拦截。"
        ) {
            HStack(spacing: 10) {
                SettingsIconBadge(
                    systemName: isAllowed ? "checkmark.shield.fill" : (isDenied ? "xmark.shield.fill" : "doc.badge.gearshape.fill"),
                    color: badgeColor
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("剪贴板访问策略（macOS 15.4+）")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("当前状态：\(state.displayLabel)")
                        .font(.system(size: 10.5))
                        .foregroundColor(isDenied ? .red : .secondary)
                }

                Spacer(minLength: 8)

                if isAllowed {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text("始终允许")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.12))
                    .clipShape(Capsule())
                } else {
                    Button(isDenied ? "去开启" : "打开设置") {
                        ClipboardMonitor.openPasteboardPrivacySettings()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(isDenied ? .white : .accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(isDenied ? Color.red : Color.accentColor.opacity(0.14))
                    .cornerRadius(6)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }
}
