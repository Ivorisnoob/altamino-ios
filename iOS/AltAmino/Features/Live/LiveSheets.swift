import AltAminoCore
import AltAminoLive
import SwiftUI

/// Someone in the voice chat: how loud they are for you, muting them for yourself, their profile,
/// and (for hosts) moving them off the stage.
struct LiveMemberSheet: View {
    let call: LiveCall
    let member: LiveMember
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigator) private var navigator

    private var isMe: Bool { member.uid == call.myUid }
    /// The member as the session knows them now (their role can change while this is open).
    private var current: LiveMember { call.status.members.first { $0.uid == member.uid } ?? member }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Avatar(user: member.profile, size: 72)
                NameText(user: member.profile, font: .system(size: 19, weight: .heavy))
                Text(current.role == .speaker ? "On stage" : "Listening")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.top, 22)

            if isMe {
                if call.role == .speaker {
                    wideButton("Leave the Stage", symbol: "arrow.down.circle") {
                        Task { await call.leaveStage() }
                        dismiss()
                    }
                }
            } else {
                volumeControl
            }

            VStack(spacing: 8) {
                wideButton("View Profile", symbol: "person.crop.circle") {
                    dismiss()
                    navigator.push(ProfileRoute(uid: member.uid, ndcId: call.ndcId, preview: member.profile))
                }
                if call.isOrganizer && !isMe && current.role == .speaker {
                    wideButton("Move to Listeners", symbol: "arrow.down.circle", destructive: true) {
                        Task { await call.moveToListeners(member.uid) }
                        dismiss()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .presentationDetents([.height(isMe ? 300 : 400)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
    }

    private var volumeControl: some View {
        let muted = call.isMutedForMe(member.uid)
        let volume = call.volume(for: member.uid)
        return VStack(spacing: 10) {
            HStack {
                Text("Volume for you").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(muted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                    .font(.system(size: 14).monospacedDigit())
                    .foregroundStyle(muted ? .orange : Theme.secondaryText)
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(Theme.secondaryText)
                Slider(value: Binding(get: { volume }, set: { call.setVolume($0, for: member.uid) }), in: 0...2, step: 0.05)
                    .tint(Theme.accent)
                    .disabled(muted)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(Theme.secondaryText)
            }
            Toggle(isOn: Binding(get: { muted }, set: { call.setMutedForMe($0, uid: member.uid) })) {
                Label("Mute for me", systemImage: "speaker.slash")
                    .font(.system(size: 15, weight: .semibold))
            }
            .tint(.orange)
            if volume != 1 && !muted {
                Button("Reset to 100%") { call.setVolume(1, for: member.uid) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func wideButton(_ title: String, symbol: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(destructive ? Color(hex: "#E94B3C") : .white)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Your audio: how loud your mic is sent (with a meter), and everyone's volume for you.
struct LiveAudioSheet: View {
    let call: LiveCall

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Your mic", systemImage: "mic.fill").font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Text("\(Int((call.micVolume * 100).rounded()))%")
                                .font(.system(size: 14).monospacedDigit())
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Slider(value: Binding(get: { call.micVolume }, set: { call.micVolume = $0 }), in: 0...1, step: 0.05)
                            .tint(Theme.accent)
                        MicMeter(call: call)
                    }
                    .padding(.vertical, 4)
                } footer: {
                    Text(call.role == .speaker
                         ? "How loud others hear you. The meter moves while you talk."
                         : "Applies when you're on stage.")
                }

                let others = call.status.members.filter { $0.uid != call.myUid }
                if !others.isEmpty {
                    Section("Volume for you") {
                        ForEach(others) { member in
                            VolumeRow(call: call, member: member)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Audio")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
    }
}

/// A live level meter for your mic, read ~15 times a second while it's on screen.
private struct MicMeter: View {
    let call: LiveCall

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !call.isMicOn)) { _ in
            let level = call.isMicOn ? CGFloat(min(1, call.micLevel * 1.6)) : 0
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.accent, level > 0.8 ? .orange : Theme.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, proxy.size.width * level))
                        .animation(.easeOut(duration: 0.08), value: level)
                }
            }
            .frame(height: 6)
        }
        .accessibilityHidden(true)
    }
}

private struct VolumeRow: View {
    let call: LiveCall
    let member: LiveMember

    var body: some View {
        let muted = call.isMutedForMe(member.uid)
        HStack(spacing: 10) {
            Avatar(user: member.profile, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                NameText(user: member.profile, font: .system(size: 14, weight: .semibold))
                Slider(value: Binding(get: { call.volume(for: member.uid) }, set: { call.setVolume($0, for: member.uid) }), in: 0...2, step: 0.05)
                    .tint(Theme.accent)
                    .disabled(muted)
            }
            Button {
                call.setMutedForMe(!muted, uid: member.uid)
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(muted ? .orange : .white.opacity(0.8))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(muted ? "Unmute \(member.profile.nickname) for me" : "Mute \(member.profile.nickname) for me")
        }
    }
}

/// Everyone listening.
struct LiveListenersSheet: View {
    let call: LiveCall
    @State private var person: LiveMember?

    var body: some View {
        NavigationStack {
            List {
                Section("On stage · \(call.speakers.count)") {
                    ForEach(call.speakers) { row($0) }
                }
                Section("Listening · \(call.listeners.count)") {
                    if call.listeners.isEmpty {
                        Text("No one yet").foregroundStyle(Theme.secondaryText)
                    }
                    ForEach(call.listeners) { row($0) }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("In the voice chat")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $person) { LiveMemberSheet(call: call, member: $0) }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
    }

    private func row(_ member: LiveMember) -> some View {
        Button { person = member } label: {
            HStack(spacing: 10) {
                Avatar(user: member.profile, size: 34)
                NameText(user: member.profile, font: .system(size: 15, weight: .semibold))
                Spacer()
                if member.uid == call.myUid {
                    Text("You").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Hosts: people asking to speak.
struct LiveRequestsSheet: View {
    let call: LiveCall
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(call.speakRequests) { person in
                    HStack(spacing: 10) {
                        Avatar(user: person, size: 36)
                        NameText(user: person, font: .system(size: 15, weight: .semibold))
                        Spacer()
                        Button { Task { await call.decline(person.uid) } } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 34, height: 34)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Decline \(person.nickname)")
                        Button { Task { await call.approve(person.uid) } } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 34, height: 34)
                                .background(Theme.accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Let \(person.nickname) speak")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if call.speakRequests.isEmpty {
                    ContentUnavailableView("No one is waiting", systemImage: "hand.raised")
                }
            }
            .navigationTitle("Asking to speak")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !call.speakRequests.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Decline All", role: .destructive) { Task { await call.declineAll() } }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
    }
}
