import CoreImage
import CoreImage.CIFilterBuiltins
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

/// Bottom-centered UIKit 120Hz horizontal cylindrical Pomodoro tick-wheel category switcher.
/// Renders bare floating typography and ruler ticks with left/right blur fade,
/// supporting tap switching, center tap scroll-to-top, inertial flick scrolling, and long-press focused scrubbing.
public struct FloatingCategoryWheel<Item: Identifiable & Hashable>: UIViewRepresentable where Item.ID: Hashable {
    public let items: [Item]
    public let selection: Item?
    public let titleProvider: (Item) -> String
    public var onSelect: (Item) -> Void
    public var onReselect: ((Item) -> Void)?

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

    private var selectedIndex: Int {
        guard !items.isEmpty else { return 0 }
        if let selection, let idx = items.firstIndex(where: { $0.id == selection.id }) {
            return idx
        }
        return 0
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> WheelHostView {
        let view = WheelHostView()
        context.coordinator.attach(to: view)
        syncCoordinator(context.coordinator)
        let titles = items.map(titleProvider)
        let ids = items.map(\.id).map { AnyHashable($0) }
        view.configure(itemIDs: ids, titles: titles, selectedIndex: selectedIndex, animated: false)
        return view
    }

    public func updateUIView(_ uiView: WheelHostView, context: Context) {
        syncCoordinator(context.coordinator)
        let titles = items.map(titleProvider)
        let ids = items.map(\.id).map { AnyHashable($0) }
        uiView.configure(itemIDs: ids, titles: titles, selectedIndex: selectedIndex, animated: true)
    }

    public static func dismantleUIView(_ uiView: WheelHostView, coordinator: Coordinator) {
        coordinator.cancelFocusCollapse()
    }

    private func syncCoordinator(_ coordinator: Coordinator) {
        coordinator.latestItems = items
        coordinator.onSelectCallback = onSelect
        coordinator.onReselectCallback = onReselect
        coordinator.onSelectIndex = { [weak coordinator] idx in
            guard let coordinator, coordinator.latestItems.indices.contains(idx) else { return }
            coordinator.onSelectCallback?(coordinator.latestItems[idx])
        }
        coordinator.onReselectIndex = { [weak coordinator] idx in
            guard let coordinator, coordinator.latestItems.indices.contains(idx) else { return }
            coordinator.onReselectCallback?(coordinator.latestItems[idx])
        }
    }

    @MainActor
    public final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var latestItems: [Item] = []
        var onSelectCallback: ((Item) -> Void)?
        var onReselectCallback: ((Item) -> Void)?
        var onSelectIndex: ((Int) -> Void)?
        var onReselectIndex: ((Int) -> Void)?

        weak var hostView: WheelHostView?
        private let selectionFeedback = UISelectionFeedbackGenerator()
        private let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        private var lastDetentIndex = 0
        private var isLongPressing = false
        private var longPressLastY: CGFloat = 0
        private var focusCollapseTask: Task<Void, Never>?

        func cancelFocusCollapse() {
            focusCollapseTask?.cancel()
            focusCollapseTask = nil
        }

        private func scheduleFocusCollapseIfIdle() {
            cancelFocusCollapse()
            guard let hostView, hostView.isDialFocused else { return }
            guard !isLongPressing, !hostView.scrollView.isDragging, !hostView.scrollView.isDecelerating else { return }
            focusCollapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self, let hostView = self.hostView else { return }
                guard !self.isLongPressing,
                      !hostView.scrollView.isDragging,
                      !hostView.scrollView.isDecelerating else { return }
                hostView.setFocused(false, animated: true)
            }
        }

        func attach(to view: WheelHostView) {
            hostView = view
            view.scrollView.delegate = self

            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.18
            longPress.allowableMovement = 14
            longPress.cancelsTouchesInView = false
            longPress.delegate = self
            view.scrollView.addGestureRecognizer(longPress)

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            view.scrollView.addGestureRecognizer(tap)
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard let hostView else { return false }
            return otherGestureRecognizer === hostView.scrollView.panGestureRecognizer
                || gestureRecognizer === hostView.scrollView.panGestureRecognizer
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let hostView else { return }
            let location = gesture.location(in: hostView)
            switch gesture.state {
            case .began:
                cancelFocusCollapse()
                isLongPressing = true
                longPressLastY = location.y
                lastDetentIndex = hostView.clampedIndex(Int(round(hostView.currentContinuousIndex)))
                impactFeedback.prepare()
                selectionFeedback.prepare()
                impactFeedback.impactOccurred()
                hostView.setFocused(true, animated: true)
            case .changed:
                let deltaY = location.y - longPressLastY
                longPressLastY = location.y
                if !hostView.scrollView.isDragging {
                    hostView.applyContinuousDragDelta(deltaY)
                }
            case .ended, .cancelled, .failed:
                isLongPressing = false
                if !hostView.scrollView.isDragging && !hostView.scrollView.isDecelerating {
                    let target = hostView.snapToNearestItem(animated: true)
                    let targetY = CGFloat(target) * hostView.scrollStep
                    let needsSnapAnimation = abs(hostView.scrollView.contentOffset.y - targetY) > 0.5
                    if target != hostView.committedIndex {
                        hostView.committedIndex = target
                        onSelectIndex?(target)
                    }
                    if !needsSnapAnimation {
                        scheduleFocusCollapseIfIdle()
                    }
                }
            default:
                break
            }
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let hostView, !isLongPressing else { return }
            cancelFocusCollapse()
            let tapPoint = gesture.location(in: hostView.stageView)
            guard let tappedIndex = hostView.nearestVisibleItemIndex(toY: tapPoint.y) else { return }
            if tappedIndex == hostView.committedIndex {
                scheduleFocusCollapseIfIdle()
                onReselectIndex?(tappedIndex)
                return
            }
            selectionFeedback.prepare()
            selectionFeedback.selectionChanged()
            hostView.committedIndex = tappedIndex
            hostView.scrollToIndex(tappedIndex, animated: true)
            onSelectIndex?(tappedIndex)
        }

        public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            cancelFocusCollapse()
            selectionFeedback.prepare()
            lastDetentIndex = hostView?.clampedIndex(Int(round(hostView?.currentContinuousIndex ?? 0))) ?? 0
        }

        public func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let hostView else { return }
            let contIdx = hostView.currentContinuousIndex
            hostView.layoutWheel(continuousIndex: contIdx)

            if scrollView.isDragging || scrollView.isDecelerating || isLongPressing {
                let nearest = hostView.clampedIndex(Int(round(contIdx)))
                if nearest != lastDetentIndex {
                    lastDetentIndex = nearest
                    selectionFeedback.selectionChanged()
                    selectionFeedback.prepare()
                }
            }
        }

        public func scrollViewWillEndDragging(
            _ scrollView: UIScrollView,
            withVelocity velocity: CGPoint,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            guard let hostView, hostView.itemCount > 0 else { return }
            let step = hostView.scrollStep
            let rawIdx = targetContentOffset.pointee.y / step
            let snapped = hostView.clampedIndex(Int(round(rawIdx)))
            targetContentOffset.pointee.y = CGFloat(snapped) * step
        }

        public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard !decelerate, !isLongPressing else { return }
            commitSettledIndex()
            scheduleFocusCollapseIfIdle()
        }

        public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            guard !isLongPressing else { return }
            commitSettledIndex()
            scheduleFocusCollapseIfIdle()
        }

        public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            guard !isLongPressing else { return }
            scheduleFocusCollapseIfIdle()
        }

        private func commitSettledIndex() {
            guard let hostView else { return }
            let target = hostView.clampedIndex(Int(round(hostView.currentContinuousIndex)))
            let targetY = CGFloat(target) * hostView.scrollStep
            if abs(hostView.scrollView.contentOffset.y - targetY) > 0.5 {
                hostView.scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: true)
            }
            if target != hostView.committedIndex {
                hostView.committedIndex = target
                onSelectIndex?(target)
            }
        }
    }
}

@MainActor
public final class WheelHostView: UIView {
    private static let blurCIContext = CIContext(options: [.useSoftwareRenderer: false])

    let scrollView = UIScrollView()
    let stageView = UIView()
    private let maskGradient = CAGradientLayer()
    private let centerPointerDot = UIView()

    private var itemViews: [WheelItemView] = []
    private var minorTickViews: [UIView] = []
    private var currentItemIDs: [AnyHashable] = []
    private var currentTitles: [String] = []
    private var didInitialAlign = false
    private var lastBoundsSize: CGSize = .zero
    private(set) var isDialFocused = false

    let scrollStep: CGFloat = 29
    var committedIndex: Int = 0
    var itemCount: Int { currentItemIDs.count }

    var currentContinuousIndex: CGFloat {
        guard scrollStep > 0 else { return 0 }
        return scrollView.contentOffset.y / scrollStep
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        scrollView.backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = true
        scrollView.alwaysBounceHorizontal = false
        scrollView.isDirectionalLockEnabled = true
        scrollView.decelerationRate = .fast
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        stageView.backgroundColor = .clear
        stageView.isUserInteractionEnabled = false
        stageView.clipsToBounds = false
        stageView.layer.anchorPoint = CGPoint(x: 1.0, y: 1.0)
        addSubview(stageView)

        maskGradient.startPoint = CGPoint(x: 0.5, y: 0)
        maskGradient.endPoint = CGPoint(x: 0.5, y: 1)
        maskGradient.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.50).cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.black.withAlphaComponent(0.50).cgColor,
            UIColor.clear.cgColor
        ]
        maskGradient.locations = [0.0, 0.14, 0.30, 0.70, 0.86, 1.0]
        stageView.layer.mask = maskGradient

        centerPointerDot.layer.cornerRadius = 2
        centerPointerDot.backgroundColor = tintColor.withAlphaComponent(0.85)
        stageView.addSubview(centerPointerDot)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (selfView: WheelHostView, _) in
            for itemView in selfView.itemViews {
                itemView.invalidateBlurSnapshot()
            }
            selfView.layoutWheel(continuousIndex: selfView.currentContinuousIndex)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func tintColorDidChange() {
        super.tintColorDidChange()
        centerPointerDot.backgroundColor = tintColor.withAlphaComponent(isDialFocused ? 1.0 : 0.82)
        layoutWheel(continuousIndex: currentContinuousIndex)
    }

    func clampedIndex(_ raw: Int) -> Int {
        guard !currentItemIDs.isEmpty else { return 0 }
        return max(0, min(currentItemIDs.count - 1, raw))
    }

    func configure(itemIDs: [AnyHashable], titles: [String], selectedIndex: Int, animated: Bool) {
        let clampedSel = itemIDs.isEmpty ? 0 : max(0, min(itemIDs.count - 1, selectedIndex))
        let listChanged = (itemIDs != currentItemIDs || titles != currentTitles)
        if listChanged {
            currentItemIDs = itemIDs
            currentTitles = titles
            rebuildSubviews()
            committedIndex = clampedSel
            scrollView.alwaysBounceVertical = itemIDs.count > 1
            if bounds.height > 1 {
                updateScrollContentSize()
                scrollView.setContentOffset(CGPoint(x: 0, y: CGFloat(clampedSel) * scrollStep), animated: false)
                didInitialAlign = true
            }
            layoutWheel(continuousIndex: CGFloat(clampedSel))
        } else if committedIndex != clampedSel {
            committedIndex = clampedSel
            if !scrollView.isDragging && !scrollView.isDecelerating {
                scrollToIndex(clampedSel, animated: animated && didInitialAlign)
            }
        }
    }

    private func rebuildSubviews() {
        for view in itemViews { view.removeFromSuperview() }
        itemViews.removeAll()
        for tick in minorTickViews { tick.removeFromSuperview() }
        minorTickViews.removeAll()

        for title in currentTitles {
            let itemView = WheelItemView(title: title)
            stageView.addSubview(itemView)
            itemViews.append(itemView)
        }

        // Pre-allocate minor tick pool (3 minor ticks per visible gap across ~6 visible slots)
        let poolCount = currentTitles.count > 1 ? 24 : 0
        for _ in 0..<poolCount {
            let tick = UIView()
            tick.layer.cornerRadius = 0.6
            tick.isHidden = true
            stageView.addSubview(tick)
            minorTickViews.append(tick)
        }
        stageView.bringSubviewToFront(centerPointerDot)
    }

    private func updateScrollContentSize() {
        let extra = CGFloat(max(0, currentItemIDs.count - 1)) * scrollStep
        let targetSize = CGSize(width: bounds.width, height: bounds.height + extra)
        if scrollView.contentSize != targetSize {
            scrollView.contentSize = targetSize
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds

        let savedTransform = stageView.transform
        stageView.transform = .identity
        stageView.frame = bounds
        maskGradient.frame = stageView.bounds
        centerPointerDot.frame = CGRect(x: bounds.width - 4, y: bounds.midY - 2, width: 4, height: 4)
        stageView.transform = savedTransform

        let sizeChanged = bounds.size != lastBoundsSize
        lastBoundsSize = bounds.size
        if sizeChanged && bounds.height > 1 {
            updateScrollContentSize()
            if !didInitialAlign {
                let targetY = CGFloat(committedIndex) * scrollStep
                scrollView.contentOffset = CGPoint(x: 0, y: targetY)
                didInitialAlign = true
            }
        }
        layoutWheel(continuousIndex: currentContinuousIndex)
    }

    func setFocused(_ focused: Bool, animated: Bool) {
        guard isDialFocused != focused else { return }
        isDialFocused = focused
        let targetTransform = focused ? CGAffineTransform(scaleX: 1.18, y: 1.18) : .identity
        let apply = {
            self.stageView.transform = targetTransform
            self.centerPointerDot.backgroundColor = self.tintColor.withAlphaComponent(focused ? 1.0 : 0.82)
            self.centerPointerDot.transform = focused ? CGAffineTransform(scaleX: 1.25, y: 1.25) : .identity
        }
        if animated {
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.76,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: apply
            )
        } else {
            apply()
        }
    }

    func applyContinuousDragDelta(_ deltaY: CGFloat) {
        guard itemCount > 1 else { return }
        let maxY = CGFloat(max(0, itemCount - 1)) * scrollStep
        let currentY = scrollView.contentOffset.y
        let effectiveDelta: CGFloat
        if (currentY < 0 && deltaY > 0) || (currentY > maxY && deltaY < 0) {
            effectiveDelta = deltaY * 0.28
        } else {
            effectiveDelta = deltaY
        }
        scrollView.contentOffset.y = currentY - effectiveDelta
    }

    func snapToNearestItem(animated: Bool) -> Int {
        let target = clampedIndex(Int(round(currentContinuousIndex)))
        scrollToIndex(target, animated: animated)
        return target
    }

    func scrollToIndex(_ index: Int, animated: Bool) {
        let clamped = clampedIndex(index)
        let targetY = CGFloat(clamped) * scrollStep
        guard bounds.height > 1 else {
            committedIndex = clamped
            return
        }
        if abs(scrollView.contentOffset.y - targetY) > 0.5 {
            scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: animated)
        } else {
            layoutWheel(continuousIndex: CGFloat(clamped))
        }
    }

    func nearestVisibleItemIndex(toY tapY: CGFloat) -> Int? {
        var bestIdx: Int?
        var bestDist: CGFloat = 24
        for (idx, view) in itemViews.enumerated() where !view.isHidden {
            let d = abs(view.center.y - tapY)
            if d < bestDist {
                bestDist = d
                bestIdx = idx
            }
        }
        return bestIdx
    }

    func layoutWheel(continuousIndex: CGFloat) {
        let width = bounds.width
        let height = bounds.height
        guard width > 1, height > 1 else { return }

        let midY = height * 0.5
        let itemWidth = max(60, width - 8)
        let visibleSlots: CGFloat = 2.9

        for (idx, itemView) in itemViews.enumerated() {
            let dist = CGFloat(idx) - continuousIndex
            let absDist = abs(dist)
            guard absDist <= visibleSlots else {
                itemView.isHidden = true
                continue
            }
            itemView.isHidden = false

            let y = midY + dist * scrollStep
            itemView.applyFlatWheelState(
                center: CGPoint(x: itemWidth * 0.5, y: y),
                containerWidth: itemWidth,
                absDistance: absDist,
                accentColor: tintColor,
                blurCIContext: Self.blurCIContext
            )
        }

        guard !minorTickViews.isEmpty, itemCount > 1 else { return }
        let minStep = max(0, Int(floor((continuousIndex - visibleSlots) * 4.0)))
        let maxStep = min((itemCount - 1) * 4, Int(ceil((continuousIndex + visibleSlots) * 4.0)))
        var tickCursor = 0

        if minStep <= maxStep {
            for q in minStep...maxStep where q % 4 != 0 {
                guard tickCursor < minorTickViews.count else { break }
                let stepPos = CGFloat(q) * 0.25
                let dist = stepPos - continuousIndex
                let absDist = abs(dist)
                guard absDist <= visibleSlots else { continue }

                let tickView = minorTickViews[tickCursor]
                tickCursor += 1
                tickView.isHidden = false

                let y = midY + dist * scrollStep
                let edgeAlpha = max(0.0, 1.0 - absDist * 0.36)
                tickView.frame = CGRect(x: itemWidth - 5, y: y - 0.6, width: 5, height: 1.2)
                tickView.backgroundColor = UIColor.secondaryLabel.withAlphaComponent(0.38 * edgeAlpha)
            }
        }
        while tickCursor < minorTickViews.count {
            minorTickViews[tickCursor].isHidden = true
            tickCursor += 1
        }
    }

    @MainActor
    private final class WheelItemView: UIView {
        private let sharpLabel = UILabel()
        private let blurredView = UIImageView()
        private let majorTick = UIView()
        private var currentTitle: String
        private var blurDirty = true
        private var lastHighlighted = false
        private var lastConfiguredWidth: CGFloat = 0

        init(title: String) {
            self.currentTitle = title
            super.init(frame: .zero)
            backgroundColor = .clear
            isUserInteractionEnabled = false

            sharpLabel.text = title
            sharpLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
            sharpLabel.textAlignment = .right
            sharpLabel.adjustsFontSizeToFitWidth = true
            sharpLabel.minimumScaleFactor = 0.78
            sharpLabel.lineBreakMode = .byTruncatingTail
            addSubview(sharpLabel)

            blurredView.contentMode = .center
            blurredView.alpha = 0
            addSubview(blurredView)

            majorTick.layer.cornerRadius = 1.25
            addSubview(majorTick)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        private func updateBoundsIfNeeded(width: CGFloat) {
            guard abs(width - lastConfiguredWidth) > 0.5 else { return }
            lastConfiguredWidth = width
            let height: CGFloat = 24
            bounds = CGRect(x: 0, y: 0, width: width, height: height)
            sharpLabel.frame = CGRect(x: 0, y: 0, width: max(24, width - 20), height: height)
            blurDirty = true
        }

        func invalidateBlurSnapshot() {
            blurDirty = true
        }

        private func ensureBlurSnapshotIfNeeded(ciContext: CIContext) {
            guard blurDirty, sharpLabel.bounds.width > 1, sharpLabel.bounds.height > 1 else { return }
            blurDirty = false

            let labelRect = sharpLabel.frame
            let pad: CGFloat = 10
            let paddedSize = CGSize(width: labelRect.width + pad * 2, height: labelRect.height + pad * 2)

            let savedColor = sharpLabel.textColor
            let savedFont = sharpLabel.font
            let savedAlpha = sharpLabel.alpha
            sharpLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
            sharpLabel.textColor = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.84)
            sharpLabel.alpha = 1.0

            let format = UIGraphicsImageRendererFormat()
            format.scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2.0
            let renderer = UIGraphicsImageRenderer(size: paddedSize, format: format)
            let sharpImg = renderer.image { ctx in
                ctx.cgContext.translateBy(x: pad, y: pad)
                sharpLabel.drawText(in: sharpLabel.bounds)
            }

            sharpLabel.font = savedFont
            sharpLabel.textColor = savedColor
            sharpLabel.alpha = savedAlpha

            let targetFrame = CGRect(x: labelRect.minX - pad, y: labelRect.minY - pad, width: paddedSize.width, height: paddedSize.height)
            guard let ciInput = CIImage(image: sharpImg) else {
                blurredView.image = sharpImg
                blurredView.frame = targetFrame
                return
            }
            let blurFilter = CIFilter.gaussianBlur()
            blurFilter.inputImage = ciInput
            blurFilter.radius = 2.6 * Float(format.scale)
            if let output = blurFilter.outputImage?.cropped(to: ciInput.extent),
               let cgBlurred = ciContext.createCGImage(output, from: ciInput.extent) {
                blurredView.image = UIImage(cgImage: cgBlurred, scale: format.scale, orientation: .up)
            } else {
                blurredView.image = sharpImg
            }
            blurredView.frame = targetFrame
        }

        func applyFlatWheelState(
            center: CGPoint,
            containerWidth: CGFloat,
            absDistance: CGFloat,
            accentColor: UIColor,
            blurCIContext: CIContext
        ) {
            updateBoundsIfNeeded(width: containerWidth)
            self.center = center

            let isHighlighted = absDistance < 0.42
            if isHighlighted != lastHighlighted {
                lastHighlighted = isHighlighted
                sharpLabel.font = UIFont.systemFont(
                    ofSize: isHighlighted ? 16 : 15,
                    weight: isHighlighted ? .semibold : .medium
                )
            }
            sharpLabel.textColor = isHighlighted ? accentColor : UIColor.label.withAlphaComponent(0.84)

            let edgeAlpha = isHighlighted ? 1.0 : max(0.06, 1.0 - absDistance * 0.30)
            if absDistance >= 0.45 {
                ensureBlurSnapshotIfNeeded(ciContext: blurCIContext)
                let blurMix = min(1.0, (absDistance - 0.45) / 1.15)
                sharpLabel.alpha = (1.0 - blurMix) * edgeAlpha
                blurredView.alpha = blurMix * edgeAlpha
            } else {
                sharpLabel.alpha = edgeAlpha
                blurredView.alpha = 0
            }

            let tickW: CGFloat = isHighlighted ? 14.0 : 8.0
            let tickH: CGFloat = isHighlighted ? 2.5 : 1.5
            majorTick.frame = CGRect(
                x: bounds.width - tickW,
                y: bounds.midY - tickH * 0.5,
                width: tickW,
                height: tickH
            )
            majorTick.backgroundColor = isHighlighted
                ? accentColor
                : UIColor.secondaryLabel.withAlphaComponent(0.55 * edgeAlpha)
        }
    }
}

/// Shared bottom-right dock hosting `FloatingCategoryWheel` and its minimized edge-handle indicator.
/// Automatically docks to a slim right-edge line on scroll-down and expands on inward swipe or tap.
public struct CategoryWheelDock<Item: Identifiable & Hashable>: View where Item.ID: Hashable {
    public let items: [Item]
    public let selection: Item?
    public let titleProvider: (Item) -> String
    public let isEdgeMinimized: Bool
    public var onSelect: (Item) -> Void
    public var onReselect: ((Item) -> Void)?
    public var onExpandFromEdge: (() -> Void)?

    @State private var summonHapticTick = 0
    @State private var didSummonDuringDrag = false

    public init(
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        isEdgeMinimized: Bool = false,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil,
        onExpandFromEdge: (() -> Void)? = nil
    ) {
        self.items = items
        self.selection = selection
        self.titleProvider = titleProvider
        self.isEdgeMinimized = isEdgeMinimized
        self.onSelect = onSelect
        self.onReselect = onReselect
        self.onExpandFromEdge = onExpandFromEdge
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            FloatingCategoryWheel(
                items: items,
                selection: selection,
                titleProvider: titleProvider,
                onSelect: onSelect,
                onReselect: onReselect
            )
            .frame(width: 112, height: 142)
            .scaleEffect(isEdgeMinimized ? 0.80 : 1.0, anchor: .trailing)
            .offset(x: isEdgeMinimized ? 44 : 0)
            .opacity(isEdgeMinimized ? 0 : 1)
            .allowsHitTesting(!isEdgeMinimized)

            if isEdgeMinimized {
                edgeIndicatorHandle
                    .transition(.opacity.combined(with: .scale(scale: 0.75, anchor: .trailing)))
            }
        }
        .frame(width: isEdgeMinimized ? 34 : 112, height: 142, alignment: .trailing)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: isEdgeMinimized)
        .sensoryFeedback(.selection, trigger: summonHapticTick)
    }

    private var edgeIndicatorHandle: some View {
        VStack(spacing: 4) {
            Capsule(style: .continuous)
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 2.5, height: 5)
            Capsule(style: .continuous)
                .fill(Color.accentColor.opacity(0.78))
                .frame(width: 3.5, height: 28)
            Capsule(style: .continuous)
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 2.5, height: 5)
        }
        .offset(x: 11)
        .frame(width: 34, height: 76, alignment: .trailing)
        .contentShape(Rectangle())
        .onTapGesture {
            triggerExpand()
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard !didSummonDuringDrag else { return }
                    if value.translation.width <= -10 || abs(value.translation.height) >= 12 {
                        didSummonDuringDrag = true
                        triggerExpand()
                    }
                }
                .onEnded { _ in
                    didSummonDuringDrag = false
                }
        )
        .accessibilityLabel("呼出分类滚轮")
    }

    private func triggerExpand() {
        summonHapticTick &+= 1
        onExpandFromEdge?()
    }
}

public extension View {
    /// Attaches a bottom-right UIKit 120Hz flat vertical category wheel overlay
    /// with smooth cloud insertion/removal and scroll edge-minimizing animations.
    func bottomCategoryWheel<Item: Identifiable & Hashable>(
        isVisible: Bool = true,
        items: [Item],
        selection: Item?,
        titleProvider: @escaping (Item) -> String,
        isEdgeMinimized: Bool = false,
        onSelect: @escaping (Item) -> Void,
        onReselect: ((Item) -> Void)? = nil,
        onExpandFromEdge: (() -> Void)? = nil
    ) -> some View where Item.ID: Hashable {
        let shouldShow = isVisible && items.count > 1
        return self
            .overlay(alignment: .bottomTrailing) {
                Group {
                    if shouldShow {
                        CategoryWheelDock(
                            items: items,
                            selection: selection,
                            titleProvider: titleProvider,
                            isEdgeMinimized: isEdgeMinimized,
                            onSelect: onSelect,
                            onReselect: onReselect,
                            onExpandFromEdge: onExpandFromEdge
                        )
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .transition(
                            .opacity
                                .combined(with: .scale(scale: 0.84, anchor: .bottomTrailing))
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

    /// Discrete edge-minimized state for the bottom-right category wheel on vertical scroll.
    public private(set) var isWheelEdgeMinimized: Bool = false

    /// Tabs that have been entered and should keep their `ScrollView` mounted to preserve scroll position.
    public var visitedTabs: Set<TabKey> = []

    @ObservationIgnored
    private var offsetsByTab: [TabKey: CGFloat] = [:]

    @ObservationIgnored
    private var previousScrollOffsetByTab: [TabKey: CGFloat] = [:]

    @ObservationIgnored
    private var upwardScrollAccumulated: CGFloat = 0

    @ObservationIgnored
    private var wheelManualExpandFloorOffset: CGFloat?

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
        let prevOffset = previousScrollOffsetByTab[tab] ?? newOffset
        previousScrollOffsetByTab[tab] = newOffset
        offsetsByTab[tab] = newOffset
        guard tab == activeTab else { return }
        let collapseLimit = max(headerHeight + 24, 160)
        if newOffset <= collapseLimit || scrollOffset <= collapseLimit {
            if abs(newOffset - scrollOffset) > 0.5 || (newOffset <= 0 && scrollOffset > 0) {
                scrollOffset = newOffset
            }
        }
        updateNavCollapsed(for: newOffset, animated: true)
        updateWheelEdgeMinimized(offset: newOffset, delta: newOffset - prevOffset)
    }

    public func switchToTab(_ tab: TabKey) {
        visitedTabs.insert(tab)
        guard activeTab != tab else { return }
        activeTab = tab
        let saved = offsetsByTab[tab] ?? 0
        previousScrollOffsetByTab[tab] = saved
        upwardScrollAccumulated = 0
        wheelManualExpandFloorOffset = nil
        let collapseLimit = max(headerHeight + 24, 160)
        let visualTarget = saved > collapseLimit ? collapseLimit : saved
        withAnimation(.snappy(duration: 0.24)) {
            scrollOffset = visualTarget
            updateNavCollapsed(for: saved, animated: false)
            isWheelEdgeMinimized = saved > 60
        }
    }

    public func expandWheel() {
        upwardScrollAccumulated = 0
        wheelManualExpandFloorOffset = activeTab.flatMap { offsetsByTab[$0] } ?? scrollOffset
        if isWheelEdgeMinimized {
            isWheelEdgeMinimized = false
        }
    }

    private func updateWheelEdgeMinimized(offset: CGFloat, delta: CGFloat) {
        if offset <= 18 {
            upwardScrollAccumulated = 0
            wheelManualExpandFloorOffset = nil
            if isWheelEdgeMinimized {
                isWheelEdgeMinimized = false
            }
            return
        }

        if delta > 0 {
            upwardScrollAccumulated = 0
            let canMinimizeFromFloor = wheelManualExpandFloorOffset.map { offset >= $0 + 28 } ?? (offset > 44 && delta > 3)
            if canMinimizeFromFloor {
                wheelManualExpandFloorOffset = nil
                if !isWheelEdgeMinimized {
                    isWheelEdgeMinimized = true
                }
            }
        } else if delta < 0 {
            upwardScrollAccumulated += -delta
            if isWheelEdgeMinimized && upwardScrollAccumulated >= 26 {
                wheelManualExpandFloorOffset = offset
                isWheelEdgeMinimized = false
            }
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
