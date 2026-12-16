import SwiftUI
import AppKit

// MARK: - Colour helper

extension Color {
    /// 0xRRGGBB in sRGB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: opacity)
    }
}

// MARK: - Appearance setting

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    /// nil = follow macOS.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Palette

/// A surface colour pair. The TOP is always lighter than the BOTTOM, as if lit from above.
struct Tone {
    let top: Color
    let bottom: Color

    var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// All colours of the app. Neither theme uses black or white: the dark theme is built from
/// layered shades of indigo, the light theme from layered shades of periwinkle.
///
/// Depth model (the "layered shades" idea): every step closer to the viewer is a lighter shade
///   canvas  <  level1 (panels)  <  level2 (cards on panels)  <  level3 (raised controls)
/// and `inset` is the darker shade used for recessed wells (photo frames, switches).
struct Palette {
    let isDark: Bool

    let canvas: Tone
    let glowA: Color
    let glowB: Color
    let sidebar: Tone

    let level1: Tone
    let level2: Tone
    let level3: Tone
    let inset: Tone

    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let onColor: Color

    let highlight: Color        // light edge ("glow") on top rims
    let shadow: Color           // tinted shadow colour, never pure black

    let accent: Color
    let accentTone: Tone
    let keep: Color
    let keepTone: Tone
    let delete: Color
    let deleteTone: Tone
    let warn: Color
    let info: Color
    let violet: Color

    static let dark = Palette(
        isDark: true,
        canvas: Tone(top: Color(hex: 0x232A74), bottom: Color(hex: 0x161B52)),
        glowA: Color(hex: 0x7A5CFF, opacity: 0.30),
        glowB: Color(hex: 0x2F8CFF, opacity: 0.22),
        sidebar: Tone(top: Color(hex: 0x1D2364), bottom: Color(hex: 0x131748)),
        level1: Tone(top: Color(hex: 0x2E3585), bottom: Color(hex: 0x242B71)),
        level2: Tone(top: Color(hex: 0x384097), bottom: Color(hex: 0x2D348A)),
        level3: Tone(top: Color(hex: 0x3C45B2), bottom: Color(hex: 0x394099)),
        inset: Tone(top: Color(hex: 0x161C51), bottom: Color(hex: 0x202668)),
        textPrimary: Color(hex: 0xF1F3FF),
        textSecondary: Color(hex: 0xBAC1F7),
        textTertiary: Color(hex: 0xA1AAE5),
        onColor: Color(hex: 0xF7F9FF),
        highlight: Color(hex: 0xBFC9FF),
        shadow: Color(hex: 0x060933),
        accent: Color(hex: 0xB1C3FF),
        accentTone: Tone(top: Color(hex: 0x3D63FF), bottom: Color(hex: 0x4F64F0)),
        keep: Color(hex: 0x57E3A4),
        keepTone: Tone(top: Color(hex: 0x188357), bottom: Color(hex: 0x0D8252)),
        delete: Color(hex: 0xFFAFBE),
        deleteTone: Tone(top: Color(hex: 0xE21439), bottom: Color(hex: 0xC62F4E)),
        warn: Color(hex: 0xFFC27A),
        info: Color(hex: 0x7CCBFF),
        violet: Color(hex: 0xCAA9FF)
    )

    static let light = Palette(
        isDark: false,
        canvas: Tone(top: Color(hex: 0xD2DBF7), bottom: Color(hex: 0xBCCAEE)),
        glowA: Color(hex: 0xFFB3DD, opacity: 0.38),
        glowB: Color(hex: 0x8ED0FF, opacity: 0.40),
        sidebar: Tone(top: Color(hex: 0xC8D3F4), bottom: Color(hex: 0xB4C3EB)),
        level1: Tone(top: Color(hex: 0xCFDBFD), bottom: Color(hex: 0xC1D0F6)),
        level2: Tone(top: Color(hex: 0xDCE3FF), bottom: Color(hex: 0xCDD8FA)),
        level3: Tone(top: Color(hex: 0xE2E9FF), bottom: Color(hex: 0xD0DCFD)),
        inset: Tone(top: Color(hex: 0xBCC9EF), bottom: Color(hex: 0xC8D3F4)),
        textPrimary: Color(hex: 0x1C2358),
        textSecondary: Color(hex: 0x424C87),
        textTertiary: Color(hex: 0x495495),
        onColor: Color(hex: 0xF7F9FF),
        highlight: Color(hex: 0xFAFBFF),
        shadow: Color(hex: 0x2A3A94),
        accent: Color(hex: 0x2943E3),
        accentTone: Tone(top: Color(hex: 0x4864F4), bottom: Color(hex: 0x3B50DB)),
        keep: Color(hex: 0x096544),
        keepTone: Tone(top: Color(hex: 0x178259), bottom: Color(hex: 0x0B8358)),
        delete: Color(hex: 0xA82543),
        deleteTone: Tone(top: Color(hex: 0xDE2248), bottom: Color(hex: 0xC0294C)),
        warn: Color(hex: 0x864A0A),
        info: Color(hex: 0x0F5D92),
        violet: Color(hex: 0x6C30D1)
    )

    static func resolve(_ scheme: ColorScheme) -> Palette {
        scheme == .dark ? .dark : .light
    }
}

// MARK: - Environment plumbing

private struct PaletteKey: EnvironmentKey {
    static let defaultValue: Palette = .dark
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Injects the palette that matches the window's current appearance (so the Light / Dark
/// setting and the macOS appearance both flow through), sets default text colour and tint.
struct ThemedModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = Palette.resolve(scheme)
        content
            .environment(\.palette, palette)
            .foregroundStyle(palette.textPrimary)
            .tint(palette.accent)
    }
}

struct ToneModifier: ViewModifier {
    @Environment(\.palette) private var p
    let keyPath: KeyPath<Palette, Color>

    func body(content: Content) -> some View {
        content.foregroundStyle(p[keyPath: keyPath])
    }
}

// MARK: - Depth

enum Depth {
    case low, mid, high

    var scale: Double {
        switch self {
        case .low: return 0.55
        case .mid: return 1.0
        case .high: return 1.5
        }
    }
}

/// Raised surface, built like the video's "depth" recipe:
///  1. a shade that is lighter at the top than at the bottom,
///  2. a thin light rim on the upper edge (soft glow) fading into a darker lower edge,
///  3. THREE shadows of different sizes: contact (tiny), mid, and a large ambient one.
/// Optional hover lift makes the surface rise: bigger shadows and a 2 pt move up.
struct ElevatedModifier: ViewModifier {
    @Environment(\.palette) private var p
    let tone: KeyPath<Palette, Tone>
    let radius: CGFloat
    let depth: Depth
    let lifts: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        let t = p[keyPath: tone]
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let raised = lifts && hovering
        let k = depth.scale * (raised ? 1.5 : 1.0)
        let rim = LinearGradient(
            colors: [p.highlight.opacity(p.isDark ? 0.45 : 0.95),
                     p.highlight.opacity(0.0),
                     p.shadow.opacity(p.isDark ? 0.40 : 0.12)],
            startPoint: .top, endPoint: .bottom)

        content
            .background(shape.fill(t.gradient))
            .overlay(shape.strokeBorder(rim, lineWidth: 1))
            .shadow(color: p.shadow.opacity(0.32 * k), radius: 1.5, x: 0, y: 1)          // contact
            .shadow(color: p.shadow.opacity(0.22 * k), radius: 7 * k, x: 0, y: 3 * k)    // mid
            .shadow(color: p.shadow.opacity(0.18 * k), radius: 22 * k, x: 0, y: 12 * k)  // ambient
            .offset(y: raised ? -2 : 0)
            .animation(.easeOut(duration: 0.16), value: hovering)
            .onHover { inside in
                if lifts { hovering = inside }
            }
    }
}

/// Sunken well (photo frames, segmented switches): the darker shade, with the light/dark
/// rim reversed so it reads as pressed into the surface.
struct RecessedModifier: ViewModifier {
    @Environment(\.palette) private var p
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(p.inset.gradient))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [p.shadow.opacity(p.isDark ? 0.55 : 0.28),
                                 p.highlight.opacity(p.isDark ? 0.18 : 0.60)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
            .clipShape(shape)
    }
}

extension View {
    func themed() -> some View { modifier(ThemedModifier()) }

    func tone(_ keyPath: KeyPath<Palette, Color>) -> some View {
        modifier(ToneModifier(keyPath: keyPath))
    }

    func elevated(_ tone: KeyPath<Palette, Tone> = \.level1,
                  radius: CGFloat = 16,
                  depth: Depth = .mid,
                  lifts: Bool = false) -> some View {
        modifier(ElevatedModifier(tone: tone, radius: radius, depth: depth, lifts: lifts))
    }

    func recessed(radius: CGFloat = 10) -> some View {
        modifier(RecessedModifier(radius: radius))
    }

    /// Standard panel: padding + level-1 elevation.
    func cardStyle(padding: CGFloat = 16, lifts: Bool = false) -> some View {
        self.padding(padding).elevated(\.level1, radius: 16, depth: .mid, lifts: lifts)
    }
}

// MARK: - Background

/// Soft two-glow gradient canvas behind everything (colourful, never black or white).
struct AppBackground: View {
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            LinearGradient(colors: [p.canvas.top, p.canvas.bottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [p.glowA, .clear], center: .topLeading, startRadius: 0, endRadius: 720)
            RadialGradient(colors: [p.glowB, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 820)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Button styles

/// Everyday button: raised level-3 surface, accent text, presses "into" the surface.
struct SoftButtonStyle: ButtonStyle {
    @Environment(\.palette) private var p
    @Environment(\.isEnabled) private var isEnabled
    var textColor: KeyPath<Palette, Color> = \.accent

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(p[keyPath: textColor])
            .background(shape.fill(p.level3.gradient))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [p.highlight.opacity(p.isDark ? 0.40 : 0.95), p.highlight.opacity(0)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.30), radius: 1, x: 0, y: 1)
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.20), radius: 5, x: 0, y: 3)
            .scaleEffect(pressed ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Primary call-to-action: saturated gradient, light rim, layered shadows.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.palette) private var p
    @Environment(\.isEnabled) private var isEnabled
    var tone: KeyPath<Palette, Tone> = \.accentTone

    func makeBody(configuration: Configuration) -> some View {
        let t = p[keyPath: tone]
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(.headline)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .foregroundStyle(p.onColor)
            .background(shape.fill(t.gradient))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [p.highlight.opacity(0.65), p.highlight.opacity(0)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.35), radius: 1.5, x: 0, y: 1)
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.28), radius: 8, x: 0, y: 4)
            .shadow(color: t.bottom.opacity(pressed ? 0 : 0.35), radius: 16, x: 0, y: 8)
            .scaleEffect(pressed ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// KEEP / DELETE toggle: raised when off, filled with the green / red tone when active.
struct DecisionButtonStyle: ButtonStyle {
    @Environment(\.palette) private var p
    let active: Bool
    let kind: Decision

    func makeBody(configuration: Configuration) -> some View {
        let tone = (kind == .keep) ? p.keepTone : p.deleteTone
        let textColor = (kind == .keep) ? p.keep : p.delete
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(.callout.weight(.semibold))
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .foregroundStyle(active ? p.onColor : textColor)
            .background(shape.fill(active ? tone.gradient : p.level3.gradient))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [p.highlight.opacity(active ? 0.55 : (p.isDark ? 0.35 : 0.9)),
                                        p.highlight.opacity(0)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.30), radius: 1, x: 0, y: 1)
            .shadow(color: p.shadow.opacity(pressed ? 0 : 0.22), radius: 5, x: 0, y: 3)
            .scaleEffect(pressed ? 0.98 : 1)
    }
}
