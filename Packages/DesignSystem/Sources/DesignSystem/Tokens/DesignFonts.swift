import CoreGraphics
import CoreText
import Foundation
import SwiftUI

public enum DesignFontFamily: String, Sendable, Equatable, CaseIterable {
    case poppins
    case mulish
    case splineSansMono
    case cairo
}

public enum DesignFontWeight: Int, Sendable, Equatable, CaseIterable {
    case regular = 400
    case semibold = 600
    case bold = 700
    case extraBold = 800
}

public struct DesignFontFace: Sendable, Equatable {
    public let family: DesignFontFamily
    public let weight: DesignFontWeight
    public let fileName: String
    public let postScriptName: String

    public init(
        family: DesignFontFamily,
        weight: DesignFontWeight,
        fileName: String,
        postScriptName: String
    ) {
        self.family = family
        self.weight = weight
        self.fileName = fileName
        self.postScriptName = postScriptName
    }
}

public enum DesignFonts {
    public static let faces: [DesignFontFace] = [
        DesignFontFace(
            family: .cairo,
            weight: .regular,
            fileName: "cairo_400.ttf",
            postScriptName: "Cairo-Regular"
        ),
        DesignFontFace(
            family: .cairo,
            weight: .semibold,
            fileName: "cairo_600.ttf",
            postScriptName: "Cairo-SemiBold"
        ),
        DesignFontFace(
            family: .cairo,
            weight: .bold,
            fileName: "cairo_700.ttf",
            postScriptName: "Cairo-Bold"
        ),
        DesignFontFace(
            family: .cairo,
            weight: .extraBold,
            fileName: "cairo_800.ttf",
            postScriptName: "Cairo-ExtraBold"
        ),
        DesignFontFace(
            family: .mulish,
            weight: .regular,
            fileName: "mulish_400.ttf",
            postScriptName: "Mulish-Regular"
        ),
        DesignFontFace(
            family: .mulish,
            weight: .semibold,
            fileName: "mulish_600.ttf",
            postScriptName: "Mulish-SemiBold"
        ),
        DesignFontFace(
            family: .mulish,
            weight: .bold,
            fileName: "mulish_700.ttf",
            postScriptName: "Mulish-Bold"
        ),
        DesignFontFace(
            family: .mulish,
            weight: .extraBold,
            fileName: "mulish_800.ttf",
            postScriptName: "Mulish-ExtraBold"
        ),
        DesignFontFace(
            family: .poppins,
            weight: .regular,
            fileName: "poppins_400.ttf",
            postScriptName: "Poppins-Regular"
        ),
        DesignFontFace(
            family: .poppins,
            weight: .semibold,
            fileName: "poppins_600.ttf",
            postScriptName: "Poppins-SemiBold"
        ),
        DesignFontFace(
            family: .poppins,
            weight: .bold,
            fileName: "poppins_700.ttf",
            postScriptName: "Poppins-Bold"
        ),
        DesignFontFace(
            family: .poppins,
            weight: .extraBold,
            fileName: "poppins_800.ttf",
            postScriptName: "Poppins-ExtraBold"
        ),
        DesignFontFace(
            family: .splineSansMono,
            weight: .regular,
            fileName: "spline_sans_mono_400.ttf",
            postScriptName: "SplineSansMono-Regular"
        ),
        DesignFontFace(
            family: .splineSansMono,
            weight: .semibold,
            fileName: "spline_sans_mono_600.ttf",
            postScriptName: "SplineSansMono-SemiBold"
        ),
        DesignFontFace(
            family: .splineSansMono,
            weight: .bold,
            fileName: "spline_sans_mono_700.ttf",
            postScriptName: "SplineSansMono-Bold"
        ),
    ]

    public static let bundledFileNames: [String] = faces.map(\.fileName)

    public static func registerAll() {
        for url in bundledFontURLs() {
            register(url: url)
        }
    }

    public static func bundledFontURLs() -> [URL] {
        var urls: [URL] = []
        let subdirectories: [String?] = [nil, "Fonts", "Resources/Fonts"]
        for subdirectory in subdirectories {
            if let found = Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: subdirectory) {
                urls.append(contentsOf: found)
            }
        }
        var unique: [String: URL] = [:]
        for url in urls {
            unique[url.lastPathComponent] = url
        }
        return unique.values.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static func face(family: DesignFontFamily, weight: DesignFontWeight) -> DesignFontFace? {
        faces.first { face in
            face.family == family && face.weight == weight
        }
    }

    public static func postScriptName(family: DesignFontFamily, weight: DesignFontWeight) -> String {
        if family == .splineSansMono, weight == .extraBold {
            return face(family: family, weight: .bold)?.postScriptName ?? "SplineSansMono-Bold"
        }
        if let match = face(family: family, weight: weight) {
            return match.postScriptName
        }
        if let regular = face(family: family, weight: .regular) {
            return regular.postScriptName
        }
        return "Poppins-Regular"
    }

    public static func font(
        family: DesignFontFamily,
        weight: DesignFontWeight,
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle
    ) -> Font {
        registerAll()
        return Font.custom(postScriptName(family: family, weight: weight), size: size, relativeTo: textStyle)
    }

    public static func resolvedPostScriptName(_ name: String) -> String? {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        let resolved = CTFontCopyPostScriptName(font) as String
        if resolved == name {
            return resolved
        }
        return nil
    }

    public static func graphicsFont(at url: URL) -> CGFont? {
        guard let provider = CGDataProvider(url: url as CFURL) else {
            return nil
        }
        return CGFont(provider)
    }

    private static func register(url: URL) {
        var error: Unmanaged<CFError>?
        let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        if registered {
            return
        }
        guard let cfError = error?.takeRetainedValue() else {
            return
        }
        if CFErrorGetCode(cfError) == CTFontManagerError.alreadyRegistered.rawValue {
            return
        }
    }
}
