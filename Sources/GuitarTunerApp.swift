import SwiftUI

@main
struct GuitarTunerApp: App {
    @State private var model = TunerModel()

    var body: some Scene {
        #if os(macOS)
        Window("Guitar Tuner", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 380, minHeight: 640)
                .task { await model.start() }
        }
        .defaultSize(width: 420, height: 700)
        #else
        WindowGroup { MobileRoot(model: model) }
        #endif
    }
}

#if os(iOS)
/// Listens only while the app is on screen, and keeps the screen awake meanwhile.
private struct MobileRoot: View {
    let model: TunerModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ContentView(model: model)
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active:
                    UIApplication.shared.isIdleTimerDisabled = true
                    Task { await model.start() }
                case .background:
                    UIApplication.shared.isIdleTimerDisabled = false
                    model.stop()
                default: break
                }
            }
    }
}
#endif
