import Observation
import SwiftUI
import UIKit

/// Unified horizontal capsule segment strip matching HomeView typography, pill sizing, and Liquid Glass chrome.
public struct FloatingTabStrip<Item: Identifiable & Hashable>: View where Item.ID: Hashable {
    public let items: [Item]
    public let selection: Item?
    public let titleProvider: (Item) -> String
    public var badgeProvider: ((Item) -> Int)?
    public var badgeRevision: Int
    public var onSelect: (Item) -> Void
    public var onReselect: ((Item) -> Void)?

    public init(
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        badgeProvider: ((Item) -> Int)? = nil,
        badgeRevision: Int = 0,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil
    ) {
        self.items = items
        self.selection = selection
        self.titleProvider = titleProvider
        self.badgeProvider = badgeProvider
        self.badgeRevision = badgeRevision
        self.onSelect = onSelect
        self.onReselect = onReselect
    }

    public var body: some View {
        let _ = badgeRevision
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            let isSelected = (selection?.id == item.id)
                            let unreadCount = badgeProvider?(item) ?? 0
                            Button {
                                if isSelected {
                                    onReselect?(item)
                                } else {
                                    withAnimation(.snappy(duration: 0.24)) {
                                        onSelect(item)
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(titleProvider(item))
                                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                        .lineLimit(1)
                                    if unreadCount > 0 {
                                        Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                                            .font(.caption2.weight(.bold))
                                            .monospacedDigit()
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.red, in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .contentShape(Capsule())
                                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                .glassEffect(.regular.interactive(), in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Capsule())
                            .id(item.id)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .onChange(of: selection?.id) { _, newID in
                guard let newID else { return }
                withAnimation(.snappy(duration: 0.24)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }
}

/// Bottom-right Pomodoro-style vertical tick wheel category switcher.
/// Renders bare floating typography and ruler ticks with top/bottom blur fade,
/// supporting tap switching, center tap scroll-to-top, flick scrolling, and long-press focused scrubbing.
public struct FloatingVerticalCategoryWheel<Item: Identifiable & Hashable>: View where Item.ID: Hashable {
    public let items: [Item]
    public let selection: Item?
    public let titleProvider: (Item) -> String
    public var onSelect: (Item) -> Void
    public var onReselect: ((Item) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var wheelPosition: CGFloat = 0
    @State private var dragStartPosition: CGFloat = 0
    @State private var isDragging = false
    @State private var isFocused = false
    @State private var pressSessionID: UUID?
    @State private var pressMovedBeyondTap = false
    @State private var lastDetentIndex = 0
    @State private var focusHapticTick = 0
    @State private var detentHapticTick = 0
    @State private var globalFrame: CGRect = .zero
    @GestureState private var isPressActive = false

    public init(
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil
    ) {
        self.items = items
        self.selection = selection
        self.titleProvider = titleProvider
        self.onSelect = onSelect
        self.onReselect = onReselect
    }

    private var maxIndex: Int {
        max(0, items.count - 1)
    }

    private var selectedIndex: Int {
        guard !items.isEmpty else { return 0 }
        if let selection, let idx = items.firstIndex(where: { $0.id == selection.id }) {
            return idx
        }
        return 0
    }

    private var rowPitch: CGFloat {
        isFocused ? 33 : 28
    }

    private var wheelWidth: CGFloat {
        isFocused ? 94 : 76
    }

    private var wheelHeight: CGFloat {
        isFocused ? 166 : 114
    }

    private var contrastShadowColor: Color {
        colorScheme == .dark ? Color.black.opacity(0.75) : Color(.systemBackground).opacity(0.88)
    }

    private func clampedIndex(_ raw: Int) -> Int {
        min(maxIndex, max(0, raw))
    }

    private func rubberBandPosition(_ raw: CGFloat) -> CGFloat {
        let upper = CGFloat(maxIndex)
        if raw < 0 {
            return raw * 0.28
        }
        if raw > upper {
            return upper + (raw - upper) * 0.28
        }
        return raw
    }

    private var minorTickOffsets: [CGFloat] {
        guard items.count > 1 else { return [] }
        let radius = isFocused ? 2.8 : 2.1
        let minSlot = max(0, Int(floor((Double(wheelPosition) - radius) * 4.0)))
        let maxSlot = min(maxIndex * 4, Int(ceil((Double(wheelPosition) + radius) * 4.0)))
        guard minSlot <= maxSlot else { return [] }
        var result: [CGFloat] = []
        result.reserveCapacity(maxSlot - minSlot + 1)
        for q in minSlot...maxSlot where q % 4 != 0 {
            result.append(CGFloat(q) * 0.25)
        }
        return result
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            // Minor Pomodoro ruler ticks between category slots
            ForEach(minorTickOffsets, id: \.self) { stepPos in
                let dist = stepPos - wheelPosition
                let absDist = abs(dist)
                let opacity = max(0.0, 1.0 - Double(absDist) * (isFocused ? 0.34 : 0.44))
                let tilt = Double(max(-52, min(52, -dist * 17)))
                let blurRadius = max(0, (absDist - 0.45) * 1.1)

                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.26 * opacity))
                    .frame(width: isFocused ? 6 : 5, height: 1.2)
                    .blur(radius: blurRadius)
                    .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                    .offset(y: dist * rowPitch)
            }

            // Major category rows + major ticks
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let dist = CGFloat(idx) - wheelPosition
                let absDist = abs(dist)
                let visibleLimit: CGFloat = isFocused ? 3.2 : 2.4
                if absDist <= visibleLimit {
                    let isHighlighted = absDist < 0.45
                    let rowOpacity = isHighlighted
                        ? 1.0
                        : max(0.0, 1.0 - Double(absDist) * (isFocused ? 0.30 : 0.38))
                    let rowScale = max(0.76, 1.0 - absDist * 0.085)
                    let tilt = Double(max(-52, min(52, -dist * 17)))
                    let blurRadius = max(0, (absDist - 0.35) * 1.2)

                    HStack(spacing: 6) {
                        Spacer(minLength: 0)
                        Text(titleProvider(item))
                            .font(.system(
                                size: isHighlighted ? (isFocused ? 13.5 : 12.5) : 11,
                                weight: isHighlighted ? .semibold : .medium,
                                design: .rounded
                            ))
                            .foregroundStyle(
                                isHighlighted
                                    ? AnyShapeStyle(Color.accentColor)
                                    : AnyShapeStyle(Color.primary.opacity(0.80))
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)

                        Capsule(style: .continuous)
                            .fill(isHighlighted ? Color.accentColor : Color.primary.opacity(0.38))
                            .frame(
                                width: isHighlighted ? (isFocused ? 16 : 13) : 8,
                                height: isHighlighted ? 2.5 : 1.5
                            )
                    }
                    .frame(width: wheelWidth - 4, alignment: .trailing)
                    .scaleEffect(rowScale, anchor: .trailing)
                    .opacity(rowOpacity)
                    .blur(radius: blurRadius)
                    .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                    .offset(y: dist * rowPitch)
                }
            }

            // Subtle focal indicator dot anchored at vertical center
            Circle()
                .fill(Color.accentColor.opacity(isFocused ? 0.95 : 0.72))
                .frame(width: isFocused ? 4 : 3, height: isFocused ? 4 : 3)
                .offset(x: 4)
        }
        .frame(width: wheelWidth, height: wheelHeight, alignment: .trailing)
        .shadow(color: contrastShadowColor, radius: 3, x: 0, y: 0)
        .shadow(color: contrastShadowColor, radius: 1.2, x: 0, y: 0)
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.55), location: 0.14),
                    .init(color: .black, location: 0.30),
                    .init(color: .black, location: 0.70),
                    .init(color: .black.opacity(0.55), location: 0.86),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .scaleEffect(isFocused ? 1.08 : 1.0, anchor: .bottomTrailing)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { geo in
            geo.frame(in: .global)
        } action: { _, newFrame in
            globalFrame = newFrame
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($isPressActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        pressMovedBeyondTap = false
                        dragStartPosition = wheelPosition
                        lastDetentIndex = clampedIndex(Int(round(wheelPosition)))
                        pressSessionID = UUID()
                    }
                    let moved = hypot(value.translation.width, value.translation.height)
                    if moved >= 6 {
                        pressMovedBeyondTap = true
                        if !isFocused {
                            pressSessionID = nil
                        }
                        let rawPos = dragStartPosition - (value.translation.height / rowPitch)
                        let nextPos = rubberBandPosition(rawPos)
                        wheelPosition = nextPos
                        let nearest = clampedIndex(Int(round(nextPos)))
                        if nearest != lastDetentIndex {
                            lastDetentIndex = nearest
                            detentHapticTick &+= 1
                        }
                    }
                }
                .onEnded { value in
                    pressSessionID = nil
                    let moved = hypot(value.translation.width, value.translation.height)
                    let currentIdx = selectedIndex
                    let wasFocused = isFocused
                    isDragging = false

                    let targetIdx: Int
                    if moved < 6 {
                        if wasFocused {
                            targetIdx = currentIdx
                        } else {
                            let tapOffsetY = value.location.y - globalFrame.midY
                            let delta = Int((tapOffsetY / rowPitch).rounded())
                            targetIdx = clampedIndex(currentIdx + delta)
                            if targetIdx == currentIdx {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                    isFocused = false
                                    wheelPosition = CGFloat(targetIdx)
                                }
                                if items.indices.contains(targetIdx) {
                                    onReselect?(items[targetIdx])
                                }
                                return
                            }
                            detentHapticTick &+= 1
                        }
                    } else {
                        let velocityLead = max(-rowPitch * 2.5, min(rowPitch * 2.5, value.predictedEndTranslation.height - value.translation.height))
                        let projectedPos = wheelPosition - (velocityLead * 0.45) / rowPitch
                        targetIdx = clampedIndex(Int(projectedPos.rounded()))
                    }

                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        isFocused = false
                        wheelPosition = CGFloat(targetIdx)
                    }
                    lastDetentIndex = targetIdx
                    if targetIdx != currentIdx, items.indices.contains(targetIdx) {
                        onSelect(items[targetIdx])
                    }
                }
        )
        .task(id: pressSessionID) {
            guard pressSessionID != nil else { return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, isPressActive, isDragging, !pressMovedBeyondTap else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                isFocused = true
            }
            focusHapticTick &+= 1
        }
        .onChange(of: isPressActive) { _, active in
            if !active && isDragging {
                pressSessionID = nil
                isDragging = false
                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                    isFocused = false
                    wheelPosition = CGFloat(selectedIndex)
                }
            }
        }
        .onAppear {
            let idx = selectedIndex
            wheelPosition = CGFloat(idx)
            lastDetentIndex = idx
        }
        .onChange(of: selection?.id) { _, _ in
            guard !isDragging else { return }
            let idx = selectedIndex
            lastDetentIndex = idx
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                wheelPosition = CGFloat(idx)
            }
        }
        .onChange(of: items.map(\.id)) { _, _ in
            guard !isDragging else { return }
            let idx = selectedIndex
            lastDetentIndex = idx
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                wheelPosition = CGFloat(idx)
            }
        }
        .sensoryFeedback(.selection, trigger: detentHapticTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: focusHapticTick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("分类切换滚轮")
        .accessibilityValue(items.indices.contains(selectedIndex) ? titleProvider(items[selectedIndex]) : "")
    }
}

public extension View {
    /// Attaches a bottom-right vertical category wheel overlay with smooth cloud insertion/removal animations.
    func bottomRightCategoryWheel<Item: Identifiable & Hashable>(
        isVisible: Bool = true,
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil
    ) -> some View where Item.ID: Hashable {
        let shouldShow = isVisible && items.count > 1
        return self
            .overlay(alignment: .bottomTrailing) {
                Group {
                    if shouldShow {
                        FloatingVerticalCategoryWheel(
                            items: items,
                            selection: selection,
                            titleProvider: titleProvider,
                            onSelect: onSelect,
                            onReselect: onReselect
                        )
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .transition(
                            .opacity
                                .combined(with: .scale(scale: 0.82, anchor: .bottomTrailing))
                                .combined(with: .offset(y: 10))
                        )
                    }
                }
                .animation(.spring(response: 0.36, dampingFraction: 0.85), value: shouldShow)
            }
    }
}


private struct ToolbarContainerWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

public extension EnvironmentValues {
    var toolbarContainerWidth: CGFloat? {
        get { self[ToolbarContainerWidthKey.self] }
        set { self[ToolbarContainerWidthKey.self] = newValue }
    }
}

private struct ToolbarContainerWidthReaderModifier: ViewModifier {
    @State private var width: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.width
            } action: { _, newWidth in
                if newWidth > 0, abs((width ?? 0) - newWidth) > 0.5 {
                    width = newWidth
                }
            }
            .environment(\.toolbarContainerWidth, width)
    }
}

public extension View {
    /// Captures the enclosing container width so top-bar `ToolbarCategoryStrip`s size dynamically
    /// without overflowing into the navigation bar's overflow menu.
    func measureToolbarContainerWidth() -> some View {
        modifier(ToolbarContainerWidthReaderModifier())
    }
}

/// Declarative horizontal space budget for `ToolbarCategoryStrip` based on neighboring bar items.
public struct ToolbarStripBudget: Sendable, Equatable {
    public var hasBackButton: Bool
    public var extraLeadingWidth: CGFloat
    public var trailingIconCount: Int
    public var trailingCustomWidth: CGFloat
    public var iPadMaxCap: CGFloat

    public init(
        hasBackButton: Bool = false,
        extraLeadingWidth: CGFloat = 0,
        trailingIconCount: Int = 0,
        trailingCustomWidth: CGFloat = 0,
        iPadMaxCap: CGFloat = 460
    ) {
        self.hasBackButton = hasBackButton
        self.extraLeadingWidth = extraLeadingWidth
        self.trailingIconCount = trailingIconCount
        self.trailingCustomWidth = trailingCustomWidth
        self.iPadMaxCap = iPadMaxCap
    }

    public func resolvedMaxWidth(forContainerWidth containerWidth: CGFloat) -> CGFloat {
        let hasTrailing = trailingIconCount > 0 || trailingCustomWidth > 0
        // Account for iOS 26 UINavigationBar horizontal margins, glass platter padding,
        // and trailing bar breathing room even when no trailing actions exist.
        let baseChrome: CGFloat = hasTrailing ? 72 : 68
        // Assumes `.minimal` icon-only back pill (~44pt + spacing); custom/leading items use extraLeadingWidth.
        let leadingReserved = (hasBackButton ? 58 : 0) + extraLeadingWidth
        let trailingIconsReserved: CGFloat
        if trailingIconCount <= 0 {
            trailingIconsReserved = 0
        } else {
            trailingIconsReserved = 44 + CGFloat(trailingIconCount - 1) * 50
        }
        let totalOverhead = baseChrome + leadingReserved + trailingIconsReserved + trailingCustomWidth
        return min(iPadMaxCap, max(136, floor(containerWidth - totalOverhead)))
    }
}

private struct MinimalBackButtonModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .background {
                MinimalBackButtonObserver(isActive: isActive)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
            }
    }
}

public extension View {
    /// Collapses the pushing screen's back button title to `.minimal` (chevron pill only) while
    /// this view displays a top-bar `ToolbarCategoryStrip`, restoring it on pop so unrelated
    /// destinations keep their native back button label.
    func c001MinimalBackButton(isActive: Bool = true) -> some View {
        modifier(MinimalBackButtonModifier(isActive: isActive))
    }
}

private struct MinimalBackButtonObserver: UIViewControllerRepresentable {
    let isActive: Bool

    func makeUIViewController(context: Context) -> ObserverViewController {
        let controller = ObserverViewController()
        controller.isActive = isActive
        return controller
    }

    func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
        uiViewController.isActive = isActive
        uiViewController.reconcile()
    }

    static func dismantleUIViewController(_ uiViewController: ObserverViewController, coordinator: ()) {
        uiViewController.handleDismantle()
    }

    final class ObserverViewController: UIViewController {
        var isActive = true

        private weak var adjustedPreviousVC: UIViewController?
        private var savedDisplayMode: UINavigationItem.BackButtonDisplayMode = .default

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            reconcile()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            reconcile()
        }

        override func viewWillLayoutSubviews() {
            super.viewWillLayoutSubviews()
            reconcile()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            reconcile()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if !isHostedInNavigationStack() {
                restoreIfNeeded()
            }
        }

        func handleDismantle() {
            restoreIfNeeded()
        }

        func reconcile() {
            guard isActive else {
                restoreIfNeeded()
                return
            }
            guard let host = enclosingNavigationChild(),
                  let nav = host.navigationController,
                  let idx = nav.viewControllers.firstIndex(of: host),
                  idx > 0 else {
                return
            }
            let prevVC = nav.viewControllers[idx - 1]
            if adjustedPreviousVC !== prevVC {
                restoreIfNeeded()
                adjustedPreviousVC = prevVC
                savedDisplayMode = prevVC.navigationItem.backButtonDisplayMode
            }
            if prevVC.navigationItem.backButtonDisplayMode != .minimal {
                prevVC.navigationItem.backButtonDisplayMode = .minimal
                nav.navigationBar.setNeedsLayout()
            }
        }

        private func restoreIfNeeded() {
            guard let prevVC = adjustedPreviousVC else { return }
            if prevVC.navigationItem.backButtonDisplayMode != savedDisplayMode {
                prevVC.navigationItem.backButtonDisplayMode = savedDisplayMode
                prevVC.navigationController?.navigationBar.setNeedsLayout()
            }
            adjustedPreviousVC = nil
        }

        private func enclosingNavigationChild() -> UIViewController? {
            var current: UIViewController? = parent ?? self
            while let candidate = current {
                if candidate.parent is UINavigationController {
                    return candidate
                }
                current = candidate.parent
            }
            return nil
        }

        private func isHostedInNavigationStack() -> Bool {
            guard let host = enclosingNavigationChild(),
                  let nav = host.navigationController else {
                return false
            }
            return nav.viewControllers.contains(host)
        }
    }
}

/// Native top-bar horizontal category strip designed for `ToolbarItem(placement: .topBarLeading)`.
/// Relies on the system iOS 26 navigation bar glass platter for native morphing transitions across Push/Pop.
public struct ToolbarCategoryStrip<Item: Identifiable & Hashable>: View where Item.ID: Hashable {
    public let items: [Item]
    public let selection: Item?
    public let titleProvider: (Item) -> String
    public var badgeProvider: ((Item) -> Int)?
    public var badgeRevision: Int
    public var maxWidth: CGFloat?
    public var budget: ToolbarStripBudget?
    public var onSelect: (Item) -> Void
    public var onReselect: ((Item) -> Void)?

    @Environment(\.toolbarContainerWidth) private var toolbarContainerWidth
    @Namespace private var pillNamespace
    @State private var measuredContentWidth: CGFloat = 0

    public init(
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        badgeProvider: ((Item) -> Int)? = nil,
        badgeRevision: Int = 0,
        maxWidth: CGFloat? = nil,
        budget: ToolbarStripBudget? = nil,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil
    ) {
        self.items = items
        self.selection = selection
        self.titleProvider = titleProvider
        self.badgeProvider = badgeProvider
        self.badgeRevision = badgeRevision
        self.maxWidth = maxWidth
        self.budget = budget
        self.onSelect = onSelect
        self.onReselect = onReselect
    }

    private var effectiveMaxWidth: CGFloat {
        let containerWidth = toolbarContainerWidth ?? Self.fallbackWindowWidth()
        if let budget {
            let budgeted = budget.resolvedMaxWidth(forContainerWidth: containerWidth)
            return maxWidth.map { min($0, budgeted) } ?? budgeted
        }
        return maxWidth ?? 256
    }

    private static func fallbackWindowWidth() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let width = activeScene?.keyWindow?.bounds.width, width > 0 {
            return width
        }
        if let width = activeScene?.windows.first?.bounds.width, width > 0 {
            return width
        }
        if let width = activeScene?.screen.bounds.width, width > 0 {
            return width
        }
        return 390
    }

    public var body: some View {
        let _ = badgeRevision
        let maxAllowedWidth = effectiveMaxWidth
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        let isSelected = (selection?.id == item.id)
                        let unreadCount = badgeProvider?(item) ?? 0
                        Button {
                            if isSelected {
                                onReselect?(item)
                            } else {
                                withAnimation(.snappy(duration: 0.24)) {
                                    onSelect(item)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(titleProvider(item))
                                    .font(.callout.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? Color(uiColor: .label) : Color(uiColor: .secondaryLabel))
                                    .lineLimit(1)
                                    .fixedSize()
                                if unreadCount > 0 {
                                    Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                                        .font(.caption2.weight(.bold))
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.red, in: Capsule())
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.12))
                                        .matchedGeometryEffect(id: "toolbar-cat-pill", in: pillNamespace)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .animation(.snappy(duration: 0.24), value: selection?.id)
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.width
                } action: { _, newWidth in
                    if abs(newWidth - measuredContentWidth) > 0.5 {
                        measuredContentWidth = newWidth
                    }
                }
            }
            .frame(
                width: measuredContentWidth > 0 ? min(max(measuredContentWidth, 64), maxAllowedWidth) : maxAllowedWidth,
                height: 38
            )
            .clipShape(Capsule())
            .onAppear {
                if let id = selection?.id {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
            .onChange(of: selection?.id) { _, newID in
                guard let newID else { return }
                withAnimation(.snappy(duration: 0.24)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }
}

/// Compact circular avatar + two-line metadata + capsule follow button for collapsed navigation toolbars.
/// Uses positive internal padding so all elements remain strictly inside the iOS 26 UINavigationBar capsule platter.
public struct CollapsedNavEntityToolbar: ToolbarContent {
    public let avatarURL: String
    public let primaryLine: String
    public let secondaryLine: String
    public let isFollowed: Bool
    public let showFollowButton: Bool
    public let isDisabled: Bool
    public let fallbackSystemImage: String
    public let fallbackTint: Color
    public let onTapAvatar: () -> Void
    public let onTapFollow: () -> Void

    public init(
        avatarURL: String,
        primaryLine: String = "",
        secondaryLine: String = "",
        isFollowed: Bool,
        showFollowButton: Bool,
        isDisabled: Bool = false,
        fallbackSystemImage: String = "person.fill",
        fallbackTint: Color = .accentColor,
        onTapAvatar: @escaping () -> Void,
        onTapFollow: @escaping () -> Void
    ) {
        self.avatarURL = avatarURL
        self.primaryLine = primaryLine
        self.secondaryLine = secondaryLine
        self.isFollowed = isFollowed
        self.showFollowButton = showFollowButton
        self.isDisabled = isDisabled
        self.fallbackSystemImage = fallbackSystemImage
        self.fallbackTint = fallbackTint
        self.onTapAvatar = onTapAvatar
        self.onTapFollow = onTapFollow
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack(spacing: 6) {
                Button(action: onTapAvatar) {
                    HStack(spacing: 6) {
                        AvatarView(
                            url: avatarURL,
                            size: 24,
                            fallbackSystemImage: fallbackSystemImage,
                            fallbackTint: fallbackTint
                        )

                        if !primaryLine.isEmpty || !secondaryLine.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                if !primaryLine.isEmpty {
                                    Text(primaryLine)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color(uiColor: .label))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                if !secondaryLine.isEmpty {
                                    Text(secondaryLine)
                                        .font(.system(size: 10.5, weight: .regular))
                                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: 165, minHeight: 24, maxHeight: 24, alignment: .leading)
                            .clipped()
                            .layoutPriority(1)
                        }
                    }
                    .frame(height: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tint(.primary)
                .accessibilityLabel("回到顶部")

                if showFollowButton {
                    Button(action: onTapFollow) {
                        Text(isFollowed ? "已关注" : "关注")
                            .font(.system(size: 11.5, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .foregroundStyle(isFollowed ? Color(uiColor: .label) : Color.white)
                            .background(
                                isFollowed ? Color(uiColor: .tertiarySystemFill) : Color.accentColor,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        isFollowed
                                            ? Color(uiColor: .separator).opacity(0.45)
                                            : Color.white.opacity(0.28),
                                        lineWidth: 0.8
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .accessibilityLabel(isFollowed ? "取消关注" : "关注")
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }
}

/// Coordinates high-frequency vertical scroll offsets for tabbed detail pages with a collapsible header.
/// Isolates `scrollOffset` inside an `@Observable` object so parent views and feed lists never re-evaluate while dragging.
@MainActor
@Observable
public final class EntityHeaderScrollCoordinator<TabKey: Hashable> {
    public static var defaultPinnedTopClearance: CGFloat { 0 }

    /// Active tab's vertical scroll offset. Read ONLY inside `PinnedEntityHeaderOverlay` transforms.
    public var scrollOffset: CGFloat = 0

    /// Measured unscaled height of the header card.
    public var headerHeight: CGFloat

    /// Measured height of the horizontal category strip.
    public var stripHeight: CGFloat

    /// Discrete collapsed flag with hysteresis for top-bar `CollapsedNavEntityToolbar`.
    public private(set) var isNavCollapsed: Bool = false

    /// Tabs that have been entered and should keep their `ScrollView` mounted to preserve scroll position.
    public var visitedTabs: Set<TabKey> = []

    @ObservationIgnored
    private var offsetsByTab: [TabKey: CGFloat] = [:]

    @ObservationIgnored
    private var activeTab: TabKey?

    public init(
        initialHeaderHeight: CGFloat = 100,
        initialStripHeight: CGFloat = 52
    ) {
        self.headerHeight = initialHeaderHeight
        self.stripHeight = initialStripHeight
    }

    public func activateInitialTab(_ tab: TabKey) {
        visitedTabs.insert(tab)
        if activeTab == nil {
            activeTab = tab
        }
    }

    public func isTabMounted(_ tab: TabKey, index: Int, activeIndex: Int) -> Bool {
        visitedTabs.contains(tab) || abs(index - activeIndex) <= 1
    }

    public func evictTab(_ tab: TabKey) {
        visitedTabs.remove(tab)
    }

    public func topSpacerHeight(hasHeader: Bool = true, hasStrip: Bool = true) -> CGFloat {
        let clearance = hasHeader ? 0 : Self.defaultPinnedTopClearance
        let stripSpace = hasStrip ? max(stripHeight, 52) : 10
        return (hasHeader ? headerHeight : 0) + clearance + stripSpace
    }

    public func updateHeaderHeight(_ height: CGFloat, hasHeader: Bool) {
        guard hasHeader else {
            if headerHeight != 0 {
                var tx = Transaction(animation: nil)
                tx.disablesAnimations = true
                withTransaction(tx) {
                    headerHeight = 0
                    updateNavCollapsed(for: scrollOffset, animated: false)
                }
            }
            return
        }
        guard height > 1, abs(height - headerHeight) > 0.5 else { return }
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            headerHeight = height
            updateNavCollapsed(for: scrollOffset, animated: false)
        }
    }

    public func updateStripHeight(_ height: CGFloat) {
        let clamped = max(0, height)
        guard abs(clamped - stripHeight) > 0.5 else { return }
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            stripHeight = clamped
        }
    }

    public func recordScrollOffset(_ newOffset: CGFloat, for tab: TabKey) {
        offsetsByTab[tab] = newOffset
        guard tab == activeTab else { return }
        let collapseLimit = max(headerHeight + 24, 160)
        if newOffset <= collapseLimit || scrollOffset <= collapseLimit {
            if abs(newOffset - scrollOffset) > 0.5 || (newOffset <= 0 && scrollOffset > 0) {
                scrollOffset = newOffset
            }
        }
        updateNavCollapsed(for: newOffset, animated: true)
    }

    public func switchToTab(_ tab: TabKey) {
        visitedTabs.insert(tab)
        guard activeTab != tab else { return }
        activeTab = tab
        let saved = offsetsByTab[tab] ?? 0
        let collapseLimit = max(headerHeight + 24, 160)
        let visualTarget = saved > collapseLimit ? collapseLimit : saved
        withAnimation(.snappy(duration: 0.24)) {
            scrollOffset = visualTarget
            updateNavCollapsed(for: saved, animated: false)
        }
    }

    private func updateNavCollapsed(for offset: CGFloat, animated: Bool) {
        guard headerHeight > 1 else {
            if isNavCollapsed {
                if animated {
                    withAnimation(.snappy(duration: 0.22)) {
                        isNavCollapsed = false
                    }
                } else {
                    isNavCollapsed = false
                }
            }
            return
        }
        let distance = max(1, headerHeight - Self.defaultPinnedTopClearance)
        let nextCollapsed: Bool
        if !isNavCollapsed && offset >= distance * 0.56 {
            nextCollapsed = true
        } else if isNavCollapsed && offset <= distance * 0.44 {
            nextCollapsed = false
        } else {
            return
        }
        if animated {
            withAnimation(.snappy(duration: 0.22)) {
                isNavCollapsed = nextCollapsed
            }
        } else {
            isNavCollapsed = nextCollapsed
        }
    }
}

private struct EntityHeaderFadeModifier<TabKey: Hashable>: ViewModifier {
    let coordinator: EntityHeaderScrollCoordinator<TabKey>
    let hasHeader: Bool
    let pinnedTopClearance: CGFloat

    func body(content: Content) -> some View {
        let distance = hasHeader ? max(1, coordinator.headerHeight - pinnedTopClearance) : 1
        let progress = min(1, max(0, coordinator.scrollOffset / distance))
        let fadeT = min(1, max(0, progress / 0.58))
        let smoothFade = fadeT * fadeT * (3 - 2 * fadeT)
        let opacity = Double(1 - smoothFade)
        let scale = 1 - 0.03 * progress

        content
            .scaleEffect(scale, anchor: .top)
            .opacity(opacity)
            .allowsHitTesting(progress < 0.50)
    }
}

private struct EntityHeaderCollapseOffsetModifier<TabKey: Hashable>: ViewModifier {
    let coordinator: EntityHeaderScrollCoordinator<TabKey>
    let hasHeader: Bool
    let pinnedTopClearance: CGFloat

    func body(content: Content) -> some View {
        let maxCollapse = hasHeader ? max(0, coordinator.headerHeight - pinnedTopClearance) : 0
        let collapseOffset = coordinator.scrollOffset < 0
            ? coordinator.scrollOffset
            : min(maxCollapse, coordinator.scrollOffset)
        let baseY: CGFloat = hasHeader ? 0 : pinnedTopClearance

        content
            .offset(y: baseY - collapseOffset)
    }
}

public struct PinnedEntityHeaderOverlay<TabKey: Hashable, Header: View, TabStrip: View>: View {
    public let coordinator: EntityHeaderScrollCoordinator<TabKey>
    public let hasHeader: Bool
    public let pinnedTopClearance: CGFloat
    @ViewBuilder public let header: Header
    @ViewBuilder public let tabStrip: TabStrip

    public init(
        coordinator: EntityHeaderScrollCoordinator<TabKey>,
        hasHeader: Bool = true,
        pinnedTopClearance: CGFloat = EntityHeaderScrollCoordinator<TabKey>.defaultPinnedTopClearance,
        @ViewBuilder header: () -> Header,
        @ViewBuilder tabStrip: () -> TabStrip
    ) {
        self.coordinator = coordinator
        self.hasHeader = hasHeader
        self.pinnedTopClearance = pinnedTopClearance
        self.header = header()
        self.tabStrip = tabStrip()
    }

    public var body: some View {
        VStack(spacing: 0) {
            if hasHeader {
                header
                    .background {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear {
                                    coordinator.updateHeaderHeight(geo.size.height, hasHeader: true)
                                }
                                .onChange(of: geo.size.height) { _, h in
                                    coordinator.updateHeaderHeight(h, hasHeader: true)
                                }
                        }
                    }
                    .modifier(EntityHeaderFadeModifier(
                        coordinator: coordinator,
                        hasHeader: hasHeader,
                        pinnedTopClearance: pinnedTopClearance
                    ))
            } else {
                Color.clear
                    .frame(height: 0)
                    .onAppear {
                        coordinator.updateHeaderHeight(0, hasHeader: false)
                    }
            }

            tabStrip
                .background {
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                coordinator.updateStripHeight(geo.size.height)
                            }
                            .onChange(of: geo.size.height) { _, h in
                                coordinator.updateStripHeight(h)
                            }
                    }
                }
        }
        .modifier(EntityHeaderCollapseOffsetModifier(
            coordinator: coordinator,
            hasHeader: hasHeader,
            pinnedTopClearance: pinnedTopClearance
        ))
    }
}

public struct HorizontalPagerGeometry: Equatable, Sendable {
    public let containerWidth: CGFloat
    public let contentWidth: CGFloat
    public let offsetX: CGFloat

    public init(containerWidth: CGFloat, contentWidth: CGFloat, offsetX: CGFloat) {
        self.containerWidth = containerWidth
        self.contentWidth = contentWidth
        self.offsetX = offsetX
    }
}

/// Prevents SwiftUI `ScrollView(.horizontal)` `.scrollPosition(id:)` from snapping an initially non-first
/// default tab back to index 0 on first layout, and aligns the pager immediately without animation.
@MainActor
@Observable
public final class HorizontalPagerAligner {
    public var pendingTabID: String?
    @ObservationIgnored
    private var didAttemptResync = false

    public init() {}

    public func expectInitialTab(_ targetID: String?, firstTabID: String?) {
        if let targetID, let firstTabID, targetID != firstTabID {
            pendingTabID = targetID
            didAttemptResync = false
        } else {
            pendingTabID = nil
            didAttemptResync = false
        }
    }

    public func clear() {
        pendingTabID = nil
        didAttemptResync = false
    }

    public func shouldIgnoreScrolledChange(_ newID: String?) -> Bool {
        if let pending = pendingTabID, newID != pending {
            return true
        }
        pendingTabID = nil
        return false
    }

    public func syncIfNeeded(
        geometry: HorizontalPagerGeometry,
        tabIDs: [String],
        proxy: ScrollViewProxy,
        setScrolledID: @escaping @MainActor (String?) -> Void
    ) {
        guard let targetID = pendingTabID,
              geometry.containerWidth > 0,
              let targetIndex = tabIDs.firstIndex(of: targetID) else { return }
        let expectedX = CGFloat(targetIndex) * geometry.containerWidth
        guard geometry.contentWidth >= expectedX + geometry.containerWidth - 2 else { return }
        if abs(geometry.offsetX - expectedX) <= 2 {
            pendingTabID = nil
            return
        }
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            proxy.scrollTo(targetID, anchor: .leading)
        }
        guard !didAttemptResync else { return }
        didAttemptResync = true
        Task { @MainActor [weak self] in
            var resetTx = Transaction(animation: nil)
            resetTx.disablesAnimations = true
            withTransaction(resetTx) {
                if self?.pendingTabID == targetID {
                    setScrolledID(nil)
                }
            }
            await Task.yield()
            guard let self, self.pendingTabID == targetID else { return }
            var jumpTx = Transaction(animation: nil)
            jumpTx.disablesAnimations = true
            withTransaction(jumpTx) {
                setScrolledID(targetID)
                proxy.scrollTo(targetID, anchor: .leading)
            }
            try? await Task.sleep(for: .milliseconds(350))
            if self.pendingTabID == targetID {
                self.pendingTabID = nil
            }
        }
    }
}

/// Explicitly binds the active vertical UIScrollView to its NavigationStack child UIViewController's
/// `setContentScrollView(_:for: .bottom)` so iOS 26 `.tabBarMinimizeBehavior(.onScrollDown)`
/// always tracks the currently active tab's vertical scroll view.
public struct ActiveContentScrollViewBinder: UIViewControllerRepresentable {
    public let isActive: Bool

    public init(isActive: Bool) {
        self.isActive = isActive
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIViewController(context: Context) -> BinderViewController {
        let controller = BinderViewController()
        controller.onLayoutOrAppear = { [weak coordinator = context.coordinator, weak controller] in
            guard let controller else { return }
            coordinator?.sync(from: controller, isActive: isActive)
        }
        return controller
    }

    public func updateUIViewController(_ uiViewController: BinderViewController, context: Context) {
        uiViewController.onLayoutOrAppear = { [weak coordinator = context.coordinator, weak uiViewController] in
            guard let uiViewController else { return }
            coordinator?.sync(from: uiViewController, isActive: isActive)
        }
        context.coordinator.sync(from: uiViewController, isActive: isActive)
    }

    @MainActor
    public final class Coordinator {
        func sync(from vc: UIViewController, isActive: Bool) {
            guard let scrollView = enclosingVerticalScrollView(for: vc.view) else { return }
            scrollView.scrollsToTop = isActive

            if isActive, let navChild = enclosingNavigationChild(for: vc) {
                if navChild.contentScrollView(for: .bottom) !== scrollView {
                    navChild.setContentScrollView(scrollView, for: .bottom)
                }
            }
        }

        private func enclosingVerticalScrollView(for view: UIView?) -> UIScrollView? {
            var current = view?.superview
            while let candidate = current {
                if let sv = candidate as? UIScrollView {
                    return sv
                }
                current = candidate.superview
            }
            return nil
        }

        private func enclosingNavigationChild(for vc: UIViewController) -> UIViewController? {
            var current: UIViewController? = vc
            while let candidate = current {
                if candidate.parent is UINavigationController {
                    return candidate
                }
                current = candidate.parent
            }
            return nil
        }
    }

    public final class BinderViewController: UIViewController {
        var onLayoutOrAppear: (@MainActor () -> Void)?

        public override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        public override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onLayoutOrAppear?()
        }

        public override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            onLayoutOrAppear?()
        }
    }
}
