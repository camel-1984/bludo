import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PhotoEntry: Codable, Identifiable, Sendable {
    let id: UUID
    var caption: String?
    var addedAt: Date
    let filename: String
    var previewAspectRatio = 1.0

    private enum CodingKeys: String, CodingKey {
        case id, caption, addedAt, filename
    }

    static func newestFirst(_ left: Self, _ right: Self) -> Bool {
        if left.addedAt == right.addedAt {
            return left.id.uuidString < right.id.uuidString
        }
        return left.addedAt > right.addedAt
    }
}

enum PhotoDate {
    static let shortFormat = Date.VerbatimFormatStyle(
        format: "\(day: .twoDigits).\(month: .twoDigits)",
        locale: Locale(identifier: "ru_RU"),
        timeZone: .autoupdatingCurrent,
        calendar: Calendar(identifier: .gregorian)
    )

    static func replacingDayAndMonth(of date: Date, with text: String) -> Date? {
        guard let match = text.wholeMatch(of: /([0-9]{2})\.([0-9]{2})/),
              let day = Int(match.1), let month = Int(match.2) else { return nil }
        if text == date.formatted(shortFormat) { return date }

        let calendar = Calendar(identifier: .gregorian)
        var components = calendar.dateComponents([.year, .hour, .minute, .second, .nanosecond], from: date)
        components.day = day
        components.month = month
        guard let result = calendar.date(from: components),
              calendar.component(.day, from: result) == day,
              calendar.component(.month, from: result) == month else { return nil }
        return result
    }
}

enum PhotoImportError: LocalizedError, Equatable {
    case unsupportedFormat
    case unreadableImage
    case cannotCopy
    case cannotSave

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "Поддерживаются только HEIC/HEIF, JPEG и PNG."
        case .unreadableImage: "Не удалось прочитать снимок."
        case .cannotCopy: "Не удалось скопировать файл. Проверьте, что он доступен в Finder."
        case .cannotSave: "Не удалось сохранить снимок в фотодневнике. Проверьте доступ и место на диске."
        }
    }
}

actor PhotoLibrary {
    static let defaultFolder = URL.applicationSupportDirectory
        .appending(path: "Bludo", directoryHint: .isDirectory)
        .appending(path: "Entries", directoryHint: .isDirectory)

    nonisolated let folder: URL
    private let files = FileManager.default

    init(folder: URL = PhotoLibrary.defaultFolder) {
        self.folder = folder
    }

    func load() throws -> [PhotoEntry] {
        try prepareFolder()
        let directories = try files.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return directories.compactMap { directory in
            guard let id = UUID(uuidString: directory.lastPathComponent),
                  var entry = try? readEntry(in: directory),
                  entry.id == id,
                  directory.lastPathComponent == id.uuidString,
                  !entry.filename.isEmpty,
                  entry.filename != ".", entry.filename != "..",
                  !entry.filename.contains("/"),
                  let aspectRatio = PhotoImage.availableAspectRatio(at: photoURL(for: entry))
            else { return nil }
            entry.previewAspectRatio = aspectRatio
            return entry
        }.sorted(by: PhotoEntry.newestFirst)
    }

    func importPhoto(from source: URL) throws -> PhotoEntry {
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }

        let id = UUID()
        let staging = folder.appending(path: ".\(id.uuidString).import", directoryHint: .isDirectory)
        do {
            try prepareFolder()
            try files.createDirectory(at: staging, withIntermediateDirectories: false)
        } catch {
            throw PhotoImportError.cannotSave
        }
        defer { try? files.removeItem(at: staging) }

        guard (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw PhotoImportError.cannotCopy
        }

        let copy = staging.appending(path: "original", directoryHint: .notDirectory)
        do {
            try files.copyItem(at: source, to: copy)
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw PhotoImportError.cannotSave
        } catch {
            throw PhotoImportError.cannotCopy
        }

        let photo = try PhotoImage.validate(copy)
        let entry = PhotoEntry(id: id, caption: nil, addedAt: .now,
                               filename: "photo.\(photo.fileExtension)", previewAspectRatio: photo.aspectRatio)
        do {
            try files.moveItem(at: copy, to: staging.appending(path: entry.filename))
            try writeEntry(entry, to: staging)
            try files.moveItem(at: staging, to: directory(for: entry.id))
        } catch {
            throw PhotoImportError.cannotSave
        }
        return entry
    }

    func updateCaption(for id: UUID, to caption: String, date: Date? = nil) throws -> PhotoEntry {
        let directory = directory(for: id)
        var entry = try readEntry(in: directory)
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.caption = trimmed.isEmpty ? nil : trimmed
        if let date { entry.addedAt = date }
        try writeEntry(entry, to: directory)
        return entry
    }

    @discardableResult
    func trashPhoto(_ id: UUID) throws -> URL? {
        var trashed: NSURL?
        try files.trashItem(at: directory(for: id), resultingItemURL: &trashed)
        return trashed as URL?
    }

    nonisolated func photoURL(for entry: PhotoEntry) -> URL {
        directory(for: entry.id).appending(path: entry.filename, directoryHint: .notDirectory)
    }

    private nonisolated func directory(for id: UUID) -> URL {
        folder.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func prepareFolder() throws {
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func readEntry(in directory: URL) throws -> PhotoEntry {
        let data = try Data(contentsOf: directory.appending(path: "metadata.json"))
        return try JSONDecoder().decode(PhotoEntry.self, from: data)
    }

    private func writeEntry(_ entry: PhotoEntry, to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(entry)
        try data.write(to: directory.appending(path: "metadata.json"), options: .atomic)
    }
}

enum PhotoImage {
    static func validate(_ url: URL) throws -> (fileExtension: String, aspectRatio: Double) {
        guard let source = open(url), let identifier = CGImageSourceGetType(source) else {
            throw PhotoImportError.unreadableImage
        }

        guard let fileExtension = fileExtension(for: identifier as String) else {
            throw PhotoImportError.unsupportedFormat
        }

        guard let preview = thumbnail(source, maxSize: 256) else {
            throw PhotoImportError.unreadableImage
        }
        return (fileExtension, aspectRatio(of: source) ?? Double(preview.width) / Double(preview.height))
    }

    static func thumbnail(at url: URL) -> CGImage? {
        guard let source = open(url) else { return nil }
        return thumbnail(source, maxSize: 1800)
    }

    static func availableAspectRatio(at url: URL) -> Double? {
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let source = open(url),
              let identifier = CGImageSourceGetType(source),
              fileExtension(for: identifier as String) != nil,
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatus(source) == .statusComplete
        else { return nil }
        return aspectRatio(of: source) ?? 1
    }

    private static func aspectRatio(of source: CGImageSource) -> Double? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Double,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Double,
              width > 0, height > 0
        else { return nil }
        let orientation = properties[kCGImagePropertyOrientation as String] as? Int ?? 1
        return (5...8).contains(orientation) ? height / width : width / height
    }

    private static func fileExtension(for identifier: String) -> String? {
        switch identifier {
        case UTType.jpeg.identifier: "jpg"
        case UTType.png.identifier: "png"
        case UTType.heic.identifier: "heic"
        case UTType.heif.identifier: "heif"
        default: nil
        }
    }

    private static func open(_ url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func thumbnail(_ source: CGImageSource, maxSize: Int) -> CGImage? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let preview = CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ] as CFDictionary),
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else { return nil }
        return preview
    }
}
