/// An action beyond opening a page. It comes from the person's permission record, never a role name.
public enum HRCapability: String, Sendable, CaseIterable {
    /// Add a file to another person's record.
    case uploadEmployeeDocuments = "hr.documents.upload"
}
