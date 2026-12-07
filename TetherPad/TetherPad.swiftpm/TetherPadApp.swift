import SwiftUI
import UIKit

@main
struct TetherPadApp: App {
    @StateObject private var store = PhotoStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onAppear { activate() }
                .onChange(of: scenePhase) { _, phase in
                    // iOS는 백그라운드 앱의 서버를 멈추므로, 다시 앞으로 오면 서버를 다시 켭니다.
                    if phase == .active { activate() }
                }
        }
    }

    private func activate() {
        store.startServer()
        // 촬영 중 화면이 꺼지면 앱이 멈추므로 자동 잠금을 끕니다.
        UIApplication.shared.isIdleTimerDisabled = true
    }
}
