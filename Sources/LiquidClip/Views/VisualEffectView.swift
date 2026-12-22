/**
 * [INPUT]: 依赖 SwiftUI 与 AppKit（NSVisualEffectView 及 macOS 26+ 原生 NSGlassEffectView / .glassEffect）
 * [OUTPUT]: 提供原生 Liquid Glass 面板宿主 NativeGlassPanelHost、向后兼容 VisualEffectBlur、自适应浮层/胶囊/描边修饰器与环境键 usesNativeWindowGlass
 * [POS]: 视觉材质基础层，统一支撑 macOS 14–27 的窗口玻璃、弹窗材质与深浅色自适应边框
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import SwiftUI
import AppKit

// MARK: - Environment Keys

private struct UsesNativeWindowGlassKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    /// True when the enclosing NSPanel already hosts the content inside a native macOS 26+ NSGlassEffectView.
    var usesNativeWindowGlass: Bool {
        get { self[UsesNativeWindowGlassKey.self] }
        set { self[UsesNativeWindowGlassKey.self] = newValue }
    }
}

// MARK: - Native AppKit Liquid Glass Window Host

@MainActor
public enum NativeGlassPanelHost {
    /// Wraps a SwiftUI root view inside NSGlassEffectView on macOS 26+, falling back to a plain NSHostingView on macOS 14–15.
    public static func makeContentView<Content: View>(
        for rootView: Content,
        size: NSSize,
        cornerRadius: CGFloat = 16
    ) -> NSView {
        if #available(macOS 26.0, *) {
            let hosted = rootView.environment(\.usesNativeWindowGlass, true)
            let hostingView = NSHostingView(rootView: hosted)
            hostingView.sizingOptions = []
            hostingView.frame = NSRect(origin: .zero, size: size)
            hostingView.autoresizingMask = [.width, .height]

            let glassView = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
            glassView.style = .regular
            glassView.cornerRadius = cornerRadius
            glassView.autoresizingMask = [.width, .height]
            glassView.contentView = hostingView
            return glassView
        } else {
            let hostingView = NSHostingView(rootView: rootView)
            hostingView.frame = NSRect(origin: .zero, size: size)
            hostingView.autoresizingMask = [.width, .height]
            return hostingView
        }
    }
}

// MARK: - Legacy NSVisualEffectView Bridge (macOS 14–15 & Fallback)

public struct VisualEffectBlur: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var state: NSVisualEffectView.State
    public var isEmphasized: Bool

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active,
        isEmphasized: Bool = false
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
        self.isEmphasized = isEmphasized
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = state
        visualEffectView.isEmphasized = isEmphasized
        return visualEffectView
    }

    public func updateNSView(_ visualEffectView: NSVisualEffectView, context: Context) {
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = state
        visualEffectView.isEmphasized = isEmphasized
    }
}

// MARK: - Adaptive Specular / Hairline Borders (Light & Dark Mode Safe)

public struct AdaptiveHairlineStroke<S: InsettableShape>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let shape: S
    private let lineWidth: CGFloat
    private let darkOpacity: Double
    private let lightOpacity: Double

    public init(shape: S, lineWidth: CGFloat = 0.6, darkOpacity: Double = 0.12, lightOpacity: Double = 0.10) {
        self.shape = shape
        self.lineWidth = lineWidth
        self.darkOpacity = darkOpacity
        self.lightOpacity = lightOpacity
    }

    public var body: some View {
        let color = colorScheme == .dark
            ? Color.white.opacity(darkOpacity)
            : Color.black.opacity(lightOpacity)
        shape.stroke(color, lineWidth: lineWidth)
    }
}

public extension View {
    func adaptiveBorder(
        cornerRadius: CGFloat,
        style: RoundedCornerStyle = .continuous,
        lineWidth: CGFloat = 0.6,
        darkOpacity: Double = 0.10,
        lightOpacity: Double = 0.09
    ) -> some View {
        self.overlay(
            AdaptiveHairlineStroke(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: style),
                lineWidth: lineWidth,
                darkOpacity: darkOpacity,
                lightOpacity: lightOpacity
            )
        )
    }

    func adaptiveCapsuleBorder(
        lineWidth: CGFloat = 0.5,
        darkOpacity: Double = 0.12,
        lightOpacity: Double = 0.10
    ) -> some View {
        self.overlay(
            AdaptiveHairlineStroke(
                shape: Capsule(),
                lineWidth: lineWidth,
                darkOpacity: darkOpacity,
                lightOpacity: lightOpacity
            )
        )
    }

    func adaptiveCircleBorder(
        lineWidth: CGFloat = 0.8,
        darkOpacity: Double = 0.25,
        lightOpacity: Double = 0.12
    ) -> some View {
        self.overlay(
            AdaptiveHairlineStroke(
                shape: Circle(),
                lineWidth: lineWidth,
                darkOpacity: darkOpacity,
                lightOpacity: lightOpacity
            )
        )
    }
}

// MARK: - Adaptive Surfaces (Respect macOS 27 Liquid Glass Slider & Reduce Transparency)

private struct AdaptiveModalSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(shape)
                .adaptiveBorder(cornerRadius: cornerRadius, lineWidth: 1, darkOpacity: 0.22, lightOpacity: 0.14)
        } else if #available(macOS 26.0, *) {
            // Avoid glass-on-glass inside the floating panel; regularMaterial follows macOS 27 tint slider cleanly.
            content
                .background(.regularMaterial, in: shape)
                .clipShape(shape)
                .adaptiveBorder(cornerRadius: cornerRadius, lineWidth: 0.8, darkOpacity: 0.22, lightOpacity: 0.12)
        } else {
            content
                .background(VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active))
                .clipShape(shape)
                .adaptiveBorder(cornerRadius: cornerRadius, lineWidth: 1, darkOpacity: 0.24, lightOpacity: 0.14)
        }
    }
}

private struct AdaptiveGlassCapsuleModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            content
                .glassEffect(.regular, in: Capsule())
        } else if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                .adaptiveCapsuleBorder(lineWidth: 0.8, darkOpacity: 0.25, lightOpacity: 0.15)
        } else {
            content
                .background(VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active))
                .clipShape(Capsule())
                .adaptiveCapsuleBorder(lineWidth: 1, darkOpacity: 0.20, lightOpacity: 0.12)
        }
    }
}

// Legacy Liquid Glass View Modifier for macOS 14–15 fallback panels
public struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat
    var borderOpacity: Double
    @Environment(\.colorScheme) private var colorScheme

    public init(cornerRadius: CGFloat = 16, borderOpacity: Double = 0.22) {
        self.cornerRadius = cornerRadius
        self.borderOpacity = borderOpacity
    }

    public func body(content: Content) -> some View {
        let topColor = colorScheme == .dark
            ? Color.white.opacity(borderOpacity * 1.4)
            : Color.white.opacity(borderOpacity * 2.2)
        let midColor = colorScheme == .dark
            ? Color.white.opacity(borderOpacity * 0.4)
            : Color.black.opacity(borderOpacity * 0.22)
        let bottomColor = Color.black.opacity(borderOpacity * 0.5)

        content
            .background(
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: topColor, location: 0),
                                .init(color: midColor, location: 0.45),
                                .init(color: bottomColor, location: 1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.18), radius: 20, x: 0, y: 10)
    }
}

public extension View {
    func adaptiveModalSurface(cornerRadius: CGFloat = 16) -> some View {
        self.modifier(AdaptiveModalSurfaceModifier(cornerRadius: cornerRadius))
    }

    func adaptiveGlassCapsule() -> some View {
        self.modifier(AdaptiveGlassCapsuleModifier())
    }

    func liquidGlass(cornerRadius: CGFloat = 16, borderOpacity: Double = 0.22) -> some View {
        self.modifier(LiquidGlassModifier(cornerRadius: cornerRadius, borderOpacity: borderOpacity))
    }
}
