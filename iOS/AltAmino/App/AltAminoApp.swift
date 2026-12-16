import AltAminoCore
import SwiftUI

@main
struct AltAminoApp: App {
    @State private var session = AminoSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
    }
}

/// Sign-in or the app, and the app lifecycle.
struct RootView: View {
    @Environment(AminoSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var inbox: ChatInbox?

    var body: some View {
        Group {
            switch session.phase {
            case .signedOut:
                LoginView()
                    .transition(.opacity)
            case .signedIn:
                if let inbox {
                    MainTabView()
                        .environment(inbox)
                        .transition(.opacity)
                } else {
                    Theme.background.ignoresSafeArea()
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: session.phase)
        .task {
            BubbleSkins.shared.client = session.client
            let info = Bundle.main.infoDictionary
            DebugLog.log("app", "launch \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?")), iOS \(UIDevice.current.systemVersion)")
            await session.start()
        }
        .onChange(of: session.phase, initial: true) { _, phase in
            switch phase {
            case .signedIn:
                let fresh = ChatInbox(session: session)
                inbox = fresh
                Task { await fresh.load() }
            case .signedOut:
                inbox = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await session.resume() }
            case .background: Task { await session.suspend() }
            default: break
            }
        }
    }
}
