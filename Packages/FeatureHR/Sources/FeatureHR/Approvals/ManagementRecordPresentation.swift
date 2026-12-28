/// Decorative initials only; row labels always use the full canonical name.
enum ManagementRecordPresentation {
    static func initials(_ name: String) -> String {
        String(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first))
    }
}
