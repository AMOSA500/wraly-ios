import SwiftUI

@main
struct WralyApp: App {
    @State private var coach = CoachController()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(coach)
                .preferredColorScheme(.dark)
                .statusBarHidden()
        }
    }
}

struct RootView: View {
    @Environment(CoachController.self) private var coach
    @Environment(\.scenePhase) private var scenePhase

    /// The camera is on screen: keep the phone awake so it doesn't dim or lock mid-shot.
    private var cameraActive: Bool { coach.permission == .authorized && scenePhase == .active }

    var body: some View {
        Group {
            switch coach.permission {
            case .authorized:
                CameraScreen()
            case .denied:
                PermissionView(denied: true)
            case .unknown:
                PermissionView(denied: false)
            }
        }
        .task { await coach.start() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = cameraActive }
        .onChange(of: cameraActive) { _, active in UIApplication.shared.isIdleTimerDisabled = active }
    }
}
