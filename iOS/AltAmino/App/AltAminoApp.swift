import AltAminoCore
import AltAminoLive
import SwiftUI

@main
struct AltAminoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
    @State private var store: StoreModel?
    @State private var live: LiveCenter?
    @State private var pictureInPicture = ScreeningPictureInPicture()

    var body: some View {
        Group {
            switch session.phase {
            case .signedOut:
                LoginView()
                    .transition(.opacity)
            case .signedIn:
                if let inbox, let store, let live {
                    MainTabView()
                        .environment(inbox)
                        .environment(store)
                        .environment(live)
                        .environment(pictureInPicture)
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
                store = StoreModel(session: session)
                live = LiveCenter(session: session)
                Task { await fresh.load() }
            case .signedOut:
                let ending = live
                Task { await ending?.leave() }
                inbox = nil
                store = nil
                live = nil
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
