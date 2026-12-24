import CoreNetwork
import DesignSystem
import SwiftUI

struct PlacesPage: View {
    @State private var model: PlacesModel
    @State private var showsForm = false

    init(context: HRFeatureContext) {
        _model = State(initialValue: PlacesModel(context: context))
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.places.value != nil {
                Section {
                    Button {
                        showsForm = true
                    } label: {
                        Label(copy("places.add"), systemImage: "plus")
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                    .accessibilityIdentifier("places-add")
                }
            }
            Section(copy("places.title")) {
                RecordRows(load: model.places, language: copy.language, retry: model.load) { places in
                    if places.isEmpty {
                        Text(copy("places.empty"))
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("places-empty")
                    }
                    ForEach(places) { row($0) }
                }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $showsForm, onDismiss: model.closeForm) {
            AddPlaceSheet(model: model, copy: copy) { showsForm = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private func row(_ place: WorkPlace) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(place.name)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            Text(copy(place.active ? "places.active" : "places.inactive"))
            Text(copy("places.meters").replacingOccurrences(
                of: "%@", with: copy.number(Int(place.radiusMeters.rounded()))
            ))
            Text(FiveLocalization.isolateLTR("\(place.latitude), \(place.longitude)"))
                .accessibilityLabel("\(copy("places.location")): \(place.latitude), \(place.longitude)")
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("places-row")
    }
}
