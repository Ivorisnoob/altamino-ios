import AltAminoCore
import AltAminoLive
import AminoKit
import SwiftUI

/// The top of a chat while a screening room runs: the screen, then who's hosting, who's watching,
/// and what's up next. (Amino stacks the video over the voice-chat stage; this keeps the video and
/// folds the six seats into one row, since in a screening people watch more than they talk.)
struct ScreeningStage: View {
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom
    let thread: ChatThread?
    /// The keyboard is up: the people row folds away so the messages keep some room.
    var isCompact = false
    var onPerson: (LiveMember) -> Void = { _ in }

    @State private var fullScreen = false
    @State private var showPlaylist = false
    @State private var showEveryone = false
    @State private var showInvite = false
    @State private var showRequests = false

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }
    private var status: LiveBoard.Status { room.live }
    private var host: LiveMember? {
        status.speakers.first { $0.uid == call?.screening?.presenterUid }
            ?? status.speakers.first { $0.uid == (room.thread ?? thread)?.host?.uid }
            ?? status.speakers.first
    }
    private var playlist: ScreeningPlaylist { call?.screening?.playlist ?? status.playlist ?? ScreeningPlaylist() }
    private var upNext: ScreeningItem? {
        guard let index = playlist.currentIndex else { return playlist.items.first }
        return playlist.items.indices.contains(index + 1) ? playlist.items[index + 1] : nil
    }

    var body: some View {
        VStack(spacing: 8) {
            ScreeningPlayerView(status: status, call: call, style: .inline,
                                usesPictureInPicture: !fullScreen,
                                onExpand: { fullScreen = true },
                                onPlaylist: { showPlaylist = true })
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            if !isCompact {
                peopleRow.transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .animation(.snappy, value: isCompact)
        .animation(.snappy, value: status.members.map(\.uid))
        .fullScreenCover(isPresented: $fullScreen) {
            ScreeningFullScreen(room: room)
        }
        .sheet(isPresented: $showPlaylist) {
            ScreeningPlaylistSheet(room: room)
        }
        .sheet(isPresented: $showEveryone) {
            LiveListenersSheet(room: room) { member in
                showEveryone = false
                onPerson(member)
            }
        }
        .sheet(isPresented: $showInvite) { LiveInviteSheet(room: room) }
        .sheet(isPresented: $showRequests) { if let call { LiveRequestsSheet(call: call) } }
    }

    private var peopleRow: some View {
        HStack(spacing: 8) {
            if let host {
                Button { onPerson(host) } label: {
                    HStack(spacing: 7) {
                        LiveSeat(member: host, call: call, size: 30, label: .none)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Hosting").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                            NameText(user: host.profile, font: .system(size: 13, weight: .semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 110, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
            }

            Button { showEveryone = true } label: {
                HStack(spacing: -8) {
                    ForEach(status.members.filter { $0.uid != host?.uid }.prefix(3)) { member in
                        Avatar(user: member.profile, size: 24)
                            .overlay(Circle().strokeBorder(Theme.background, lineWidth: 1.5))
                    }
                    Text("\(status.members.count)")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.leading, 12)
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(status.members.count) watching")
            .accessibilityHint("Shows everyone")

            Spacer(minLength: 0)

            if let call, call.isOrganizer, !call.speakRequests.isEmpty {
                Button { showRequests = true } label: {
                    Label("\(call.speakRequests.count)", systemImage: "hand.raised.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Theme.accent.opacity(0.35), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(call.speakRequests.count) asking to speak")
            }

            Button { showPlaylist = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet").font(.system(size: 12, weight: .bold))
                    if let upNext {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Up next").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.55))
                            Text(upNext.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: 110, alignment: .leading)
                    } else {
                        Text("Playlist").font(.system(size: 12, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(upNext.map { "Playlist, up next: \($0.title)" } ?? "Playlist")

            if (room.thread ?? thread)?.isMember == true {
                Button { showInvite = true } label: {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Invite people")
            }
        }
    }
}

/// The screening full screen and sideways.
struct ScreeningFullScreen: View {
    @Environment(LiveCenter.self) private var live
    @Environment(\.dismiss) private var dismiss
    let room: ChatRoom
    @State private var showPlaylist = false

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }

    var body: some View {
        ScreeningPlayerView(status: room.live, call: call, style: .fullScreen,
                            onPlaylist: { showPlaylist = true },
                            onClose: { dismiss() })
            .ignoresSafeArea()
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .onAppear { Orientation.lock(.landscape) }
            .onDisappear { Orientation.lock(.portrait) }
            // The session ended under you.
            .onChange(of: call == nil) { _, ended in if ended { dismiss() } }
            .sheet(isPresented: $showPlaylist) { ScreeningPlaylistSheet(room: room) }
    }
}
