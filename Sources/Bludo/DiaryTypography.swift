import CoreText
import SwiftUI

enum DiaryTypography {
    enum Weight: String {
        case regular = "Regular"
        case semibold = "SemiBold"
        case bold = "Bold"
    }

    private static let registerFonts: Void = {
        let fonts = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
        for url in fonts {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func display(_ size: CGFloat) -> Font {
        _ = registerFonts
        return .custom("Ponomar-Regular", size: size, relativeTo: .title)
    }

    static func text(_ size: CGFloat, weight: Weight = .regular) -> Font {
        _ = registerFonts
        return .custom("GolosText-\(weight.rawValue)", size: size, relativeTo: .body)
    }
}
