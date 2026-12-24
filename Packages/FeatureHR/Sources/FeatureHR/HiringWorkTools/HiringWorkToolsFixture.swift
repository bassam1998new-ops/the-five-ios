#if DEBUG
import CoreAuth
import Foundation

/// Synthetic review only, scoped to a caller-supplied disposable session. Never uses HTTP or actual HR data.
public struct HiringWorkToolsFixture: Sendable {
    public let access: HiringWorkToolsAccess
    public let api: any HiringWorkToolsReadProviding

    public init(
        scope: SessionScope, authorityRevision: UUID, navigationEpoch: UUID,
        surface: HiringWorkToolsSurface, arabic: Bool
    ) {
        let data = FixtureRows(surface: surface, arabic: arabic)
        let ids = Set(data.records.map(\.id))
        let grant = HiringWorkToolsGrant(
            listIDs: ids, detailIDs: ids, relatedSubjectIDs: Set(data.details.values.flatMap {
                $0.related.map(\.subjectID)
            }), allowsRelatedSummary: surface == .roles
        )
        let access = HiringWorkToolsAccess(
            scope: scope, authorityRevision: authorityRevision, navigationEpoch: navigationEpoch,
            surface: surface, permission: .granted(grant)
        )
        self.access = access
        api = FixtureReader(
            access: access,
            window: HiringWorkToolsWindow(records: data.records, coverage: .complete, snapshotDetails: data.snapshots),
            details: data.details
        )
    }
}

private struct FixtureReader: HiringWorkToolsReadProviding {
    let access: HiringWorkToolsAccess
    let window: HiringWorkToolsWindow
    let details: [UUID: HiringWorkToolsDetail]

    func list(_ request: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow> {
        guard request == access, request.surface != .pipeline else { return .denied }
        return .success(window, access: request)
    }

    func detail(
        _ id: UUID, access request: HiringWorkToolsAccess
    ) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail> {
        guard request == access, request.surface.hasSeparateDetail, let detail = details[id] else { return .denied }
        return .success(detail, access: request)
    }
}

private struct FixtureRows {
    let surface: HiringWorkToolsSurface
    let arabic: Bool

    var records: [HiringWorkToolsRecord] {
        switch surface {
        case .projects: [
                row(1, text("Office access update", "تحديث الوصول إلى المكتب"), .active, [
                    .init(.starts, "2026-12-14"), .init(.due, "2027-01-08"),
                ]),
                row(2, text("New starter orientation", "تهيئة الموظفين الجدد"), .onHold, [
                    .init(.starts, "2026-12-20"), .init(.due, "2027-01-12"),
                ]),
                row(3, text("Shared equipment inventory", "جرد المعدات المشتركة"), .done, [
                    .init(.starts, "2026-12-06"), .init(.due, "2026-12-22"),
                ]),
            ]
        case .tasks: [
                row(4, text("Review onboarding checklist", "مراجعة قائمة التهيئة"), .open, [
                    .init(.priority, text("High", "مرتفع")), .init(.due, "2026-12-28"), .init(.localTime, "10:00"),
                ]),
                row(5, text("Update team directory", "تحديث دليل الفريق"), .open, [
                    .init(.priority, text("Normal", "عادي")), .init(.due, "2027-01-02"),
                ]),
                row(6, text("Confirm equipment return", "تأكيد إعادة المعدات"), .done, [
                    .init(.priority, text("Low", "منخفض")), .init(.due, "2026-12-22"),
                ]),
            ]
        case .calendar: [
                row(7, text("Team planning", "تخطيط الفريق"), .scheduled, [
                    .init(.kind, text("Meeting", "اجتماع")), .init(.starts, "2026-12-28 09:30"),
                    .init(.ends, "2026-12-28 10:00"),
                ]),
                row(8, text("Orientation session", "جلسة التهيئة"), .scheduled, [
                    .init(.kind, text("Meeting", "اجتماع")), .init(.starts, "2026-12-29 12:00"),
                    .init(.ends, "2026-12-29 13:00"),
                ]),
                row(9, text("Office walkthrough", "جولة في المكتب"), .cancelled, [
                    .init(.kind, text("Meeting", "اجتماع")), .init(.starts, "2026-12-27 11:00"),
                ]),
            ]
        case .assets: [
                row(10, text("Laptop 01", "حاسوب محمول 01"), .available, [
                    .init(.code, "DEMO-001"), .init(.category, text("Computing", "الحواسيب")),
                ]),
                row(11, text("Monitor 02", "شاشة 02"), .assigned, [
                    .init(.code, "DEMO-002"), .init(.category, text("Equipment", "معدات")),
                ]),
                row(12, text("Headset 03", "سماعة 03"), .available, [
                    .init(.code, "DEMO-003"), .init(.category, text("Accessories", "ملحقات")),
                ]),
            ]
        case .roles: [
                row(13, text("Product designer", "مصمم منتجات"), .open, [
                    .init(.department, text("Product", "المنتج")), .init(.city, text("Cairo", "القاهرة")),
                    .init(.vacancies, "2"), .init(.priority, text("High", "مرتفع")),
                ]),
                row(14, text("Support specialist", "أخصائي دعم"), .placed, [
                    .init(.department, text("Operations", "العمليات")), .init(.vacancies, "1"),
                ]),
                row(15, text("Office coordinator", "منسق المكتب"), .archived, [
                    .init(.department, text("Operations", "العمليات")), .init(.vacancies, "1"),
                ]),
            ]
        case .candidates: [
                row(16, text("Sample candidate A", "مرشح تجريبي أ"), .active, [
                    .init(.city, text("Cairo", "القاهرة")), .init(.experience, text("4 years", "4 سنوات")),
                ], subtitle: text("Product designer", "مصمم منتجات"), tags: [.warm]),
                row(17, text("Sample candidate B", "مرشح تجريبي ب"), .active, [
                    .init(.city, text("Giza", "الجيزة")), .init(.experience, text("3 years", "3 سنوات")),
                ], subtitle: text("Support specialist", "أخصائي دعم"), tags: [.talentPool]),
                row(18, text("Sample candidate C", "مرشح تجريبي ج"), .archived, [
                    .init(.city, text("Cairo", "القاهرة")),
                ], subtitle: text("Office coordinator", "منسق المكتب")),
            ]
        case .pipeline: []
        }
    }

    var snapshots: [HiringWorkToolsRecord] {
        guard !surface.hasSeparateDetail else { return [] }
        return records.map { record in
            let extra: [HiringWorkToolsFact] = switch surface {
            case .tasks: [.init(
                    .notes,
                    text("Review the sample checklist before the due date.", "راجع القائمة التجريبية قبل الموعد.")
                )]
            case .calendar: [.init(.location, text("Sample meeting room", "غرفة اجتماعات تجريبية"))]
            case .assets: [.init(.location, text("Sample equipment room", "غرفة معدات تجريبية"))]
            default: []
            }
            return withFacts(record, record.facts + extra)
        }
    }

    var details: [UUID: HiringWorkToolsDetail] {
        guard surface.hasSeparateDetail else { return [:] }
        return Dictionary(uniqueKeysWithValues: records.map { record in
            (record.id, detail(record))
        })
    }

    private func detail(_ record: HiringWorkToolsRecord) -> HiringWorkToolsDetail {
        switch surface {
        case .projects:
            let member = HiringWorkToolsRelatedRow(
                id: id(31), subjectID: id(32),
                facts: [.init(.memberRole, text("Coordinator", "منسق")), .init(.starts, "2026-12-14")]
            )
            // Member name is not in this detail schema; display only admitted role/date, never raw IDs.
            return HiringWorkToolsDetail(record: record, related: record.id == id(1) ? [member] : [])
        case .roles:
            return HiringWorkToolsDetail(record: withFacts(record, record.facts + [
                .init(.skills, text("Planning, collaboration", "التخطيط، التعاون")),
                .init(.applications, record.id == id(13) ? "3" : "0"),
            ]))
        case .candidates:
            // The pinned candidate detail includes applications but no canonical localized stage label.
            // Do not fabricate stages or a complete pipeline from isolated details.
            return HiringWorkToolsDetail(record: withFacts(record, record.facts + [
                .init(.skills, text("Collaboration, communication", "التعاون، التواصل")),
                .init(.source, text("Sample application", "طلب توظيف تجريبي")),
            ]))
        default: return HiringWorkToolsDetail(record: record)
        }
    }

    private func row(
        _ index: UInt8, _ title: String, _ status: HiringWorkToolsStatus, _ facts: [HiringWorkToolsFact],
        subtitle: String? = nil, tags: Set<HiringWorkToolsStatus> = []
    ) -> HiringWorkToolsRecord {
        HiringWorkToolsRecord(
            id: id(index), surface: surface, title: title, subtitle: subtitle, status: status,
            additionalStatuses: tags, facts: facts
        )
    }

    private func withFacts(_ row: HiringWorkToolsRecord, _ facts: [HiringWorkToolsFact]) -> HiringWorkToolsRecord {
        HiringWorkToolsRecord(
            id: row.id, surface: row.surface, title: row.title, subtitle: row.subtitle, status: row.status,
            additionalStatuses: row.additionalStatuses, facts: facts
        )
    }

    private func text(_ en: String, _ ar: String) -> String {
        arabic ? ar : en
    }

    private func id(_ index: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, index))
    }
}
#endif
