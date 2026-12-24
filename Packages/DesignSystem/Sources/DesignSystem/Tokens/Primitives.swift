import SwiftUI

/// Internal raw palette reference from `tokens.json`.
/// Views must use semantic `Color.five.*` tokens instead of these primitive values.
/// Kept as the internal source of truth for primitive hexes; semantic colors load from `Colors.xcassets`.
/// Tests still read this type; it is not part of the public view-styling API.
enum FivePrimitives {
    enum Neutral {
        static let n0 = Color(red: 1, green: 1, blue: 1)
        static let n25 = Color(red: 252 / 255, green: 252 / 255, blue: 252 / 255)
        static let n50 = Color(red: 249 / 255, green: 249 / 255, blue: 247 / 255)
        static let n100 = Color(red: 242 / 255, green: 242 / 255, blue: 244 / 255)
        static let n200 = Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255)
        static let n300 = Color(red: 215 / 255, green: 215 / 255, blue: 217 / 255)
        static let n400 = Color(red: 199 / 255, green: 199 / 255, blue: 204 / 255)
        static let n500 = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
        static let n600 = Color(red: 110 / 255, green: 110 / 255, blue: 115 / 255)
        static let n900 = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
        static let n950 = Color(red: 15 / 255, green: 17 / 255, blue: 21 / 255)
        static let n1000 = Color(red: 0, green: 0, blue: 0)
    }

    enum Brand {
        static let b700 = Color(red: 0 / 255, green: 17 / 255, blue: 168 / 255)
        static let b400 = Color(red: 122 / 255, green: 136 / 255, blue: 255 / 255)
    }

    enum Green {
        static let soft = Color(red: 169 / 255, green: 225 / 255, blue: 176 / 255)
        static let g500 = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
    }

    enum Amber {
        static let a500 = Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
    }

    enum Red {
        static let r500 = Color(red: 229 / 255, green: 72 / 255, blue: 77 / 255)
        static let r700 = Color(red: 215 / 255, green: 0 / 255, blue: 21 / 255)
    }

    enum Teal {
        static let t500 = Color(red: 75 / 255, green: 158 / 255, blue: 135 / 255)
    }
}
