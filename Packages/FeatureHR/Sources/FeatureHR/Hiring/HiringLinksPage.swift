import CoreNetwork
import DesignSystem
import SwiftUI

struct HiringLinksPage: View {
    private let language: FiveAppLanguage
    @State private var model: HiringLinksModel
    @State private var adding = false

    init(context: HRFeatureContext) {
        language = context.language
        _model = State(initialValue: HiringLinksModel(context: context))
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if model.created != nil {
                Section {
                    Label(copy("link.created"), systemImage: "checkmark.circle")
                        .accessibilityIdentifier("link-created")
                }
            }
            if model.list.value != nil, !model.linkableRoles.isEmpty {
                Section {
                    Button(copy("link.new")) {
                        model.startNew()
                        adding = true
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("link-new")
                }
            }
            filters
            results
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .searchable(text: $model.query, prompt: copy("links.search"))
        .refreshable { await model.reload() }
        .task(id: model.question) { await model.reload() }
        .sheet(isPresented: $adding) {
            HiringLinkForm(model: model, language: language)
        }
        .accessibilityIdentifier("hiring-links")
    }

    private var filters: some View {
        Section {
            Picker(copy("candidates.role"), selection: $model.filterRole) {
                Text(copy("filter.allRoles")).tag(UUID?.none)
                ForEach(model.roles.value?.roles ?? []) { role in
                    Text(role.title).tag(UUID?.some(role.id))
                }
            }
            .accessibilityIdentifier("links-role-filter")
            Picker(copy("roles.filter"), selection: $model.filterStatus) {
                Text(copy("roles.filter.all")).tag(String?.none)
                ForEach(["active", "paused", "archived"], id: \.self) {
                    Text(copy.linkStatus($0)).tag(String?.some($0))
                }
            }
            .accessibilityIdentifier("links-status-filter")
        }
    }

    private var results: some View {
        Section {
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if let list = model.list.value {
                if model.rows.isEmpty {
                    HiringNote(copy(list.links.isEmpty && !model.pages.isPartial ? "links.empty" : "list.noMatch"))
                        .accessibilityIdentifier("links-empty")
                }
                ForEach(model.rows) { link in
                    HiringRowText(title: title(link), lines: [
                        model.roleTitle(link.roleID),
                        [copy.channel(link.channel), copy.linkStatus(link.status)].joined(separator: " · "),
                        link.isDefault ? copy("link.default") : nil,
                        copy.format("link.createdOn", copy.date(link.createdAt)),
                    ])
                    .accessibilityIdentifier("link-row")
                }
                HiringMore(pages: model.pages, language: language) { await model.loadMore() }
            }
        } footer: {
            if model.list.value != nil {
                Text(copy("links.addressOnWeb"))
            }
        }
    }

    private func title(_ link: HiringLink) -> String {
        language == .arabic && !link.labelArabic.isEmpty ? link.labelArabic : link.label
    }
}

struct HiringLinkForm: View {
    @Bindable var model: HiringLinksModel
    let language: FiveAppLanguage
    @Environment(\.dismiss) private var dismiss

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                fields.disabled(model.isLocked || model.write.savedEarlier)
                sendSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("link.new"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close")) { dismiss() }
                        .accessibilityIdentifier("link-form-close")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(model.write.isSending)
        .onChange(of: [model.label, model.labelArabic, model.channel, model.roleID?.uuidString ?? ""]) {
            model.edited()
        }
    }

    private var fields: some View {
        Section {
            Picker(copy("candidates.role"), selection: $model.roleID) {
                ForEach(model.linkableRoles) { role in
                    Text(role.title).tag(UUID?.some(role.id))
                }
            }
            .accessibilityIdentifier("link-role")
            HiringFieldError(text: model.error("role").map { copy($0) })
            TextField(copy("link.label"), text: $model.label)
                .accessibilityIdentifier("link-label")
            HiringFieldError(text: model.error("label").map { copy($0) })
            TextField(copy("link.labelArabic"), text: $model.labelArabic)
                .accessibilityIdentifier("link-label-arabic")
            HiringFieldError(text: model.error("labelArabic").map { copy($0) })
            Picker(copy("link.channel"), selection: $model.channel) {
                ForEach(HiringLinksModel.channels, id: \.self) { channel in
                    Text(copy.channel(channel)).tag(channel)
                }
            }
            .accessibilityIdentifier("link-channel")
            Toggle(copy("link.makeDefault"), isOn: $model.isDefault)
        }
    }

    private var sendSection: some View {
        Section {
            OnceWriteNotice(write: model.write, language: language)
            if model.write.isSending {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if model.write.phase != .unconfirmed, !model.write.savedEarlier {
                FiveButton(copy("action.save")) {
                    Task {
                        await model.save()
                        if model.created != nil {
                            dismiss()
                        }
                    }
                }
                .accessibilityIdentifier("link-save")
            }
        }
    }
}
