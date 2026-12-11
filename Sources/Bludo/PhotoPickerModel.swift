import Foundation
import ImageIO
import Observation

struct PhotoPickerItem: Identifiable, Sendable {
    let url: URL
    let isDirectory: Bool

    var id: URL { url }
    var name: String { url.lastPathComponent }
}

enum PhotoPickerIssue: Error, Sendable {
    case restricted
    case unavailable

    var title: String {
        switch self {
        case .restricted: "Нет доступа к папке"
        case .unavailable: "Не удалось открыть папку"
        }
    }

    var explanation: String {
        switch self {
        case .restricted: "macOS ограничивает доступ к этой папке. Можно выбрать фотографии через Finder."
        case .unavailable: "Папка могла быть перемещена или отключена. Выберите другую папку или откройте файлы через Finder."
        }
    }
}

@MainActor @Observable
final class PhotoPickerModel {
    private(set) var directory: URL
    private(set) var items: [PhotoPickerItem] = []
    private(set) var selection: Set<URL> = []
    private(set) var loading = true
    private(set) var filtering = false
    private(set) var issue: PhotoPickerIssue?
    var query = ""

    @ObservationIgnored private var allItems: [PhotoPickerItem] = []
    @ObservationIgnored private var search: Task<Void, Never>?

    init(directory: URL) {
        self.directory = directory
    }

    func navigate(to folder: URL) {
        guard folder != directory else { return }
        search?.cancel()
        filtering = false
        allItems = []
        items = []
        issue = nil
        loading = true
        query = ""
        directory = folder
    }

    func load() async {
        let folder = directory
        let operation = Task.detached(priority: .userInitiated) { Result { try Self.read(folder) } }
        let result = await withTaskCancellationHandler {
            await operation.value
        } onCancel: {
            operation.cancel()
        }
        guard !Task.isCancelled, directory == folder else { return }
        loading = false
        switch result {
        case .success(let contents):
            allItems = contents
            filter()
        case .failure(let error):
            issue = error as? PhotoPickerIssue ?? .unavailable
        }
    }

    func filter() {
        search?.cancel()
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let contents = allItems
        guard !value.isEmpty else {
            items = contents
            filtering = false
            return
        }

        filtering = true
        search = Task {
            let operation = Task.detached(priority: .userInitiated) {
                contents.filter { !Task.isCancelled && $0.name.localizedStandardContains(value) }
            }
            let matches = await withTaskCancellationHandler {
                await operation.value
            } onCancel: {
                operation.cancel()
            }
            guard !Task.isCancelled else { return }
            items = matches
            filtering = false
        }
    }

    func toggle(_ url: URL) {
        if selection.contains(url) {
            selection.remove(url)
        } else {
            selection.insert(url)
        }
    }

    func selectVisiblePhotos() {
        selection.formUnion(items.lazy.filter { !$0.isDirectory }.map(\.url))
    }

    func clearSelection() {
        selection.removeAll()
    }

    var sortedSelection: [URL] {
        selection.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private nonisolated static func read(_ directory: URL) throws -> [PhotoPickerItem] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isRegularFileKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
            )
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw PhotoPickerIssue.restricted
        } catch {
            throw PhotoPickerIssue.unavailable
        }

        let supported = ["heic", "heif", "jpeg", "jpg", "png", "jpe", "hif"]
        return urls.compactMap { url in
            guard !Task.isCancelled, let values = try? url.resourceValues(forKeys: keys) else { return nil }
            if values.isDirectory == true && values.isPackage != true {
                return PhotoPickerItem(url: url, isDirectory: true)
            }
            if values.isRegularFile == true && supported.contains(url.pathExtension.lowercased()) {
                return PhotoPickerItem(url: url, isDirectory: false)
            }
            return nil
        }.sorted { first, second in
            if first.isDirectory != second.isDirectory { return first.isDirectory }
            let comparison = first.name.localizedStandardCompare(second.name)
            if comparison == .orderedSame { return first.name < second.name }
            return comparison == .orderedAscending
        }
    }
}

enum PhotoPickerPreview {
    static func make(from url: URL) -> CGImage? {
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }

        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 88,
        ] as CFDictionary)
    }
}
