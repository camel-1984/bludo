import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DiaryView: View {
    let library: PhotoLibrary

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entries: [PhotoEntry] = []
    @State private var loading = true
    @State private var loadFailed = false
    @State private var dropTarget = false
    @State private var modal: DiaryModal?
    @State private var savingChanges = false
    @State private var scrollToStart = 0

    private var palette: DiaryPalette { DiaryPalette(colorScheme) }
    private var canImport: Bool { !loading && modal == nil && !savingChanges }
    private var transitionAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.2) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if loading {
                DiaryActivity(color: palette.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty && loadFailed {
                unavailableLibrary
            } else if entries.isEmpty {
                EmptyDiary(palette: palette)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                feed
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(modal != nil)
        .accessibilityHidden(modal != nil)
        .background {
            RadialGradient(colors: [palette.surface, palette.paper], center: .topLeading,
                           startRadius: 20, endRadius: 690)
                .ignoresSafeArea()
        }
        .overlay {
            if dropTarget && canImport {
                dropIndicator
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget, perform: receiveDrop)
        .task { await loadEntries() }
        .overlay {
            ZStack {
                if let modal {
                    modalOverlay(modal)
                        .transition(.opacity)
                }
            }
            .animation(transitionAnimation, value: modal != nil)
        }
        .font(DiaryTypography.text(14))
        .textSelection(.disabled)
        .focusEffectDisabled()
    }

    private var header: some View {
        VStack(spacing: 15) {
            HStack(spacing: 12) {
                FolkOrnament(color: palette.accent).frame(width: 25, height: 25)
                Text("Блюдо")
                    .font(DiaryTypography.display(47))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 10)
                Button {
                    modal = .picker
                } label: {
                    DiaryLabel("Добавить", glyph: .add)
                }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .primary))
                .keyboardShortcut("o", modifiers: .command)
                .disabled(!canImport)
                .accessibilityIdentifier("addPhotos")
            }
            FolkDivider(palette: palette)
        }
        .frame(maxWidth: 900)
        .padding(.horizontal, 25)
        .padding(.top, 34)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    private var unavailableLibrary: some View {
        VStack(spacing: 12) {
            DiaryGlyph(.warning)
                .stroke(palette.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            Text("Не удалось открыть фотодневник")
                .font(DiaryTypography.display(27))
                .foregroundStyle(palette.ink)
            Button("Повторить") { Task { await loadEntries() } }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var feed: some View {
        GeometryReader { viewport in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 22) {
                        Color.clear.frame(height: 0).id("feed-start")
                        ForEach(entries) { entry in
                            PhotoCard(entry: entry, url: library.photoURL(for: entry), palette: palette,
                                      photoHeight: max(160, viewport.size.height - 85),
                                      editCaption: {
                                          if canImport { modal = .captions([CaptionDraft(entry)], imported: false, notice: nil) }
                                      },
                                      deletePhoto: {
                                          if canImport { modal = .delete(entry) }
                                      })
                            .disabled(savingChanges)
                        }
                    }
                    .frame(maxWidth: 900)
                    .padding(.horizontal, 25)
                    .padding(.bottom, 26)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never, axes: .vertical)
                .onChange(of: scrollToStart) { _, _ in
                    withAnimation(transitionAnimation) {
                        reader.scrollTo("feed-start", anchor: .top)
                    }
                }
            }
        }
    }

    private var dropIndicator: some View {
        RoundedRectangle(cornerRadius: 18)
            .strokeBorder(palette.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .padding(9)
            .overlay(alignment: .bottom) {
                DiaryLabel("Отпустите, чтобы добавить фото", glyph: .importPhotos)
                    .font(DiaryTypography.text(14, weight: .semibold))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .foregroundStyle(palette.ink)
                    .background(palette.surface, in: .capsule)
                    .overlay { Capsule().strokeBorder(palette.accent, lineWidth: 1) }
                    .padding(.bottom, 21)
            }
    }

    private func modalOverlay(_ modal: DiaryModal) -> some View {
        GeometryReader { viewport in
            ZStack {
                Color.black.opacity(colorScheme == .dark ? 0.44 : 0.26)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                DiaryPanel(palette: palette) {
                    switch modal {
                    case .picker:
                        PhotoPicker(palette: palette, onCancel: dismissModal, onImport: startImport)
                            .frame(maxHeight: min(640, max(220, viewport.size.height - 104)))
                    case .importing(let progress):
                        HStack(spacing: 10) {
                            DiaryActivity(color: palette.accent).accessibilityHidden(true)
                            Text("Добавляем фото: \(progress.processed) из \(progress.total)")
                                .font(DiaryTypography.text(14, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.ink)
                        }
                        .frame(maxWidth: .infinity)
                    case .captions(let drafts, let imported, let notice):
                        CaptionEditor(drafts: drafts, imported: imported, palette: palette,
                                      listHeight: min(330, max(128, viewport.size.height - 184)),
                                      cancel: { finishCaptionPrompt(notice) }) { edited in
                            saveCaptions(edited, then: notice)
                        }
                        .disabled(savingChanges)
                    case .delete(let entry):
                        DeletePhotoPrompt(palette: palette, cancel: dismissModal) {
                            trashPhoto(entry)
                        }
                    case .notice(let notice):
                        ImportNoticeView(notice: notice, palette: palette, dismiss: dismissModal)
                    }
                }
                .frame(maxWidth: min(modal.presentation.rawValue, max(0, viewport.size.width - 28)))
                .accessibilityElement(children: .contain)
                .onExitCommand {
                    guard !savingChanges else { return }
                    switch self.modal {
                    case .importing?, nil:
                        break
                    case .captions(_, _, let notice)?:
                        finishCaptionPrompt(notice)
                    default:
                        dismissModal()
                    }
                }
                .id(modal.presentation)
                .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(transitionAnimation, value: modal.presentation)
        }
    }

    private func dismissModal() {
        guard modal?.presentation != .importing else { return }
        modal = nil
    }

    private func loadEntries() async {
        loading = true
        defer { loading = false }
        do {
            entries = try await library.load()
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }

    private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        guard canImport, !providers.isEmpty else { return false }
        startImport(providers.map(ImportSource.drop))
        return true
    }

    private func startImport(_ sources: [ImportSource]) {
        guard !sources.isEmpty, modal == nil || modal?.presentation == .picker else { return }
        var progress = ImportProgress(total: sources.count)
        modal = .importing(progress)
        Task {
            var failures: [String] = []
            var imported: [CaptionDraft] = []
            var newEntries: [PhotoEntry] = []
            for (offset, source) in sources.enumerated() {
                let (url, filename) = await source.resolve()
                if let url {
                    defer {
                        if case .gallery = source {
                            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                        }
                    }
                    do {
                        let entry = try await library.importPhoto(from: url)
                        newEntries.append(entry)
                        imported.append(CaptionDraft(entry, filename: filename))
                    } catch {
                        failures.append("\(filename) — \((error as? PhotoImportError)?.errorDescription ?? "Не удалось сохранить фото.")")
                    }
                } else if case .gallery = source {
                    failures.append("\(filename) — не удалось получить снимок из медиатеки.")
                } else {
                    failures.append("\(filename) — не удалось получить файл из Finder.")
                }
                progress.processed = offset + 1
                modal = .importing(progress)
            }
            let notice: DiaryNotice? = if failures.isEmpty {
                nil
            } else {
                DiaryNotice(
                    title: imported.isEmpty ? "Фотографии не добавлены" : "Не все фотографии добавлены",
                    message: "Сохранено \(imported.count) из \(sources.count).\n\n" +
                        failures.prefix(6).joined(separator: "\n") +
                        (failures.count > 6 ? "\nПропущено ещё файлов — \(failures.count - 6)." : "") +
                        "\n\nПроверьте файлы и попробуйте снова."
                )
            }
            if imported.isEmpty {
                finishCaptionPrompt(notice)
            } else {
                newEntries.sort(by: PhotoEntry.newestFirst)
                await preparePreviews(for: newEntries.prefix(4))
                entries = (newEntries + entries).sorted(by: PhotoEntry.newestFirst)
                scrollToStart += 1
                modal = .captions(imported, imported: true, notice: notice)
            }
        }
    }

    private func preparePreviews(for entries: ArraySlice<PhotoEntry>) async {
        let urls = entries.map { library.photoURL(for: $0) }
        let previews = await Task.detached(priority: .userInitiated) {
            urls.map { PhotoImage.thumbnail(at: $0) }
        }.value
        for (url, preview) in zip(urls, previews) {
            if let preview { PhotoCard.cachePreview(preview, for: url) }
        }
    }

    private func finishCaptionPrompt(_ notice: DiaryNotice?) {
        modal = notice.map(DiaryModal.notice)
    }

    private func saveCaptions(_ drafts: [CaptionDraft], then notice: DiaryNotice?) {
        guard !savingChanges, modal?.presentation == .captions else { return }
        savingChanges = true
        Task {
            var failures: [String] = []
            var updatedEntries = entries
            defer { savingChanges = false }
            for draft in drafts where draft.text != draft.original || draft.date != draft.originalDate {
                do {
                    let updated = try await library.updateCaption(for: draft.id, to: draft.text, date: draft.date)
                    if let index = updatedEntries.firstIndex(where: { $0.id == draft.id }) {
                        updatedEntries[index].caption = updated.caption
                        updatedEntries[index].addedAt = updated.addedAt
                    }
                } catch {
                    failures.append(draft.filename ?? "Фотография в ленте")
                }
            }
            entries = updatedEntries.sorted(by: PhotoEntry.newestFirst)
            if failures.isEmpty {
                finishCaptionPrompt(notice)
            } else {
                let importDetails = notice.map { "\n\n\($0.title)\n\($0.message)" } ?? ""
                modal = .notice(DiaryNotice(
                    title: "Не удалось сохранить изменения",
                    message: failures.joined(separator: "\n") +
                        "\n\nПроверьте доступ к хранилищу и место на диске." + importDetails
                ))
            }
        }
    }

    private func trashPhoto(_ entry: PhotoEntry) {
        savingChanges = true
        dismissModal()
        Task {
            defer { savingChanges = false }
            do {
                try await library.trashPhoto(entry.id)
                entries.removeAll { $0.id == entry.id }
            } catch {
                modal = .notice(DiaryNotice(
                    title: "Не удалось удалить фото",
                    message: "Не удалось переместить запись в Корзину. Попробуйте ещё раз."
                ))
            }
        }
    }
}

private struct PhotoCard: View {
    let entry: PhotoEntry
    let url: URL
    let palette: DiaryPalette
    let photoHeight: CGFloat
    let editCaption: () -> Void
    let deletePhoto: () -> Void

    @State private var preview: CGImage?
    @State private var unreadable = false

    private static let previews: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.totalCostLimit = 72 * 1024 * 1024
        return cache
    }()

    static func cachePreview(_ image: CGImage, for url: URL) {
        previews.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
    }

    var body: some View {
        Group {
            if !unreadable {
                contents
                    .focusable()
                    .onKeyPress(.return) {
                        editCaption()
                        return .handled
                    }
                    .gesture(PhotoSecondaryClick(action: editCaption))
                    .accessibilityAction(named: Text("Изменить подпись"), editCaption)
            }
        }
        .task { await loadPreview() }
        .onDisappear { preview = nil }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            palette.paper
                .aspectRatio(CGFloat(entry.previewAspectRatio), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: photoHeight)
                .overlay {
                    if let image = preview ?? Self.previews.object(forKey: url as NSURL) {
                        Image(image, scale: 1, label: Text("Фото блюда"))
                            .resizable()
                    } else {
                        DiaryActivity(color: palette.accent)
                    }
                }

            HStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if let caption = entry.caption {
                        Text(caption)
                            .font(DiaryTypography.display(28))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                            .frame(minWidth: 24, alignment: .leading)
                            .help(caption)
                        Text("·")
                            .font(DiaryTypography.text(14, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .fixedSize()
                            .accessibilityHidden(true)
                    }
                    Text(entry.addedAt.formatted(PhotoDate.shortFormat))
                        .font(DiaryTypography.display(22))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button(action: editCaption) {
                    DiaryGlyph(.edit)
                        .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary, compact: true))
                .accessibilityLabel(entry.caption == nil ? "Добавить подпись" : "Изменить подпись")
                .help(entry.caption == nil ? "Добавить подпись" : "Изменить подпись")
                Button(action: deletePhoto) {
                    DiaryGlyph(.trash)
                        .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary, compact: true))
                .accessibilityLabel("Удалить фото")
                .accessibilityIdentifier("deletePhoto")
                .help("Удалить фото")
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.surface, in: .rect(cornerRadius: 17))
        .clipShape(.rect(cornerRadius: 17))
        .overlay {
            RoundedRectangle(cornerRadius: 17)
                .strokeBorder(palette.edge, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .contentShape(.rect(cornerRadius: 17))
    }

    private func loadPreview() async {
        guard !Task.isCancelled, preview == nil else { return }
        if let cached = Self.previews.object(forKey: url as NSURL) {
            preview = cached
            return
        }

        let imageURL = url
        let operation = Task.detached(priority: .utility) {
            Task.isCancelled ? nil : PhotoImage.thumbnail(at: imageURL)
        }
        let image = await withTaskCancellationHandler {
            await operation.value
        } onCancel: {
            operation.cancel()
        }

        if let image {
            Self.cachePreview(image, for: url)
            if !Task.isCancelled { preview = image }
        } else if !Task.isCancelled {
            unreadable = true
        }
    }
}

private struct CaptionDraft: Identifiable {
    let id: UUID
    let filename: String?
    let original: String
    var text: String
    let originalDate: Date
    var date: Date

    init(_ entry: PhotoEntry, filename: String? = nil) {
        id = entry.id
        self.filename = filename
        original = entry.caption ?? ""
        text = original
        originalDate = entry.addedAt
        date = originalDate
    }
}

private struct CaptionEditor: View {
    @State var drafts: [CaptionDraft]
    @State private var dateText = ""
    @FocusState private var editingText: UUID?
    let imported: Bool
    let palette: DiaryPalette
    let listHeight: CGFloat
    let cancel: () -> Void
    let save: ([CaptionDraft]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(drafts.count > 1 ? "Подписи к фотографиям" : "Что приготовили?")
                .font(DiaryTypography.display(30))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            if drafts.count > 1 {
                ScrollView {
                    fields
                }
                .frame(height: min(listHeight, CGFloat(drafts.count) * 78))
            } else {
                fields
            }
            HStack(spacing: 9) {
                if !imported {
                    TextField("Дата", text: $dateText, prompt: Text("дд.мм"))
                        .textFieldStyle(.plain)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 8)
                        .frame(width: 68)
                        .background(palette.paper, in: .rect(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(palette.edge) }
                        .accessibilityLabel("Дата, день и месяц")
                        .accessibilityIdentifier("photoDate")
                        .help("Введите дату в формате дд.мм")
                        .onSubmit(commit)
                }
                Spacer(minLength: 0)
                Button(imported ? "Пропустить" : "Отмена", action: cancel)
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(action: commit) { DiaryLabel("Сохранить", glyph: .check) }
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .primary))
                    .disabled(!imported && editedDate == nil)
            }
        }
        .onAppear {
            editingText = drafts.first?.id
            if !imported, let draft = drafts.first {
                dateText = draft.originalDate.formatted(PhotoDate.shortFormat)
            }
        }
    }

    private var editedDate: Date? {
        guard let draft = drafts.first else { return nil }
        return PhotoDate.replacingDayAndMonth(of: draft.originalDate, with: dateText)
    }

    private func commit() {
        if !imported {
            guard let editedDate else { return }
            drafts[0].date = editedDate
        }
        save(drafts)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach($drafts) { $draft in
                VStack(alignment: .leading, spacing: 5) {
                    if drafts.count > 1, let name = draft.filename {
                        Text(name)
                            .font(DiaryTypography.text(12))
                            .foregroundStyle(palette.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    TextField("Подпись к фото", text: $draft.text,
                              prompt: Text("Например, щи с грибами").foregroundStyle(palette.muted))
                        .textFieldStyle(.plain)
                        .foregroundStyle(palette.ink)
                        .padding(12)
                        .background(palette.paper, in: .rect(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(palette.edge) }
                        .focused($editingText, equals: draft.id)
                        .accessibilityLabel(drafts.count > 1 ? "Подпись к фото \(draft.filename ?? "")" : "Подпись к фото")
                        .accessibilityIdentifier("photoCaption")
                        .onSubmit {
                            if let next = drafts.drop(while: { $0.id != draft.id }).dropFirst().first {
                                editingText = next.id
                            } else {
                                commit()
                            }
                        }
                }
            }
        }
    }
}

private struct DeletePhotoPrompt: View {
    let palette: DiaryPalette
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Удалить фотографию?")
                .font(DiaryTypography.display(28))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Запись будет перемещена в Корзину.")
                .foregroundStyle(palette.ink)
            HStack(spacing: 9) {
                Spacer()
                Button("Отмена", action: cancel)
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive, action: confirm) {
                    DiaryLabel("Удалить", glyph: .trash)
                }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .primary))
                .accessibilityIdentifier("confirmDeletePhoto")
            }
        }
    }
}

private struct ImportProgress {
    let total: Int
    var processed = 0
}

private struct DiaryNotice {
    let title: String
    let message: String
}

private enum DiaryModal {
    case picker
    case importing(ImportProgress)
    case captions([CaptionDraft], imported: Bool, notice: DiaryNotice?)
    case delete(PhotoEntry)
    case notice(DiaryNotice)

    enum Presentation: CGFloat {
        case picker = 790
        case importing = 360
        case captions = 510
        case delete = 425
        case notice = 495
    }

    var presentation: Presentation {
        switch self {
        case .picker: .picker
        case .importing: .importing
        case .captions: .captions
        case .delete: .delete
        case .notice: .notice
        }
    }
}

private struct ImportNoticeView: View {
    let notice: DiaryNotice
    let palette: DiaryPalette
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center, spacing: 12) {
                DiaryGlyph(.warning)
                    .stroke(palette.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 25, height: 25)
                    .accessibilityHidden(true)
                Text(notice.title)
                    .font(DiaryTypography.display(28))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            ViewThatFits(in: .vertical) {
                message.fixedSize(horizontal: false, vertical: true)
                ScrollView { message }.frame(height: 190)
            }
            .frame(maxHeight: 200)
            HStack {
                Spacer()
                Button("Закрыть", action: dismiss)
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var message: some View {
        Text(notice.message)
            .font(DiaryTypography.text(14))
            .foregroundStyle(palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DiaryLabel: View {
    let title: String
    let glyph: DiaryGlyph.Kind

    init(_ title: String, glyph: DiaryGlyph.Kind) {
        self.title = title
        self.glyph = glyph
    }

    var body: some View {
        HStack(spacing: 7) {
            DiaryGlyph(glyph)
                .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

private struct DiaryActivity: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 360))
                .frame(width: 15, height: 15)
        }
        .accessibilityLabel("Загрузка")
    }
}

private struct PhotoSecondaryClick: NSGestureRecognizerRepresentable {
    let action: () -> Void

    func makeNSGestureRecognizer(context: Context) -> NSClickGestureRecognizer {
        let recognizer = NSClickGestureRecognizer()
        recognizer.buttonMask = 0x2
        return recognizer
    }

    func handleNSGestureRecognizerAction(_ recognizer: NSClickGestureRecognizer, context: Context) {
        if recognizer.state == .ended {
            action()
        }
    }
}
