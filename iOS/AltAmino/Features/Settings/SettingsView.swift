import AltAminoCore
import SwiftUI

struct SettingsRoute: Hashable {}

/// Account, storage and about.
struct SettingsView: View {
    @Environment(AminoSession.self) private var session
    @State private var confirmSignOut = false
    @State private var cleared = false

    var body: some View {
        List {
            Section {
                if let me = session.me {
                    HStack(spacing: 12) {
                        Avatar(url: me.icon, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            NameText(user: me, font: .system(size: 17, weight: .bold))
                            if let aminoId = me.aminoId {
                                Text("@\(aminoId)").font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                HStack {
                    Text("Coins")
                    Spacer()
                    Text("\(session.coins ?? 0)").foregroundStyle(Theme.secondaryText).monospacedDigit()
                }
                HStack {
                    Text("Live connection")
                    Spacer()
                    Text(connectionText).foregroundStyle(Theme.secondaryText)
                }
            }
            Section {
                Button(cleared ? "Image Cache Cleared" : "Clear Image Cache") {
                    ImagePipeline.shared.clear()
                    cleared = true
                }
                .disabled(cleared)
            } footer: {
                Text("Pictures load again as you scroll. Your chats and sign-in aren't affected.")
            }
            Section {
                ShareLink(item: DebugLog.fileURL) {
                    Label("Share Debug Log", systemImage: "doc.text.magnifyingglass")
                }
                Button("Clear Debug Log", role: .destructive) { DebugLog.clear() }
            } footer: {
                Text("A record of what the app did (opening chats, loading messages, navigation). Send it when something looks wrong.")
            }
            Section {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(version).foregroundStyle(Theme.secondaryText)
                }
            } footer: {
                Text("AltAmino is a community project and isn't affiliated with Amino or Narvii.")
            }
            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog("Sign out of AltAmino?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await session.signOut() } }
        }
    }

    private var connectionText: String {
        switch session.realtimeState {
        case .online: "Connected"
        case .connecting: "Connecting…"
        default: "Offline"
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
