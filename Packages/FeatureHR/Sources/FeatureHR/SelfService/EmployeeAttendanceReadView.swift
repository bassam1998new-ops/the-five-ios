import CoreNetwork
import DesignSystem
import SwiftUI

public struct EmployeeAttendanceReadView: View {
    @State private var month = EmployeeReadPeriods.current(.month)
    private let model: EmployeeSelfServiceModel
    private let copy: EmployeeSelfServiceCopy

    public init(model: EmployeeSelfServiceModel, language: FiveAppLanguage) {
        self.model = model
        copy = EmployeeSelfServiceCopy(language: language)
    }

    public var body: some View {
        List {
            Section {
                EmployeeReadPeriodControl(
                    label: copy.month(month), previous: copy.text("employee.attendance.previousMonth"),
                    next: copy.text("employee.attendance.nextMonth"),
                    canPrevious: EmployeeReadPeriods.step(month, unit: .month, by: -1) != nil,
                    canNext: EmployeeReadPeriods.step(month, unit: .month, by: 1) != nil,
                    onPrevious: { move(-1) }, onNext: { move(1) }
                )
            }
            if case let .content(window) = model.attendance, window.month == month {
                if let summary = window.summary {
                    Section(copy.text("employee.attendance.summary")) {
                        summaryRows(summary)
                    }
                }
                Section(copy.text("employee.attendance.history")) {
                    ForEach(window.days) { day in
                        NavigationLink {
                            EmployeeAttendanceDayReadView(model: model, date: day.date, copy: copy)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(copy.day(day.date)).font(.headline)
                                Text(copy.attendanceStatus(day.status)).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("employee-attendance-day-row")
                    }
                    EmployeeReadCoverageRow(coverage: window.coverage, copy: copy)
                }
            } else if case .content = model.attendance {
                ProgressView(copy.text("common.loading"))
            } else {
                EmployeeReadStatusRow(state: model.attendance, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.text("employee.attendance.title"))
        .employeeReadPresentation(language: copy.language)
        .task(id: month + model.accessRevision.uuidString) { await reload() }
        .refreshable { await reload() }
    }

    private func move(_ delta: Int) {
        if let next = EmployeeReadPeriods.step(month, unit: .month, by: delta) {
            month = next
        }
    }

    private func reload() async {
        await model.loadAttendance(month: month)
    }

    @ViewBuilder
    private func summaryRows(_ summary: OwnAttendanceSummary) -> some View {
        EmployeeReadField(label: copy.text("employee.attendance.present"), value: copy.number(summary.present))
        EmployeeReadField(label: copy.text("employee.attendance.late"), value: copy.number(summary.late))
        EmployeeReadField(label: copy.text("employee.attendance.absent"), value: copy.number(summary.absent))
        EmployeeReadField(label: copy.text("employee.attendance.leave"), value: copy.number(summary.leave))
        EmployeeReadField(
            label: copy.text("employee.attendance.workedMinutes"), value: copy.number(summary.totalMinutes)
        )
    }
}

private struct EmployeeAttendanceDayReadView: View {
    let model: EmployeeSelfServiceModel
    let date: String
    let copy: EmployeeSelfServiceCopy

    var body: some View {
        List {
            if case let .content(detail) = model.attendanceDay, detail.day.date == date {
                Section(copy.text("employee.attendance.dayDetails")) {
                    EmployeeReadField(
                        label: copy.text("employee.read.status"), value: copy.attendanceStatus(detail.day.status)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.attendance.checkIn"), value: copy.instant(detail.day.checkInAt)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.attendance.checkOut"), value: copy.instant(detail.day.checkOutAt)
                    )
                    EmployeeReadField(
                        label: copy.text("employee.attendance.workedMinutes"),
                        value: copy.number(detail.day.workedMinutes)
                    )
                    if let place = detail.day.placeName {
                        EmployeeReadField(label: copy.text("employee.attendance.place"), value: place)
                    }
                    if detail.correctionPending == true {
                        Label(copy.text("employee.attendance.correctionPending"), systemImage: "clock")
                    }
                }
                if !detail.events.isEmpty {
                    Section(copy.text("employee.attendance.events")) {
                        ForEach(detail.events) { event in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(copy.event(event.kind)).font(.headline)
                                Text(copy.instant(event.recordedAt)).foregroundStyle(.secondary)
                                if let place = event.placeName {
                                    Text(place)
                                }
                            }
                        }
                    }
                }
                EmployeeReadCoverageRow(coverage: detail.coverage, copy: copy)
            } else {
                EmployeeReadStatusRow(state: model.attendanceDay, copy: copy, retry: reload)
            }
        }
        .navigationTitle(copy.day(date))
        .employeeReadPresentation(language: copy.language)
        .task(id: model.accessRevision) { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        await model.loadAttendanceDay(date: date)
    }
}
