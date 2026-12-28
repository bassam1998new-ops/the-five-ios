import SwiftUI

/// Dina's picture in a circle. Decoration only: the words next to it carry the meaning.
public struct DinaPortrait: View {
    public enum Pose: String, CaseIterable, Sendable {
        case smiling = "dinaPortrait"
        case waving = "dinaWave"
    }

    private let pose: Pose
    private let size: CGFloat

    public init(_ pose: Pose = .smiling, size: CGFloat) {
        self.pose = pose
        self.size = size
    }

    public var body: some View {
        Image(pose.rawValue, bundle: .module)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.five.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }
}
