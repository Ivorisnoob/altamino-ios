import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's voice chat buttons in the message bar: "•••", then a teal Join before you're in, or
/// your mic and the red hang-up once you are. Listeners get a raised hand instead of the mic
/// (members only: people who haven't joined a public chat can listen but not speak).
struct LiveBarControls: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom

    @State private var confirmLeave = false
    @State private var showAudio = false
    @State private var showReport = false
    @State private var micDenied = false

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }
    private var isOrganizer: Bool { room.thread?.isOrganizer(session.uid) ?? false }

    var body: some View {
        HStack(spacing: 6) {
            more
            if let call {
                if call.role == .speaker {
                    micButton(call)
                } else if call.role == .listener, call.canTakeStage {
                    handButton(call)
                }
                hangUp(call)
            } else {
                joinButton
            }
        }
        .animation(.snappy, value: call?.role)
        .sheet(isPresented: $showAudio) { if let call { LiveAudioSheet(call: call) } }
        .sheet(isPresented: $showReport) {
            ReportSheet(name: room.thread?.title ?? "this chat") { reason, details in
                await room.report(reason, details: details)
            }
        }
        .alert("Microphone access is off", isPresented: $micDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow AltAmino to use the microphone in Settings to talk in voice chats.")
        }
    }

    // MARK: - •••

    private var more: some View {
        Menu {
            if let call {
                Button {
                    call.prefersSpeaker.toggle()
                } label: {
                    Label(call.prefersSpeaker ? "Speaker" : "Earpiece",
                          systemImage: call.prefersSpeaker ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                Button { showAudio = true } label: { Label("Audio", systemImage: "slider.horizontal.3") }
            }
            if isOrganizer, let access = room.thread?.stageAccess {
                Menu {
                    Picker("Who can speak", selection: Binding(get: { access }, set: { setAccess($0) })) {
                        Text("Anyone").tag(StageAccess.open)
                        Text("Ask a Host First").tag(StageAccess.approval)
                        Text("Invited Only").tag(StageAccess.inviteOnly)
                    }
                } label: {
                    Label("Permissions", systemImage: "lock.fill")
                }
            }
            Button { showReport = true } label: { Label("Report", systemImage: "flag.fill") }
            if let call, call.isOrganizer {
                Divider()
                Button(role: .destructive) { Task { await call.endForEveryone() } } label: {
                    Label("End for Everyone", systemImage: "xmark.circle.fill")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 38)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Voice chat options")
    }

    // MARK: - Buttons

    private var joinButton: some View {
        Button {
            guard let thread = room.thread else { return }
            Task { await live.enter(thread, starting: false) }
        } label: {
            HStack(spacing: 5) {
                if live.isJoining {
                    ProgressView().controlSize(.small).tint(.white)
                } else {
                    Image(systemName: "phone.fill").font(.system(size: 13, weight: .bold))
                }
                Text("JOIN").font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color(hex: "#1FAE8C"), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(live.isJoining || room.thread == nil)
        .accessibilityLabel("Join the voice chat")
    }

    private func micButton(_ call: LiveCall) -> some View {
        Button {
            Task {
                if !call.isMicOn, await !LiveAudio.requestMicrophone() { micDenied = true; return }
                await call.setMic(!call.isMicOn)
            }
        } label: {
            Image(systemName: call.isMicOn ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(call.isMicOn ? .white : Theme.unreadRed)
                .frame(width: 38, height: 38)
                .background(.white.opacity(call.isMicOn ? 0.18 : 0.92), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(call.phase != .live && call.phase != .reconnecting)
        .sensoryFeedback(.impact(weight: .light), trigger: call.isMicOn)
        .accessibilityLabel(call.isMicOn ? "Mute your mic" : "Unmute your mic")
    }

    /// Listeners: step up (when anyone may speak), ask, or take the request back.
    private func handButton(_ call: LiveCall) -> some View {
        Button {
            Task {
                if call.canSpeakFreely { await call.goOnStage() }
                else if call.hasAskedToSpeak { await call.withdrawRequest() }
                else { await call.askToSpeak() }
            }
        } label: {
            Image(systemName: call.canSpeakFreely ? "mic.badge.plus" : "hand.raised.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(call.hasAskedToSpeak ? Color(hex: "#0E3B30") : .white)
                .frame(width: 38, height: 38)
                .background(call.hasAskedToSpeak ? Theme.accent : .white.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(call.canSpeakFreely ? "Go on stage" : call.hasAskedToSpeak ? "Take back your request to speak" : "Ask to speak")
    }

    private func hangUp(_ call: LiveCall) -> some View {
        Button { confirmLeave = true } label: {
            Image(systemName: "phone.down.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Theme.unreadRed, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Leave the voice chat")
        .confirmationDialog("Leave the voice chat?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { Task { await live.leave() } }
            if call.isOrganizer {
                Button("End for Everyone", role: .destructive) { Task { await call.endForEveryone() } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func setAccess(_ access: StageAccess) {
        Task {
            do { try await room.setStageAccess(access) } catch { live.notice = AminoError.wrap(error).message }
        }
    }
}
