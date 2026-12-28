import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

struct CheckinPage: View {
    @State private var model: CheckinModel

    init(context: HRFeatureContext, device: CheckinDevice, flow: CheckinFlowStore? = nil) {
        _model = State(initialValue: CheckinModel(context: context, device: device, flow: flow))
    }

    private var copy: CheckinCopy {
        CheckinCopy(language: model.context.language)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                CheckinStatusCard(model: model, copy: copy)
                if model.isAvailable {
                    CheckinPlaceCard(model: model, copy: copy)
                    if model.canBegin {
                        actions
                    }
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .task { await model.load() }
        .sheet(isPresented: cameraOpen) {
            camera.interactiveDismissDisabled()
        }
        .accessibilityIdentifier("checkin-page")
    }

    private var actions: some View {
        let first = model.suggested
        let second: PunchKind = first == .checkIn ? .checkOut : .checkIn
        return EmployeeBoardCard {
            FiveButton(copy("action", first)) {
                Task { await model.begin(first) }
            }
            .accessibilityIdentifier("checkin-\(first.rawValue)")
            FiveButton(copy("action", second), role: .secondary) {
                Task { await model.begin(second) }
            }
            .accessibilityIdentifier("checkin-\(second.rawValue)")
            FiveButton(copy("code", first), role: .ghost) {
                model.scanCode(for: first)
            }
            .accessibilityIdentifier("checkin-code")
            EmployeeNote(text: copy("privacy"))
        }
    }

    /// Both camera steps share one sheet, which only the camera screen itself closes.
    private var cameraOpen: Binding<Bool> {
        Binding(
            get: {
                guard model.isAvailable, model.cameraPresentation != nil else { return false }
                return switch model.stage {
                case .scanning: true
                case .faceCheck: model.faceSession != nil
                default: false
                }
            },
            set: { _ in }
        )
    }

    @ViewBuilder
    private var camera: some View {
        if model.isAvailable, let presentation = model.cameraPresentation {
            let epoch = model.flow.epoch
            switch model.stage {
            case .scanning:
                model.device.scanner.screen(language: model.context.language.rawValue) { end in
                    Task { await model.scanEnded(end, presentation: presentation, epoch: epoch) }
                }
                .id(presentation)
            case .faceCheck:
                if let session = model.faceSession {
                    model.device.face.screen(session, language: model.context.language.rawValue) { end in
                        Task { await model.faceEnded(end, presentation: presentation, epoch: epoch) }
                    }
                    .id(presentation)
                }
            default:
                EmptyView()
            }
        }
    }
}
