import CoreNetwork
import DesignSystem
import SwiftUI

struct AccessCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "AccessRequests")
    }

    func text(_ key: String, _ value: String) -> String {
        text(key).replacingOccurrences(of: "%@", with: value)
    }

    func section(_ key: String) -> String {
        let known = AccessRequestsModel.sections.contains { $0.rawValue == key }
        return text(known ? "section.\(key)" : "section.other")
    }

    /// The day in the company's time zone.
    func day(_ instant: Date) -> String {
        let day = LeaveDay.today(now: instant).key
        return FiveLocalization.dateOnly(day, language: language) ?? day
    }
}

/// The person's own requests for more access. Draws nothing when the server does not offer it.
public struct HRAccessRequestsCard: View {
    @State private var model: AccessRequestsModel
    @State private var isAsking = false

    public init(context: HRFeatureContext) {
        _model = State(initialValue: AccessRequestsModel(context: context))
    }

    private var copy: AccessCopy {
        AccessCopy(language: model.context.language)
    }

    public var body: some View {
        if !model.isHidden {
            FiveSurface {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    FiveSectionHeading(copy.text("card.title"))
                    LiveStateView(
                        model.pending, language: model.context.language, retry: { await model.load() },
                        content: { rows($0) }
                    )
                    if model.pending.value != nil, !model.choices.isEmpty || model.isLocked {
                        FiveButton(copy.text("ask.action"), role: .secondary) { isAsking = true }
                            .accessibilityIdentifier("access-ask")
                    }
                }
            }
            .task { await model.load() }
            .sheet(isPresented: $isAsking) {
                AccessRequestSheet(model: model)
            }
        }
    }

    @ViewBuilder
    private func rows(_ items: [AccessRequestItem]) -> some View {
        if items.isEmpty {
            EmployeeNote(text: copy.text("card.none"))
        }
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy.section(item.section))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                FiveStatusBadge(kind: .pending, label: copy.text("card.waiting"))
                EmployeeNote(text: copy.text("card.sentOn", copy.day(item.createdAt)))
                EmployeeNote(text: copy.text("card.deciders", String(item.grantorCount)))
                if let note = item.note {
                    EmployeeNote(text: note)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("access-pending")
        }
    }
}
