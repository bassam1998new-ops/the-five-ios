import CoreNetwork
import DesignSystem
import SwiftUI

struct CompanyPage: View {
    @State private var model: CompanyModel
    @State private var showsBilling = false
    @State private var showsAccessRequests = false
    private let context: HRFeatureContext
    private let billingAdmission: BillingAdmission?

    init(context: HRFeatureContext, billingAdmission: BillingAdmission?) {
        self.context = context
        self.billingAdmission = billingAdmission
        _model = State(initialValue: CompanyModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Company")
    }

    private var billingIsOffered: Bool {
        context.space == .management && context.has(.billing) && context.can(.management(.settings))
            && billingAdmission?.isCurrent == true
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
            if billingIsOffered {
                Section {
                    Button {
                        if billingIsOffered { showsBilling = true }
                    } label: {
                        FiveRecordRow(copy("billing"), leading: .symbol("creditcard"), showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("company-billing")
                }
            }
            if model.context.has(.accessDecisions) {
                Section {
                    Button {
                        showsAccessRequests = true
                    } label: {
                        FiveRecordRow(
                            AccessCopy(language: copy.language).text("waiting.title"),
                            leading: .symbol("person.badge.key"), showsChevron: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("company-access-requests")
                }
            }
            RecordRows(load: model.settings, language: copy.language, retry: model.load) { settings in
                ForEach(Self.sections, id: \.key) { section in
                    Section {
                        ForEach(section.fields, id: \.self) { field($0, canManage: settings.canManage) }
                    } header: {
                        FiveSectionHeading(copy("section.\(section.key)"))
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
        .scrollContentBackground(.hidden)
        .background(Color.five.grouped)
        .tint(Color.five.primaryAction)
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(isPresented: $showsAccessRequests) {
            AccessWaitingPage(context: model.context)
        }
        .navigationDestination(isPresented: $showsBilling) {
            if let billingAdmission, billingIsOffered {
                BillingPage(context: context, admission: billingAdmission)
                    .id(billingAdmission.id)
            }
        }
        .onChange(of: billingAdmission?.id) { _, _ in showsBilling = false }
        .onChange(of: billingIsOffered) { _, offered in
            if !offered { showsBilling = false }
        }
    }

    @ViewBuilder
    private func field(_ field: CompanyField, canManage: Bool) -> some View {
        if canManage, CompanyModel.holdReason(field) == nil {
            let error = model.error(field)
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                WorkTextField(
                    label: copy(field.rawValue), text: binding(field), identifier: "company-\(field.rawValue)",
                    error: error.key.map(copy.callAsFunction) ?? error.message
                )
                if model.conflicts.contains(field) {
                    conflictReview(field)
                }
            }
            .disabled(!model.canWrite || model.write.unconfirmedDraft != nil)
        } else {
            let value = model.settings.value?[field] ?? ""
            LabeledContent(copy(field.rawValue), value: value.isEmpty ? copy("empty.value") : value)
            if canManage, let reason = CompanyModel.holdReason(field) {
                Text(copy(reason))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }

    private func conflictReview(_ field: CompanyField) -> some View {
        let current = model.settings.value?[field] ?? ""
        return VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Label(copy("conflict.title"), systemImage: "exclamationmark.circle")
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("company-conflict-\(field.rawValue)")
            LabeledContent(copy("conflict.current"), value: current.isEmpty ? copy("empty.value") : current)
            Button(copy("conflict.useCurrent")) { model.resolve(field, keepMine: false) }
                .buttonStyle(.borderless)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("company-use-current-\(field.rawValue)")
            Button(copy("conflict.keepMine")) { model.resolve(field, keepMine: true) }
                .buttonStyle(.borderless)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("company-keep-mine-\(field.rawValue)")
        }
    }

    private func binding(_ field: CompanyField) -> Binding<String> {
        Binding(
            get: { model.draft[field] ?? model.settings.value?[field] ?? "" },
            set: { model.draft[field] = $0 }
        )
    }

    private var actions: some View {
        Section {
            if model.write.isSaved, model.changes.isEmpty {
                Label(copy("saved"), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("company-saved")
            }
            if model.write.unconfirmedDraft != nil, let problem = model.write.problem {
                unconfirmedReceipt(problem)
            } else if model.write.problem?.kind == .conflict, model.canWrite {
                Text(copy("conflict.refreshed"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            } else {
                LiveWriteNotice(model.write, language: copy.language) { _ in
                    Task { await model.saved() }
                }
            }
            if !model.canWrite, !model.settings.isLoading, !model.write.isSending {
                Text(copy("refresh.required"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Button(LiveCopy.retry(copy.language)) { Task { await model.load() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("company-refresh")
            }
            if model.write.unconfirmedDraft == nil {
                FiveButton(
                    copy.shared(model.write.isSending ? "saving" : "save"),
                    isDisabled: !model.canWrite || !model.conflicts.isEmpty || model.changes.isEmpty
                ) {
                    Task { await model.save() }
                }
                .accessibilityIdentifier("company-save")
            }
        }
    }

    private func unconfirmedReceipt(_ problem: APIProblem) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(LiveCopy.text("live.unconfirmed.title", copy.language))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("write-unconfirmed")
            Text(problem.kind == .unreachable
                ? LiveCopy.text("live.unconfirmed.detail", copy.language)
                : problem.message ?? LiveCopy.text("live.unconfirmed.detail", copy.language))
                .font(Font.five.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(LiveCopy.text("live.unconfirmed.check", copy.language)) {
                Task { await model.save() }
            }
            .font(Font.five.button)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(!model.canWrite)
            .accessibilityIdentifier("write-check")
        }
    }
}
