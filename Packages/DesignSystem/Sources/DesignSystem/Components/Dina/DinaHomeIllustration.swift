import SwiftUI

/// The five owner-approved Dina V180 home illustrations, in their original sequence.
public struct DinaHomeIllustration: View {
    public enum Pose: String, CaseIterable, Sendable {
        case wave = "dinaV180Wave"
        case coffee = "dinaV180Coffee"
        case owl = "dinaV180Owl"
        case think = "dinaV180Think"
        case cheer = "dinaV180Cheer"
    }

    @Environment(\.colorScheme) private var colorScheme
    private let pose: Pose
    private let size: CGFloat

    public init(_ pose: Pose, size: CGFloat) {
        self.pose = pose
        self.size = size
    }

    public var body: some View {
        Image(pose.rawValue, bundle: .module)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: colorScheme == .dark ? 24 : 0))
            .blendMode(colorScheme == .dark ? .normal : .multiply)
            .accessibilityHidden(true)
    }
}
