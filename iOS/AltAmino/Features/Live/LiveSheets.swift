import AltAminoCore
import AltAminoLive
import SwiftUI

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

/// Everyone in the voice chat, from tapping the count in the stage's strip.
struct LiveListenersSheet: View {
    @Environment(AminoSession.self) private var session
    let room: ChatRoom
    @State private var person: LiveMember?

    var body: some View {
        let status = room.live
        NavigationStack {
            List {
                Section("On stage · \(status.speakers.count)") {
                    ForEach(status.speakers) { row($0) }
                }
                Section("Listening · \(status.listeners.count)") {
                    if status.listeners.isEmpty {
                        Text("No one yet").foregroundStyle(Theme.secondaryText)
                    }
                    ForEach(status.listeners) { row($0) }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("In the voice chat")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $person) { LiveMemberCard(room: room, member: $0) }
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
                if member.uid == session.uid {
                    Text("You").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// The stage's "+": chat members who aren't in the voice chat yet, each with an Invite button
/// that rings them in.
struct LiveInviteSheet: View {
    let room: ChatRoom
    @State private var invited: Set<String> = []
    @State private var failure: String?

    var body: some View {
        let inCall = Set(room.live.members.map(\.uid))
        let people = room.members.filter { !inCall.contains($0.uid) }
        NavigationStack {
            List(people) { person in
                HStack(spacing: 10) {
                    Avatar(user: person, size: 36)
                    NameText(user: person, font: .system(size: 15, weight: .semibold))
                    Spacer()
                    let done = invited.contains(person.uid)
                    Button(done ? "Invited" : "Invite") { invite(person.uid) }
                        .font(.system(size: 14, weight: .bold))
                        .buttonStyle(.borderedProminent)
                        .tint(done ? .gray : Color(hex: "#1FAE8C"))
                        .disabled(done)
                }
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if people.isEmpty && !room.members.isEmpty {
                    ContentUnavailableView("Everyone's here", systemImage: "person.3.fill")
                } else if room.members.isEmpty {
                    ProgressView()
                }
            }
            .navigationTitle("Invite to Voice Chat")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { if room.members.isEmpty { await room.loadMembers() } }
        .alert("Couldn't invite", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
    }

    private func invite(_ uid: String) {
        invited.insert(uid)
        Task {
            do { try await room.inviteToLive(uid) } catch {
                invited.remove(uid)
                failure = AminoError.wrap(error).message
            }
        }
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
