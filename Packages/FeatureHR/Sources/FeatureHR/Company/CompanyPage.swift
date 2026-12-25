import CoreNetwork
import DesignSystem
import SwiftUI

struct CompanyPage: View {
    @State private var model: CompanyModel
    @State private var showsBilling = false
    @State private var showsAccessRequests = false

    init(context: HRFeatureContext) {
        _model = State(initialValue: CompanyModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Company")
    }

    private static let sections: [(key: String, fields: [CompanyField])] = [
        ("names", [.name, .legalName, .legalNameAr, .industry, .teamSize]),
        ("contact", [.email, .emailFromName, .emailReplyTo, .phone]),
        ("address", [.country, .addressEn, .addressAr, .address, .cityAr]),
        ("registration", [.taxId, .regNo]),
        ("money", [.currency, .financialYearStart]),
    ]

    var body: some View {
        Form {
            if model.context.has(.billing) {
                Section {
                    Button(copy("billing")) { showsBilling = true }
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("company-billing")
                }
            }
            if model.context.has(.accessDecisions) {
                Section {
                    Button(AccessCopy(language: copy.language).text("waiting.title")) { showsAccessRequests = true }
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("company-access-requests")
                }
            }
            RecordRows(load: model.settings, language: copy.language, retry: model.load) { settings in
                ForEach(Self.sections, id: \.key) { section in
                    Section(copy("section.\(section.key)")) {
                        ForEach(section.fields, id: \.self) { field($0, canManage: settings.canManage) }
                    }
                }
                if settings.canManage {
                    actions
                } else {
                    Text(copy("readOnly"))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("company-read-only")
                }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(isPresented: $showsAccessRequests) {
            AccessWaitingPage(context: model.context)
        }
        .navigationDestination(isPresented: $showsBilling) {
            BillingPage(context: model.context)
        }
    }

    @ViewBuilder
    private func field(_ field: CompanyField, canManage: Bool) -> some View {
        if canManage {
            let error = model.error(field)
            WorkTextField(
                label: copy(field.rawValue), text: binding(field), identifier: "company-\(field.rawValue)",
                error: error.key.map(copy.callAsFunction) ?? error.message
            )
            .disabled(model.write.isSending || model.write.unconfirmedDraft != nil)
        } else {
            let value = model.draft[field] ?? ""
            LabeledContent(copy(field.rawValue), value: value.isEmpty ? copy("empty.value") : value)
        }
    }

    private func binding(_ field: CompanyField) -> Binding<String> {
        Binding(get: { model.draft[field] ?? "" }, set: { model.draft[field] = $0 })
    }

    private var actions: some View {
        Section {
            if model.write.isSaved, model.changes.isEmpty {
                Label(copy("saved"), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("company-saved")
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await model.saved() }
            }
            if model.write.unconfirmedDraft == nil {
                Button(copy.shared(model.write.isSending ? "saving" : "save")) {
                    Task { await model.save() }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.write.isSending || model.changes.isEmpty)
                .accessibilityIdentifier("company-save")
            }
        }
    }
}
