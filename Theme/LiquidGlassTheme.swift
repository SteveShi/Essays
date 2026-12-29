import SwiftUI
import Foundation

struct LiquidGlassTheme {
    static let colors = ThemeColors()
    static let typography = ThemeTypography()
    static let spacing = ThemeSpacing()
    static let animation = ThemeAnimation()
}

struct ThemeColors {
    let background = Color.clear
    #if os(macOS)
    let windowBackground = Color(nsColor: .windowBackgroundColor)
    let secondaryBackground = Color(nsColor: .controlBackgroundColor)
    let tertiaryBackground = Color(nsColor: .underPageBackgroundColor)
    let text = Color(nsColor: .labelColor)
    let secondaryText = Color(nsColor: .secondaryLabelColor)
    let tertiaryText = Color(nsColor: .tertiaryLabelColor)
    let separator = Color(nsColor: .separatorColor)
    let border = Color(nsColor: .separatorColor)
    let sidebarBackground = Color(nsColor: .windowBackgroundColor)
    #else
    let windowBackground = Color(.systemGroupedBackground)
    let secondaryBackground = Color(.secondarySystemGroupedBackground)
    let tertiaryBackground = Color(.tertiarySystemGroupedBackground)
    let text = Color.primary
    let secondaryText = Color.secondary
    let tertiaryText = Color(.tertiaryLabel)
    let separator = Color(.separator)
    let border = Color(.separator)
    let sidebarBackground = Color(.systemGroupedBackground)
    #endif

    let accent = Color.accentColor
    let accentHover = Color.accentColor.opacity(0.85)

    let success = Color.green
    let warning = Color.orange
    let error = Color.red
    let info = Color.blue

    let tagBackground = Color.accentColor.opacity(0.14)
    let tagText = Color.accentColor

    let pinnedBackground = Color.orange.opacity(0.12)
    let pinnedBorder = Color.orange.opacity(0.35)

    let hoverOverlay = Color.primary.opacity(0.05)
    let pressedOverlay = Color.primary.opacity(0.09)

    func cardFill(
        isHovered: Bool,
        isSelected: Bool = false,
        colorScheme: ColorScheme,
        reduceTransparency: Bool = false
    ) -> Color {
        if isSelected {
            return Color.accentColor.opacity(reduceTransparency ? 0.18 : 0.12)
        }
        #if os(macOS)
        if reduceTransparency {
            return Color(nsColor: .controlBackgroundColor)
        }
        switch colorScheme {
        case .dark:
            return isHovered
                ? Color(nsColor: .controlBackgroundColor)
                : Color(nsColor: .controlBackgroundColor).opacity(0.82)
        case .light:
            return isHovered
                ? Color(nsColor: .textBackgroundColor)
                : Color(nsColor: .controlBackgroundColor)
        @unknown default:
            return Color(nsColor: .controlBackgroundColor)
        }
        #else
        return Color(.secondarySystemGroupedBackground)
        #endif
    }
}

/// Semantic Dynamic Type typography scale conforming to Apple HIG.
struct ThemeTypography {
    let largeTitle = Font.largeTitle.weight(.semibold)
    let title = Font.title.weight(.semibold)
    let title2 = Font.title2.weight(.semibold)
    let title3 = Font.title3.weight(.semibold)
    let headline = Font.headline
    let body = Font.body
    let callout = Font.callout
    let subheadline = Font.subheadline
    let footnote = Font.footnote
    let caption = Font.caption
    let caption2 = Font.caption2

    let monoBody = Font.system(.callout, design: .monospaced)
    let monoCaption = Font.system(.caption, design: .monospaced)
}

struct ThemeSpacing {
    let extraSmall: CGFloat = 4
    let small: CGFloat = 8
    let medium: CGFloat = 12
    let standard: CGFloat = 16
    let large: CGFloat = 20
    let extraLarge: CGFloat = 24
    let huge: CGFloat = 32

    let cardPadding: CGFloat = 16
    let sectionSpacing: CGFloat = 24
    let listItemSpacing: CGFloat = 12

    let sidebarMinWidth: CGFloat = 200
    let sidebarIdealWidth: CGFloat = 230
    let sidebarMaxWidth: CGFloat = 280
    let contentMinWidth: CGFloat = 320
    let contentIdealWidth: CGFloat = 380
    let detailMinWidth: CGFloat = 420
    let readingMaxWidth: CGFloat = 700
}

struct ThemeAnimation {
    let fast: Double = 0.15
    let standard: Double = 0.25
    let slow: Double = 0.35

    let spring = Animation.spring(response: 0.3, dampingFraction: 0.75, blendDuration: 0)
    let easeInOut = Animation.easeInOut(duration: 0.25)
    let easeOut = Animation.easeOut(duration: 0.18)

    func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

/// Crisp, high-legibility surface for content cards (no glass stacking on content layer).
private struct ContentCardSurfaceModifier: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let strokeColor: Color = {
            if isSelected {
                return LiquidGlassTheme.colors.accent.opacity(contrast == .increased ? 0.9 : 0.6)
            }
            if isHovered {
                return LiquidGlassTheme.colors.accent.opacity(contrast == .increased ? 0.65 : 0.35)
            }
            return LiquidGlassTheme.colors.border.opacity(contrast == .increased ? 0.7 : 0.28)
        }()

        content
            .background(
                shape
                    .fill(
                        LiquidGlassTheme.colors.cardFill(
                            isHovered: isHovered,
                            isSelected: isSelected,
                            colorScheme: colorScheme,
                            reduceTransparency: reduceTransparency
                        )
                    )
                    .overlay(
                        shape.stroke(
                            strokeColor,
                            lineWidth: isSelected || contrast == .increased ? 1.0 : 0.5
                        )
                    )
            )
    }
}

/// Translucent floating surface strictly reserved for navigation/control chrome (quick capture, comment bar).
private struct AdaptiveControlSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape
                        .fill(LiquidGlassTheme.colors.secondaryBackground)
                        .overlay(
                            shape.stroke(
                                LiquidGlassTheme.colors.border.opacity(contrast == .increased ? 0.85 : 0.45),
                                lineWidth: contrast == .increased ? 1.0 : 0.5
                            )
                        )
                } else {
                    if #available(macOS 26.0, iOS 26.0, *) {
                        shape
                            .fill(Color.clear)
                            .glassEffect(.regular, in: shape)
                            .overlay(
                                shape.stroke(
                                    LiquidGlassTheme.colors.border.opacity(contrast == .increased ? 0.75 : 0.22),
                                    lineWidth: contrast == .increased ? 1.0 : 0.5
                                )
                            )
                    } else {
                        shape
                            .fill(.regularMaterial)
                            .overlay(
                                shape.stroke(
                                    LiquidGlassTheme.colors.border.opacity(contrast == .increased ? 0.75 : 0.28),
                                    lineWidth: contrast == .increased ? 1.0 : 0.5
                                )
                            )
                    }
                }
            }
    }
}

extension View {
    func contentCardSurface(
        isSelected: Bool = false,
        isHovered: Bool = false,
        cornerRadius: CGFloat = 12
    ) -> some View {
        modifier(
            ContentCardSurfaceModifier(
                isSelected: isSelected,
                isHovered: isHovered,
                cornerRadius: cornerRadius
            )
        )
    }

    func adaptiveControlSurface(cornerRadius: CGFloat = 14) -> some View {
        modifier(AdaptiveControlSurfaceModifier(cornerRadius: cornerRadius))
    }
}
