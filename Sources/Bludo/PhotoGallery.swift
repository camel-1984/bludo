import AppKit
import Photos
import SwiftUI

struct PhotoGallery: View {
    let palette: DiaryPalette
    @Binding var selection: [String]

    @State private var assets: PHFetchResult<PHAsset>?
    @State private var denied = false
    @State private var windowActive = true

    var body: some View {
        Group {
            if denied {
                VStack(spacing: 7) {
                    DiaryGlyph(.photo).stroke(lineWidth: 1.3).frame(width: 25, height: 25)
                        .accessibilityHidden(true)
                    Text("Нет доступа к медиатеке")
                        .font(DiaryTypography.text(15, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("Разрешите доступ для «Блюда» в настройках macOS: Конфиденциальность и безопасность → Фото.")
                        .font(DiaryTypography.text(12))
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            } else if let assets {
                if assets.count == 0 {
                    Text("В медиатеке нет доступных фотографий")
                        .font(DiaryTypography.text(14))
                        .padding(16)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 87), spacing: 8)], spacing: 8) {
                            ForEach(0..<assets.count, id: \.self) { index in
                                let asset = assets.object(at: index)
                                let id = asset.localIdentifier
                                GalleryTile(asset: asset, index: index, palette: palette, selected: selection.contains(id)) {
                                    if let selectedIndex = selection.firstIndex(of: id) {
                                        selection.remove(at: selectedIndex)
                                    } else {
                                        selection.append(id)
                                    }
                                }
                                .id(id)
                            }
                        }
                        .padding(8)
                    }
                    .scrollIndicators(.never)
                }
            } else {
                Text("Открываем медиатеку…")
                    .font(DiaryTypography.text(14))
                    .padding(16)
            }
        }
        .foregroundStyle(palette.muted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.paper.opacity(0.47), in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(palette.edge).allowsHitTesting(false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            windowActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            windowActive = false
        }
        .task(id: windowActive) {
            guard windowActive else { return }
            var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .notDetermined {
                status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
            guard !Task.isCancelled else { return }
            denied = status != .authorized && status != .limited
            if denied {
                assets = nil
            } else {
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                assets = PHAsset.fetchAssets(with: .image, options: options)
            }
        }
        .accessibilityIdentifier("photoGallery")
    }
}

private struct GalleryTile: View {
    let asset: PHAsset
    let index: Int
    let palette: DiaryPalette
    let selected: Bool
    let toggle: () -> Void

    @State private var preview: CGImage?
    @State private var request: PHImageRequestID?

    var body: some View {
        Button(action: toggle) {
            palette.surface
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let preview {
                        Image(decorative: preview, scale: 1).resizable().scaledToFill()
                    } else {
                        DiaryGlyph(.photo).stroke(lineWidth: 1.3).frame(width: 20, height: 20)
                            .foregroundStyle(palette.muted)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected ? palette.accent : palette.edge, lineWidth: selected ? 2 : 1)
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        DiaryGlyph(.check).stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .frame(width: 12, height: 12)
                            .padding(5)
                            .background(palette.button, in: .circle)
                            .padding(5)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(asset.creationDate?.formatted(date: .abbreviated, time: .shortened)
                            ?? "Фотография \(index + 1)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onAppear {
            guard preview == nil, request == nil else { return }
            let options = PHImageRequestOptions()
            options.version = .original
            options.deliveryMode = .opportunistic
            request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 260, height: 260),
                                                           contentMode: .aspectFill, options: options) { image, _ in
                guard let pixels = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                Task { @MainActor in
                    guard request != nil else { return }
                    preview = pixels
                }
            }
        }
        .onDisappear {
            if let request { PHImageManager.default().cancelImageRequest(request) }
            request = nil
            preview = nil
        }
    }
}

enum GalleryImport {
    static func resolve(_ identifier: String) async -> (URL?, String) {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject,
              let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .photo })
        else { return (nil, "Фотография из галереи") }

        let folder = URL.temporaryDirectory.appending(path: "Bludo-\(UUID().uuidString)", directoryHint: .isDirectory)
        let name = (resource.originalFilename as NSString).lastPathComponent
        let filename = name.isEmpty || name == "." || name == ".." ? "Фотография" : name
        let file = folder.appending(path: filename, directoryHint: .notDirectory)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options)
            return (file, filename)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return (nil, filename)
        }
    }
}
