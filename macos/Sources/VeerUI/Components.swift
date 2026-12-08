import AppKit
import SwiftUI
import VeerCore

/// Icon + text status label. Color is never the only cue.
public struct StatusBadge: View {
    public init(kind: StatusKind, text: String, compact: Bool = false) {
        self.kind = kind
        self.text = text
        self.compact = compact
    }

    public let kind: StatusKind
    public let text: String
    public var compact = false

    public var body: some View {
        Label {
            Text(text).foregroundStyle(compact ? Color.secondary : Color.primary)
        } icon: {
            Image(systemName: kind.symbol).foregroundStyle(kind.color)
        }
        .font(compact ? .caption : .callout)
        .accessibilityElement(children: .combine)
    }
}

/// Small rounded tag, e.g. "策略组", "新增".
public struct Tag: View {
    public init(text: String, tint: Color = .secondary) {
        self.text = text
        self.tint = tint
    }

    public let text: String
    public var tint: Color = .secondary

    public var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            // One line whatever the room: broken up, it stops reading as a label.
            .fixedSize()
            .foregroundStyle(tint)
            .padding(.horizontal, Spacing.xs + Spacing.xxs)
            .padding(.vertical, Spacing.xxs)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

/// Selectable suggestion pill. Enabled pills carry a faint accent edge and react to the pointer,
/// so they read as clickable; disabled ones (for example in older turns) fade out.
public struct Chip: View {
    public init(text: String, symbol: String? = nil, action: @escaping () -> Void) {
        self.text = text
        self.symbol = symbol
        self.action = action
    }

    public let text: String
    public var symbol: String?
    public let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    public var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                if let symbol { Image(systemName: symbol).imageScale(.small).foregroundStyle(isEnabled ? Color.veerAccent : Color.secondary) }
                Text(text).lineLimit(1)
            }
            .font(.callout)
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs + Spacing.xxs)
            .background(hovering && isEnabled ? Color.veerAccent.opacity(0.12) : Color.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(isEnabled ? Color.veerAccent.opacity(0.35) : Color.separatorLine))
            .opacity(isEnabled ? 1 : 0.6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// Centered empty / error / informational state with optional actions.
public struct StateView: View {
    public init(symbol: String, title: String, message: String? = nil, actionNotice: String? = nil,
                actionTitle: String? = nil, secondaryActionTitle: String? = nil,
                secondaryAction: (() -> Void)? = nil, action: (() -> Void)? = nil) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actionNotice = actionNotice
        self.actionTitle = actionTitle
        self.secondaryActionTitle = secondaryActionTitle
        self.secondaryAction = secondaryAction
        self.action = action
    }

    /// Work under way: a spinner over `title`, read by VoiceOver as the title.
    public init(loading title: String) {
        symbol = ""
        self.title = title
        isLoading = true
    }

    public let symbol: String
    var isLoading = false
    public let title: String
    public var message: String?
    private var actionNotice: String?
    public var actionTitle: String?
    public var secondaryActionTitle: String?
    public var secondaryAction: (() -> Void)?
    public var action: (() -> Void)?

    public var body: some View {
        VStack(spacing: Spacing.md) {
            if isLoading {
                ProgressView().controlSize(.regular).accessibilityHidden(true)
            } else {
                Image(systemName: symbol).font(.title).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            // Centred like the message: a long title (a search, a name) wraps in a narrow column.
            Text(title).font(.headline).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                if let actionNotice {
                    Text(actionNotice).font(.callout).foregroundStyle(.primary).multilineTextAlignment(.center)
                }
                if let secondaryActionTitle, let secondaryAction {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.sm) {
                            Button(actionTitle, action: action).secondaryAction()
                            Button(secondaryActionTitle, action: secondaryAction).secondaryAction()
                        }
                        VStack(spacing: Spacing.sm) {
                            Button(actionTitle, action: action).secondaryAction()
                            Button(secondaryActionTitle, action: secondaryAction).secondaryAction()
                        }
                    }
                } else {
                    Button(actionTitle, action: action).secondaryAction()
                }
            }
        }
        .frame(maxWidth: 320)
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Exit name with its region and kind, used in lists and completions.
public struct ExitLabel: View {
    public init(name: String, region: Region?, kind: Target.Kind? = nil) {
        self.name = name
        self.region = region
        self.kind = kind
    }

    public let name: String
    public let region: Region?
    public var kind: Target.Kind?

    public var body: some View {
        HStack(spacing: Spacing.sm) {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            if let region { Text(region == .unknown ? String(localized: "未指定地区") : region.displayName).font(.caption).foregroundStyle(.secondary) }
            if let kind { Tag(text: kind.label) }
        }
    }
}

/// Primary glass action. Uses native Liquid Glass on macOS 26, where the system falls back to an
/// opaque treatment when Reduce Transparency is on; older systems get the bordered prominent style.
public struct PrimaryActionStyle: ViewModifier {
    public init(size: ControlSize = .large) { self.size = size }

    public let size: ControlSize

    public func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *) {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.borderedProminent)
            }
        }
        .tint(.accentFill)
        .controlSize(size)
    }
}

/// A selected row in a sidebar or list, the same whether the list or something else has the focus. The
/// system dims it when the focus leaves, and a page that moves the focus to its own field makes that
/// flash between the two. Only a window in the background still looks dimmed, as it should.
private struct SelectionHighlight: ViewModifier {
    let isSelected: Bool
    @Environment(\.controlActiveState) private var activeState

    private var isShown: Bool { isSelected && activeState != .inactive }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isShown ? AnyShapeStyle(Color.onAccent) : AnyShapeStyle(.primary))
            .listRowBackground(
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                    .fill(isShown ? Color.selectionFill : .clear)
                    .padding(.horizontal, Spacing.sm + Spacing.xxs),
            )
    }
}

public extension View {
    func selectionHighlight(_ isSelected: Bool) -> some View { modifier(SelectionHighlight(isSelected: isSelected)) }
}

/// Secondary action beside content (Update, Test, Use): clear Liquid Glass on macOS 26, the
/// bordered style before it. Uncolored, so the accent stays on the one primary action.
public struct SecondaryActionStyle: ViewModifier {
    public init() {}

    public func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *) {
                content.buttonStyle(.glass)
            } else {
                content.buttonStyle(.bordered)
            }
        }
        .tint(nil)
    }
}

/// Icon only, in a `Metrics.iconTarget` square that takes the click, not only the glyph. The frame has
/// to be inside the label: a borderless button on macOS is an AppKit button sized to its label, so a
/// frame or content shape around the button leaves its click target at the glyph. The title stays in
/// the label, so VoiceOver still reads it.
public struct IconTargetLabelStyle: LabelStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Label(configuration)
            .labelStyle(.iconOnly)
            .frame(width: Metrics.iconTarget, height: Metrics.iconTarget)
            .contentShape(Rectangle())
    }
}

public extension LabelStyle where Self == IconTargetLabelStyle {
    static var iconTarget: IconTargetLabelStyle { IconTargetLabelStyle() }
}

public extension View {
    func primaryAction(_ size: ControlSize = .large) -> some View { modifier(PrimaryActionStyle(size: size)) }
    func secondaryAction() -> some View { modifier(SecondaryActionStyle()) }

    /// A panel that floats above the window, such as onboarding: Liquid Glass on macOS 26, the
    /// regular material before it. Not for ordinary content, which stays on solid `panel()`.
    func floatingPanel(padding: CGFloat = Spacing.xl) -> some View {
        self.padding(padding).glassSurface(in: RoundedRectangle(cornerRadius: Radius.xxlarge, style: .continuous))
    }

    /// Liquid Glass in `shape` on macOS 26; the regular material with a hairline edge before it.
    @ViewBuilder func glassSurface<S: InsettableShape>(in shape: S) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape).overlay(shape.strokeBorder(Color.separatorLine.opacity(0.6)))
        }
    }

    /// Glass inside a `GlassGroup` that fades in and out where it stands as the view comes and goes,
    /// the same way both ways, instead of morphing out of its neighbour and shrinking back into it.
    /// Before macOS 26, the material in `shape`, which the view's transition fades.
    @ViewBuilder func glassSurface<S: InsettableShape>(in shape: S, id: some Hashable & Sendable, namespace: Namespace.ID) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape).glassEffectID(id, in: namespace).glassEffectTransition(.materialize)
        } else {
            glassSurface(in: shape)
        }
    }

    /// Solid content panel: no glass on content.
    func panel(padding: CGFloat = Spacing.lg) -> some View {
        self.padding(padding)
            .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.large, style: .continuous).strokeBorder(Color.separatorLine.opacity(0.6)))
    }

    /// One part of a `panel()` that a lazy list draws as several of its items, top to bottom, so
    /// that only the items in view are made: the same fill, corners and edge, without padding (each
    /// part pads its own content). Where two parts meet there is no edge.
    func panelSlice(_ slice: PanelSlice) -> some View {
        let top = slice == .whole || slice == .top, bottom = slice == .whole || slice == .bottom
        let shape = UnevenRoundedRectangle(topLeadingRadius: top ? Radius.large : 0, bottomLeadingRadius: bottom ? Radius.large : 0,
                                           bottomTrailingRadius: bottom ? Radius.large : 0, topTrailingRadius: top ? Radius.large : 0,
                                           style: .continuous)
        return background(Color.surfaceRaised, in: shape)
            .overlay {
                // The edge drawn past the open sides and cut there, so only the outer edges show.
                shape.strokeBorder(Color.separatorLine.opacity(0.6))
                    .padding(.top, top ? 0 : -2)
                    .padding(.bottom, bottom ? 0 : -2)
                    .clipped()
                    .allowsHitTesting(false)
            }
    }
}

/// Where a `panelSlice` sits in its panel.
public enum PanelSlice: Sendable {
    case whole, top, middle, bottom
}

/// Neighbouring glass shapes: `GlassEffectContainer` on macOS 26, its content before it. Shapes
/// closer than `spacing` blend.
public struct GlassGroup<Content: View>: View {
    public init(spacing: CGFloat, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    let spacing: CGFloat
    let content: Content

    public var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

public extension View {
    /// The system's own look for selection controls and secondary buttons, rather than Veer's
    /// green, which is kept for the one primary action of a view so it stays easy to find.
    func neutralControl() -> some View { tint(nil) }

    /// A checkbox whose white check reads in dark too, as it doesn't on the accent everything else
    /// inherits. Not by changing that tint: the text caret takes it, and would be dark green on dark.
    func accentCheckbox() -> some View { toggleStyle(.checkbox).tint(.accentFill) }
}

/// The standard SwiftUI segmented picker, with the selected segment in the system's own color (the
/// accent the person chose) rather than Veer's green, as in any other Mac app.
public struct SegmentedControl<Value: Hashable>: View {
    public init(label: String, selection: Binding<Value>, options: [Option]) {
        self.label = label
        _selection = selection
        self.options = options
    }

    public struct Option {
        public init(value: Value, title: String, symbol: String? = nil) {
            self.value = value
            self.title = title
            self.symbol = symbol
        }

        public let value: Value
        public let title: String
        public var symbol: String?
    }

    public let label: String
    @Binding public var selection: Value
    public let options: [Option]

    public var body: some View {
        Picker(label, selection: $selection) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Group {
                    if let symbol = option.symbol {
                        Image(systemName: symbol).accessibilityLabel(option.title).help(option.title)
                    } else {
                        Text(option.title)
                    }
                }
                .tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .neutralControl()
    }
}

/// Pure geometry helpers for `GlassSwitch` drag scrubbing and snapping.
nonisolated public enum GlassSwitchLayout {
    public static func clampedCenterX(for locationX: CGFloat, in frames: [CGRect]) -> CGFloat? {
        guard let minimum = frames.map(\.midX).min(), let maximum = frames.map(\.midX).max() else { return nil }
        return min(max(locationX, minimum), maximum)
    }

    public static func nearestIndex(for centerX: CGFloat, in frames: [CGRect]) -> Int? {
        frames.enumerated().min { abs($0.element.midX - centerX) < abs($1.element.midX - centerX) }?.offset
    }

    public static func lensWidth(at index: Int, in frames: [CGRect], expanded: Bool) -> CGFloat {
        guard frames.indices.contains(index) else { return 44 }
        return frames[index].width + (expanded ? 6 : 0)
    }
}

private struct GlassSwitchFramesKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// A switch that stands alone in the window's top row, on glass that the toolbar gives it. Custom because the system's segmented picker draws its own track there, and only takes on glass
/// inside a real toolbar, which Veer leaves empty (see DESIGN_SPEC). Selection is a shape, not a
/// color, and buttons keep it reachable from the keyboard and VoiceOver. On macOS 26 the selected
/// pill uses interactive Liquid Glass and dragging across segments slides a clear glass lens.
public struct GlassSwitch<Value: Hashable>: View {
    public init(label: String, selection: Binding<Value>, options: [Option]) {
        self.label = label
        _selection = selection
        self.options = options
    }

    public struct Option {
        public init(value: Value, title: String, symbol: String? = nil) {
            self.value = value
            self.title = title
            self.symbol = symbol
        }

        public let value: Value
        public let title: String
        public let symbol: String?
    }

    public let label: String
    @Binding public var selection: Value
    public let options: [Option]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var indicator
    @State private var segmentFrames: [Int: CGRect] = [:]
    @GestureState private var dragLocationX: CGFloat?

    private static var trackSpace: String { "GlassSwitchTrack" }

    private var orderedFrames: [CGRect] {
        let frames = options.indices.compactMap { segmentFrames[$0] }
        return frames.count == options.count ? frames : []
    }

    private var selectedIndex: Int? { options.firstIndex { $0.value == selection } }

    private var dragCenterX: CGFloat? {
        guard isEnabled, let dragLocationX, !orderedFrames.isEmpty else { return nil }
        return GlassSwitchLayout.clampedCenterX(for: dragLocationX, in: orderedFrames)
    }

    private var dragTargetIndex: Int? {
        dragCenterX.flatMap { GlassSwitchLayout.nearestIndex(for: $0, in: orderedFrames) }
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                segmentButton(index: index, option: option)
            }
        }
        .coordinateSpace(name: Self.trackSpace)
        .onPreferenceChange(GlassSwitchFramesKey.self) { segmentFrames = $0 }
        .background { dragFallbackLens }
        .overlay { dragGlassLens }
        .simultaneousGesture(dragGesture)
        .animation(reduceMotion ? nil : Motion.standard, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segmentButton(index: Int, option: Option) -> some View {
        let isSelected = option.value == selection
        return Button { selection = option.value } label: {
            if let symbol = option.symbol {
                Label(option.title, systemImage: symbol).labelStyle(.iconOnly).font(.title3)
            } else {
                Text(option.title).font(.callout.weight(.medium)).padding(.horizontal, Spacing.md)
            }
        }
        .buttonStyle(GlassSwitchButtonStyle())
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: GlassSwitchFramesKey.self, value: [index: proxy.frame(in: .named(Self.trackSpace))])
            }
        }
        .background {
            if isSelected, dragCenterX == nil {
                GlassSwitchSelectionPill(indicator: indicator)
            }
        }
        // A word says it already; a symbol needs the tooltip.
        .help(option.symbol == nil ? "" : option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var dragGlassLens: some View {
        if #available(macOS 26, *), let dragCenterX, !orderedFrames.isEmpty {
            let target = dragTargetIndex ?? selectedIndex ?? 0
            let width = GlassSwitchLayout.lensWidth(at: target, in: orderedFrames, expanded: !reduceMotion)
            let height: CGFloat = reduceMotion ? 32 : 36
            let midY = orderedFrames[target].midY
            Color.clear
                .frame(width: width, height: height)
                .glassEffect(.clear.interactive(), in: Capsule())
                .position(x: dragCenterX, y: midY)
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : Motion.quick, value: width)
        }
    }

    @ViewBuilder private var dragFallbackLens: some View {
        if #unavailable(macOS 26), let dragCenterX, !orderedFrames.isEmpty {
            let target = dragTargetIndex ?? selectedIndex ?? 0
            let width = GlassSwitchLayout.lensWidth(at: target, in: orderedFrames, expanded: false)
            Capsule()
                .fill(Color.primary.opacity(0.14))
                .frame(width: width, height: orderedFrames[target].height)
                .position(x: dragCenterX, y: orderedFrames[target].midY)
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : Motion.quick, value: width)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.trackSpace))
            .updating($dragLocationX) { value, state, _ in
                state = value.location.x
            }
            .onEnded { value in
                let frames = orderedFrames
                guard isEnabled, !frames.isEmpty,
                      let clamped = GlassSwitchLayout.clampedCenterX(for: value.location.x, in: frames),
                      let target = GlassSwitchLayout.nearestIndex(for: clamped, in: frames),
                      options[target].value != selection else { return }
                withAnimation(reduceMotion ? nil : Motion.standard) {
                    selection = options[target].value
                }
            }
    }
}

private struct GlassSwitchSelectionPill: View {
    @Environment(\.isEnabled) private var isEnabled
    let indicator: Namespace.ID

    var body: some View {
        if #available(macOS 26, *) {
            Capsule()
                .fill(Color.primary.opacity(isEnabled ? 0.08 : 0.04))
                .glassEffect(isEnabled ? .regular.interactive() : .regular, in: Capsule())
                .opacity(isEnabled ? 1 : 0.45)
                .matchedGeometryEffect(id: "selection", in: indicator)
        } else {
            Capsule()
                .fill(Color.primary.opacity(isEnabled ? 0.14 : 0.06))
                .matchedGeometryEffect(id: "selection", in: indicator)
        }
    }
}

/// A segment of `GlassSwitch`: a soft highlight on hover and press, under the selection's own.
private struct GlassSwitchButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.primary)
            .opacity(isEnabled ? 1 : 0.35)
            .frame(minWidth: 44, minHeight: 32)
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.06 : 0), in: Capsule())
            .contentShape(Capsule())
            .onHover { hovering = $0 && isEnabled }
            .animation(Motion.quick, value: configuration.isPressed)
            .animation(Motion.quick, value: hovering)
    }
}

/// A key or key combination shown as a keycap, e.g. "⇧↩" or "1": one surface step up with a
/// hairline edge, no gradient or shadow. Decorative for VoiceOver; the action's label says it.
public struct KeyCap: View {
    public init(keys: String) { self.keys = keys }

    public let keys: String

    public var body: some View {
        Text(verbatim: keys)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.xxs / 2)
            .frame(minWidth: Spacing.lg)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.tiny))
            .overlay(RoundedRectangle(cornerRadius: Radius.tiny).strokeBorder(Color.separatorLine))
            .accessibilityHidden(true)
    }
}

/// Keycap followed by what it does, for hint rows.
public struct ShortcutHint: View {
    public init(keys: String, label: String) {
        self.keys = keys
        self.label = label
    }

    public let keys: String
    public let label: String

    public var body: some View {
        HStack(spacing: Spacing.xs) {
            KeyCap(keys: keys)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(keys) \(label)")
    }
}

/// A menu choice like Claude's mode menu: icon, title, what it does, a check when current, and
/// its number key (pressed while the menu is open).
public struct ChoiceRow: View {
    public init(number: Int, symbol: String, title: String, detail: String, selected: Bool, tint: Color? = nil, action: @escaping () -> Void) {
        self.number = number
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.selected = selected
        self.tint = tint
        self.action = action
    }

    public let number: Int
    public let symbol: String
    public let title: String
    public let detail: String
    public let selected: Bool
    public var tint: Color? = nil
    public let action: () -> Void
    @State private var hovering = false

    public var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                Image(systemName: symbol).frame(width: Spacing.lg).foregroundStyle(tint ?? .secondary)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).font(.body).foregroundStyle(tint ?? .primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Spacing.sm)
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.veerAccent).fontWeight(.semibold) }
                KeyCap(keys: "\(number)")
            }
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, Spacing.sm)
            .background(hovering ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
