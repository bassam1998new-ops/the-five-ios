import Foundation

/// Private files that exist only while a page shows or shares them. The app clears them at launch and on
/// sign-out too, for the case where it was stopped while one was open.
public enum PrivateCopies {
    public static func removeAll() {
        PayrollExportFile.remove()
        PayslipFileCopy.remove()
        ProofVideoCopy.remove()
        PrivateProofCopies.removeAll()
        DocumentPreviewFile.removeAll()
        CandidateCVLegacyCopies.removeAll()
    }
}
