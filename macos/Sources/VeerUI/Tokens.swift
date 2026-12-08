import SwiftUI
import VeerCore

/// 4-point spacing grid. Views use these instead of literal values.
nonisolated public enum Spacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
    public static let xxxl: CGFloat = 48
}

nonisolated public enum Radius {
    /// Small marks: keycaps, map legend swatches, a replaced rule's strike-through chip.
    public static let tiny: CGFloat = 4
    public static let small: CGFloat = 6
    public static let medium: CGFloat = 10
    public static let large: CGFloat = 16
    /// The Agent composer's glass container.
    public static let xlarge: CGFloat = 20
    /// `floatingPanel()`, such as onboarding.
    public static let xxlarge: CGFloat = 24
}

nonisolated public enum Metrics {
    public static let readingWidth: CGFloat = 760
    /// An icon-only button's target: the HIG's default control size on macOS (28 × 28 pt).
    public static let iconTarget: CGFloat = 28
    public static let sidebarWidth: CGFloat = 240
    public static let minWindow = CGSize(width: 860, height: 560)
    public static let defaultWindow = CGSize(width: 1080, height: 720)
    /// Below this the page title leaves the profile's name less room beside the toolbar.
    public static let roomyTitleWidth: CGFloat = 960
    public static let attachmentWidth: CGFloat = 220
}

nonisolated public enum Motion {
    public static let quick = Animation.easeOut(duration: 0.15)
    public static let standardDuration = 0.22
    public static let standard = Animation.easeInOut(duration: standardDuration)
    /// The Agent panel and the page beside it: one spring for both, near critically damped so it
    /// settles without a visible bounce.
    public static let panel = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// The top row's glass groups on a page switch: one that stays springs to its new width with a
    /// slight bounce, as the system's glass does.
    public static let toolbar = Animation.spring(duration: 0.38, bounce: 0.14)
    /// The Overview's ripple when the core has started or stopped: state feedback (DESIGN_SPEC, Motion).
    public static let ripple = Animation.easeOut(duration: 0.6)
    /// A keyframe step that should land at once, between the steps of a phase animation.
    public static let step = Animation.linear(duration: 0.01)

    /// `animation`, or none when Reduce Motion is on: what moves or resizes then switches at once.
    /// (A fade may stay; see DESIGN_SPEC, Motion.)
    public static func unlessReduced(_ animation: Animation, _ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

private func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
}

/// One color for each of the appearances people can choose, including Increase Contrast.
private func adaptive(_ name: String, light: NSColor, dark: NSColor, highContrastLight: NSColor, highContrastDark: NSColor) -> Color {
    Color(nsColor: NSColor(name: name) { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: dark
        case .accessibilityHighContrastAqua: highContrastLight
        case .accessibilityHighContrastDarkAqua: highContrastDark
        default: light
        }
    })
}

public extension Color {
    /// Veer green: small-area emphasis only (primary actions, selection, written state).
    static let veerAccent = adaptive("VeerAccent", light: rgb(0.075, 0.46, 0.22), dark: rgb(0.24, 0.80, 0.50),
                                     highContrastLight: rgb(0.039, 0.33, 0.145), highContrastDark: rgb(0.42, 0.91, 0.64))
    /// Veer green behind a label or mark, in primary actions, toolbar toggles and checkboxes. Darker than the accent in
    /// dark, where the accent has to read as text on the window and is too light for a white label.
    /// Darker than it needs on paper: Liquid Glass lightens what it is tinted with.
    static let accentFill = adaptive("VeerAccentFill", light: rgb(0.075, 0.46, 0.22), dark: rgb(0.067, 0.42, 0.196),
                                     highContrastLight: rgb(0.039, 0.33, 0.145), highContrastDark: rgb(0.05, 0.36, 0.16))
    /// A label or glyph on `accentFill`.
    static let onAccent = Color.white
    /// Veer green as text on Liquid Glass (a toast's Retry or Undo). The glass lightens what it draws: the
    /// accent rendered at 3.9:1 on a light toast, below 4.5:1 for small text. In light this is the
    /// accent's Increase Contrast green (rendered 4.5:1 or more, measured); dark keeps the accent.
    static let accentOnGlass = adaptive("VeerAccentOnGlass", light: rgb(0.039, 0.33, 0.145), dark: rgb(0.24, 0.80, 0.50),
                                        highContrastLight: rgb(0.02, 0.25, 0.10), highContrastDark: rgb(0.42, 0.91, 0.64))

    /// Behind the selected row of a sidebar or list: the system's own, which follows the color the
    /// person chose and stays dark enough for a white label, as the plain accent color doesn't.
    static let selectionFill = Color(nsColor: .selectedContentBackgroundColor)

    /// User message bubble: a light wash of the accent with normal text, so the solid accent is
    /// left for primary actions.
    /// Under Increase Contrast the wash is a little stronger, so the bubble stands further from the page.
    static let userBubble = adaptive("VeerBubble", light: rgb(0.88, 0.95, 0.90), dark: rgb(0.16, 0.27, 0.20),
                                     highContrastLight: rgb(0.80, 0.91, 0.83), highContrastDark: rgb(0.18, 0.32, 0.23))
    static let statusSuccess = Color.veerAccent
    /// Not the system's: these are small text, such as a node's delay, on white and on a selected
    /// tile's wash of the accent, where the system's are too faint.
    static let statusWarning = adaptive("VeerWarning", light: rgb(0.659, 0.294, 0.027), dark: .systemOrange,
                                        highContrastLight: rgb(0.58, 0.25, 0.02), highContrastDark: .systemOrange)
    static let statusFailure = adaptive("VeerFailure", light: rgb(0.776, 0.157, 0.157), dark: rgb(1, 0.518, 0.518),
                                        highContrastLight: rgb(0.63, 0.1, 0.1), highContrastDark: rgb(1, 0.62, 0.62))
    static let statusInfo = Color(nsColor: .systemBlue)

    static let surface = Color(nsColor: .windowBackgroundColor)
    static let surfaceRaised = Color(nsColor: .controlBackgroundColor)
    static let separatorLine = Color(nsColor: .separatorColor)
    static let codeBackground = Color(nsColor: .textBackgroundColor)
    static let diffAdded = Color.veerAccent.opacity(0.13)
    /// Quiet fill that sets secondary text (model reasoning) apart from the white page.
    static let subtleFill = Color.primary.opacity(0.05)
    static let diffRemoved = Color(nsColor: .systemRed).opacity(0.11)
}

public enum Typography {
    public static let code = Font.system(.callout, design: .monospaced)
    public static let codeSmall = Font.system(.caption, design: .monospaced)
}

/// Semantic status, always rendered as icon + text.
public enum StatusKind {
    case success, warning, failure, info, neutral

    public var color: Color {
        switch self {
        case .success: .statusSuccess
        case .warning: .statusWarning
        case .failure: .statusFailure
        case .info: .statusInfo
        case .neutral: .secondary
        }
    }

    public var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failure: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        case .neutral: "circle.dashed"
        }
    }

    public init(_ validation: ValidationResult.Status) {
        switch validation {
        case .passed: self = .success
        case .unavailable: self = .warning
        case .failed: self = .failure
        }
    }

    public init(_ verification: RuleSetVerification) {
        switch verification {
        case .verified, .reused: self = .success
        case .unverified: self = .warning
        case .missing: self = .failure
        }
    }
}

public extension RuleSetVerification {
    var label: String {
        switch self {
        case .verified: String(localized: "地址已验证")
        case .unverified: String(localized: "地址未验证（网络不可达）")
        case .missing: String(localized: "地址不存在")
        case .reused: String(localized: "复用已有规则集")
        }
    }
}

public extension Target.Kind {
    var label: String {
        switch self {
        case .group: String(localized: "策略组")
        case .node: String(localized: "节点")
        case .builtin: String(localized: "内置")
        }
    }
}
