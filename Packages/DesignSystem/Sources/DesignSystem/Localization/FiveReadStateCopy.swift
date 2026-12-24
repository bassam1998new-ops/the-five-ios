/// Copy for the semantic state decided by the authorized data reader, not by the view.
/// An incomplete, failed or denied read must never be represented as verifiedZero or empty.
public enum FiveReadState: String, CaseIterable, Sendable {
    case loading
    case empty
    case verifiedZero
    case partial
    case offline
    case unavailable
    case denied
    case readOnly

    public func copy(language: FiveAppLanguage) -> FiveReadStateCopy {
        FiveReadStateCopy(
            title: FiveLocalization.text("state.\(rawValue).title", language: language),
            detail: FiveLocalization.text("state.\(rawValue).detail", language: language),
            retryTitle: self == .unavailable ? FiveLocalization.text("common.retry", language: language) : nil
        )
    }
}

/// A retry label is optional. Render a control only when a real callback is also available.
public struct FiveReadStateCopy: Sendable {
    public let title: String
    public let detail: String
    public let retryTitle: String?
}
