import CoolapkKit
import PhotosUI
import SwiftUI
import UIKit

@MainActor
private func resignComposeKeyboardImmediately() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

public struct ComposeFloatingOverlayHost: View {
    @Binding public var composeMode: ComposeMode?

    public init(composeMode: Binding<ComposeMode?>) {
        self._composeMode = composeMode
    }

    private func dismissWithSlide() {
        resignComposeKeyboardImmediately()
        withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
            composeMode = nil
        }
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            if let mode = composeMode {
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissWithSlide()
                    }
                    .ignoresSafeArea(.all)
                    .transition(.opacity)

                ComposeSheet(mode: mode) {
                    dismissWithSlide()
                }
                .contentShape(Rectangle())
                .transition(
                    .asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .offset(y: 42).combined(with: .opacity)
                    )
                )
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .scrollEdgeEffectHidden(true)
        .animation(.snappy(duration: 0.24, extraBounce: 0), value: composeMode?.id)
    }
}

public struct ComposeSheet: View {
    public let mode: ComposeMode
    public var onDismiss: (() -> Void)?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var envDismiss
    @State private var viewModel = ComposeViewModel()
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var articleCoverItem: PhotosPickerItem?
    @State private var articleBlockImageItems: [PhotosPickerItem] = []
    @State private var showEmojiPanel = false
    @State private var showMentionUserPopover = false
    @State private var showMentionTopicPopover = false
    @State private var showTargetPickerPopover = false
    @State private var showGoodsPickerPopover = false
    @State private var showDyhPickerPopover = false
    @State private var showErshouPickerPopover = false
    @State private var keyboardOverlapHeight: CGFloat = 0
    @State private var isInputFocused = false
    @FocusState private var isArticleTitleFocused: Bool
    @State private var activeArticleBlockID: UUID?
    @State private var measuredScrollContentHeight: CGFloat = 104
    @State private var editorController = RichEmojiTextEditorController()

    private let fixedFeedContentHeight: CGFloat = 148

    private var themeColor: Color {
        appState.settings.accentColor
    }

    public init(mode: ComposeMode, onDismiss: (() -> Void)? = nil) {
        self.mode = mode
        self.onDismiss = onDismiss
    }

    private func closeSheet() {
        showEmojiPanel = false
        showMentionUserPopover = false
        showMentionTopicPopover = false
        showTargetPickerPopover = false
        showGoodsPickerPopover = false
        showDyhPickerPopover = false
        showErshouPickerPopover = false
        isInputFocused = false
        isArticleTitleFocused = false
        editorController.resignFocus()
        for block in viewModel.articleBlocks {
            block.controller.resignFocus()
        }
        resignComposeKeyboardImmediately()
        if let onDismiss {
            onDismiss()
        } else {
            envDismiss()
        }
    }

    private var titleText: String {
        switch mode {
        case .newFeed, .contextualFeed:
            switch viewModel.publishKind {
            case .article: return "发布图文"
            case .rating: return "发布点评"
            case .ershou: return "发布二手"
            case .answer: return "发布回答"
            case .comment: return "发布应用评价"
            case .feed: return "发布动态"
            }
        case .forward: return "转发动态"
        case let .replyToFeed(_, author): return "评论 @\(author)"
        case let .replyToComment(_, name): return "回复 @\(name)"
        }
    }

    private var placeholderText: String {
        switch mode {
        case .newFeed, .contextualFeed:
            switch viewModel.publishKind {
            case .rating: return "写下你的真实使用评价…"
            case .ershou: return "描述成色、箱说配件、瑕疵或交易说明…"
            case .answer: return "写下你的回答…"
            case .comment: return "分享这款应用的使用体验…"
            default: return "分享数码新鲜事、玩法或点评…"
            }
        case .forward: return "写下转发感想（可选）…"
        case let .replyToFeed(_, author): return "写下给 @\(author) 的评论…"
        case let .replyToComment(_, name): return "回复 @\(name)…"
        }
    }

    private var isQuickReply: Bool {
        !mode.isNewFeed
    }

    private var allowsImages: Bool {
        if case .forward = mode { return false }
        return true
    }

    public var body: some View {
        composeRootContainer
            .tint(themeColor)
            .onAppear {
                viewModel.applyInitialContext(from: mode)
                if !isQuickReply && viewModel.publishKind == .article {
                    isInputFocused = false
                    isArticleTitleFocused = true
                } else {
                    isInputFocused = true
                }
            }
            .onChange(of: viewModel.publishKind) { _, nextKind in
                guard !isQuickReply else { return }
                if nextKind == .article {
                    isInputFocused = false
                    isArticleTitleFocused = true
                } else {
                    isArticleTitleFocused = false
                    isInputFocused = true
                }
            }
            .task {
                await viewModel.loadRecommendTagsIfNeeded()
                if viewModel.targetKind == .product && viewModel.subTabOption == .daoshoujia {
                    await viewModel.loadProductVersionsIfNeeded()
                }
            }
            .onChange(of: viewModel.subTabOption) { _, next in
                if next == .daoshoujia && viewModel.targetKind == .product {
                    Task { await viewModel.loadProductVersionsIfNeeded() }
                }
            }
            .onChange(of: isInputFocused) { _, focused in
                if focused {
                    dismissAuxiliaryPopovers()
                }
            }
            .onChange(of: isArticleTitleFocused) { _, focused in
                if focused {
                    dismissAuxiliaryPopovers()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                updateKeyboardOverlap(from: note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                updateKeyboardOverlap(from: note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
                updateKeyboardOverlap(from: note, hiding: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                if keyboardOverlapHeight != 0 {
                    keyboardOverlapHeight = 0
                }
            }
            .onChange(of: photoItems) { _, items in
                handleSelectedPhotoItems(items)
            }
            .onChange(of: articleCoverItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        viewModel.setArticleCoverData(data)
                    }
                    articleCoverItem = nil
                }
            }
            .onChange(of: articleBlockImageItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            viewModel.appendArticleImageData(data)
                        }
                    }
                    articleBlockImageItems.removeAll()
                }
            }
    }

    private func dismissAuxiliaryPopovers() {
        if showEmojiPanel || showMentionUserPopover || showMentionTopicPopover {
            withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                showEmojiPanel = false
                showMentionUserPopover = false
                showMentionTopicPopover = false
            }
        }
    }

    private var composeRootContainer: some View {
        let baseBottomPadding: CGFloat = currentBottomSafeAreaInset() > 0 ? 8 : 10
        return composeMainGlassCard
            .padding(.bottom, keyboardOverlapHeight + baseBottomPadding)
    }

    private var composeMainGlassCard: some View {
        let replyHeight = min(max(measuredScrollContentHeight, 104), 192)
        return VStack(spacing: 10) {
            cardHeader
            if !isQuickReply {
                composeContextHeaderRow
            }
            Group {
                if isQuickReply {
                    ScrollView {
                        composeScrollableFields
                            .onGeometryChange(for: CGFloat.self) { geo in
                                geo.size.height
                            } action: { _, newHeight in
                                if newHeight > 1, abs(measuredScrollContentHeight - newHeight) > 0.5 {
                                    measuredScrollContentHeight = newHeight
                                }
                            }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollEdgeEffectHidden(true)
                    .frame(height: replyHeight)
                } else {
                    ScrollView {
                        composeScrollableFields
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollEdgeEffectHidden(true)
                    .frame(height: fixedFeedContentHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            if !isQuickReply {
                recommendedTopicBar
            }
            toolbarStrip
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 12)
    }

    private func handleSelectedPhotoItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if !isQuickReply && viewModel.publishKind == .article {
                        viewModel.appendArticleImageData(data)
                    } else {
                        viewModel.addImageData(data)
                    }
                }
            }
            photoItems.removeAll()
        }
    }

    private func activeKeyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let keyWindow = scene.windows.first(where: { $0.isKeyWindow }) {
                return keyWindow
            }
        }
        return scenes.first?.windows.first
    }

    private func currentBottomSafeAreaInset() -> CGFloat {
        activeKeyWindow()?.safeAreaInsets.bottom ?? 0
    }

    private func currentTopSafeAreaInset() -> CGFloat {
        activeKeyWindow()?.safeAreaInsets.top ?? 0
    }

    private func updateKeyboardOverlap(from notification: Notification, hiding: Bool = false) {
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int) ?? 7
        let targetOverlap: CGFloat
        if hiding {
            targetOverlap = 0
        } else if let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  let window = activeKeyWindow() {
            let localFrame = window.convert(endFrame, from: nil)
            if localFrame.maxY >= window.bounds.maxY - 12 {
                let coveredFromBottom = max(0, window.bounds.maxY - localFrame.minY)
                targetOverlap = max(0, coveredFromBottom - window.safeAreaInsets.bottom)
            } else {
                targetOverlap = 0
            }
        } else {
            targetOverlap = keyboardOverlapHeight
        }
        if duration <= 0.01 {
            keyboardOverlapHeight = targetOverlap
        } else if hiding || curveRaw == 7 {
            let snappyDuration = hiding ? min(0.20, max(0.16, duration)) : min(0.24, max(0.18, duration))
            withAnimation(.snappy(duration: snappyDuration, extraBounce: 0)) {
                keyboardOverlapHeight = targetOverlap
            }
        } else {
            withAnimation(.easeOut(duration: max(0.16, duration))) {
                keyboardOverlapHeight = targetOverlap
            }
        }
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Button {
                closeSheet()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
                    .glassEffect(.regular.interactive(), in: .circle)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .disabled(viewModel.isSubmitting)

            Spacer(minLength: 4)

            Text(titleText)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 4)

            if viewModel.isSubmitting {
                ProgressView()
                    .frame(width: 62, height: 38)
            } else {
                Button {
                    Task {
                        if await viewModel.submit(mode: mode, appState: appState) {
                            closeSheet()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up")
                            .font(.caption.weight(.bold))
                        Text("发送")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .contentShape(Capsule())
                    .background(themeColor.opacity(0.18), in: Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .foregroundStyle(themeColor)
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
            }
        }
    }

    private var composeContextHeaderRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Button {
                            showTargetPickerPopover.toggle()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: targetIconName)
                                    .font(.caption.weight(.semibold))
                                Text(targetButtonTitle)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .contentShape(Capsule())
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .foregroundStyle(viewModel.targetKind == nil ? Color.secondary : themeColor)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showTargetPickerPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                            ComposeTargetPickerPopover(
                                currentKind: viewModel.targetKind,
                                currentTargetID: viewModel.targetID,
                                accentColor: themeColor,
                                onSelect: { kind, id, title, logo, subTabs, allowRate in
                                    viewModel.applyTargetSelection(
                                        kind: kind,
                                        id: id,
                                        title: title,
                                        logo: logo,
                                        allowRating: allowRate,
                                        subTabs: subTabs
                                    )
                                    showTargetPickerPopover = false
                                },
                                onClear: {
                                    viewModel.clearTargetSelection()
                                    showTargetPickerPopover = false
                                }
                            )
                            .presentationCompactAdaptation(.popover)
                        }

                        if viewModel.targetKind != nil {
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    viewModel.clearTargetSelection()
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除关联板块")
                        }
                    }

                    let kinds = viewModel.availablePublishKinds
                    if kinds.count > 1 {
                        ForEach(kinds, id: \.self) { kind in
                            let isSelected = viewModel.publishKind == kind
                            Button {
                                withAnimation(.snappy(duration: 0.22)) {
                                    viewModel.publishKind = kind
                                }
                            } label: {
                                Text(publishKindTitle(kind))
                                    .font(.caption.weight(isSelected ? .semibold : .medium))
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .background(
                                        isSelected ? themeColor.opacity(0.18) : Color(.tertiarySystemFill),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(isSelected ? themeColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !viewModel.selectedDyhTitle.isEmpty || !viewModel.selectedDyhID.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "newspaper")
                                .font(.caption2.weight(.semibold))
                            Text(viewModel.selectedDyhTitle.isEmpty ? "看看号" : viewModel.selectedDyhTitle)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Button {
                                viewModel.selectedDyhID = ""
                                viewModel.selectedDyhTitle = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(themeColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(themeColor)
                    }

                    if !viewModel.selectedGoodsTitle.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "bag")
                                .font(.caption2.weight(.semibold))
                            Text(viewModel.selectedGoodsTitle)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: 140)
                            Button {
                                viewModel.selectedGoodsURL = ""
                                viewModel.selectedGoodsTitle = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(themeColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(themeColor)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
        }
        .scrollEdgeEffectHidden(true)
    }

    private var targetIconName: String {
        switch viewModel.targetKind {
        case .tag: return "number"
        case .product: return "iphone"
        case .apk: return "app.badge"
        case .question: return "questionmark.circle"
        case .dyh: return "newspaper"
        case nil: return "plus.circle"
        }
    }

    private var targetButtonTitle: String {
        guard let kind = viewModel.targetKind, !viewModel.targetTitle.isEmpty else {
            return "关联板块"
        }
        if kind == .tag {
            return "#\(viewModel.targetTitle)#"
        }
        return viewModel.targetTitle
    }

    private func publishKindTitle(_ kind: FeedPublishKind) -> String {
        switch kind {
        case .feed: return "动态"
        case .comment: return "评价"
        case .article: return "图文"
        case .rating: return "点评"
        case .ershou: return "二手"
        case .answer: return "回答"
        }
    }

    @ViewBuilder
    private var composeScrollableFields: some View {
        VStack(spacing: 10) {
            if !isQuickReply && viewModel.publishKind == .article {
                articleComposerSection
            } else {
                if !isQuickReply && viewModel.publishKind == .answer && !viewModel.questionTitle.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.bubble")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(themeColor)
                        Text(viewModel.questionTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !isQuickReply && viewModel.publishKind == .rating {
                    ratingComposerHeader
                }

                if !isQuickReply && viewModel.publishKind == .ershou {
                    ershouComposerSection
                }

                mainTextEditorCard

                if !viewModel.pickedImages.isEmpty {
                    pickedImagesStrip
                }

                if !isQuickReply && viewModel.publishKind == .rating {
                    ratingExtraFieldsSection
                }

                if !isQuickReply && viewModel.publishKind == .feed && viewModel.targetKind == .product && viewModel.subTabOption != .none {
                    productSubTabInputRow
                }
            }
        }
    }

    private var mainTextEditorCard: some View {
        let hasCompactHeader = !isQuickReply && (
            viewModel.publishKind == .rating
                || viewModel.publishKind == .ershou
                || (viewModel.publishKind == .feed && viewModel.targetKind == .product && viewModel.subTabOption != .none)
        )
        let minHeight: CGFloat = isQuickReply ? 104 : (hasCompactHeader ? 92 : 136)
        let minLines = isQuickReply ? 4 : (hasCompactHeader ? 3 : 5)
        let maxLines = isQuickReply ? 7 : 18

        return RichEmojiTextEditor(
            placeholderText,
            text: $viewModel.text,
            isFocused: $isInputFocused,
            controller: editorController,
            textStyle: .body,
            minLines: minLines,
            maxLines: maxLines
        )
        .padding(12)
        .frame(minHeight: minHeight, alignment: .topLeading)
        .background(
            Color(.secondarySystemGroupedBackground).opacity(0.68),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture {
            activeArticleBlockID = nil
            editorController.focus()
        }
    }

    private var pickedImagesStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !isQuickReply
                && viewModel.publishKind == .feed
                && viewModel.subTabOption != .handsOn
                && viewModel.subTabOption != .samples {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            viewModel.largeCover.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.largeCover ? "rectangle.inset.filled" : "square.grid.2x2")
                                .font(.caption2.weight(.semibold))
                            Text(viewModel.largeCover ? "大图封面展示" : "九宫格展示")
                                .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            viewModel.largeCover ? themeColor.opacity(0.18) : Color(.tertiarySystemFill),
                            in: Capsule()
                        )
                        .foregroundStyle(viewModel.largeCover ? themeColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.pickedImages) { item in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: item.image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 68, height: 68)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            Button {
                                viewModel.removeImage(id: item.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white, .black.opacity(0.65))
                            }
                            .padding(3)
                        }
                    }
                }
            }
            .scrollEdgeEffectHidden(true)
        }
    }

    private var articleComposerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("请输入图文标题（必填）", text: $viewModel.articleTitle)
                .font(.headline)
                .focused($isArticleTitleFocused)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 10) {
                let hasCover = viewModel.articleCover != nil
                PhotosPicker(selection: $articleCoverItem, matching: .images) {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.artframe")
                            .font(.caption.weight(.semibold))
                        Text(hasCover ? "更换封面" : "添加题图封面（可选）")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .foregroundStyle(Color.primary)
                }

                if let cover = viewModel.articleCover {
                    Image(uiImage: cover.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 28)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Button {
                        viewModel.articleCover = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }

            ForEach($viewModel.articleBlocks) { $block in
                let index = viewModel.articleBlocks.firstIndex(where: { $0.id == block.id }) ?? 0
                if block.isImage, let img = block.image {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: img.image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Button {
                                viewModel.removeArticleBlock(id: block.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white, .black.opacity(0.65))
                            }
                            .padding(6)
                        }
                        TextField("图片注释（可选）", text: $block.description)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                } else {
                    let blockID = block.id
                    let blockController = block.controller
                    let blockFocus = Binding<Bool>(
                        get: { activeArticleBlockID == blockID && isInputFocused },
                        set: { focused in
                            if focused {
                                activeArticleBlockID = blockID
                                isInputFocused = true
                            } else if activeArticleBlockID == blockID {
                                isInputFocused = false
                            }
                        }
                    )
                    ZStack(alignment: .topTrailing) {
                        RichEmojiTextEditor(
                            index == 0 ? "开始写图文正文，可随时在下方插入图片段落…" : "继续编辑文字段落…",
                            text: $block.text,
                            isFocused: blockFocus,
                            controller: blockController,
                            textStyle: .body,
                            minLines: 3,
                            maxLines: 10
                        )
                        .padding(12)
                        .background(
                            Color(.secondarySystemGroupedBackground).opacity(0.68),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .onTapGesture {
                            activeArticleBlockID = blockID
                            blockController.focus()
                        }

                        if viewModel.articleBlocks.filter({ !$0.isImage }).count > 1 {
                            Button {
                                viewModel.removeArticleBlock(id: blockID)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    viewModel.appendArticleTextBlock()
                } label: {
                    Label("文字段落", systemImage: "text.badge.plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                let pillTint = themeColor
                PhotosPicker(selection: $articleBlockImageItems, maxSelectionCount: 9, matching: .images) {
                    Label("插入图片段落", systemImage: "photo.badge.plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(pillTint.opacity(0.14), in: Capsule())
                        .foregroundStyle(pillTint)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var ratingComposerHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.ratingScore = star
                    } label: {
                        Image(systemName: star <= viewModel.ratingScore ? "star.fill" : "star")
                            .font(.subheadline)
                            .foregroundStyle(star <= viewModel.ratingScore ? Color.orange : Color.secondary.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("\(viewModel.ratingScore) 星")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)

            Spacer(minLength: 4)

            Button {
                viewModel.ratingBuyStatus.toggle()
            } label: {
                Text(viewModel.ratingBuyStatus ? "已购买/拥有" : "暂未拥有")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        viewModel.ratingBuyStatus ? themeColor.opacity(0.16) : Color(.tertiarySystemFill),
                        in: Capsule()
                    )
                    .foregroundStyle(viewModel.ratingBuyStatus ? themeColor : Color.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var ratingExtraFieldsSection: some View {
        VStack(spacing: 6) {
            TextField("优点 / 亮点（可选）", text: $viewModel.ratingGood)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            TextField("缺点 / 不足（可选）", text: $viewModel.ratingBad)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var ershouComposerSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("二手物品名称（必填）", text: $viewModel.ershouProductTitle)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    showErshouPickerPopover.toggle()
                    Task { await viewModel.loadSecondHandBrandsIfNeeded() }
                } label: {
                    Image(systemName: "tag.square")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(themeColor)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showErshouPickerPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    ComposeErshouPickerPopover(viewModel: viewModel, accentColor: themeColor) { item in
                        if item.isCategoryType {
                            viewModel.ershouTypeID = item.typeID.isEmpty ? item.id : item.typeID
                            if viewModel.ershouProductTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                viewModel.ershouProductTitle = item.title
                            }
                        } else {
                            viewModel.ershouProductTitle = item.title
                            if !item.typeID.isEmpty { viewModel.ershouTypeID = item.typeID }
                            let resolvedPID = item.productID.isEmpty ? item.id : item.productID
                            if !resolvedPID.isEmpty { viewModel.ershouProductID = resolvedPID }
                        }
                        showErshouPickerPopover = false
                    }
                    .presentationCompactAdaptation(.popover)
                }
            }

            HStack(spacing: 8) {
                TextField("价格（元）", text: $viewModel.ershouPrice)
                    .font(.subheadline)
                    .keyboardType(.decimalPad)
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    viewModel.ershouIsFaceDeal.toggle()
                } label: {
                    Text(viewModel.ershouIsFaceDeal ? "支持面交" : "平台担保")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(
                            viewModel.ershouIsFaceDeal ? Color.orange.opacity(0.16) : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .foregroundStyle(viewModel.ershouIsFaceDeal ? Color.orange : Color.secondary)
                }
                .buttonStyle(.plain)

                TextField("城市（可选）", text: $viewModel.ershouCity)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(width: 96, height: 36)
                    .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            TextField("交易链接（闲鱼/转转等，可选）", text: $viewModel.ershouLinkURL)
                .font(.caption)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    @ViewBuilder
    private var productSubTabInputRow: some View {
        let rule = viewModel.subTabMetadata(for: viewModel.subTabOption)?.rule
        switch viewModel.subTabOption {
        case .none:
            EmptyView()
        case .handsOn, .samples:
            HStack(spacing: 6) {
                Image(systemName: viewModel.pickedImages.isEmpty ? "photo.badge.exclamationmark" : "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(viewModel.pickedImages.isEmpty ? Color.orange : Color.green)
                Text(viewModel.pickedImages.isEmpty ? "\(viewModel.subTabTitle(for: viewModel.subTabOption))需要至少附上 1 张图片" : "已添加 \(viewModel.pickedImages.count) 张图片")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .daoshoujia:
            HStack(spacing: 8) {
                TextField("到手价（如 4999）", text: $viewModel.finalPriceInput)
                    .font(.subheadline)
                    .keyboardType(.decimalPad)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: Capsule())

                if !viewModel.productVersions.isEmpty {
                    Menu {
                        ForEach(viewModel.productVersions) { ver in
                            Button {
                                viewModel.selectedVersionID = ver.id
                                viewModel.configNameInput = ver.title
                            } label: {
                                HStack {
                                    Text(ver.title)
                                    if viewModel.selectedVersionID == ver.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(viewModel.configNameInput.isEmpty ? "选择版本配置" : viewModel.configNameInput)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: Capsule())
                        .foregroundStyle(viewModel.configNameInput.isEmpty ? Color.secondary : themeColor)
                    }
                } else {
                    TextField(viewModel.isLoadingVersions ? "读取配置中…" : "版本配置（如 16GB+512GB）", text: $viewModel.configNameInput)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: Capsule())
                }
            }
        case .battery:
            let minStr = rule?.min.isEmpty == false ? rule!.min : "2"
            let maxStr = rule?.max.isEmpty == false ? rule!.max : "17"
            TextField("亮屏续航时长（\(minStr)~\(maxStr) 小时）", text: $viewModel.batteryHoursInput)
                .font(.subheadline)
                .keyboardType(.decimalPad)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: Capsule())
        case .benchmark:
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    TextField("安兔兔", text: $viewModel.antutuScoreInput)
                        .font(.caption)
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    TextField("GeekBench 单核", text: $viewModel.geekBenchSingleInput)
                        .font(.caption)
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                HStack(spacing: 6) {
                    TextField("GeekBench 多核", text: $viewModel.geekBenchMultiInput)
                        .font(.caption)
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    TextField("3DMark WildLife Extreme", text: $viewModel.threeDMarkScoreInput)
                        .font(.caption)
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Color(.secondarySystemGroupedBackground).opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        case .feedback:
            HStack(spacing: 6) {
                Text("严重程度：")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                ForEach([("1", "较低"), ("2", "一般"), ("3", "次要"), ("4", "严重"), ("5", "致命")], id: \.0) { code, label in
                    let isSel = viewModel.feedbackLevel == code
                    Button {
                        viewModel.feedbackLevel = code
                    } label: {
                        Text(label)
                            .font(.caption.weight(isSel ? .semibold : .regular))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(isSel ? themeColor.opacity(0.18) : Color(.tertiarySystemFill), in: Capsule())
                            .foregroundStyle(isSel ? themeColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 36)
        }
    }

    @ViewBuilder
    private var recommendedTopicBar: some View {
        let activeBlockComposing = viewModel.publishKind == .article
            && viewModel.articleBlocks.first(where: { $0.id == activeArticleBlockID && !$0.isImage })?.controller.isComposing == true
        let topics = viewModel.recommendedTopicSuggestions(isComposing: editorController.isComposing || activeBlockComposing)
        if !topics.isEmpty {
            let tint = themeColor
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(Array(topics.enumerated()), id: \.element) { idx, tag in
                            let isFirst = idx == 0
                            Button {
                                insertIntoActiveEditor(" #\(tag)# ")
                            } label: {
                                Text("#\(tag)#")
                                    .font(.caption.weight(isFirst ? .semibold : .medium))
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .contentShape(Capsule())
                                    .glassEffect(.regular.interactive(), in: .capsule)
                                    .foregroundStyle(isFirst ? tint : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            .scrollEdgeEffectHidden(true)
            .frame(height: 30)
        }
    }

    private var isAnyKeyboardEditorFocused: Bool {
        keyboardOverlapHeight > 1 || isInputFocused || isArticleTitleFocused
    }

    private func toggleKeyboardFocus() {
        dismissAuxiliaryPopovers()
        if isAnyKeyboardEditorFocused {
            isInputFocused = false
            isArticleTitleFocused = false
            editorController.resignFocus()
            for block in viewModel.articleBlocks {
                block.controller.resignFocus()
            }
            resignComposeKeyboardImmediately()
        } else if !isQuickReply && viewModel.publishKind == .article {
            if let blockID = activeArticleBlockID,
               let block = viewModel.articleBlocks.first(where: { $0.id == blockID && !$0.isImage }) {
                isInputFocused = true
                block.controller.focus()
            } else {
                isArticleTitleFocused = true
            }
        } else {
            isInputFocused = true
            editorController.focus()
        }
    }

    private func insertIntoActiveEditor(_ text: String) {
        if !isQuickReply && viewModel.publishKind == .article,
           let targetBlock = viewModel.articleBlocks.first(where: { $0.id == activeArticleBlockID && !$0.isImage })
            ?? viewModel.articleBlocks.last(where: { !$0.isImage }) {
            if targetBlock.controller.coordinator != nil || targetBlock.controller.textView != nil {
                targetBlock.controller.insert(text)
            } else if let idx = viewModel.articleBlocks.firstIndex(where: { $0.id == targetBlock.id }) {
                viewModel.articleBlocks[idx].text += text
            }
        } else {
            if editorController.coordinator != nil || editorController.textView != nil {
                editorController.insert(text)
            } else {
                viewModel.text += text
            }
        }
    }

    private var toolbarStrip: some View {
        let keyboardActive = isAnyKeyboardEditorFocused
        let moreTint = themeColor
        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    toggleKeyboardFocus()
                } label: {
                    Image(systemName: keyboardActive ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                        .foregroundStyle(keyboardActive ? moreTint : Color.primary)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .accessibilityLabel(keyboardActive ? "收起键盘" : "展开键盘")

                if allowsImages {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 9, matching: .images) {
                        Image(systemName: "photo")
                            .font(.body.weight(.semibold))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .glassEffect(.regular.interactive(), in: .circle)
                            .foregroundStyle(.primary)
                    }
                    .contentShape(Circle())
                }

                Button {
                    showMentionUserPopover = false
                    showMentionTopicPopover = false
                    showEmojiPanel.toggle()
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                        .foregroundStyle(showEmojiPanel ? themeColor : Color.primary)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .accessibilityLabel("选择表情")
                .popover(isPresented: $showEmojiPanel, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    EmojiPickerView(width: 316, height: 276, accentColor: themeColor) { name in
                        insertIntoActiveEditor(name)
                    }
                    .presentationCompactAdaptation(.popover)
                }

                Button {
                    showEmojiPanel = false
                    showMentionTopicPopover = false
                    showMentionUserPopover.toggle()
                } label: {
                    Image(systemName: "at")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                        .foregroundStyle(showMentionUserPopover ? themeColor : Color.primary)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .accessibilityLabel("提及用户")
                .popover(isPresented: $showMentionUserPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    ComposeMentionPickerPopover(kind: .user, accentColor: themeColor) { insertion in
                        insertIntoActiveEditor(insertion)
                        showMentionUserPopover = false
                    }
                    .presentationCompactAdaptation(.popover)
                }

                Button {
                    showEmojiPanel = false
                    showMentionUserPopover = false
                    showMentionTopicPopover.toggle()
                } label: {
                    Image(systemName: "number")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                        .foregroundStyle(showMentionTopicPopover ? themeColor : Color.primary)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .accessibilityLabel("插入话题")
                .popover(isPresented: $showMentionTopicPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    ComposeMentionPickerPopover(kind: .topic, accentColor: themeColor) { insertion in
                        insertIntoActiveEditor(insertion)
                        showMentionTopicPopover = false
                    }
                    .presentationCompactAdaptation(.popover)
                }

                Spacer(minLength: 4)

                if !isQuickReply {
                    if viewModel.targetKind == .product && viewModel.publishKind == .feed {
                        let subOptions = viewModel.availableProductSubTabOptions
                        Menu {
                            ForEach(subOptions) { opt in
                                Button {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        viewModel.subTabOption = opt
                                    }
                                } label: {
                                    HStack {
                                        Text(viewModel.subTabTitle(for: opt))
                                        if viewModel.subTabOption == opt {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "tag")
                                    .font(.caption2.weight(.semibold))
                                Text(viewModel.subTabTitle(for: viewModel.subTabOption))
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .contentShape(Capsule())
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .foregroundStyle(viewModel.subTabOption == .none ? Color.secondary : themeColor)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Capsule())
                    }

                    Menu {
                        Section("可见范围") {
                            Button {
                                viewModel.isSelfOnly = false
                            } label: {
                                HStack {
                                    Text("所有人可见")
                                    if !viewModel.isSelfOnly { Image(systemName: "checkmark") }
                                }
                            }
                            Button {
                                viewModel.isSelfOnly = true
                            } label: {
                                HStack {
                                    Text("仅自己可见")
                                    if viewModel.isSelfOnly { Image(systemName: "checkmark") }
                                }
                            }
                        }

                        Section("内容声明") {
                            ForEach([(0, "无需声明"), (1, "内容原创"), (2, "原创，禁止转载"), (3, "内容转载")], id: \.0) { code, label in
                                Button {
                                    viewModel.originalType = code
                                } label: {
                                    HStack {
                                        Text(label)
                                        if viewModel.originalType == code { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        }

                        Section("附加内容") {
                            Button {
                                showGoodsPickerPopover = true
                            } label: {
                                Label(viewModel.selectedGoodsURL.isEmpty ? "附加好物商品" : "更换好物商品", systemImage: "bag")
                            }
                            Button {
                                showDyhPickerPopover = true
                                Task { await viewModel.loadEditableDyhsIfNeeded() }
                            } label: {
                                Label(viewModel.selectedDyhID.isEmpty ? "发布到看看号" : "更换看看号", systemImage: "newspaper")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.isSelfOnly ? "lock.fill" : "slider.horizontal.3")
                                .font(.caption2.weight(.semibold))
                            Text(viewModel.isSelfOnly ? "仅自己" : (viewModel.originalType > 0 ? viewModel.declarationLabel : "更多"))
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .contentShape(Capsule())
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .foregroundStyle((viewModel.isSelfOnly || viewModel.originalType > 0) ? themeColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .popover(isPresented: $showGoodsPickerPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                        ComposeGoodsPickerPopover(
                            appState: appState,
                            selectedGoodsURL: viewModel.selectedGoodsURL,
                            accentColor: moreTint
                        ) { title, url in
                            viewModel.selectedGoodsTitle = title
                            viewModel.selectedGoodsURL = url
                            showGoodsPickerPopover = false
                        }
                        .presentationCompactAdaptation(.popover)
                    }
                    .popover(isPresented: $showDyhPickerPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                        ComposeDyhPickerPopover(viewModel: viewModel, accentColor: moreTint) { id, title in
                            viewModel.selectedDyhID = id
                            viewModel.selectedDyhTitle = title
                            showDyhPickerPopover = false
                        }
                        .presentationCompactAdaptation(.popover)
                    }
                }
            }
        }
    }
}

private struct ComposePopoverSearchField: View {
    let prompt: String
    @Binding var text: String
    let accentColor: Color
    var onClear: (() -> Void)? = nil

    private var hasQuery: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(hasQuery ? accentColor : Color.secondary)
            TextField(prompt, text: $text)
                .font(.subheadline)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                    onClear?()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

private struct ComposeMentionPickerPopover: View {
    enum Kind {
        case user
        case topic
    }

    let kind: Kind
    let accentColor: Color
    let onSelect: (String) -> Void

    @State private var keyword = ""
    @State private var users: [UserBrief] = []
    @State private var topics: [TopicItem] = []
    @State private var isSearching = false

    private var searchPrompt: String {
        kind == .user ? "搜索用户名…" : "搜索话题标签…"
    }

    var body: some View {
        VStack(spacing: 0) {
            ComposePopoverSearchField(
                prompt: searchPrompt,
                text: $keyword,
                accentColor: accentColor
            ) {
                users = []
                topics = []
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    if isSearching {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    } else if kind == .user {
                        if users.isEmpty {
                            Text(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入用户名搜索" : "未找到匹配用户")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(users) { user in
                                Button {
                                    onSelect(" @\(user.username) ")
                                } label: {
                                    HStack(spacing: 10) {
                                        AvatarView(url: user.avatar, size: 32)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(user.username)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                            if user.level > 0 {
                                                Text("Lv.\(user.level)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        if topics.isEmpty {
                            Text(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入话题名称搜索" : "未找到相关话题")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(topics) { topic in
                                Button {
                                    onSelect(" #\(topic.title)# ")
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("#\(topic.title)#")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(accentColor)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        Text("\(Formatting.count(topic.feedNum)) 动态")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 10)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
            .scrollEdgeEffectHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 316, height: 276, alignment: .top)
        .clipped()
        .tint(accentColor)
        .task(id: keyword) {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                users = []
                topics = []
                isSearching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            isSearching = true
            switch kind {
            case .user:
                users = (try? await API.searchUsers(keyword: trimmed)) ?? []
            case .topic:
                topics = (try? await API.searchTags(keyword: trimmed)) ?? []
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
    }
}

private struct ComposeTargetPickerPopover: View {
    enum Tab: String, CaseIterable, Identifiable {
        case tag = "话题"
        case product = "数码"
        case apk = "应用"

        var id: String { rawValue }
    }

    let currentKind: ComposeTargetKind?
    let currentTargetID: String
    let accentColor: Color
    let onSelect: (ComposeTargetKind, String, String, String, [ProductSubTabMetadata], Bool) -> Void
    let onClear: () -> Void

    @State private var selectedTab: Tab = .tag
    @State private var keyword = ""
    @State private var topics: [TopicItem] = []
    @State private var products: [ProductItem] = []
    @State private var apps: [AppItem] = []
    @State private var isSearching = false
    @State private var isResolvingSelection = false

    var body: some View {
        VStack(spacing: 0) {
            ComposePopoverSearchField(
                prompt: "搜索\(selectedTab.rawValue)…",
                text: $keyword,
                accentColor: accentColor
            ) {
                topics = []
                products = []
                apps = []
            }

            HStack(spacing: 6) {
                ForEach(Tab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            selectedTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.caption.weight(isSelected ? .semibold : .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? accentColor.opacity(0.18) : Color(.tertiarySystemFill),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                if currentKind != nil {
                    Button {
                        onClear()
                    } label: {
                        Text("不关联")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(spacing: 6) {
                    if isSearching || isResolvingSelection {
                        ProgressView().padding(.vertical, 28)
                    } else if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("输入名称搜索\(selectedTab.rawValue)板块")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 28)
                    } else {
                        switch selectedTab {
                        case .tag:
                            ForEach(topics) { item in
                                let resolvedTagID = (!item.id.hasPrefix("topic-") && item.id.allSatisfy(\.isNumber)) ? item.id : item.title
                                let isPicked = (currentKind == .tag && (currentTargetID == item.id || currentTargetID == item.title))
                                Button {
                                    onSelect(.tag, resolvedTagID, item.title, item.logo, [], item.allowRate || item.openRate)
                                } label: {
                                    HStack {
                                        Text("#\(item.title)#")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPicked ? accentColor : Color.primary)
                                        Spacer()
                                        Text("\(Formatting.count(item.feedNum)) 动态")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if isPicked {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .padding(10)
                                    .background(
                                        isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        case .product:
                            ForEach(products) { item in
                                let isPicked = (currentKind == .product && currentTargetID == item.id)
                                Button {
                                    Task {
                                        isResolvingSelection = true
                                        defer { isResolvingSelection = false }
                                        let detail = try? await API.productDetail(id: item.id)
                                        let resolvedID = (detail?.id.isEmpty == false && detail?.id != "0") ? detail!.id : item.id
                                        let resolvedTitle = (detail?.title.isEmpty == false) ? detail!.title : item.title
                                        let resolvedLogo = (detail?.logo.isEmpty == false) ? detail!.logo : item.logo
                                        let resolvedSubTabs = (detail?.subTabs.isEmpty == false) ? detail!.subTabs : item.subTabs
                                        let resolvedAllowRate = detail?.allowRate ?? item.allowRate
                                        onSelect(.product, resolvedID, resolvedTitle, resolvedLogo, resolvedSubTabs, resolvedAllowRate)
                                    }
                                } label: {
                                    HStack {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPicked ? accentColor : Color.primary)
                                        Spacer()
                                        if !item.priceText.isEmpty {
                                            Text(item.priceText)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if isPicked {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .padding(10)
                                    .background(
                                        isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        case .apk:
                            ForEach(apps) { item in
                                let isPicked = (currentKind == .apk && currentTargetID == item.id)
                                Button {
                                    onSelect(.apk, item.id, item.title, item.logo, [], item.allowRating)
                                } label: {
                                    HStack {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPicked ? accentColor : Color.primary)
                                        Spacer()
                                        if !item.score.isEmpty {
                                            Text("\(item.score)分")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if isPicked {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .padding(10)
                                    .background(
                                        isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollEdgeEffectHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 316, height: 296, alignment: .top)
        .clipped()
        .tint(accentColor)
        .onAppear {
            switch currentKind {
            case .product: selectedTab = .product
            case .apk: selectedTab = .apk
            default: selectedTab = .tag
            }
        }
        .task(id: "\(selectedTab.rawValue)|\(keyword)") {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                topics = []; products = []; apps = []; isSearching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            isSearching = true
            switch selectedTab {
            case .tag:
                topics = (try? await API.searchTags(keyword: trimmed)) ?? []
            case .product:
                let raw = (try? await API.search(keyword: trimmed, type: "product", page: 1)) ?? []
                products = raw.map { ProductItem(json: $0) }.filter { !$0.id.isEmpty && !$0.title.isEmpty }
            case .apk:
                let raw = (try? await API.search(keyword: trimmed, type: "apk", page: 1)) ?? []
                apps = raw.map { AppItem(json: $0) }.filter { !$0.id.isEmpty && !$0.title.isEmpty }
            }
            if !Task.isCancelled { isSearching = false }
        }
    }
}

private struct ComposeGoodsPickerPopover: View {
    let appState: AppState
    let selectedGoodsURL: String
    let accentColor: Color
    let onPick: (String, String) -> Void

    @State private var keyword = ""
    @State private var items: [FeedGoodsPreparedItem] = []
    @State private var isSearching = false
    @State private var isPreparing = false

    var body: some View {
        VStack(spacing: 0) {
            ComposePopoverSearchField(
                prompt: "搜索商品名称或粘贴商品链接…",
                text: $keyword,
                accentColor: accentColor
            ) {
                items = []
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    if isSearching || isPreparing {
                        ProgressView().padding(.vertical, 28)
                    } else if items.isEmpty {
                        Text(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "输入好物名称搜索" : "未找到匹配商品")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(items) { item in
                            let isPicked = !selectedGoodsURL.isEmpty && (selectedGoodsURL == item.url || selectedGoodsURL == item.mallURL)
                            Button {
                                Task { await choose(item) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPicked ? accentColor : Color.primary)
                                            .lineLimit(1)
                                        let meta = [item.mallTitle, item.price.isEmpty ? "" : "¥\(item.price)"].filter { !$0.isEmpty }.joined(separator: " · ")
                                        if !meta.isEmpty {
                                            Text(meta)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if isPicked {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(accentColor)
                                    }
                                }
                                .padding(10)
                                .background(
                                    isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
            .scrollEdgeEffectHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 316, height: 280, alignment: .top)
        .clipped()
        .tint(accentColor)
        .task(id: keyword) {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                items = []; isSearching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            isSearching = true
            items = (try? await API.searchGoods(keyword: trimmed)) ?? []
            if !Task.isCancelled { isSearching = false }
        }
    }

    private func choose(_ item: FeedGoodsPreparedItem) async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        do {
            if item.isMallGoods {
                let sourceURL = item.mallURL.isEmpty ? item.url : item.mallURL
                let prepared = try await API.prepareGoods(url: sourceURL)
                let resolvedTitle = prepared.title.isEmpty ? item.title : prepared.title
                onPick(resolvedTitle, prepared.url)
            } else {
                onPick(item.title, item.url)
            }
        } catch {
            appState.showToast(error.localizedDescription)
        }
    }
}

private struct ComposeDyhPickerPopover: View {
    @Bindable var viewModel: ComposeViewModel
    let accentColor: Color
    let onSelect: (String, String) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                let isNoneSelected = viewModel.selectedDyhID.isEmpty
                Button {
                    onSelect("", "")
                } label: {
                    HStack {
                        Text("不发布到看看号")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isNoneSelected ? accentColor : Color.primary)
                        Spacer()
                        if isNoneSelected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(accentColor)
                        }
                    }
                    .padding(10)
                    .background(
                        isNoneSelected ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                if viewModel.isLoadingDyhs {
                    ProgressView().padding(.vertical, 20)
                } else {
                    ForEach(viewModel.editableDyhs) { dyh in
                        let isSelected = viewModel.selectedDyhID == dyh.id
                        Button {
                            onSelect(dyh.id, dyh.title)
                        } label: {
                            HStack {
                                Text(dyh.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(isSelected ? accentColor : Color.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(accentColor)
                                }
                            }
                            .padding(10)
                            .background(
                                isSelected ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
        }
        .scrollEdgeEffectHidden(true)
        .frame(width: 280, height: 240, alignment: .top)
        .clipped()
        .tint(accentColor)
    }
}

private struct ComposeErshouPickerPopover: View {
    @Bindable var viewModel: ComposeViewModel
    let accentColor: Color
    let onPick: (SecondHandCategoryItem) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("选择闲置分类/机型")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 6) {
                    if viewModel.isLoadingSecondHand {
                        ProgressView().padding(.vertical, 24)
                    } else if !viewModel.selectedSecondHandBrandID.isEmpty {
                        Button("← 返回品牌分类") {
                            viewModel.secondHandProducts = []
                            viewModel.selectedSecondHandBrandID = ""
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)

                        if viewModel.secondHandProducts.isEmpty {
                            Text("该分类下暂无可选机型")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(viewModel.secondHandProducts) { item in
                                let isPicked = item.isCategoryType
                                    ? (!viewModel.ershouTypeID.isEmpty && viewModel.ershouTypeID == item.typeID)
                                    : (!viewModel.ershouProductID.isEmpty && viewModel.ershouProductID == item.productID)
                                Button {
                                    onPick(item)
                                } label: {
                                    HStack {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPicked ? accentColor : Color.primary)
                                        Spacer()
                                        if isPicked {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .padding(10)
                                    .background(
                                        isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else if viewModel.secondHandBrands.isEmpty {
                        Text("暂无闲置品牌分类")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(viewModel.secondHandBrands) { brand in
                            let isPicked = viewModel.selectedSecondHandBrandID == brand.id
                            Button {
                                Task { await viewModel.selectSecondHandBrand(brand) }
                            } label: {
                                HStack {
                                    Text(brand.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(isPicked ? accentColor : Color.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(isPicked ? accentColor : Color.secondary)
                                }
                                .padding(10)
                                .background(
                                    isPicked ? accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollEdgeEffectHidden(true)
        }
        .frame(width: 300, height: 280, alignment: .top)
        .clipped()
        .tint(accentColor)
    }
}
