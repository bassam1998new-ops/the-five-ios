#if DEBUG
public enum ComponentsGallerySection: String, Sendable {
    case top
    case cards
    case dina
    case states
    case switcher
    case overview
}

struct GalleryCopy {
    var brand: String
    var buttons: String
    var inputs: String
    var selection: String
    var cards: String
    var dina: String
    var states: String
    var products: String
    var approve: String
    var reject: String
    var secondary: String
    var ghost: String
    var loading: String
    var loadingContent: String
    var lockedHint: String
    var confirm: String
    var notifications: String
    var settings: String
    var name: String
    var search: String
    var mic: String
    var filter: String
    var clear: String
    var decrease: String
    var increase: String
    var leaveType: String
    var annual: String
    var sick: String
    var notes: String
    var reminders: String
    var week: String
    var month: String
    var pending: String
    var approved: String
    var swatch: String
    var leave: String
    var attendance: String
    var profile: String
    var profileHint: String
    var documents: String
    var hq: String
    var clockIn: String
    var employee: String
    var days: String
    var leaveBalance: String
    var period: String
    var basic: String
    var allowance: String
    var dinaHello: String
    var dinaAsk: String
    var promptLeave: String
    var promptPay: String
    var thinking: String
    var askDina: String
    var add: String
    var send: String
    var emptyTitle: String
    var emptySubtitle: String
    var create: String
    var errorTitle: String
    var errorBody: String
    var retry: String
    var offline: String
    var savedData: String
    var lockedTitle: String
    var lockedBody: String
    var toast: String
    var undo: String
    var hr: String
    var hrHint: String
    var workplace: String
    var workplaceHint: String
    var finance: String
    var financeHint: String
    var hiddenProduct: String

    static let english = GalleryCopy(
        brand: "The Five",
        buttons: "Buttons",
        inputs: "Inputs",
        selection: "Selection",
        cards: "Cards",
        dina: "Dina",
        states: "States",
        products: "Products",
        approve: "Approve",
        reject: "Reject",
        secondary: "Secondary",
        ghost: "Ghost",
        loading: "Saving",
        loadingContent: "Loading",
        lockedHint: "Locked",
        confirm: "Confirm",
        notifications: "Notifications",
        settings: "Settings",
        name: "Name",
        search: "Search",
        mic: "Microphone",
        filter: "Filter",
        clear: "Clear",
        decrease: "Decrease",
        increase: "Increase",
        leaveType: "Leave type",
        annual: "Annual",
        sick: "Sick",
        notes: "Notes",
        reminders: "Reminders",
        week: "Week",
        month: "Month",
        pending: "Pending",
        approved: "Approved",
        swatch: "Swatch",
        leave: "Leave",
        attendance: "Attendance",
        profile: "Profile",
        profileHint: "Personal details",
        documents: "Documents",
        hq: "Riyadh HQ",
        clockIn: "Clock in",
        employee: "Noura Alharbi",
        days: "days",
        leaveBalance: "Leave balance",
        period: "March 2026",
        basic: "Basic",
        allowance: "Allowance",
        dinaHello: "I can help with leave, attendance, and payroll.",
        dinaAsk: "How many leave days do I have?",
        promptLeave: "Leave balance",
        promptPay: "Payslip",
        thinking: "Checking your balance",
        askDina: "Ask Dina...",
        add: "Add",
        send: "Send",
        emptyTitle: "No requests yet",
        emptySubtitle: "Create a request to get started.",
        create: "Create request",
        errorTitle: "Could not load",
        errorBody: "Check the connection and try again.",
        retry: "Try again",
        offline: "You are offline",
        savedData: "Showing saved data",
        lockedTitle: "Finance is locked",
        lockedBody: "Ask Dina to request access.",
        toast: "Request submitted",
        undo: "Undo",
        hr: "HR",
        hrHint: "People and leave",
        workplace: "Workplace",
        workplaceHint: "Attendance and sites",
        finance: "Finance",
        financeHint: "Payroll access needed",
        hiddenProduct: "Hidden"
    )

    static let arabic = GalleryCopy(
        brand: "The Five",
        buttons: "الأزرار",
        inputs: "الحقول",
        selection: "الاختيار",
        cards: "البطاقات",
        dina: "دينا",
        states: "الحالات",
        products: "المنتجات",
        approve: "موافقة",
        reject: "رفض",
        secondary: "ثانوي",
        ghost: "شفاف",
        loading: "جار الحفظ",
        loadingContent: "جار التحميل",
        lockedHint: "مقفل",
        confirm: "تأكيد",
        notifications: "الإشعارات",
        settings: "الإعدادات",
        name: "الاسم",
        search: "بحث",
        mic: "الميكروفون",
        filter: "تصفية",
        clear: "مسح",
        decrease: "إنقاص",
        increase: "زيادة",
        leaveType: "نوع الإجازة",
        annual: "سنوية",
        sick: "مرضية",
        notes: "ملاحظات",
        reminders: "التذكيرات",
        week: "أسبوع",
        month: "شهر",
        pending: "قيد الانتظار",
        approved: "موافق عليه",
        swatch: "لون",
        leave: "إجازة",
        attendance: "حضور",
        profile: "الملف",
        profileHint: "البيانات الشخصية",
        documents: "المستندات",
        hq: "المقر الرئيسي",
        clockIn: "تسجيل حضور",
        employee: "نورة الحربي",
        days: "أيام",
        leaveBalance: "رصيد الإجازات",
        period: "مارس 2026",
        basic: "الأساسي",
        allowance: "البدل",
        dinaHello: "يمكنني المساعدة في الإجازة والحضور والرواتب.",
        dinaAsk: "كم يوم إجازة متبق لدي؟",
        promptLeave: "رصيد الإجازة",
        promptPay: "قسيمة الراتب",
        thinking: "جار التحقق من الرصيد",
        askDina: "اسأل دينا...",
        add: "إضافة",
        send: "إرسال",
        emptyTitle: "لا توجد طلبات",
        emptySubtitle: "أنشئ طلبا للبدء.",
        create: "إنشاء طلب",
        errorTitle: "تعذر التحميل",
        errorBody: "تحقق من الاتصال ثم أعد المحاولة.",
        retry: "إعادة المحاولة",
        offline: "أنت غير متصل",
        savedData: "عرض البيانات المحفوظة",
        lockedTitle: "المالية مقفلة",
        lockedBody: "اطلب من دينا صلاحية الوصول.",
        toast: "تم إرسال الطلب",
        undo: "تراجع",
        hr: "الموارد البشرية",
        hrHint: "الأفراد والإجازات",
        workplace: "بيئة العمل",
        workplaceHint: "الحضور والمواقع",
        finance: "المالية",
        financeHint: "يلزم إذن الرواتب",
        hiddenProduct: "مخفي"
    )
}
#endif
