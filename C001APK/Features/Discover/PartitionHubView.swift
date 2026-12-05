import CoolapkKit
import SwiftUI

public enum PartitionWidgetSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case s1x1 = "1x1"
    case s2x1 = "2x1"
    case s2x2 = "2x2"
    case s4x2 = "4x2"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "1x1": self = .s1x1
        case "2x1": self = .s2x1
        case "2x2", "1x2": self = .s2x2
        case "4x2": self = .s4x2
        default: self = .s2x1
        }
    }

    public var columnSpan: Int {
        switch self {
        case .s1x1: return 1
        case .s2x1, .s2x2: return 2
        case .s4x2: return 4
        }
    }

    public var rowSpan: Int {
        switch self {
        case .s1x1, .s2x1: return 1
        case .s2x2, .s4x2: return 2
        }
    }

    public var displayName: String {
        switch self {
        case .s1x1: return "1×1 圆形图标"
        case .s2x1: return "2×1 胶囊"
        case .s2x2: return "2×2 方形"
        case .s4x2: return "4×2 宽卡片"
        }
    }
}

private struct PlacedPartitionWidget: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var size: PartitionWidgetSize
}

private enum PartitionWidgetCategory: String, CaseIterable, Identifiable {
    case partitions = "分区与发现"
    case homeChannels = "首页与云端频道"
    case myContent = "我的内容"

    var id: String { rawValue }
}

private enum PartitionWidgetAction: Sendable {
    case route(@Sendable () -> AppRoute)
    case rawLink(String, String)
    case homeTab(HomeDisplayTab)
}

private struct PartitionWidgetDefinition: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let category: PartitionWidgetCategory
    let defaultSize: PartitionWidgetSize
    let action: PartitionWidgetAction
}

public struct PartitionHubView: View {
    @Environment(AppState.self) private var appState

    @State private var placedWidgets: [PlacedPartitionWidget] = Self.loadSavedWidgets()
    @State private var isEditing = false
    @State private var showAddWidgetSheet = false
    @State private var draggingWidgetID: String?
    @State private var dragOriginFrame: CGRect?
    @State private var dragTranslation: CGSize = .zero
    @State private var resizingWidgetID: String?
    @State private var resizeOriginSize: CGSize?
    @State private var liveResizeSize: CGSize?
    @State private var gridWidth: CGFloat = 0

    private static let storageKey = "c001apk.partitionWidgets.v2"

    public init() {}

    private static let defaultWidgets: [PlacedPartitionWidget] = [
        PlacedPartitionWidget(id: "dig-lib", size: .s2x2),
        PlacedPartitionWidget(id: "com-headline", size: .s1x1),
        PlacedPartitionWidget(id: "com-rank", size: .s1x1),
        PlacedPartitionWidget(id: "com-coolpic", size: .s2x1),
        PlacedPartitionWidget(id: "dig-home", size: .s2x1),
        PlacedPartitionWidget(id: "dig-review", size: .s2x1),
        PlacedPartitionWidget(id: "com-topic", size: .s4x2),
        PlacedPartitionWidget(id: "act-apps", size: .s1x1),
        PlacedPartitionWidget(id: "act-games", size: .s1x1),
        PlacedPartitionWidget(id: "my-favorites", size: .s1x1),
        PlacedPartitionWidget(id: "my-history", size: .s1x1)
    ]

    private static func loadSavedWidgets() -> [PlacedPartitionWidget] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([PlacedPartitionWidget].self, from: data),
              !decoded.isEmpty else {
            return defaultWidgets
        }
        return decoded
    }

    private func persistWidgets(_ items: [PlacedPartitionWidget]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    private var catalog: [PartitionWidgetDefinition] {
        var items: [PartitionWidgetDefinition] = [
            // 原分区入口
            PartitionWidgetDefinition(id: "dig-lib", title: "数码分类库", subtitle: "品牌与机型大全", systemImage: "cpu", category: .partitions, defaultSize: .s2x2, action: .route { .productCategoryBrowser() }),
            PartitionWidgetDefinition(id: "dig-home", title: "数码广场", subtitle: "热门新机与到手价", systemImage: "iphone.gen3", category: .partitions, defaultSize: .s2x1, action: .rawLink("#/page?url=V10_DIGITAL_HOME&title=数码", "数码广场")),
            PartitionWidgetDefinition(id: "dig-review", title: "评测专区", subtitle: "深度开箱与横评", systemImage: "checkmark.seal", category: .partitions, defaultSize: .s2x1, action: .rawLink("#/board/数码测评", "评测专区")),
            PartitionWidgetDefinition(id: "dig-ershou", title: "好物推荐", subtitle: "精选好物与闲置", systemImage: "tag", category: .partitions, defaultSize: .s2x1, action: .rawLink("#/page?url=V11_FIND_GOOD_GOODS_HOME&title=好物推荐", "好物推荐")),
            PartitionWidgetDefinition(id: "com-headline", title: "头条快讯", subtitle: "每日科技资讯", systemImage: "newspaper", category: .partitions, defaultSize: .s1x1, action: .rawLink("/main/headline", "头条快讯")),
            PartitionWidgetDefinition(id: "com-rank", title: "酷安热榜", subtitle: "全站高能风向标", systemImage: "flame", category: .partitions, defaultSize: .s1x1, action: .rawLink("#/page?url=V9_HOME_TAB_RANKING&title=热榜", "酷安热榜")),
            PartitionWidgetDefinition(id: "com-dyh", title: "看看号", subtitle: "图文专栏与订阅", systemImage: "doc.richtext", category: .partitions, defaultSize: .s1x1, action: .rawLink("/user/dyhSubscribe", "看看号")),
            PartitionWidgetDefinition(id: "com-qa", title: "问答社区", subtitle: "购机求助互助", systemImage: "questionmark.bubble", category: .partitions, defaultSize: .s1x1, action: .rawLink("#/page?url=V9_HOME_TAB_WENDA&title=问答", "问答社区")),
            PartitionWidgetDefinition(id: "com-coolpic", title: "酷图精选", subtitle: "壁纸与摄影作品", systemImage: "photo.on.rectangle.angled", category: .partitions, defaultSize: .s2x1, action: .route { .coolpic(tag: "全部") }),
            PartitionWidgetDefinition(id: "com-topic", title: "话题广场", subtitle: "全站兴趣圈子与讨论", systemImage: "number.circle", category: .partitions, defaultSize: .s4x2, action: .rawLink("#/page?url=V11_VERTICAL_TOPIC&title=话题广场", "话题广场")),
            PartitionWidgetDefinition(id: "act-goods", title: "好物榜单", subtitle: "真实买点推荐", systemImage: "bag", category: .partitions, defaultSize: .s1x1, action: .rawLink("#/page?url=V11_FIND_GOODS&title=好物", "好物")),
            PartitionWidgetDefinition(id: "act-events", title: "酷友圈活动", subtitle: "众测与有奖话题", systemImage: "flag.2.crossed", category: .partitions, defaultSize: .s1x1, action: .rawLink("/v6/event/list", "酷友圈活动")),
            PartitionWidgetDefinition(id: "act-apps", title: "应用中心", subtitle: "精品应用排行", systemImage: "app.badge.checkmark", category: .partitions, defaultSize: .s1x1, action: .rawLink("/v6/apk/index?apkType=1", "应用中心")),
            PartitionWidgetDefinition(id: "act-albums", title: "应用集", subtitle: "酷友精选合集", systemImage: "square.stack.3d.down.right", category: .partitions, defaultSize: .s1x1, action: .rawLink("/v6/album/list", "应用集")),
            PartitionWidgetDefinition(id: "act-games", title: "游戏中心", subtitle: "热门新游与独立游", systemImage: "gamecontroller", category: .partitions, defaultSize: .s1x1, action: .rawLink("/v6/apk/index?apkType=2", "游戏中心")),
            PartitionWidgetDefinition(id: "tool-filter", title: "内容与关键词过滤", subtitle: "屏蔽词与黑名单", systemImage: "line.3.horizontal.decrease.circle", category: .partitions, defaultSize: .s2x1, action: .route { .contentFilterSettings() }),

            // 我的内容全部入口
            PartitionWidgetDefinition(id: "my-follow", title: "我的关注", subtitle: "动态与板块", systemImage: "person.2", category: .myContent, defaultSize: .s2x1, action: .route { .followFeed() }),
            PartitionWidgetDefinition(id: "my-favorites", title: "我的收藏", subtitle: "本地与云端收藏夹", systemImage: "star", category: .myContent, defaultSize: .s1x1, action: .route { .favorites() }),
            PartitionWidgetDefinition(id: "my-history", title: "浏览历史", subtitle: "跨设备浏览足迹", systemImage: "clock", category: .myContent, defaultSize: .s1x1, action: .route { .history() }),
            PartitionWidgetDefinition(id: "my-localfollow", title: appState.accounts.isLoggedIn ? "悄悄关注" : "本机关注", subtitle: "\(appState.localFollow.users.count) 位关注对象", systemImage: "person.badge.shield.checkmark", category: .myContent, defaultSize: .s2x1, action: .route { .localFollowList() }),
            PartitionWidgetDefinition(id: "my-visits", title: "我的常去", subtitle: "最近常逛板块", systemImage: "location", category: .myContent, defaultSize: .s1x1, action: .route { .myRecentVisits() }),
            PartitionWidgetDefinition(id: "my-likes", title: "我的赞", subtitle: "赞过的动态", systemImage: "hand.thumbsup", category: .myContent, defaultSize: .s1x1, action: .route { .myLikes() }),
            PartitionWidgetDefinition(id: "my-replies", title: "我的回复", subtitle: "评论与互动", systemImage: "bubble.left.and.bubble.right", category: .myContent, defaultSize: .s1x1, action: .route { .myReplies() })
        ]

        // 首页全部频道（含云端同步频道）
        for dTab in appState.settings.homeTabConfig.allDisplayTabs {
            switch dTab {
            case let .builtin(tab):
                let id = "home-tab-\(tab.rawValue)"
                items.append(PartitionWidgetDefinition(
                    id: id,
                    title: tab.label,
                    subtitle: "首页频道",
                    systemImage: Self.icon(for: tab),
                    category: .homeChannels,
                    defaultSize: .s1x1,
                    action: Self.action(for: tab, displayTab: dTab)
                ))
            case let .server(sTab):
                let id = "home-srv-\(sTab.id)"
                items.append(PartitionWidgetDefinition(
                    id: id,
                    title: sTab.title,
                    subtitle: "云端频道",
                    systemImage: "sparkles",
                    category: .homeChannels,
                    defaultSize: .s2x1,
                    action: .rawLink(sTab.url, sTab.title)
                ))
            }
        }

        return items
    }

    private var catalogByID: [String: PartitionWidgetDefinition] {
        Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    }

    public var body: some View {
        let map = catalogByID
        let visiblePlaced = placedWidgets.filter { map[$0.id] != nil }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if visiblePlaced.isEmpty {
                    ContentUnavailableView {
                        Label("暂无小组件", systemImage: "square.grid.2x2")
                    } description: {
                        Text("点击右上角“添加”可自由添加分区、首页频道或我的内容小组件。")
                    } actions: {
                        Button("恢复默认布局") {
                            withAnimation(.snappy(duration: 0.28)) {
                                placedWidgets = Self.defaultWidgets
                                persistWidgets(placedWidgets)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 80)
                } else {
                    widgetGrid(placed: visiblePlaced, catalogByID: map)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .c001PageBackground()
        .navigationTitle("分区")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showAddWidgetSheet = true
                } label: {
                    Label("添加小组件", systemImage: "plus")
                }
                .accessibilityLabel("添加小组件")

                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        isEditing.toggle()
                        if !isEditing {
                            draggingWidgetID = nil
                            dragOriginFrame = nil
                            dragTranslation = .zero
                            resizingWidgetID = nil
                            resizeOriginSize = nil
                            liveResizeSize = nil
                        }
                    }
                } label: {
                    if isEditing {
                        Label("完成", systemImage: "checkmark")
                    } else {
                        Label("编辑", systemImage: "slider.horizontal.3")
                    }
                }
                .accessibilityLabel(isEditing ? "完成编辑" : "编辑小组件")
            }
        }
        .sheet(isPresented: $showAddWidgetSheet) {
            PartitionWidgetPickerSheet(
                catalog: catalog,
                placedIDs: Set(placedWidgets.map(\.id)),
                onAdd: { def in
                    withAnimation(.snappy(duration: 0.28)) {
                        if !placedWidgets.contains(where: { $0.id == def.id }) {
                            placedWidgets.append(PlacedPartitionWidget(id: def.id, size: def.defaultSize))
                            persistWidgets(placedWidgets)
                        }
                    }
                },
                onRemove: { id in
                    withAnimation(.snappy(duration: 0.25)) {
                        placedWidgets.removeAll { $0.id == id }
                        persistWidgets(placedWidgets)
                    }
                },
                onResetDefault: {
                    withAnimation(.snappy(duration: 0.28)) {
                        placedWidgets = Self.defaultWidgets
                        persistWidgets(placedWidgets)
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func widgetGrid(
        placed: [PlacedPartitionWidget],
        catalogByID: [String: PartitionWidgetDefinition]
    ) -> some View {
        let spacing: CGFloat = 14
        let effectiveWidth = max(280, gridWidth)
        let layout = Self.computeGridLayout(
            items: placed,
            totalWidth: effectiveWidth,
            spacing: spacing
        )

        GlassEffectContainer(spacing: spacing) {
            ZStack(alignment: .topLeading) {
                ForEach(placed) { item in
                    if let def = catalogByID[item.id], let frame = layout.frames[item.id] {
                        let isDragging = (draggingWidgetID == item.id)
                        let isResizing = (resizingWidgetID == item.id)
                        let activeOrigin = isDragging ? (dragOriginFrame ?? frame) : frame
                        let activeSize = (isResizing ? liveResizeSize : nil) ?? frame.size
                        let visualSize = isResizing ? Self.visualMode(for: activeSize, unitSize: layout.unitSize) : item.size
                        let posX = activeOrigin.minX + (isDragging ? dragTranslation.width : 0)
                        let posY = activeOrigin.minY + (isDragging ? dragTranslation.height : 0)

                        widgetCard(
                            item: item,
                            visualSize: visualSize,
                            definition: def,
                            frameSize: activeSize,
                            totalWidth: effectiveWidth,
                            unitSize: layout.unitSize,
                            spacing: spacing
                        )
                        .frame(width: activeSize.width, height: activeSize.height)
                        .offset(x: posX, y: posY)
                        .scaleEffect(isDragging ? 1.04 : 1.0)
                        .zIndex(isDragging ? 100 : (isResizing ? 90 : 1))
                        .gesture(
                            isEditing ? DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    guard resizingWidgetID == nil else { return }
                                    if draggingWidgetID != item.id {
                                        draggingWidgetID = item.id
                                        dragOriginFrame = frame
                                    }
                                    dragTranslation = value.translation
                                    let origin = dragOriginFrame ?? frame
                                    let draggedCenter = CGPoint(
                                        x: origin.midX + value.translation.width,
                                        y: origin.midY + value.translation.height
                                    )
                                    if let targetID = Self.hitTestSwapTarget(
                                        draggedID: item.id,
                                        draggedCenter: draggedCenter,
                                        frames: layout.frames
                                    ),
                                       let fromIdx = placedWidgets.firstIndex(where: { $0.id == item.id }),
                                       let toIdx = placedWidgets.firstIndex(where: { $0.id == targetID }),
                                       fromIdx != toIdx {
                                        withAnimation(.snappy(duration: 0.24)) {
                                            let moved = placedWidgets.remove(at: fromIdx)
                                            placedWidgets.insert(moved, at: toIdx)
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    withAnimation(.snappy(duration: 0.24)) {
                                        draggingWidgetID = nil
                                        dragOriginFrame = nil
                                        dragTranslation = .zero
                                    }
                                    persistWidgets(placedWidgets)
                                } : nil
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: layout.totalHeight, maxHeight: layout.totalHeight, alignment: .topLeading)
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.width
        } action: { _, newWidth in
            if abs(newWidth - gridWidth) > 0.5 {
                gridWidth = newWidth
            }
        }
    }

    @ViewBuilder
    private func widgetCard(
        item: PlacedPartitionWidget,
        visualSize: PartitionWidgetSize,
        definition: PartitionWidgetDefinition,
        frameSize: CGSize,
        totalWidth: CGFloat,
        unitSize: CGFloat,
        spacing: CGFloat
    ) -> some View {
        let shape = widgetShape(for: visualSize)

        ZStack {
            // Base glass button (single stable view tree across normal & edit mode)
            Button {
                guard !isEditing else { return }
                trigger(definition)
            } label: {
                widgetCardInterior(size: visualSize, definition: definition)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: visualSize == .s1x1 ? .center : .topLeading)
                    .padding(visualSize == .s1x1 ? 8 : 16)
                    .contentShape(shape)
                    .glassEffect(.regular.interactive(), in: shape)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Menu("调整尺寸", systemImage: "arrow.up.left.and.arrow.down.right") {
                    ForEach(PartitionWidgetSize.allCases) { sz in
                        Button {
                            resizeWidget(id: item.id, to: sz)
                        } label: {
                            HStack {
                                Text(sz.displayName)
                                if item.size == sz {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        isEditing = true
                    }
                } label: {
                    Label("编辑布局与拖动位置", systemImage: "slider.horizontal.3")
                }

                Button(role: .destructive) {
                    withAnimation(.snappy(duration: 0.24)) {
                        placedWidgets.removeAll { $0.id == item.id }
                        persistWidgets(placedWidgets)
                    }
                } label: {
                    Label("移除小组件", systemImage: "trash")
                }
            } preview: {
                widgetCardInterior(size: visualSize, definition: definition)
                    .frame(width: frameSize.width, height: frameSize.height, alignment: visualSize == .s1x1 ? .center : .topLeading)
                    .padding(visualSize == .s1x1 ? 8 : 16)
                    .background(.regularMaterial, in: shape)
                    .clipShape(shape)
            }

            // Edit-mode top-leading remove badge (explicitly above card glass layer)
            VStack {
                HStack {
                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            placedWidgets.removeAll { $0.id == item.id }
                            persistWidgets(placedWidgets)
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.secondary)
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                    .offset(x: visualSize == .s1x1 ? -4 : -6, y: visualSize == .s1x1 ? -4 : -6)
                    .accessibilityLabel("移除\(definition.title)")
                    Spacer()
                }
                Spacer()
            }
            .zIndex(10)
            .opacity(isEditing ? 1 : 0)
            .allowsHitTesting(isEditing)

            // Edit-mode bottom-trailing continuous resize grip
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    ControlCenterResizeGrip(isCircular: visualSize == .s1x1 || visualSize == .s2x1)
                        .padding(visualSize == .s1x1 ? 4 : 8)
                        .contentShape(Rectangle().inset(by: -8))
                        .gesture(
                            isEditing ? DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    if resizingWidgetID != item.id {
                                        resizingWidgetID = item.id
                                        resizeOriginSize = frameSize
                                    }
                                    guard let baseSize = resizeOriginSize else { return }
                                    let maxW = totalWidth
                                    let maxH = unitSize * 2.0 + spacing
                                    let w = max(unitSize, min(maxW, baseSize.width + value.translation.width))
                                    let h = max(unitSize, min(maxH, baseSize.height + value.translation.height))
                                    liveResizeSize = CGSize(width: w, height: h)
                                }
                                .onEnded { _ in
                                    let finalSize = liveResizeSize ?? frameSize
                                    let snapped = Self.snappedSize(for: finalSize, unitSize: unitSize, spacing: spacing)
                                    resizingWidgetID = nil
                                    resizeOriginSize = nil
                                    liveResizeSize = nil
                                    resizeWidget(id: item.id, to: snapped)
                                } : nil
                        )
                }
            }
            .zIndex(10)
            .opacity(isEditing ? 1 : 0)
            .allowsHitTesting(isEditing)
        }
    }

    private func widgetShape(for size: PartitionWidgetSize) -> AnyShape {
        switch size {
        case .s1x1:
            return AnyShape(Circle())
        case .s2x1:
            return AnyShape(Capsule())
        case .s2x2, .s4x2:
            return AnyShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    @ViewBuilder
    private func widgetCardInterior(
        size: PartitionWidgetSize,
        definition: PartitionWidgetDefinition
    ) -> some View {
        switch size {
        case .s1x1:
            Image(systemName: definition.systemImage)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .accessibilityLabel(definition.title)

        case .s2x1:
            HStack(spacing: 10) {
                Image(systemName: definition.systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                Text(definition.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .center)

        case .s2x2:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: definition.systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                Spacer(minLength: 0)
                Text(definition.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !definition.subtitle.isEmpty {
                    Text(definition.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

        case .s4x2:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: definition.systemImage)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28, height: 28)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Text(definition.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !definition.subtitle.isEmpty {
                    Text(definition.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    private static func visualMode(for size: CGSize, unitSize: CGFloat) -> PartitionWidgetSize {
        let isTall = size.height > unitSize * 1.45
        let isWide = size.width > unitSize * 1.45
        let isFull = size.width > unitSize * 2.8
        if isTall {
            return isFull ? .s4x2 : .s2x2
        } else {
            return isWide ? .s2x1 : .s1x1
        }
    }

    private static func snappedSize(for size: CGSize, unitSize: CGFloat, spacing: CGFloat) -> PartitionWidgetSize {
        let twoColW = unitSize * 2.0 + spacing
        let fourColW = unitSize * 4.0 + spacing * 3.0
        let twoRowH = unitSize * 2.0 + spacing

        let isTall = size.height >= (unitSize + twoRowH) * 0.5
        if isTall {
            return size.width >= (twoColW + fourColW) * 0.5 ? .s4x2 : .s2x2
        } else {
            return size.width >= (unitSize + twoColW) * 0.5 ? .s2x1 : .s1x1
        }
    }

    private func resizeWidget(id: String, to size: PartitionWidgetSize) {
        guard let idx = placedWidgets.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.26)) {
            placedWidgets[idx].size = size
            persistWidgets(placedWidgets)
        }
    }

    private func trigger(_ definition: PartitionWidgetDefinition) {
        switch definition.action {
        case let .route(builder):
            appState.push(builder())
        case let .rawLink(link, title):
            appState.openRawLink(link, title: title, transitionID: nil)
        case let .homeTab(dTab):
            appState.homeSelectedDisplayTabID = dTab.id
            if case let .builtin(tab) = dTab {
                appState.homeSelectedTab = tab
            }
            appState.selectedTab = .home
        }
    }

    // MARK: - 4-Column Control Center Grid Packing Engine

    private struct GridLayoutResult {
        let frames: [String: CGRect]
        let totalHeight: CGFloat
        let unitSize: CGFloat
    }

    private static func computeGridLayout(
        items: [PlacedPartitionWidget],
        totalWidth: CGFloat,
        spacing: CGFloat
    ) -> GridLayoutResult {
        let unitSize = max(56, (totalWidth - spacing * 3.0) / 4.0)

        var occupied: [[Bool]] = []
        func isFree(col: Int, row: Int, colSpan: Int, rowSpan: Int) -> Bool {
            guard col + colSpan <= 4 else { return false }
            while occupied.count < row + rowSpan {
                occupied.append([false, false, false, false])
            }
            for r in row..<(row + rowSpan) {
                for c in col..<(col + colSpan) where occupied[r][c] {
                    return false
                }
            }
            return true
        }

        func markOccupied(col: Int, row: Int, colSpan: Int, rowSpan: Int) {
            for r in row..<(row + rowSpan) {
                for c in col..<(col + colSpan) {
                    occupied[r][c] = true
                }
            }
        }

        var frames: [String: CGRect] = [:]
        var maxBottom: CGFloat = 0

        for item in items {
            let cs = item.size.columnSpan
            let rs = item.size.rowSpan
            var placedRow = 0
            var placedCol = 0
            outer: while true {
                for col in 0..<4 {
                    if isFree(col: col, row: placedRow, colSpan: cs, rowSpan: rs) {
                        placedCol = col
                        break outer
                    }
                }
                placedRow += 1
            }
            markOccupied(col: placedCol, row: placedRow, colSpan: cs, rowSpan: rs)

            let x = CGFloat(placedCol) * (unitSize + spacing)
            let y = CGFloat(placedRow) * (unitSize + spacing)
            let w = CGFloat(cs) * unitSize + CGFloat(max(0, cs - 1)) * spacing
            let h = CGFloat(rs) * unitSize + CGFloat(max(0, rs - 1)) * spacing
            let rect = CGRect(x: x, y: y, width: w, height: h)
            frames[item.id] = rect
            maxBottom = max(maxBottom, rect.maxY)
        }

        return GridLayoutResult(frames: frames, totalHeight: maxBottom, unitSize: unitSize)
    }

    private static func hitTestSwapTarget(
        draggedID: String,
        draggedCenter: CGPoint,
        frames: [String: CGRect]
    ) -> String? {
        for (id, rect) in frames where id != draggedID {
            if rect.insetBy(dx: 6, dy: 6).contains(draggedCenter) {
                return id
            }
        }
        return nil
    }

    // MARK: - HomeTab Mapping Helpers

    private static func icon(for tab: HomeTabType) -> String {
        switch tab {
        case .feed: return "sparkles.rectangle.stack"
        case .follow: return "person.2"
        case .hot: return "flame"
        case .headline: return "newspaper"
        case .topic: return "number.circle"
        case .product: return "iphone.gen3"
        case .dyh: return "doc.richtext"
        case .secondHand: return "tag"
        case .review: return "checkmark.seal"
        case .coolpic: return "photo.on.rectangle.angled"
        case .question: return "questionmark.bubble"
        case .goods: return "bag"
        case .app: return "app.badge.checkmark"
        case .game: return "gamecontroller"
        case .album: return "square.stack.3d.down.right"
        case .none: return "square.grid.2x2"
        }
    }

    private static func action(for tab: HomeTabType, displayTab: HomeDisplayTab) -> PartitionWidgetAction {
        switch tab {
        case .headline: return .rawLink("/main/headline", "头条")
        case .topic: return .rawLink("#/page?url=V11_VERTICAL_TOPIC&title=话题", "话题")
        case .product: return .route { .productCategoryBrowser() }
        case .dyh: return .rawLink("/user/dyhSubscribe", "看看号")
        case .coolpic: return .route { .coolpic(tag: "全部") }
        case .secondHand: return .rawLink("#/page?url=V11_FIND_GOOD_GOODS_HOME&title=好物推荐", "好物推荐")
        case .review: return .rawLink("#/board/数码测评", "评测")
        case .goods: return .rawLink("#/page?url=V11_FIND_GOODS&title=好物", "好物")
        case .question: return .rawLink("#/page?url=V9_HOME_TAB_WENDA&title=问答", "问答")
        case .app: return .rawLink("/v6/apk/index?apkType=1", "应用")
        case .game: return .rawLink("/v6/apk/index?apkType=2", "游戏")
        case .album: return .rawLink("/v6/album/list", "应用集")
        case .follow: return .route { .followFeed() }
        case .feed, .hot, .none: return .homeTab(displayTab)
        }
    }
}

private struct ControlCenterResizeGrip: View {
    let isCircular: Bool

    var body: some View {
        Path { path in
            if isCircular {
                path.addArc(
                    center: CGPoint(x: 0, y: 0),
                    radius: 14,
                    startAngle: .degrees(20),
                    endAngle: .degrees(70),
                    clockwise: false
                )
            } else {
                path.addArc(
                    center: CGPoint(x: 4, y: 4),
                    radius: 12,
                    startAngle: .degrees(5),
                    endAngle: .degrees(85),
                    clockwise: false
                )
            }
        }
        .stroke(style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        .foregroundStyle(.primary.opacity(0.65))
        .frame(width: 20, height: 20)
    }
}

private struct PartitionWidgetPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let catalog: [PartitionWidgetDefinition]
    let placedIDs: Set<String>
    let onAdd: (PartitionWidgetDefinition) -> Void
    let onRemove: (String) -> Void
    let onResetDefault: () -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(PartitionWidgetCategory.allCases) { category in
                    let items = catalog.filter { $0.category == category }
                    if !items.isEmpty {
                        Section(category.rawValue) {
                            ForEach(items) { def in
                                let isPlaced = placedIDs.contains(def.id)
                                HStack(spacing: 12) {
                                    Image(systemName: def.systemImage)
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(def.title)
                                            .font(.body.weight(.medium))
                                        if !def.subtitle.isEmpty {
                                            Text(def.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    Spacer()

                                    if isPlaced {
                                        Button {
                                            onRemove(def.id)
                                        } label: {
                                            Text("移除")
                                                .font(.subheadline.weight(.medium))
                                                .frame(width: 56, height: 22)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.red)
                                    } else {
                                        Button {
                                            onAdd(def)
                                        } label: {
                                            Text("添加")
                                                .font(.subheadline.weight(.medium))
                                                .frame(width: 56, height: 22)
                                        }
                                        .buttonStyle(.borderedProminent)
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button("恢复默认小组件布局", role: .destructive) {
                        onResetDefault()
                        dismiss()
                    }
                }
            }
            .navigationTitle("添加小组件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}
