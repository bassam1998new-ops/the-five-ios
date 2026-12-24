import DesignSystem

/// Scoped review copy; the production catalog integration awaits the typed Dina feature contract.
enum DinaWorkspaceLabel: CaseIterable, Hashable, Sendable {
    case title, chat, files, approvals, fixture, reviewOnly, receivedHistory, receivedThread, receivedFiles,
         receivedApprovals
    case search, noMatch, noHistory, noMessages, noFiles, noApprovals, noSelection, backToHistory
    case loading, denied, unavailable, retry, localDraft, compose, attachmentUnavailable, voiceUnavailable,
         sendUnavailable
    case sourceReported, metadataOnly, recordsOnly, unnamed, temporaryUnavailable, refresh

    private static let translations: [Self: (String, String)] = [
        .title: ("Dina", "دينا"),
        .chat: ("Chats", "المحادثات"),
        .files: ("Files", "الملفات"),
        .approvals: ("Approvals", "الموافقات"),
        .fixture: ("Synthetic review only", "معاينة تجريبية فقط"),
        .reviewOnly: ("No live Dina connection", "دينا غير متصلة حالياً"),
        .receivedHistory: (
            "Only received chats; older chats may be missing.",
            "المحادثات المستلمة فقط؛ قد لا تظهر المحادثات الأقدم."
        ),
        .receivedThread: (
            "Only received messages; full history is not verified.",
            "الرسائل المستلمة فقط؛ لم يتم التحقق من السجل الكامل."
        ),
        .receivedFiles: (
            "Received file metadata only; access and contents are not verified.",
            "بيانات الملفات المستلمة فقط؛ لم يتم التحقق من الوصول أو المحتوى."
        ),
        .receivedApprovals: (
            "Received review records, not confirmed decisions or action receipts.",
            "سجلات المراجعة المستلمة وليست قرارات مؤكدة أو إيصالات تنفيذ."
        ),
        .search: ("Search received chats", "بحث في المحادثات المستلمة"),
        .noMatch: ("No matching received chats", "لا توجد محادثات مستلمة مطابقة"),
        .noHistory: ("No chats were returned", "لم يتم استلام محادثات"),
        .noMessages: ("No messages were returned", "لم يتم استلام رسائل"),
        .noFiles: ("No file metadata was returned", "لم يتم استلام بيانات ملفات"),
        .noApprovals: ("No review records were returned", "لم يتم استلام سجلات مراجعة"),
        .noSelection: ("Select a conversation", "اختر محادثة"),
        .backToHistory: ("Chat history", "سجل المحادثات"),
        .loading: ("Loading", "جارٍ التحميل"),
        .denied: ("Access not permitted", "الوصول غير مصرح به"),
        .unavailable: ("This information is unavailable", "هذه المعلومات غير متاحة"),
        .retry: ("Try again", "حاول مرة أخرى"),
        .localDraft: (
            "Local draft only. Not sent or saved; changing chats clears it.",
            "مسودة محلية فقط. لا تُرسل أو تُحفظ؛ يتم مسحها عند تغيير المحادثة."
        ),
        .compose: ("Type a sample draft", "اكتب مسودة تجريبية"),
        .attachmentUnavailable: ("Attachments unavailable", "المرفقات غير متاحة"),
        .voiceUnavailable: ("Voice unavailable", "الصوت غير متاح"),
        .sendUnavailable: ("Sending is unavailable", "الإرسال غير متاح"),
        .sourceReported: ("Reported state: ", "الحالة الواردة: "),
        .metadataOnly: (
            "Metadata only; opening or downloading is unavailable.",
            "بيانات وصفية فقط؛ فتح الملف أو تنزيله غير متاح."
        ),
        .recordsOnly: ("Review only; actions are unavailable.", "للمراجعة فقط؛ الإجراءات غير متاحة."),
        .unnamed: ("Untitled", "بدون عنوان"),
        .temporaryUnavailable: ("Temporary chats are not connected.", "المحادثات المؤقتة غير متصلة."),
        .refresh: ("Refresh received entries", "تحديث العناصر المستلمة"),
    ]

    func text(_ language: FiveAppLanguage) -> String {
        guard let pair = Self.translations[self] else { return "" }
        return language == .arabic ? pair.1 : pair.0
    }
}
