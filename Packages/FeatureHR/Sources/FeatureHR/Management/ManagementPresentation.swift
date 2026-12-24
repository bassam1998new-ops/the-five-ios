import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

struct ManagementCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text("management.\(key)", language: language, table: "ManagementJourney")
    }

    func common(_ key: String) -> String {
        FiveLocalization.text("common.\(key)", language: language)
    }

    func kind(_ kind: ManagementApprovalKind) -> String {
        text("kind.\(kind.rawValue)")
    }

    func status(_ value: String) -> String {
        let allowed: Set = [
            "pending", "approved", "rejected", "cancelled", "reviewed", "more_info", "active", "on_leave", "offboarded",
        ]
        return text("status.\(allowed.contains(value) ? value : "unknown")")
    }

    func day(_ value: String) -> String {
        FiveLocalization.dateOnly(value, language: language)
            ?? FiveLocalization.text("leave.dateUnavailable", language: language)
    }

    func instant(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("d MMM y HH:mm")
        return "\(formatter.string(from: value)) UTC"
    }
}

/// Status and optional real Retry remain separately accessible. No action on denied/empty states.
struct ManagementStateRow: View {
    let label: String
    let icon: String
    let retryLabel: String?
    let retry: (() -> Void)?

    init(_ label: String, icon: String, retryLabel: String? = nil, retry: (() -> Void)? = nil) {
        self.label = label
        self.icon = icon
        self.retryLabel = retryLabel
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Label(label, systemImage: icon)
                .font(Font.five.body)
                .foregroundStyle(Color.five.inkSecondary)
            if let retryLabel, let retry {
                Button(retryLabel, action: retry)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, CGFloat.five.space4)
    }
}

struct ManagementRecordRow: View {
    let title: String
    let subtitle: String?
    let status: String?
    let opensDetail: Bool

    var body: some View {
        HStack(alignment: .top, spacing: CGFloat.five.space12) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(title).font(Font.five.rowTitle).foregroundStyle(Color.five.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(Font.five.secondary).foregroundStyle(Color.five.inkSecondary)
                }
                if let status {
                    Text(status).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if opensDetail {
                Image(systemName: "chevron.forward")
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ManagementDetailField: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title).font(Font.five.hint).foregroundStyle(Color.five.inkSecondary)
            Text(value).font(Font.five.body).foregroundStyle(Color.five.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ManagementPresentation<Content: View>: View {
    let copy: ManagementCopy
    let close: () -> Void
    private let content: Content

    init(copy: ManagementCopy, close: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.copy = copy
        self.close = close
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            List {
                content
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.inset)
            #endif
            .navigationTitle(copy.text("detail"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.common("close"), action: close)
                        .accessibilityIdentifier("management-detail-close")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.locale, copy.language.locale)
        .environment(\.layoutDirection, copy.language.layoutDirection)
    }
}
