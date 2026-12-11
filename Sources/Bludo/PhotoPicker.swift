import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PhotoPicker: View {
    let palette: DiaryPalette
    let onCancel: () -> Void
    let onImport: ([ImportSource]) -> Void

    @State private var model: PhotoPickerModel
    @FocusState private var focus: Focus?
    @State private var showingGallery = false
    @State private var gallerySelection: [String] = []

    init(palette: DiaryPalette, onCancel: @escaping () -> Void, onImport: @escaping ([ImportSource]) -> Void) {
        self.palette = palette
        self.onCancel = onCancel
        self.onImport = onImport
        self._model = State(initialValue: PhotoPickerModel(directory: Self.locations[0].url))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Добавить фотографии")
                .font(DiaryTypography.display(30))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)

            GeometryReader { geometry in
                if geometry.size.width >= 550 {
                    HStack(alignment: .top, spacing: 14) {
                        locations.frame(width: 147)
                        pickerContent
                    }
                } else {
                    VStack(spacing: 10) {
                        ScrollView(.horizontal) {
                            HStack(spacing: 4) { locationButtons(horizontal: true) }
                        }
                        .scrollIndicators(.hidden)
                        pickerContent
                    }
                }
            }

            Rectangle().fill(palette.edge).frame(height: 1)
            footer
        }
        .task(id: model.directory) { await model.load() }
        .onChange(of: model.query) { _, _ in model.filter() }
        .defaultFocus($focus, .search)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photoPicker")
    }

    private var locations: some View {
        VStack(alignment: .leading, spacing: 4) {
            locationButtons(horizontal: false)
            Spacer(minLength: 0)
        }
        .padding(5)
        .background(palette.paper.opacity(0.6), in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(palette.edge, lineWidth: 1).allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func locationButtons(horizontal: Bool) -> some View {
        ForEach(Self.locations) { location in
            let current = !showingGallery && model.directory.path == location.url.path
            Button {
                showingGallery = false
                model.navigate(to: location.url)
            } label: {
                HStack(spacing: 7) {
                    if !horizontal {
                        DiaryGlyph(.folder)
                            .stroke(lineWidth: 1.25)
                            .frame(width: 15, height: 15)
                            .accessibilityHidden(true)
                    }
                    Text(location.name).lineLimit(1)
                }
                .font(DiaryTypography.text(12, weight: current ? .semibold : .regular))
                .frame(maxWidth: horizontal ? nil : .infinity, alignment: .leading)
                .padding(.horizontal, horizontal ? 5 : 9)
                .frame(height: 32)
            }
            .buttonStyle(PickerRowStyle(palette: palette, selected: current))
            .accessibilityAddTraits(current ? .isSelected : [])
        }

        Rectangle()
            .fill(palette.edge.opacity(0.55))
            .frame(width: horizontal ? 1 : nil, height: horizontal ? 15 : 1)
            .padding(.horizontal, horizontal ? 1 : 9)
            .padding(.vertical, 3)
            .accessibilityHidden(true)

        Button {
            showingGallery = true
        } label: {
            HStack(spacing: 7) {
                if !horizontal {
                    DiaryGlyph(.photo).stroke(lineWidth: 1.25).frame(width: 15, height: 15)
                        .accessibilityHidden(true)
                }
                Text("Галерея")
            }
            .font(DiaryTypography.text(12, weight: showingGallery ? .semibold : .regular))
            .frame(maxWidth: horizontal ? nil : .infinity, alignment: .leading)
            .padding(.horizontal, horizontal ? 5 : 9)
            .frame(height: 32)
        }
        .buttonStyle(PickerRowStyle(palette: palette, selected: showingGallery))
        .accessibilityAddTraits(showingGallery ? .isSelected : [])
    }

    @ViewBuilder
    private var pickerContent: some View {
        if showingGallery {
            PhotoGallery(palette: palette, selection: $gallerySelection)
        } else {
            browser
        }
    }

    private var browser: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Button {
                    model.navigate(to: model.directory.deletingLastPathComponent())
                } label: {
                    DiaryGlyph(.up).stroke(lineWidth: 1.35).frame(width: 15, height: 15)
                }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary, compact: true))
                .disabled(model.directory.path == "/")
                .accessibilityLabel("В родительскую папку")
                .help("В родительскую папку")

                Text(directoryName)
                    .font(DiaryTypography.text(15, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.directory.path)
                    .accessibilityIdentifier("photoPickerDirectory")
                Spacer(minLength: 6)
                Button("Выбрать все") { model.selectVisiblePhotos() }
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
                    .disabled(model.filtering || !model.items.contains { !$0.isDirectory })
                    .help("Выбрать все фотографии в списке")
            }
            searchField
            results
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var searchField: some View {
        @Bindable var model = model
        return HStack(spacing: 8) {
            DiaryGlyph(.search)
                .stroke(lineWidth: 1.35)
                .frame(width: 16, height: 16)
                .foregroundStyle(palette.muted)
                .accessibilityHidden(true)

            TextField("Поиск по имени", text: $model.query, prompt: Text("Поиск по имени").foregroundStyle(palette.muted))
                .textFieldStyle(.plain)
                .foregroundStyle(palette.ink)
                .tint(palette.accent)
                .focused($focus, equals: .search)
                .accessibilityIdentifier("photoPickerSearch")
                .onKeyPress(.downArrow) {
                    guard let first = model.items.first else { return .ignored }
                    focus = .row(first.id)
                    return .handled
                }

            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    focus = .search
                } label: {
                    DiaryGlyph(.close).stroke(lineWidth: 1.35).frame(width: 13, height: 13)
                }
                .buttonStyle(PickerRowStyle(palette: palette, selected: false))
                .accessibilityLabel("Очистить поиск")
                .help("Очистить поиск")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(palette.paper, in: .rect(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(palette.edge, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var results: some View {
        Group {
            if model.loading {
                message("Открываем папку…", icon: .folder)
            } else if let issue = model.issue {
                message(issue.title, explanation: issue.explanation, icon: .warning, showFinder: true)
            } else if model.filtering {
                message("Ищем фотографии…", icon: .search)
            } else if model.items.isEmpty {
                message(model.query.isEmpty ? "В этой папке нет фотографий" : "Ничего не найдено",
                        icon: model.query.isEmpty ? .photo : .search)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.paper.opacity(0.47), in: .rect(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11).strokeBorder(palette.edge, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var list: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(model.items) { item in
                        let selected = model.selection.contains(item.id)
                        Button { activate(item) } label: {
                            PickerItemLabel(item: item, palette: palette, selected: selected)
                        }
                        .buttonStyle(PickerRowStyle(palette: palette, selected: selected))
                        .focused($focus, equals: .row(item.id))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityLabel(item.name)
                        .accessibilityHint(item.isDirectory ? "Открыть папку" : "Переключить выбор фотографии")
                        .onKeyPress(.return) {
                            activate(item)
                            return .handled
                        }
                        .onKeyPress(.upArrow) { moveFocus(from: item, by: -1, reader: reader) }
                        .onKeyPress(.downArrow) { moveFocus(from: item, by: 1, reader: reader) }
                        .id(item.id)
                    }
                }
                .padding(5)
            }
        }
    }

    private func message(_ title: String, explanation: String? = nil, icon: DiaryGlyph.Kind,
                         showFinder: Bool = false) -> some View {
        let contents = VStack(spacing: 8) {
            DiaryGlyph(icon)
                .stroke(lineWidth: 1.25)
                .frame(width: 23, height: 23)
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)
            Text(title)
                .font(DiaryTypography.text(14, weight: .semibold))
                .foregroundStyle(palette.ink)
            if let explanation {
                Text(explanation)
                    .font(DiaryTypography.text(12))
                    .foregroundStyle(palette.muted)
            }
            if showFinder {
                Button("Выбрать через Finder", action: openFinder)
                    .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
            }
        }
        .multilineTextAlignment(.center)
        .padding(11)

        return ViewThatFits(in: .vertical) {
            contents.fixedSize(horizontal: false, vertical: true)
            ScrollView { contents.frame(maxWidth: .infinity) }
        }
    }

    private var selectionCount: Int { model.selection.count + gallerySelection.count }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("Выбрано \(selectionCount)")
                .font(DiaryTypography.text(12, weight: .semibold).monospacedDigit())
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("photoPickerCount")
            if selectionCount > 0 {
                Button {
                    model.clearSelection()
                    gallerySelection.removeAll()
                } label: {
                    DiaryGlyph(.close).stroke(lineWidth: 1.25).frame(width: 13, height: 13)
                }
                .buttonStyle(PickerRowStyle(palette: palette, selected: false))
                .accessibilityLabel("Снять выбор")
                .help("Снять выбор")
            }
            Spacer(minLength: 0)
            Button("Отмена", action: onCancel)
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .secondary))
                .keyboardShortcut(.cancelAction)
            Button("Добавить фото") {
                onImport(model.sortedSelection.map(ImportSource.file) + gallerySelection.map(ImportSource.gallery))
            }
                .buttonStyle(DiaryButtonStyle(palette: palette, kind: .primary))
                .disabled(selectionCount == 0)
                .accessibilityIdentifier("photoPickerImport")
        }
    }

    private var directoryName: String {
        Self.locations.first { $0.url.path == model.directory.path }?.name
            ?? (model.directory.path == "/" ? "Этот Mac" : model.directory.lastPathComponent)
    }

    private func activate(_ item: PhotoPickerItem) {
        if item.isDirectory {
            model.navigate(to: item.url)
            focus = .search
        } else {
            model.toggle(item.url)
        }
    }

    private func moveFocus(from item: PhotoPickerItem, by step: Int, reader: ScrollViewProxy) -> KeyPress.Result {
        guard let index = model.items.firstIndex(where: { $0.id == item.id }) else { return .ignored }
        let target = index + step
        if target < 0 {
            focus = .search
        } else if model.items.indices.contains(target) {
            let id = model.items[target].id
            reader.scrollTo(id)
            focus = .row(id)
        }
        return .handled
    }

    private func openFinder() {
        let panel = NSOpenPanel()
        panel.title = "Добавить фотографии"
        panel.prompt = "Добавить"
        panel.directoryURL = model.directory
        panel.allowedContentTypes = [.heic, .heif, .jpeg, .png]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let complete: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            let selected = model.sortedSelection
            let urls = selected + panel.urls.filter { !model.selection.contains($0) }
            if !urls.isEmpty { onImport(urls.map(ImportSource.file) + gallerySelection.map(ImportSource.gallery)) }
        }
        if let window = NSApplication.shared.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: complete)
        } else {
            panel.begin(completionHandler: complete)
        }
    }

    private enum Focus: Hashable {
        case search
        case row(URL)
    }

    private struct Location: Identifiable {
        let name: String
        let url: URL
        var id: String { name }
    }

    private static let locations: [Location] = {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        let places: [(String, FileManager.SearchPathDirectory, String)] = [
            ("Рабочий стол", .desktopDirectory, "Desktop"),
            ("Документы", .documentDirectory, "Documents"),
            ("Загрузки", .downloadsDirectory, "Downloads"),
        ]
        return places.map { name, searchPath, fallback in
            Location(name: name, url: manager.urls(for: searchPath, in: .userDomainMask).first
                     ?? home.appending(path: fallback, directoryHint: .isDirectory))
        }
    }()
}

private struct PickerItemLabel: View {
    let item: PhotoPickerItem
    let palette: DiaryPalette
    let selected: Bool

    @State private var preview: CGImage?

    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(palette.surface)
                if let preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFill()
                } else {
                    DiaryGlyph(item.isDirectory ? .folder : .photo)
                        .stroke(lineWidth: 1.3).frame(width: 16, height: 16)
                        .foregroundStyle(palette.muted)
                }
            }
            .frame(width: 34, height: 30)
            .clipShape(.rect(cornerRadius: 5))
            .accessibilityHidden(true)

            Text(item.name)
                .font(DiaryTypography.text(13, weight: selected || item.isDirectory ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if selected {
                DiaryGlyph(.check).stroke(lineWidth: 1.5).frame(width: 15, height: 15)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 36)
        .help(item.name)
        .task {
            guard !item.isDirectory else { return }
            let url = item.url
            let operation = Task.detached(priority: .utility) { PhotoPickerPreview.make(from: url) }
            let image = await withTaskCancellationHandler {
                await operation.value
            } onCancel: {
                operation.cancel()
            }
            if !Task.isCancelled { preview = image }
        }
        .onDisappear { preview = nil }
    }
}

private struct PickerRowStyle: ButtonStyle {
    let palette: DiaryPalette
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        configuration.label
            .foregroundStyle(selected ? palette.accent : palette.ink)
            .background(palette.accent.opacity(configuration.isPressed ? 0.12 : 0), in: shape)
            .contentShape(shape)
    }
}
