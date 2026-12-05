import CoolapkKit
import SwiftUI
import UIKit

public struct SwipeDeckView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.oledPureBlack) private var oledPureBlack
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewModel = SwipeDeckViewModel()
    @State private var deckPhase: CGFloat = 0
    @State private var dragProgress: CGFloat = 0
    @State private var isHorizontalDragging = false
    @State private var canDragCardFromStart = false
    @State private var isOverviewMode = false
    @State private var overviewFeedbackTick = 0
    @State private var lastDragEndedAt: Date = .distantPast
    @State private var shareFileURL: URL?

    public init() {}

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: oledPureBlack && colorScheme == .dark
                ? [Color.black, Color.black]
                : [
                    Color(.systemGroupedBackground),
                    appState.settings.accentColor.opacity(0.06),
                    Color(.systemGroupedBackground)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if viewModel.isLoading && viewModel.cards.isEmpty {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("正在聚合全站图文动态…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if let error = viewModel.errorMessage, viewModel.cards.isEmpty {
                ContentUnavailableView {
                    Label("暂无图集动态", systemImage: "rectangle.stack.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重新抽取") {
                        Task { await reloadDeck(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if viewModel.cards.isEmpty {
                ContentUnavailableView("正在准备推荐卡片", systemImage: "rectangle.stack")
            } else {
                GeometryReader { geo in
                    let cardWidth = min(max(geo.size.width - 42, 272), 404)
                    let cardHeight = min(max(geo.size.height - 28, 430), max(450, geo.size.height * 0.90))
                    let mediaHeight = min(floor(cardHeight * 0.75), max(240, cardHeight - 136))
                    let mediaHitZone = CGRect(x: 12, y: 10, width: max(120, cardWidth - 24), height: max(120, mediaHeight - 10))

                    CoverFlowDeckContainer(
                        cards: viewModel.cards,
                        currentIndex: viewModel.currentIndex,
                        isOverviewMode: isOverviewMode,
                        isDragging: isHorizontalDragging,
                        cardSize: CGSize(width: cardWidth, height: cardHeight),
                        mediaHitZone: mediaHitZone,
                        onDragStateChanged: { dragging in
                            if isHorizontalDragging != dragging {
                                isHorizontalDragging = dragging
                            }
                            if dragging {
                                lastDragEndedAt = Date()
                            }
                        },
                        onToggleOverview: {
                            withAnimation(.snappy(duration: 0.24)) {
                                isOverviewMode.toggle()
                            }
                        },
                        onExitOverview: {
                            if isOverviewMode {
                                withAnimation(.snappy(duration: 0.24)) {
                                    isOverviewMode = false
                                }
                            }
                        },
                        onCommitIndex: { targetIndex in
                            lastDragEndedAt = Date()
                            if viewModel.currentIndex != targetIndex {
                                viewModel.currentIndex = targetIndex
                            }
                            preheatUpcomingCards(from: targetIndex)
                            Task { await viewModel.loadMoreIfNeeded(appState: appState) }
                        },
                        cardBuilder: { card, frontState in
                            SwipeFeedCardItemView(
                                card: card,
                                frontState: frontState,
                                cardWidth: cardWidth,
                                cardHeight: cardHeight,
                                mediaHeight: mediaHeight,
                                onOpenFeed: {
                                    guard Date().timeIntervalSince(lastDragEndedAt) > 0.22 else { return }
                                    openFeedDetail(card.feed, transitionID: "swipe-card-\(card.id)")
                                },
                                onOpenComments: {
                                    guard Date().timeIntervalSince(lastDragEndedAt) > 0.22 else { return }
                                    openFeedDetail(card.feed, transitionID: "swipe-card-\(card.id)", scrollToComments: true)
                                },
                                onToggleLike: {
                                    Task { await viewModel.toggleLike(for: card.id, appState: appState) }
                                },
                                onShareFile: { url in
                                    shareFileURL = url
                                }
                            )
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .navigationTitle("刷动态")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("聚合范围", selection: $viewModel.sourceMode) {
                        ForEach(SwipeDeckSourceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                } label: {
                    Label("筛选聚合范围", systemImage: "line.3.horizontal.decrease")
                        .foregroundStyle(viewModel.sourceMode != .all ? Color.accentColor : Color.primary)
                }
                .accessibilityLabel("筛选聚合范围：\(viewModel.sourceMode.rawValue)")
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if viewModel.currentIndex > 0 {
                    Button {
                        stepDeck(by: -1)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .accessibilityLabel("上一条")
                }

                Button {
                    Task { await reloadDeck(force: true) }
                } label: {
                    if viewModel.isLoading || viewModel.isLoadingMore {
                        ProgressView()
                    } else {
                        Image(systemName: "shuffle")
                    }
                }
                .accessibilityLabel("换一批")
            }
        }
        .sheet(item: Binding(
            get: { shareFileURL.map { SwipeShareFileItem(url: $0) } },
            set: { if $0 == nil { shareFileURL = nil } }
        )) { item in
            SwipeShareActivityView(items: [item.url])
        }
        .task(id: "\(appState.isSessionBootstrapped)|\(appState.settings.onboardingCompleted)|\(appState.sessionVersion)|\(viewModel.sourceMode.rawValue)") {
            guard appState.isSessionBootstrapped, appState.settings.onboardingCompleted else { return }
            await viewModel.reload(appState: appState, force: viewModel.cards.isEmpty)
            preheatUpcomingCards(from: viewModel.currentIndex)
        }
        .onChange(of: viewModel.sourceMode) { _, _ in
            guard appState.isSessionBootstrapped, appState.settings.onboardingCompleted else { return }
            Task { await reloadDeck(force: true) }
        }
        .onChange(of: appState.swipeDoubleTapTrigger) { _, _ in
            Task { await reloadDeck(force: true) }
        }
    }

    private func reloadDeck(force: Bool) async {
        isOverviewMode = false
        isHorizontalDragging = false
        await viewModel.reload(appState: appState, force: force)
    }

    private func stepDeck(by delta: Int) {
        let maxIdx = max(0, viewModel.cards.count - 1)
        let target = max(0, min(maxIdx, viewModel.currentIndex + delta))
        viewModel.currentIndex = target
        preheatUpcomingCards(from: target)
        Task { await viewModel.loadMoreIfNeeded(appState: appState) }
    }

    private func preheatUpcomingCards(from index: Int) {
        let start = index + 1
        let end = min(viewModel.cards.count, index + 4)
        guard start < end else { return }
        var avatars: [String] = []
        var covers: [String] = []
        for card in viewModel.cards[start..<end] {
            if !card.feed.avatar.isEmpty {
                avatars.append(card.feed.avatar)
            }
            if let first = card.feed.mediaItems.first {
                let target = first.thumbnailUrl.isEmpty ? first.sourceUrl : first.thumbnailUrl
                if !target.isEmpty { covers.append(target) }
            }
        }
        Task(priority: .background) {
            if !avatars.isEmpty {
                await ImagePipeline.shared.preheat(urls: avatars, maxPixelSize: 240)
            }
            if !covers.isEmpty {
                await ImagePipeline.shared.preheat(urls: covers, maxPixelSize: 960)
            }
        }
    }

    private func openFeedDetail(_ feed: FeedItem, transitionID: String, scrollToComments: Bool = false) {
        let targetID = feed.effectiveFeedID
        guard !targetID.isEmpty else { return }
        appState.push(.feed(
            id: targetID,
            initial: targetID == feed.id ? feed : nil,
            transitionID: transitionID,
            scrollToComments: scrollToComments
        ))
    }
}

@MainActor
@Observable
private final class SwipeCardFrontState {
    var isFront: Bool
    init(isFront: Bool) { self.isFront = isFront }
}

private struct SwipeFeedCardItemView: View {
    let card: SwipeFeedCard
    let frontState: SwipeCardFrontState
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let mediaHeight: CGFloat
    let onOpenFeed: () -> Void
    let onOpenComments: () -> Void
    let onToggleLike: () -> Void
    let onShareFile: (URL) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.oledPureBlack) private var oledPureBlack
    @Environment(\.colorScheme) private var colorScheme
    @State private var photoDeckPhase: CGFloat = 0
    @State private var transitionSeed = UUID().uuidString
    @State private var singleDetectedRatio: CGFloat?

    var body: some View {
        let feed = card.feed
        let items = feed.mediaItems

        VStack(spacing: 0) {
            // Top ~67%: Image / Orbital stacked images container
            ZStack(alignment: .center) {
                if items.count > 1 {
                    PhotoStackCardView(
                        items: items,
                        deckPhase: $photoDeckPhase,
                        transitionSeed: transitionSeed,
                        enableZoomSource: true,
                        disableHDR: appState.settings.disableHDR,
                        cardHeight: max(210, mediaHeight - 24),
                        maxAdaptiveHeight: max(210, mediaHeight - 24),
                        cornerRadius: 20,
                        adaptiveContentMode: false,
                        adaptivePerItemAspect: true,
                        initialWidth: max(180, cardWidth - 24),
                        showFloatingControls: frontState.isFront,
                        onTapCard: { idx in
                            appState.openMedia(items, at: idx, sourcePrefix: "media-\(transitionSeed)")
                        },
                        onShareFile: onShareFile,
                        contextMenuBuilder: { item, idx in
                            MediaActionsContextMenu(
                                item: item,
                                onViewFull: {
                                    appState.openMedia(items, at: idx, sourcePrefix: "media-\(transitionSeed)")
                                },
                                onShareFile: onShareFile
                            )
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                } else if let first = items.first {
                    singlePortraitMedia(item: first)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                }

            }
            .frame(height: mediaHeight)

            // Bottom area: dedicated non-overlapping hit targets so buttons NEVER get stolen by onOpenFeed
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button {
                        if !feed.uid.isEmpty {
                            appState.push(.user(
                                uid: feed.uid,
                                initialUsername: feed.username,
                                initialAvatar: feed.avatar,
                                transitionID: "swipe-avatar-\(feed.id)-\(transitionSeed)"
                            ))
                        }
                    } label: {
                        HStack(spacing: 8) {
                            AvatarView(url: feed.avatar, size: 30)
                                .applyZoomSource(
                                    id: "swipe-avatar-\(feed.id)-\(transitionSeed)",
                                    in: zoomNamespace,
                                    cornerRadius: 15
                                )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(feed.username.isEmpty ? "匿名酷友" : feed.username)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text([Formatting.relativeTime(feed.dateline, fallback: feed.datelineText), feed.deviceTitle]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)

                    Color.clear
                        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onOpenFeed)

                    if let firstTag = feed.relationEntities.first {
                        Button {
                            if !firstTag.url.isEmpty {
                                appState.openRawLink(firstTag.url)
                            } else {
                                appState.push(.topic(tag: firstTag.title))
                            }
                        } label: {
                            Text(TopicItem.cleanTitle(firstTag.title))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    if !feed.messageTitle.isEmpty {
                        EmojiBundleStore.richEmojiText(
                            feed.messageTitle,
                            emojiPointSize: 17,
                            showEmoji: appState.settings.showEmoji,
                            enableLinks: false
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    }
                    if !card.plainSummary.isEmpty {
                        EmojiBundleStore.richEmojiText(
                            feed.message.isEmpty ? card.plainSummary : feed.message,
                            emojiPointSize: 15,
                            showEmoji: appState.settings.showEmoji,
                            enableLinks: false
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(feed.messageTitle.isEmpty ? 2 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenFeed)

                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpenFeed)

                HStack(spacing: 8) {
                    Button(action: onToggleLike) {
                        HStack(spacing: 4) {
                            Image(systemName: feed.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            Text(feed.likeNum > 0 ? Formatting.count(feed.likeNum) : "赞")
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(feed.isLiked ? Color.accentColor : Color.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            feed.isLiked ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemFill),
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.borderless)

                    Button(action: onOpenComments) {
                        HStack(spacing: 4) {
                            Image(systemName: "bubble.right")
                            Text(feed.replyNum > 0 ? Formatting.count(feed.replyNum) : "评论")
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.borderless)

                    let isBookmarked = appState.historyAndFav.isFavoritedAnywhere(feed)
                    Button {
                        appState.favoritePickerFeed = feed
                    } label: {
                        Image(systemName: isBookmarked ? "star.fill" : "star")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isBookmarked ? Color.orange : Color.primary)
                            .frame(width: 30, height: 28)
                            .background(
                                isBookmarked ? Color.orange.opacity(0.14) : Color(.tertiarySystemFill),
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.borderless)

                    Color.clear
                        .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onOpenFeed)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: cardWidth, height: cardHeight)
        .c001CardStyle(cornerRadius: 28)
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
        .applyZoomSource(id: "swipe-card-\(card.id)", in: zoomNamespace, cornerRadius: 28)
    }

    @ViewBuilder
    private func singlePortraitMedia(item: FeedMedia) -> some View {
        let cachedImg = ImagePipeline.cachedAnyImageSync(urlString: item.sourceUrl)
            ?? ImagePipeline.cachedAnyImageSync(urlString: item.thumbnailUrl)
        let cachedRatio: CGFloat? = {
            if let size = cachedImg?.image.size, size.height > 0 {
                return size.width / size.height
            }
            return nil
        }()
        let rawRatio = singleDetectedRatio
            ?? cachedRatio
            ?? MediaGridView.inferredAspectRatio(from: item.sourceUrl)
            ?? MediaGridView.inferredAspectRatio(from: item.thumbnailUrl)
            ?? 1.25
        let clampedRatio = max(0.45, min(rawRatio, 2.4))
        let maxW = max(180, cardWidth - 24)
        let maxH = max(200, mediaHeight - 16)
        let naturalH = maxW / clampedRatio
        let targetH = min(maxH, max(120, naturalH))
        let targetW = min(maxW, max(140, targetH * clampedRatio))
        let isLong = rawRatio < 0.44
        let showLive = item.isLivePhoto
            || ImagePipeline.cachedLiveFlagSync(urlString: item.sourceUrl)
            || ImagePipeline.cachedLiveFlagSync(urlString: item.thumbnailUrl)
        let showHDR = item.isHdr
            || ImagePipeline.cachedHDRFlagSync(urlString: item.sourceUrl)
            || ImagePipeline.cachedHDRFlagSync(urlString: item.thumbnailUrl)
        let displayURL = item.resolvedThumbnailURL(alwaysLoadOriginal: appState.settings.alwaysLoadOriginalImages)

        ZStack(alignment: .topTrailing) {
            RemoteImageView(url: displayURL, maxPixelSize: 960, contentMode: .fill) { size in
                guard size.width > 0, size.height > 0 else { return }
                let ratio = size.width / size.height
                if let existing = singleDetectedRatio, abs(existing - ratio) < 0.01 { return }
                var tx = Transaction(animation: nil)
                tx.disablesAnimations = true
                withTransaction(tx) {
                    singleDetectedRatio = ratio
                }
            }
            .frame(width: targetW, height: targetH)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
            .applyZoomSource(id: "swipe-single-\(transitionSeed)-0", in: zoomNamespace, cornerRadius: 20)
            .overlay {
                NativeMediaContextMenuOverlay(
                    item: item,
                    disableHDR: appState.settings.disableHDR,
                    cornerRadius: 20,
                    onTap: {
                        appState.openMedia([item], at: 0, sourcePrefix: "swipe-single-\(transitionSeed)")
                    },
                    onShareFile: onShareFile
                )
            }

            if showLive || showHDR || item.isGif || isLong {
                HStack(spacing: 4) {
                    if showLive {
                        HStack(spacing: 2) {
                            Image(systemName: "livephoto")
                            Text("Live")
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .glassEffect(.regular, in: .capsule)
                    }
                    if showHDR {
                        Text("HDR")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                    }
                    if item.isGif {
                        Text("GIF")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                    }
                    if isLong {
                        Text("长图")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                    }
                }
                .padding(10)
                .allowsHitTesting(false)
                .opacity(frontState.isFront ? 1 : 0)
                .animation(.easeInOut(duration: 0.32), value: frontState.isFront)
            }
        }
    }
}

private struct CoverFlowDeckContainer<CardContent: View>: UIViewControllerRepresentable {
    let cards: [SwipeFeedCard]
    let currentIndex: Int
    let isOverviewMode: Bool
    let isDragging: Bool
    let cardSize: CGSize
    let mediaHitZone: CGRect
    let onDragStateChanged: @MainActor (Bool) -> Void
    let onToggleOverview: @MainActor () -> Void
    let onExitOverview: @MainActor () -> Void
    let onCommitIndex: @MainActor (Int) -> Void
    let cardBuilder: (SwipeFeedCard, SwipeCardFrontState) -> CardContent

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> CoverFlowDeckViewController<CardContent> {
        let vc = CoverFlowDeckViewController<CardContent>()
        vc.coordinator = context.coordinator
        vc.sync(
            cards: cards,
            currentIndex: currentIndex,
            isOverviewMode: isOverviewMode,
            isDragging: isDragging,
            cardSize: cardSize,
            mediaHitZone: mediaHitZone,
            cardBuilder: cardBuilder
        )
        return vc
    }

    func updateUIViewController(_ uiViewController: CoverFlowDeckViewController<CardContent>, context: Context) {
        context.coordinator.parent = self
        uiViewController.coordinator = context.coordinator
        uiViewController.sync(
            cards: cards,
            currentIndex: currentIndex,
            isOverviewMode: isOverviewMode,
            isDragging: isDragging,
            cardSize: cardSize,
            mediaHitZone: mediaHitZone,
            cardBuilder: cardBuilder
        )
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: CoverFlowDeckContainer
        init(parent: CoverFlowDeckContainer) { self.parent = parent }
    }
}

@MainActor
private final class CoverFlowDeckViewController<CardContent: View>: UIViewController, UIGestureRecognizerDelegate {
    private struct MountedCard {
        var index: Int
        let frontState: SwipeCardFrontState
        let host: UIHostingController<CardContent>
    }

    weak var coordinator: CoverFlowDeckContainer<CardContent>.Coordinator?

    private let stageView = UIView()
    private var cards: [SwipeFeedCard] = []
    private var committedIndex: Int = 0
    private var currentPhase: CGFloat = 0
    private var targetPhase: CGFloat = 0
    private var phaseVelocity: CGFloat = 0
    private var isOverviewMode = false
    private var isDragging = false
    private var cardSize: CGSize = CGSize(width: 320, height: 500)
    private var mediaHitZone: CGRect = .zero
    private var cardBuilder: ((SwipeFeedCard, SwipeCardFrontState) -> CardContent)?

    private var mountedByID: [String: MountedCard] = [:]
    private var panStartPhase: CGFloat = 0
    private var displayLink: CADisplayLink?
    private var lastDisplayTimestamp: CFTimeInterval = 0
    private var overviewTapRecognizer: UITapGestureRecognizer?

    override func loadView() {
        let root = UIView()
        root.backgroundColor = .clear
        root.clipsToBounds = false
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stageView.backgroundColor = .clear
        stageView.clipsToBounds = false
        view.addSubview(stageView)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delaysTouchesBegan = false
        pan.delegate = self
        view.addGestureRecognizer(pan)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.36
        longPress.allowableMovement = 20
        longPress.delaysTouchesBegan = false
        longPress.cancelsTouchesInView = false
        longPress.delegate = self
        view.addGestureRecognizer(longPress)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.isEnabled = isOverviewMode
        tap.delegate = self
        view.addGestureRecognizer(tap)
        overviewTapRecognizer = tap
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        stageView.bounds = view.bounds
        stageView.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY - 4)
        layoutMountedCardFrames()
        applyCoverFlowTransforms(phase: currentPhase)
    }

    func sync(
        cards newCards: [SwipeFeedCard],
        currentIndex newIndex: Int,
        isOverviewMode newOverview: Bool,
        isDragging newDragging: Bool,
        cardSize newCardSize: CGSize,
        mediaHitZone newMediaHitZone: CGRect,
        cardBuilder newBuilder: @escaping (SwipeFeedCard, SwipeCardFrontState) -> CardContent
    ) {
        let oldIDs = cards.map(\.id)
        let newIDs = newCards.map(\.id)
        let isReset = oldIDs.isEmpty || (newIDs.first != oldIDs.first && !newIDs.isEmpty)

        self.cards = newCards
        self.cardSize = newCardSize
        self.mediaHitZone = newMediaHitZone
        self.cardBuilder = newBuilder
        self.isDragging = newDragging

        overviewTapRecognizer?.isEnabled = newOverview
        if self.isOverviewMode != newOverview {
            self.isOverviewMode = newOverview
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0.3,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                let s: CGFloat = newOverview ? 0.76 : 1.0
                self.stageView.transform = CGAffineTransform(scaleX: s, y: s)
            }
        }

        if isReset {
            stopSpring()
            committedIndex = max(0, min(newCards.count - 1, newIndex))
            currentPhase = CGFloat(committedIndex)
            targetPhase = currentPhase
        } else if newIndex != committedIndex && displayLink == nil && !isDragging {
            committedIndex = max(0, min(newCards.count - 1, newIndex))
            animateSpring(to: CGFloat(committedIndex), velocity: 0)
        }

        reconcileMountedCards(centerIndex: Int(round(currentPhase)), pruneOutOfWindow: !isDragging && displayLink == nil)
        refreshMountedCardsContent(isDraggingNow: isDragging)
        layoutMountedCardFrames()
        applyCoverFlowTransforms(phase: currentPhase)
    }

    private func reconcileMountedCards(centerIndex: Int, pruneOutOfWindow: Bool = true) {
        guard !cards.isEmpty, let cardBuilder else {
            for (_, m) in mountedByID { unmount(m.host) }
            mountedByID.removeAll()
            return
        }
        let radius = isOverviewMode ? 3 : 2
        let low = max(0, centerIndex - radius)
        let high = min(cards.count - 1, centerIndex + radius)

        var keepIDs = Set<String>()
        for idx in low...high {
            let card = cards[idx]
            keepIDs.insert(card.id)
            if var existing = mountedByID[card.id] {
                existing.index = idx
                mountedByID[card.id] = existing
            } else {
                let isFront = (idx == committedIndex) && !isDragging && !isOverviewMode
                let frontState = SwipeCardFrontState(isFront: isFront)
                let hc = UIHostingController(rootView: cardBuilder(card, frontState))
                hc.view.backgroundColor = .clear
                hc.view.clipsToBounds = false
                hc.sizingOptions = []
                hc.view.bounds = CGRect(origin: .zero, size: cardSize)
                hc.view.center = CGPoint(x: stageView.bounds.midX, y: stageView.bounds.midY)
                hc.view.layer.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: cardSize), cornerRadius: 28).cgPath
                addChild(hc)
                stageView.addSubview(hc.view)
                hc.didMove(toParent: self)
                mountedByID[card.id] = MountedCard(index: idx, frontState: frontState, host: hc)
            }
        }

        if pruneOutOfWindow {
            for (id, mounted) in mountedByID where !keepIDs.contains(id) {
                unmount(mounted.host)
                mountedByID.removeValue(forKey: id)
            }
        }
    }

    private func unmount(_ host: UIHostingController<CardContent>) {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
    }

    private func refreshMountedCardsContent(isDraggingNow: Bool) {
        let frontIdx = Int(round(currentPhase))
        for (_, mounted) in mountedByID {
            let isFront = (mounted.index == frontIdx) && !isDraggingNow && !isOverviewMode && displayLink == nil
            if mounted.frontState.isFront != isFront {
                mounted.frontState.isFront = isFront
            }
        }
    }

    private func layoutMountedCardFrames() {
        let center = CGPoint(x: stageView.bounds.midX, y: stageView.bounds.midY)
        let shadowRect = CGRect(origin: .zero, size: cardSize)
        for (_, mounted) in mountedByID {
            let v = mounted.host.view!
            if v.bounds.size != cardSize {
                v.bounds = shadowRect
                v.layer.shadowPath = UIBezierPath(roundedRect: shadowRect, cornerRadius: 28).cgPath
            } else if v.layer.shadowPath == nil {
                v.layer.shadowPath = UIBezierPath(roundedRect: shadowRect, cornerRadius: 28).cgPath
            }
            v.center = center
        }
    }

    private func applyCoverFlowTransforms(phase: CGFloat) {
        let edgeClearance = isOverviewMode ? max(160, cardSize.width * 0.46) : max(225, cardSize.width * 0.68)
        let stackStep = isOverviewMode ? max(96, cardSize.width * 0.29) : max(120, cardSize.width * 0.36)
        let spreadAmplitude = cardSize.width * (isOverviewMode ? 0.08 : 0.16)
        for (_, mounted) in mountedByID {
            let t = CGFloat(mounted.index) - phase
            let absT = abs(t)
            let isFront = absT < 0.25

            let sign: CGFloat = t >= 0 ? 1 : -1
            let transitionSpread = CGFloat(sin(min(1.0, Double(absT)) * .pi)) * spreadAmplitude
            let baseX: CGFloat = absT <= 1.0
                ? (t * edgeClearance)
                : (sign * (edgeClearance + (absT - 1.0) * stackStep))
            let x = baseX + sign * transitionSpread
            let y = absT * 5.0
            let zTranslate = -CGFloat(pow(min(2.5, Double(absT)), 0.85)) * 140.0
            let scale = max(0.76, 1.0 - min(1.5, absT) * 0.15)
            let tiltRad = max(-62.0, min(62.0, Double(-t) * 54.0)) * (.pi / 180.0)
            let fadeStart = isOverviewMode ? 2.1 : 1.25
            let opacity = Float(max(0.0, 1.0 - max(0.0, Double(absT) - fadeStart) * 0.85))
            let zPos = CGFloat(100.0 - Double(absT) * 20.0)

            var transform = CATransform3DIdentity
            transform.m34 = -1.0 / 560.0
            transform = CATransform3DTranslate(transform, x, y, zTranslate)
            transform = CATransform3DRotate(transform, CGFloat(tiltRad), 0, 1, 0)
            transform = CATransform3DScale(transform, scale, scale, 1)

            let layer = mounted.host.view.layer
            layer.transform = transform
            layer.opacity = opacity
            layer.zPosition = zPos
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = isFront ? 0.14 : Float(max(0.03, 0.09 - Double(absT) * 0.03))
            layer.shadowRadius = isFront ? 14 : 8
            layer.shadowOffset = CGSize(width: 0, height: 6)

            mounted.host.view.isUserInteractionEnabled = isFront
        }
    }

    // MARK: - Gestures

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            guard !cards.isEmpty else { return false }
            let vel = pan.velocity(in: view)
            let trans = pan.translation(in: view)
            guard abs(vel.x) > abs(vel.y) * 1.1 || abs(trans.x) > abs(trans.y) * 1.1 else {
                return false
            }
            if !isOverviewMode, cards.indices.contains(committedIndex), cards[committedIndex].feed.mediaItems.count > 1 {
                let stageLoc = pan.location(in: stageView)
                let cardOrigin = CGPoint(x: stageView.bounds.midX - cardSize.width / 2, y: stageView.bounds.midY - cardSize.height / 2)
                let localPoint = CGPoint(x: stageLoc.x - cardOrigin.x, y: stageLoc.y - cardOrigin.y)
                if mediaHitZone.contains(localPoint) {
                    return false
                }
            }
            return true
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer is UITapGestureRecognizer
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        coordinator?.parent.onToggleOverview()
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        if isOverviewMode {
            coordinator?.parent.onExitOverview()
        }
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard !cards.isEmpty else { return }
        let stride = isOverviewMode ? max(120, cardSize.width * 0.42) : max(210, cardSize.width * 0.78)
        let maxIdx = CGFloat(max(0, cards.count - 1))

        switch recognizer.state {
        case .began:
            stopSpring()
            panStartPhase = currentPhase
            isDragging = true
            coordinator?.parent.onDragStateChanged(true)
            refreshMountedCardsContent(isDraggingNow: true)

        case .changed:
            let dx = recognizer.translation(in: view).x
            var nextPhase = panStartPhase + (-dx / stride)
            if nextPhase < 0 {
                nextPhase = max(-0.26, nextPhase * 0.35)
            } else if nextPhase > maxIdx {
                nextPhase = min(maxIdx + 0.26, maxIdx + (nextPhase - maxIdx) * 0.35)
            }
            currentPhase = nextPhase
            reconcileMountedCards(centerIndex: Int(round(nextPhase)), pruneOutOfWindow: false)
            applyCoverFlowTransforms(phase: nextPhase)

        case .ended, .cancelled:
            isDragging = false
            let velX = recognizer.velocity(in: view).x
            let dx = recognizer.translation(in: view).x
            let base = Int(round(panStartPhase))
            var target = base
            if isOverviewMode {
                let projectedDx = dx + velX * 0.18
                let jump = Int(round(-projectedDx / max(130, cardSize.width * 0.45)))
                let effective = jump == 0 ? (dx < -30 ? 1 : (dx > 30 ? -1 : 0)) : jump
                target = max(0, min(cards.count - 1, base + effective))
            } else {
                if dx < -48 || velX < -320 {
                    target = min(cards.count - 1, base + 1)
                } else if dx > 48 || velX > 320 {
                    target = max(0, base - 1)
                }
            }
            committedIndex = target
            animateSpring(to: CGFloat(target), velocity: -velX / stride)

        default:
            break
        }
    }

    private func animateSpring(to target: CGFloat, velocity: CGFloat) {
        stopSpring()
        targetPhase = target
        phaseVelocity = velocity
        lastDisplayTimestamp = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(stepSpring(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func stepSpring(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(1.0 / 30.0, max(1.0 / 240.0, now - lastDisplayTimestamp)))
        lastDisplayTimestamp = now

        let stiffness: CGFloat = 260
        let damping: CGFloat = 28
        let displacement = currentPhase - targetPhase
        let accel = -stiffness * displacement - damping * phaseVelocity
        phaseVelocity += accel * dt
        currentPhase += phaseVelocity * dt

        applyCoverFlowTransforms(phase: currentPhase)

        if abs(displacement) < 0.002 && abs(phaseVelocity) < 0.02 {
            currentPhase = targetPhase
            stopSpring()
            applyCoverFlowTransforms(phase: currentPhase)
            refreshMountedCardsContent(isDraggingNow: false)
            let targetCommitted = committedIndex
            DispatchQueue.main.async { [weak self] in
                guard let self, self.displayLink == nil, !self.isDragging else { return }
                self.reconcileMountedCards(centerIndex: targetCommitted, pruneOutOfWindow: true)
                self.layoutMountedCardFrames()
                self.applyCoverFlowTransforms(phase: self.currentPhase)
                self.coordinator?.parent.onDragStateChanged(false)
                self.coordinator?.parent.onCommitIndex(targetCommitted)
                self.refreshMountedCardsContent(isDraggingNow: false)
            }
        }
    }

    private func stopSpring() {
        displayLink?.invalidate()
        displayLink = nil
    }
}

private struct SwipeShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SwipeShareActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
