// App/Sources/QuickAccess/QuickAccessView.swift
import SwiftUI
import AppKit
import CaptureKit
import SharedKit
import ShareKit

struct QuickAccessView: View {
    /// Replaced when an annotation is saved from this card.
    var thumbnail: NSImage
    var captureImage: CGImage           // used for cloud upload (temp-file write)
    var dimensions: String           // e.g. "1920×1080"
    let capturedAt: Date
    let sourceAppName: String?
    let sourceWindowTitle: String?
    let screenshotOutput: ScreenshotOutputOptions
    let screenshotFilenameTemplate: String
    let targetLanguageDisplay: String?  // e.g. "Simplified Chinese"
    let shareCoordinator: ShareCoordinator?
    let autoUpload: Bool
    /// Called with the public URL string when a cloud upload succeeds.
    /// Use this to persist the URL to the history entry.
    let onUploadSucceeded: ((String) -> Void)?
    let onCopy: () -> Void
    let onSave: () -> Void
    let onSaveAs: () -> Void
    let onAnnotate: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onPin: () -> Void
    let onPreview: () -> Void
    let onQuickLook: () -> Void
    let onDragStarted: () -> Void
    let onDragEnded: (Bool) -> Void
    let onHoverChanged: (Bool) -> Void
    let stackRole: QuickAccessCardStackRole
    let onToggleStack: () -> Void
    let onStackDrag: (QuickAccessStackDrag) -> Void
    let onMarkProcessed: () -> Void
    let onClose: () -> Void
    let onOpenHistory: () -> Void

    @State private var isHovering = false
    @State private var hoveredAction: HoverAction?
    @State private var visualState: PanelUploadState = .idle
    @State private var uploadAttemptGate = UploadAttemptGate()
    @State private var didStartAutoUpload = false
    @State private var dragFileStore = QuickAccessDragFileStore()
    @State private var dragFileID = UUID()
    @State private var preparedDragFileURL: URL?
    @State private var dragPreparationTask: Task<Void, Never>?
    @State private var dragError: QuickAccessDragFileStoreError?
    @State private var didDropDragFile = false
    @FocusState private var isFocused: Bool

    private typealias DragPreparationResult = Result<URL, QuickAccessDragFileStoreError>

    private enum PanelUploadState: Equatable {
        case idle
        case uploading
        case succeeded
        case failed(ShareError)
    }

    private enum HoverAction: Hashable {
        case copy, save, drag, annotate, ocr, translate, pin, upload, linkCopied, overflow
    }

    private var isRevealed: Bool { isHovering || isFocused }
    private static let panelCornerRadius: CGFloat = 14
    private static let thumbnailSize = CGSize(width: 268, height: 142)

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack {
            if stackRole.showsTab {
                tabFace
            } else {
                cardFace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(hiddenEscapeButton)
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged(hovering)
        }
        .onAppear {
            prepareDragFileIfNeeded()
            startAutoUploadIfNeeded()
        }
        .onDisappear { cleanupPreparedDragFile() }
        .onChange(of: ObjectIdentifier(captureImage)) {
            // The prepared drag file holds the old image; drag out the annotated one instead.
            cleanupPreparedDragFile()
            // A file already dropped elsewhere stays for that app; the next drag gets a fresh one.
            preparedDragFileURL = nil
            didDropDragFile = false
            dragFileID = UUID()
            prepareDragFileIfNeeded()
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .overlay(alignment: .bottom) {
            if case .failed(let err) = visualState {
                FailureToast(error: err) {
                    Task { await performUpload() }  // retry
                } onDismiss: {
                    visualState = .idle
                }
                .padding(.bottom, 8)
            }
        }
    }

    private var cardFace: some View {
        VStack(spacing: 8) {
            thumbnailFrame

            // Caption at rest / chrome on hover share the same slot so the
            // panel does not resize while the user's pointer moves across it.
            ZStack {
                captionRow
                    .opacity(isRevealed ? 0 : 1)
                chromeStrip
                    .opacity(isRevealed ? 1 : 0)
            }
            .frame(height: 34)
        }
        .padding(8)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous)
                .stroke(panelStroke, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        .offset(y: isRevealed ? -2 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.26), value: isRevealed)
    }

    // MARK: - Tab (parked stack)

    private static let tabInset: CGFloat = 5
    private static let tabThumbnailCornerRadius: CGFloat = 7

    /// A sliver of the newest capture's top edge plus the count, so the parked stack stays recognisable.
    private var tabFace: some View {
        ZStack(alignment: .trailing) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(
                    width: QuickAccessWindow.tabSize.width - 2 * Self.tabInset,
                    height: QuickAccessWindow.tabSize.height - 2 * Self.tabInset,
                    alignment: .top
                )
                .clipShape(RoundedRectangle(cornerRadius: Self.tabThumbnailCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Self.tabThumbnailCornerRadius, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
                .accessibilityHidden(true)
                .overlay {
                    QuickAccessStackHandle(
                        onClick: onToggleStack,
                        onDoubleClick: onPreview,
                        onDrag: onStackDrag
                    )
                    .accessibilityHidden(true)
                }
                .help(Text("Hover to show your screenshots. Drag to move them out of the way."))

            HStack(spacing: 4) {
                if stackRole.showsHiddenCapturesPill {
                    hiddenCapturesPill(isCompact: true)
                }
                tabBadge
            }
            .padding(.trailing, Self.tabInset + 4)
        }
        .padding(Self.tabInset)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Screenshot stack"))
    }

    private var tabBadge: some View {
        Button(action: onToggleStack) {
            HStack(spacing: 3) {
                Image(systemName: "square.stack.3d.up.fill")
                Text(stackRole.stackCount, format: .number)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(Color.accentColor, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .help(Text("Show all \(stackRole.stackCount) screenshots"))
        .accessibilityLabel(Text("Show stack of \(stackRole.stackCount) screenshots"))
    }

    private var panelStroke: Color {
        isRevealed ? Color.primary.opacity(0.14) : Color.primary.opacity(0.08)
    }

    // MARK: - Thumbnail

    private var thumbnailFrame: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
                .background(Color.black.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
                .accessibilityLabel(Text("Screenshot preview"))
                .accessibilityHint(Text("Press Space to enlarge. Double-click to open it in a window."))
                .accessibilityAction(.default, onPreview)
                .accessibilityAction(named: Text("Enlarge"), onQuickLook)
                .overlay {
                    QuickAccessStackHandle(
                        onClick: onToggleStack,
                        onDoubleClick: onPreview,
                        onDrag: onStackDrag
                    )
                    .accessibilityHidden(true)
                }
                .help(Text(thumbnailHelp))

            HStack(spacing: 6) {
                HoldToProcessButton(onConfirmed: onMarkProcessed)
                if isRevealed {
                    closeButton
                }
            }
            .padding(7)
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                stackControl
                if stackRole.showsHiddenCapturesPill {
                    hiddenCapturesPill(isCompact: false)
                }
            }
            .padding(7)
        }
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.primary.opacity(0.78))
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .transition(.opacity)
        .help("Close")
    }

    // MARK: - Stack

    private var thumbnailHelp: String {
        stackRole.mode == .expanded
            ? String(localized: "Click to tuck the stack away. Drag to move it. Double-click to preview.")
            : String(localized: "Click to show all screenshots. Drag to move the stack. Double-click to preview.")
    }

    @ViewBuilder
    private var stackControl: some View {
        if stackRole.showsStackBadge {
            Button(action: onToggleStack) {
                HStack(spacing: 4) {
                    Image(systemName: "square.stack.3d.up.fill")
                    Text(stackRole.stackCount, format: .number)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Color.accentColor, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help(Text("Show all \(stackRole.stackCount) screenshots"))
            .accessibilityLabel(Text("Expand stack of \(stackRole.stackCount) screenshots"))
        } else if stackRole.showsCollapseButton {
            Button(action: onToggleStack) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.primary.opacity(0.78))
                    .frame(width: 24, height: 24)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help(Text("Collapse stack"))
            .accessibilityLabel(Text("Collapse Stack"))
        }
    }

    /// Captures pushed off the pile, still waiting in History. Compact on the parked tab.
    private func hiddenCapturesPill(isCompact: Bool) -> some View {
        let count = stackRole.hiddenCaptureCount
        return Button(action: onOpenHistory) {
            Text(isCompact ? "+\(count)" : "+\(count) more")
                .font(.system(size: isCompact ? 10 : 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.88))
                .padding(.horizontal, isCompact ? 6 : 8)
                .frame(height: isCompact ? 20 : 24)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(Text("\(count) more screenshots are waiting in History. They come back here as you clear the stack. Click to see them."))
        .accessibilityLabel(Text("\(count) more screenshots in History"))
        .accessibilityHint(Text("Opens History on the screenshots waiting behind the stack"))
    }

    // MARK: - Caption (at rest)

    private var captionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Label {
                Text("Captured")
                    .font(.system(size: 13, weight: .semibold))
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.green)
            }
            Spacer()
            Text(metaLine)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
        .padding(.horizontal, 6)
    }

    private var metaLine: String {
        "\(dimensions) · \(relativeTime)"
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: capturedAt, relativeTo: Date())
    }

    // MARK: - Chrome (revealed on hover/focus)

    private var chromeStrip: some View {
        toolbar
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            ForEach(visibleActions, id: \.self) { action in
                if startsNewGroup(action) {
                    toolDivider
                }
                visibleTool(action)
            }
            toolDivider
            overflowMenu
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Quick Access actions"))
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var visibleActions: [QuickAccessActionKind] {
        QuickAccessActionLayout.visibleActions(sharingAvailable: shareCoordinator != nil)
    }

    private func startsNewGroup(_ action: QuickAccessActionKind) -> Bool {
        switch action {
        case .upload, .annotate, .pin:
            return true
        case .drag, .copy, .save, .ocr, .translate:
            return false
        }
    }

    @ViewBuilder
    private func visibleTool(_ action: QuickAccessActionKind) -> some View {
        switch action {
        case .drag:
            dragTool
        case .copy:
            toolButton(.copy, icon: "doc.on.doc", action: onCopy)
        case .save:
            toolButton(.save, icon: "square.and.arrow.down", isPrimary: true) {
                NSEvent.modifierFlags.contains(.option) ? onSaveAs() : onSave()
            }
        case .upload:
            if shareCoordinator != nil {
                uploadButton
            }
        case .annotate:
            toolButton(.annotate, icon: "pencil.tip.crop.circle", action: onAnnotate)
        case .pin:
            toolButton(.pin, icon: "pin", action: onPin)
        case .ocr, .translate:
            EmptyView()
        }
    }

    private var overflowMenu: some View {
        Menu {
            Button(action: onSaveAs) {
                Label("Save As…", systemImage: "square.and.arrow.down.on.square")
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            ForEach(QuickAccessActionLayout.overflowActions, id: \.rawValue) { action in
                overflowTool(action)
            }
        } label: {
            toolFace(.overflow, icon: "ellipsis", isPrimary: false)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hoveredAction = $0 ? .overflow : nil }
        .help("More actions")
        .accessibilityLabel(Text("More actions"))
    }

    @ViewBuilder
    private func overflowTool(_ action: QuickAccessActionKind) -> some View {
        switch action {
        case .ocr:
            Button(action: onOCR) {
                Label("Extract Text", systemImage: "text.viewfinder")
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
        case .translate:
            Button(action: onTranslate) {
                if let targetLanguageDisplay, !targetLanguageDisplay.isEmpty {
                    Label("Translate to \(targetLanguageDisplay)", systemImage: "character.bubble")
                } else {
                    Label("Translate", systemImage: "character.bubble")
                }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
        case .drag, .copy, .save, .upload, .annotate, .pin:
            EmptyView()
        }
    }

    @ViewBuilder
    private var uploadButton: some View {
        if shareCoordinator != nil {
            switch visualState {
            case .idle, .failed:
                toolButton(
                    .upload,
                    icon: "icloud.and.arrow.up",
                    action: { Task { await performUpload() } }
                )
            case .uploading:
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28, height: 26)  // matches toolButton height
            case .succeeded:
                toolButton(.linkCopied, icon: "checkmark.circle.fill", action: {})
                    .foregroundStyle(.green)
                    .disabled(true)
            }
        }
    }

    private var dragTool: some View {
        ZStack {
            dragToolFace
            QuickAccessDragSourceView(
                thumbnail: thumbnail,
                dragImageSize: Self.thumbnailSize,
                fileURLProvider: dragFileURL,
                dragImageProvider: { ImageUtilities.nsImage(from: captureImage) },
                onDragStarted: onDragStarted,
                onDragEnded: { dropped in
                    if dropped { didDropDragFile = true }
                    onDragEnded(dropped)
                }
            )
            .frame(width: 29, height: 28)
            .disabled(dragError != nil)
            .accessibilityHidden(true)
        }
        .onHover { hovering in
            hoveredAction = hovering ? .drag : nil
            if hovering {
                prepareDragFileIfNeeded()
            }
        }
        .help(Text(dragError == nil ? label(.drag) : dragUnavailableHelp))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label(.drag)))
        .accessibilityHint(Text(dragError == nil ? hintForAccessibility(.drag) : dragUnavailableHelp))
    }

    private var dragToolFace: some View {
        let unavailable = dragError != nil
        return toolFace(
            .drag,
            icon: "hand.draw",
            isPrimary: false
        )
        .opacity(unavailable ? 0.45 : 1)
    }

    private var dragUnavailableHelp: String {
        String(localized: "Drag unavailable because the temporary screenshot file could not be created")
    }

    private func dragFileURL() -> URL? {
        if let preparedDragFileURL,
           FileManager.default.isReadableFile(atPath: preparedDragFileURL.path) {
            return preparedDragFileURL
        }

        prepareDragFileIfNeeded()

        do {
            let url = try dragFileStore.fileURL(
                for: captureImage,
                id: dragFileID,
                output: screenshotOutput,
                date: capturedAt,
                sourceAppName: sourceAppName,
                sourceWindowTitle: sourceWindowTitle,
                template: screenshotFilenameTemplate
            )
            preparedDragFileURL = url
            dragError = nil
            return url
        } catch let error as QuickAccessDragFileStoreError {
            dragError = error
            return nil
        } catch {
            dragError = .storageUnavailable
            return nil
        }
    }

    private func prepareDragFileIfNeeded() {
        guard preparedDragFileURL == nil, dragPreparationTask == nil else { return }

        let image = captureImage
        let id = dragFileID
        let output = screenshotOutput
        let date = capturedAt
        let sourceAppName = sourceAppName
        let sourceWindowTitle = sourceWindowTitle
        let template = screenshotFilenameTemplate

        dragPreparationTask = Task { @MainActor in
            let result = await Task.detached(priority: .utility) { () -> DragPreparationResult in
                let store = QuickAccessDragFileStore()
                do {
                    let url = try store.fileURL(
                        for: image,
                        id: id,
                        output: output,
                        date: date,
                        sourceAppName: sourceAppName,
                        sourceWindowTitle: sourceWindowTitle,
                        template: template
                    )
                    return .success(url)
                } catch let error as QuickAccessDragFileStoreError {
                    return .failure(error)
                } catch {
                    return .failure(.storageUnavailable)
                }
            }.value

            dragPreparationTask = nil
            if Task.isCancelled {
                if case .success(let url) = result {
                    try? FileManager.default.removeItem(at: url)
                }
                return
            }

            switch result {
            case .success(let url):
                if let preparedDragFileURL, preparedDragFileURL != url {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                preparedDragFileURL = url
                dragError = nil
            case .failure(let error):
                dragError = error
            }
        }
    }

    private func cleanupPreparedDragFile() {
        dragPreparationTask?.cancel()
        dragPreparationTask = nil

        // The app that received a dropped file may read it long after the card closes; stale-file pruning removes it later.
        guard !didDropDragFile else { return }

        if let preparedDragFileURL {
            try? FileManager.default.removeItem(at: preparedDragFileURL)
            self.preparedDragFileURL = nil
        }

        try? dragFileStore.removeFile(for: dragFileID)
    }

    private func performUpload() async {
        guard let coord = shareCoordinator else { return }
        guard uploadAttemptGate.begin() else { return }
        visualState = .uploading
        defer { uploadAttemptGate.finish() }

        let image = captureImage  // capture into local for the detached closure
        let output = screenshotOutput

        // Encode + write off main actor — large images block UI for hundreds of ms otherwise
        let tempURL: URL? = await Task.detached(priority: .userInitiated) { () -> URL? in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(output.format.fileFormat.rawValue)
            guard let data = ImageEncoders.default.encode(
                image, format: output.format, quality: output.quality
            ) else { return nil }
            do {
                try data.write(to: url)
                return url
            } catch {
                return nil
            }
        }.value

        guard let tempURL else {
            // Encode/write failed — show as failure
            visualState = .failed(.unknown("Failed to encode capture for upload"))
            return
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        do {
            let cloudURL = try await coord.upload(file: tempURL, contentType: output.format.mimeType)
            onUploadSucceeded?(cloudURL.absoluteString)
            visualState = .succeeded
            try? await Task.sleep(for: .seconds(3))
            if case .succeeded = visualState {
                visualState = .idle
            }
        } catch let err as ShareError {
            visualState = .failed(err)
        } catch {
            visualState = .failed(.unknown(error.localizedDescription))
        }
    }

    private func startAutoUploadIfNeeded() {
        guard autoUpload, !didStartAutoUpload, shareCoordinator != nil else { return }
        didStartAutoUpload = true
        Task { await performUpload() }
    }

    @ViewBuilder
    private func toolButton(
        _ kind: HoverAction,
        icon: String,
        isPrimary: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            toolFace(kind, icon: icon, isPrimary: isPrimary)
        }
        .buttonStyle(.plain)
        .onHover { hoveredAction = $0 ? kind : nil }
        .help(Text(label(kind)))
        .accessibilityLabel(Text(label(kind)))
        .accessibilityHint(Text(hintForAccessibility(kind)))

        // Apply local keyboard shortcut so pressing the hinted key activates the action
        // whenever the Quick Access panel is key. `.nonactivatingPanel` + canBecomeKey=true
        // means shortcuts work while the panel is frontmost in our app, without stealing
        // focus from other apps.
        if let shortcut = shortcut(for: kind) {
            button.keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
        } else {
            button
        }
    }

    private func toolFace(_ kind: HoverAction, icon: String, isPrimary: Bool) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(toolForeground(kind, isPrimary: isPrimary))
            .frame(width: 29, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(toolBackground(kind, isPrimary: isPrimary))
            )
    }

    private func toolForeground(_ kind: HoverAction, isPrimary: Bool) -> Color {
        if isPrimary { return .white }
        if kind == .linkCopied { return .green }
        return Color.primary.opacity(hoveredAction == kind ? 0.96 : 0.78)
    }

    private func toolBackground(_ kind: HoverAction, isPrimary: Bool) -> Color {
        if isPrimary {
            return Color.accentColor.opacity(hoveredAction == kind ? 0.92 : 0.78)
        }
        return hoveredAction == kind ? Color.primary.opacity(0.12) : Color.clear
    }

    private func shortcut(for kind: HoverAction) -> (key: KeyEquivalent, modifiers: EventModifiers)? {
        switch kind {
        case .copy:      return ("c", [.command])
        case .save:      return ("s", [.command])
        case .drag:      return nil
        case .annotate:  return ("e", [.command])
        case .ocr:       return ("o", [.command, .shift])
        case .translate: return ("t", [.command, .shift])
        case .pin:       return ("p", [.command])
        case .upload, .linkCopied, .overflow: return nil
        }
    }

    private var hiddenEscapeButton: some View {
        Button {
            // Holding Escape would otherwise beep once the card is gone (#356).
            EscapeKeyPressSwallower.shared.swallowRemainder(of: NSApp.currentEvent)
            onClose()
        } label: { EmptyView() }
            .keyboardShortcut(.escape, modifiers: [])
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
    }

    private var toolDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1, height: 14)
    }

    private func label(_ kind: HoverAction) -> String {
        switch kind {
        case .copy: return String(localized: "Copy")
        case .save: return String(localized: "Save")
        case .drag: return String(localized: "Drag Screenshot")
        case .annotate: return String(localized: "Annotate")
        case .ocr: return String(localized: "Extract Text")
        case .translate: return String(localized: "Translate")
        case .pin: return String(localized: "Pin")
        case .upload: return String(localized: "Upload to Cloud")
        case .linkCopied: return String(localized: "Link Copied!")
        case .overflow: return String(localized: "More actions")
        }
    }

    private func hintForAccessibility(_ kind: HoverAction) -> String {
        switch kind {
        case .copy: return String(localized: "Copy to clipboard")
        case .save: return String(localized: "Save screenshot")
        case .drag: return String(localized: "Drag this screenshot into another app using your screenshot export settings")
        case .annotate: return String(localized: "Open annotation editor")
        case .ocr: return String(localized: "Extract text from screenshot")
        case .translate: return String(localized: "Translate text in screenshot")
        case .pin: return String(localized: "Pin to screen")
        case .upload: return String(localized: "Upload screenshot to cloud and copy link")
        case .linkCopied: return String(localized: "Link has been copied to clipboard")
        case .overflow: return String(localized: "Show extract text and translation actions")
        }
    }
}

// MARK: - Failure toast

private struct FailureToast: View {
    let error: ShareError
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.system(size: 12))
            Button(String(localized: "Retry"), action: onRetry)
                .controlSize(.small)
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
    }

    private var message: String {
        switch error {
        case .invalidCredentials:
            return String(localized: "Cloud credentials are invalid. Open Settings to fix.")
        case .network(let underlying):
            return String(localized: "Upload failed — network error: \(underlying)")
        case .quotaExceeded:
            return String(localized: "Cloud quota exceeded.")
        case .publicAccessUnreachable:
            return String(localized: "Upload OK but public URL unreachable. Check bucket settings.")
        case .invalidURLPrefix(let reason):
            return String(localized: "Cloud URL prefix is invalid: \(reason)")
        case .notConfigured:
            return String(localized: "Cloud sharing is not configured.")
        case .unknown(let detail):
            return String(localized: "Upload failed: \(detail)")
        }
    }
}
