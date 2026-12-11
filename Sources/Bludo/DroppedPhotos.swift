import Foundation
import UniformTypeIdentifiers

enum ImportSource {
    case file(URL)
    case gallery(String)
    case incoming(AsyncStream<URL?>, String)

    static func drop(_ provider: NSItemProvider) -> Self {
        let (stream, continuation) = AsyncStream<URL?>.makeStream()
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            switch item {
            case let file as URL:
                continuation.yield(file)
            case let data as Data where !data.isEmpty:
                continuation.yield(URL(dataRepresentation: data, relativeTo: nil))
            default:
                continuation.yield(nil)
            }
            continuation.finish()
        }
        return .incoming(stream, provider.suggestedName ?? "Файл")
    }

    func resolve() async -> (URL?, String) {
        let candidate: URL?
        let suggestedName: String
        switch self {
        case .gallery(let identifier):
            return await GalleryImport.resolve(identifier)
        case .file(let url):
            candidate = url
            suggestedName = "Файл"
        case .incoming(let stream, let name):
            var iterator = stream.makeAsyncIterator()
            candidate = await iterator.next() ?? nil
            suggestedName = name
        }

        guard let candidate, candidate.isFileURL, !candidate.path(percentEncoded: false).isEmpty else {
            return (nil, suggestedName.isEmpty ? "Файл" : suggestedName)
        }
        return (candidate, candidate.lastPathComponent)
    }
}
