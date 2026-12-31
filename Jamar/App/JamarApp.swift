import SwiftUI

@main
struct JamarApp: App {
    @State private var studio = Studio()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            StudioView()
                .environment(studio)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .defersSystemGestures(on: .bottom)
                .onOpenURL { studio.receive($0) }
                .onAppear {
                    studio.wake()
                    #if targetEnvironment(simulator)
                    SelfCheck.run(studio)
                    #endif
                }
        }
        .onChange(of: phase) { _, now in
            if now == .active {
                studio.wake()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { studio.emptyInbox() }
            }
            if now == .background { studio.sleep() }
        }
    }
}
