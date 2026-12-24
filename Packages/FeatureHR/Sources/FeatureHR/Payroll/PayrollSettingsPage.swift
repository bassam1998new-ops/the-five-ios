import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollSettingsPage: View {
    @State private var model: PayrollSettingsModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: PayrollSettingsModel(context: context))
    }

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    var body: some View {
        Form {
            if model.settings.value == nil || model.settings.problem != nil {
                LiveStateView(model.settings, language: copy.language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
            if let saved = model.settings.value {
                pay.disabled(model.isLocked)
                time(saved).disabled(model.isLocked)
                methods.disabled(model.isLocked)
                actions
            }
        }
        .task {
            model.write.clear()
            await model.load()
        }
        .refreshable { await model.load() }
        .accessibilityIdentifier("payroll-settings")
    }

    private var pay: some View {
        Section(copy("settings.group.pay")) {
            choice("settings.calcMode", $model.form.calcMode, ["simple", "statutory"], prefix: "settings.calc.")
            dayPicker("settings.payDay", $model.form.payDay, identifier: "payroll-pay-day")
            Picker(copy("settings.language"), selection: $model.form.language) {
                if model.form.language == nil {
                    Text(copy("overview.notSet")).tag(String?.none)
                }
                ForEach(["en", "ar", "bilingual"], id: \.self) { value in
                    Text(copy("settings.language.\(value)")).tag(String?.some(value))
                }
            }
        }
    }

    private func time(_ saved: PayrollSettings) -> some View {
        Section(copy("settings.group.time")) {
            choice(
                "settings.basis", $model.form.workingDaysBasis, ["26", "30", "actual"], prefix: "settings.basis."
            )
            hours("settings.dailyHours", $model.form.dailyHours, identifier: "payroll-daily-hours")
            hours("settings.monthlyHours", $model.form.monthlyHours, identifier: "payroll-monthly-hours")
            if !model.form.hoursAreValid {
                EmployeeNote(text: copy("settings.badHours"))
            }
            dayPicker("settings.closingDay", $model.form.closingDay, identifier: "payroll-closing-day")
            Toggle(copy("settings.autoUnpaid"), isOn: $model.form.autoUnpaidLeave)
            FinanceFact(label: copy("settings.attendanceSource"), value: source(saved.attendanceSource))
        }
    }

    private var methods: some View {
        Section(copy("settings.methods")) {
            let known = ["bank", "cash", "wallet", "visa", "instapay"]
            ForEach(known + model.form.methods.filter { !known.contains($0) }, id: \.self) { method in
                Toggle(methodName(method), isOn: Binding(
                    get: { model.form.methods.contains(method) },
                    set: { isOn in
                        model.form.methods.removeAll { $0 == method }
                        if isOn {
                            model.form.methods.append(method)
                        }
                    }
                ))
            }
        }
    }

    private func methodName(_ method: String) -> String {
        let key = method == "visa" ? "card" : method
        return ["bank", "cash", "wallet", "card", "instapay"].contains(key)
            ? copy("method.\(key)") : copy("method.other")
    }

    private var actions: some View {
        Section {
            EmployeeNote(text: copy("settings.cannotClear"))
            Button(copy("settings.save")) { Task { await model.save() } }
                .disabled(!model.canSave)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("payroll-settings-save")
            if case .confirmed = model.write.phase {
                Text(copy("settings.saved"))
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityIdentifier("payroll-settings-saved")
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await model.saved() }
            }
        }
    }

    /// A saved value this app does not know stays selectable, so opening the page changes nothing.
    private func choice(
        _ key: String, _ selection: Binding<String>, _ values: [String], prefix: String
    ) -> some View {
        Picker(copy(key), selection: selection) {
            ForEach(values, id: \.self) { value in
                Text(copy(prefix + value)).tag(value)
            }
            if !values.contains(selection.wrappedValue) {
                Text(copy("settings.source.other")).tag(selection.wrappedValue)
            }
        }
    }

    private func dayPicker(_ key: String, _ day: Binding<Int?>, identifier: String) -> some View {
        Picker(copy(key), selection: day) {
            if day.wrappedValue == nil {
                Text(copy("overview.notSet")).tag(Int?.none)
            }
            ForEach(1 ... 31, id: \.self) { value in
                Text(copy.number(value)).tag(Int?.some(value))
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private func hours(_ key: String, _ text: Binding<String>, identifier: String) -> some View {
        LabeledContent(copy(key)) {
            TextField(copy(key), text: text)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier)
        }
    }

    private func source(_ value: String) -> String {
        ["manual", "payroll_only"].contains(value) ? copy("settings.source.\(value)") : copy("settings.source.other")
    }
}
