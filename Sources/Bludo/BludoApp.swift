import SwiftUI

@main
struct BludoApp: App {
    private let library = PhotoLibrary()

    var body: some Scene {
        Window("Блюдо", id: "diary") {
            DiaryView(library: library)
                .frame(minWidth: 390, minHeight: 420)
        }
        .defaultSize(width: 760, height: 800)
        .windowStyle(.hiddenTitleBar)
    }
}
