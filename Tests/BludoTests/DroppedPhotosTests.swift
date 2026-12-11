import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Bludo

struct DroppedPhotosTests {
    @Test
    func droppedBatchKeepsBothValidPhotosWhenAnotherIsUnreadable() async throws {
        let folder = URL.temporaryDirectory.appending(path: "BludoDropTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appending(path: "Первое блюдо.png")
        let broken = folder.appending(path: "Битый файл.png")
        let last = folder.appending(path: "Второе блюдо.png")
        try writePNG(at: first, width: 32)
        try Data("сломанный PNG".utf8).write(to: broken)
        try writePNG(at: last, width: 24)

        let type = UTType.fileURL.identifier
        let providers = [
            NSItemProvider(item: first as NSURL, typeIdentifier: type),
            NSItemProvider(item: broken as NSURL, typeIdentifier: type),
            NSItemProvider(item: last.dataRepresentation as NSData, typeIdentifier: type)
        ]
        let sources = providers.map(ImportSource.drop)
        let photos = PhotoLibrary(folder: folder.appending(path: "Entries"))
        let expectedURLs = [first, broken, last]
        var saved: [PhotoEntry] = []
        var rejected: [String] = []

        for (source, expectedURL) in zip(sources, expectedURLs) {
            let (url, filename) = await source.resolve()
            let file = try #require(url)
            #expect(file.path == expectedURL.path)
            #expect(filename == expectedURL.lastPathComponent)
            do {
                saved.append(try await photos.importPhoto(from: file))
            } catch PhotoImportError.unreadableImage {
                rejected.append(filename)
            }
        }

        #expect(rejected == [broken.lastPathComponent])
        #expect(saved.count == 2)
        try FileManager.default.removeItem(at: first)
        try FileManager.default.removeItem(at: last)
        let reopened = try await PhotoLibrary(folder: photos.folder).load()
        #expect(Set(reopened.map(\.id)) == Set(saved.map(\.id)))
        let widths = reopened.compactMap { PhotoImage.thumbnail(at: photos.photoURL(for: $0))?.width }
        #expect(widths.sorted() == [24, 32])
    }

    @Test
    func dropRejectsEmptyAndNonFileURLs() async throws {
        let type = UTType.fileURL.identifier
        let webURL = try #require(URL(string: "https://example.org/food.png"))
        let noPath = try #require(URL(string: "file:"))
        let providers = [
            NSItemProvider(item: webURL as NSURL, typeIdentifier: type),
            NSItemProvider(item: Data() as NSData, typeIdentifier: type),
            NSItemProvider(item: noPath as NSURL, typeIdentifier: type)
        ]
        for provider in providers {
            provider.suggestedName = "Исходный файл"
            let (url, filename) = await ImportSource.drop(provider).resolve()
            #expect(url == nil)
            #expect(filename == "Исходный файл")
        }
    }

    private func writePNG(at url: URL, width: Int) throws {
        let context = try #require(CGContext(data: nil, width: width, height: 20, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.5, green: 0.12, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: 20))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
    }
}
