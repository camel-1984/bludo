import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Bludo

struct PhotoLibraryTests {
    @Test(arguments: [UTType.jpeg, .png, .heic, .heif])
    func originalsSurviveSourceDeletion(_ type: UTType) async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let fileExtension = try #require(type.preferredFilenameExtension)
        let source = try fixture.writeImage(named: "снимок.\(fileExtension)", type: type)
        let original = try Data(contentsOf: source)
        let before = Date.now

        let imported = try await fixture.library.importPhoto(from: source)

        #expect(imported.addedAt >= before && imported.addedAt <= Date.now)
        #expect(imported.caption == nil)
        #expect(imported.filename == "photo.\(type == .jpeg ? "jpg" : fileExtension)")
        try FileManager.default.removeItem(at: source)

        let reopened = PhotoLibrary(folder: fixture.library.folder)
        let entries = try await reopened.load()
        #expect(entries.map(\.id) == [imported.id])
        #expect(entries.first?.addedAt == imported.addedAt)
        let saved = reopened.photoURL(for: imported)
        #expect(try Data(contentsOf: saved) == original)
        let preview = try #require(PhotoImage.thumbnail(at: saved))
        #expect(preview.width == 240 && preview.height == 128)
    }

    @Test
    func previewAppliesOrientationAndLimitsSize() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "vertical.jpg", type: .jpeg,
                                            orientation: .right, width: 2400, height: 1200)
        let imported = try await fixture.library.importPhoto(from: source)
        let preview = try #require(PhotoImage.thumbnail(at: fixture.library.photoURL(for: imported)))
        #expect(preview.width == 900 && preview.height == 1800)
    }

    @Test
    func failedPhotoDoesNotBlockOtherImports() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let valid = try fixture.writeImage(named: "valid.png", type: .png)
        let unsupported = try fixture.writeImage(named: "unsupported.gif", type: .gif)
        let broken = fixture.folder.appending(path: "broken.jpg")
        try Data("broken JPEG".utf8).write(to: broken)
        let first = try await fixture.library.importPhoto(from: valid)

        await #expect(throws: PhotoImportError.unreadableImage) {
            try await fixture.library.importPhoto(from: broken)
        }
        await #expect(throws: PhotoImportError.unsupportedFormat) {
            try await fixture.library.importPhoto(from: unsupported)
        }

        let second = try await fixture.library.importPhoto(from: valid)
        let entries = try await fixture.library.load()
        #expect(Set(entries.map(\.id)) == [first.id, second.id])
        let paths = try FileManager.default.contentsOfDirectory(atPath: fixture.library.folder.path)
        #expect(Set(paths) == [first.id.uuidString, second.id.uuidString])
    }

    @Test
    func loadingSkipsDamagedAndUnfinishedEntries() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "original.jpg", type: .jpeg)
        let valid = try await fixture.library.importPhoto(from: source)
        let unreadable = try await fixture.library.importPhoto(from: source)
        let missing = try await fixture.library.importPhoto(from: source)
        let brokenMetadata = try await fixture.library.importPhoto(from: source)
        let unfinished = try await fixture.library.importPhoto(from: source)

        try Data("corrupted image".utf8).write(to: fixture.library.photoURL(for: unreadable))
        try FileManager.default.removeItem(at: fixture.library.photoURL(for: missing))
        try Data("{".utf8).write(to: fixture.metadata(for: brokenMetadata))
        try FileManager.default.moveItem(
            at: fixture.metadata(for: unfinished).deletingLastPathComponent(),
            to: fixture.library.folder.appending(path: ".\(unfinished.id.uuidString).import")
        )

        let reopened = PhotoLibrary(folder: fixture.library.folder)
        let entries = try await reopened.load()
        #expect(entries.map(\.id) == [valid.id])
    }

    @Test
    func captionsAreTrimmedPersistedAndClearable() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "original.jpg", type: .jpeg)
        let entry = try await fixture.library.importPhoto(from: source)

        let edited = try await fixture.library.updateCaption(for: entry.id, to: "  Борщ\n")
        #expect(edited.caption == "Борщ")
        #expect(edited.addedAt == entry.addedAt)
        #expect(edited.filename == entry.filename)
        let reopened = PhotoLibrary(folder: fixture.library.folder)
        let reloaded = try await reopened.load()
        #expect(reloaded.first?.caption == "Борщ")

        _ = try await reopened.updateCaption(for: entry.id, to: " \t\n")
        let cleared = try await PhotoLibrary(folder: fixture.library.folder).load()
        #expect(cleared.count == 1)
        #expect(cleared.first?.caption == nil)
    }

    @Test
    func editingDatePersistsAndReordersTheDiary() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "date.png", type: .png)
        let first = try await fixture.library.importPhoto(from: source)
        let second = try await fixture.library.importPhoto(from: source)
        let calendar = Calendar(identifier: .gregorian)
        let baseline = try #require(calendar.date(from: DateComponents(year: 2024, month: 12, day: 6, hour: 14)))
        let leapDay = try #require(PhotoDate.replacingDayAndMonth(of: baseline, with: "29.02"))

        #expect(leapDay.formatted(PhotoDate.shortFormat) == "29.02")
        #expect(calendar.component(.year, from: leapDay) == 2024)
        #expect(calendar.component(.hour, from: leapDay) == 14)
        #expect(PhotoDate.replacingDayAndMonth(of: baseline, with: "06.12") == baseline)
        #expect(PhotoDate.replacingDayAndMonth(of: baseline, with: "31.04") == nil)
        #expect(PhotoDate.replacingDayAndMonth(of: baseline, with: "6.12") == nil)

        _ = try await fixture.library.updateCaption(for: second.id, to: "Щи", date: leapDay)
        _ = try await fixture.library.updateCaption(for: first.id, to: "", date: baseline)
        let entries = try await PhotoLibrary(folder: fixture.library.folder).load()
        #expect(entries.map(\.id) == [first.id, second.id])
        #expect(entries.last?.addedAt == leapDay)
        #expect(entries.last?.caption == "Щи")
    }

    @Test
    func deletingMovesOnlyTheDiaryCopyToTrash() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "original.png", type: .png)
        let removed = try await fixture.library.importPhoto(from: source)
        let kept = try await fixture.library.importPhoto(from: source)
        _ = try await fixture.library.updateCaption(for: removed.id, to: "Щи")
        let original = try Data(contentsOf: source)

        let trashed = try #require(try await fixture.library.trashPhoto(removed.id))
        defer { try? FileManager.default.removeItem(at: trashed) }
        let reopened = PhotoLibrary(folder: fixture.library.folder)
        let remaining = try await reopened.load()
        #expect(remaining.map(\.id) == [kept.id])
        #expect(try Data(contentsOf: source) == original)
        #expect(try Data(contentsOf: trashed.appending(path: removed.filename)) == original)

        let formerFolder = fixture.library.photoURL(for: removed).deletingLastPathComponent()
        try FileManager.default.moveItem(at: trashed, to: formerFolder)
        let restored = try await reopened.load()
        #expect(restored.first { $0.id == removed.id }?.caption == "Щи")
    }

    @Test
    func newestEntriesLeadAndTiesKeepTheirOrder() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.remove() }
        let source = try fixture.writeImage(named: "original.jpg", type: .jpeg)
        let first = try await fixture.library.importPhoto(from: source)
        let second = try await fixture.library.importPhoto(from: source)
        let third = try await fixture.library.importPhoto(from: source)
        try fixture.setTimestamp(100, for: first)
        try fixture.setTimestamp(200, for: second)
        try fixture.setTimestamp(200, for: third)

        let expected = [second.id, third.id].sorted { $0.uuidString < $1.uuidString } + [first.id]
        let entries = try await fixture.library.load()
        let reopened = try await PhotoLibrary(folder: fixture.library.folder).load()
        #expect(entries.map(\.id) == expected)
        #expect(reopened.map(\.id) == expected)
    }
}

private struct LibraryFixture {
    let folder: URL
    let library: PhotoLibrary

    init() throws {
        folder = URL.temporaryDirectory.appending(path: "BludoTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        library = PhotoLibrary(folder: folder.appending(path: "Entries"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    func metadata(for entry: PhotoEntry) -> URL {
        library.photoURL(for: entry).deletingLastPathComponent().appending(path: "metadata.json")
    }

    func setTimestamp(_ timestamp: TimeInterval, for entry: PhotoEntry) throws {
        let url = metadata(for: entry)
        var fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        fields["addedAt"] = timestamp
        try JSONSerialization.data(withJSONObject: fields).write(to: url)
    }

    func writeImage(named filename: String, type: UTType, orientation: CGImagePropertyOrientation = .up,
                    width: Int = 240, height: Int = 128) throws -> URL {
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 0.4, green: 0.1, blue: 0.1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(ctx.makeImage())
        let url = folder.appending(path: filename)
        let encoderType = type == .heif ? UTType.heic : type
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, encoderType.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        if type == .heif {
            try useGenericHEIFBrand(at: url)
        }
        return url
    }

    private func useGenericHEIFBrand(at url: URL) throws {
        var data = try Data(contentsOf: url)
        let boxSize = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        try #require(boxSize >= 16 && boxSize <= data.count && boxSize.isMultiple(of: 4))
        try #require(data[4..<8].elementsEqual("ftyp".utf8))
        data.replaceSubrange(8..<12, with: "mif1".utf8)
        for offset in stride(from: 16, to: boxSize, by: 4) {
            let range = offset..<(offset + 4)
            if data[range].elementsEqual("heic".utf8) {
                data.replaceSubrange(range, with: "mif1".utf8)
            }
        }
        try data.write(to: url)
    }
}
