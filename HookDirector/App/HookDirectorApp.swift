import SwiftUI

@main
struct HookDirectorApp: App {
    var body: some Scene {
        WindowGroup {
            MainCameraView()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                .onDisappear {
                    UIApplication.shared.isIdleTimerDisabled = false
                }
        }
    }
}
