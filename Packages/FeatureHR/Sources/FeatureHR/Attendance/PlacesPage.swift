import CoreNetwork
import DesignSystem
import SwiftUI

struct PlacesPage: View {
    @State private var model: PlacesModel
    @State private var showsForm = false
    @State private var opened: PlaceSetup?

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
                    FiveButton(copy("places.add"), systemName: "plus") {
                        showsForm = true
                    }
                    .accessibilityIdentifier("places-add")
                }
            }
            Section(copy("places.title")) {
                RecordRows(load: model.places, language: copy.language, retry: model.load) { places in
                    if places.isEmpty {
                        FiveEmptyRow(systemName: "building.2", text: copy("places.empty"))
                            .accessibilityIdentifier("places-empty")
                    }
                    ForEach(places) { row($0) }
                }
            }
        }
        .fiveBoardList()
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $showsForm, onDismiss: model.closeForm) {
            AddPlaceSheet(model: model, copy: copy) { showsForm = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
        .navigationDestination(item: $opened) { place in
            PlaceDetailPage(list: model, place: place) { opened = nil }
        }
    }

    private func row(_ place: PlaceSetup) -> some View {
        Button {
            opened = place
        } label: {
            FiveRecordRow(
                place.name, subtitle: copy(place.pins.isEmpty ? "places.noPin" : "places.pinned"),
                leading: .symbol("location"), showsChevron: true
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("places-row")
    }
}
