import CoreNetwork
import DesignSystem
import SwiftUI

/// A label over its value. Nothing is shown for a value the server did not send.
struct HiringFact: View {
    private let label: String
    private let value: String?

    init(_ label: String, _ value: String?) {
        self.label = label
        self.value = value
    }

    var body: some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(label)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(value)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A title with smaller lines under it, for list rows.
struct HiringRowText: View {
    let title: String
    let lines: [String?]

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            ForEach(Array(lines.compactMap(\.self).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct HiringNote: View {
    private let text: String
    private let symbol: String?

    init(_ text: String, symbol: String? = nil) {
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
            if let symbol {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .accessibilityElement(children: .combine)
    }
}

/// A field with the reason it cannot be sent as it is.
struct HiringFieldError: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension APIProblem {
    /// The answer means the person may no longer see what is on screen.
    var removesAccess: Bool {
        kind == .denied || kind == .signedOut
    }

    var concernsSession: Bool {
        removesAccess || kind == .updateRequired
    }
}

extension LiveLoad {
    /// Drops what is shown and says why.
    func refuse(_ problem: APIProblem) async {
        await load(fresh: true) { .failure(problem) }
    }
}
