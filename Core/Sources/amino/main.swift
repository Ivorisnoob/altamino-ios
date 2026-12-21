import AltAminoCore
import Foundation

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

// A small terminal client over the shared core, for checking it against the live server from a Mac.
// The session lives in ~/Library/Application Support/AltAmino/cli-session.json (readable only by you).

let usage = """
usage: amino <command>
  login <email>                 sign in (asks for the password, or reads one line from a pipe)
  logout
  me                            your global profile
  suggested                     suggested communities (works signed out)
  communities                   communities you joined
  chats <ndcId>                 your chats (0 = global)
  messages <ndcId> <threadId>   the newest messages
  existing <ndcId> <uid>        your 1-to-1 chat with someone, if any (read-only)
  send <ndcId> <threadId> <text...>
  listen [seconds]              print realtime events
  room <ndcId> <threadId>       open a chat: live messages, and each line you type is sent
  live <ndcId> <threadId> [s]   a chat's live session (voice chat): who's in it, then changes (read-only)
"""

let storeURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("AltAmino/cli-session.json")
let session = AminoSession(store: FileSessionStore(url: storeURL))
let client = session.client
var args = Array(CommandLine.arguments.dropFirst())
let command = args.isEmpty ? "help" : args.removeFirst()

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

@MainActor func arg(_ index: Int, _ name: String) -> String {
    guard index < args.count else { fail("missing <\(name)>\n\n" + usage) }
    return args[index]
}

@MainActor func intArg(_ index: Int, _ name: String) -> Int {
    guard let value = Int(arg(index, name)) else { fail("<\(name)> must be a number") }
    return value
}

let timeFormat = Date.FormatStyle(date: .abbreviated, time: .shortened)

func line(_ message: ChatMessage) -> String {
    var who = message.author?.nickname ?? message.uid ?? "?"
    if let style = message.author?.nameStyle { who += " [\(style.colors.joined(separator: "→"))]" }
    if let frame = message.author?.avatarFrame { who += " {frame: \(frame.name ?? frame.frameId)}" }
    let body: String
    switch (message.type, message.mediaType) {
    case (0, 0): body = message.content ?? ""
    case (_, 100): body = "[image]"
    case (_, 113), (3, _): body = message.stickerEmoji.map { "[emoji sticker \($0)]" } ?? "[sticker]"
    case (_, 110): body = "[voice note]"
    default: body = "[type \(message.type)] \(message.content ?? "")"
    }
    return "\(message.createdTime.formatted(timeFormat))  \(who): \(body)"
}

@MainActor func run() async throws {
    switch command {
    case "login":
        let email = arg(0, "email")
        // Interactive: ask without echo. Piped (echo pw | amino login email): read one line from stdin.
        let password: String
        if isatty(0) != 0 {
            guard let raw = getpass("Password for \(email): ") else { fail("no password") }
            password = String(cString: raw)
        } else {
            guard let piped = readLine(), !piped.isEmpty else { fail("no password on stdin") }
            password = piped
        }
        try await session.signIn(email: email, password: password)
        print("Signed in as \(session.me?.nickname ?? "?") (\(session.uid ?? "?"))")

    case "logout":
        await session.signOut()
        print("Signed out")

    case "me":
        guard let uid = session.uid else { fail("not signed in; run: amino login <email>") }
        let me = try await client.profile(uid: uid)
        print("\(me.nickname)  uid \(me.uid)  aminoId \(me.aminoId ?? "-")  level \(me.level)  followers \(me.followersCount)")

    case "existing":
        if let thread = try await client.existingPrivateChat(with: arg(1, "uid"), ndcId: intArg(0, "ndcId")) {
            print("\(thread.threadId)  \(thread.displayTitle(me: session.uid))")
        } else {
            print("no chat yet")
        }

    case "store":
        // amino store [groupId]: the store's sections, or every item of one section
        if let group = args.first {
            for item in try await client.storeItems(groupId: group, size: 50) {
                print("\(item.objectId.prefix(8))  \(item.name)  \(item.price)  owned=\(item.isOwned) new=\(item.isNew) frame=\(item.frame != nil) bubble=\(item.bubble != nil)")
            }
        } else {
            for section in try await client.storeSections() {
                print("\(section.groupId)  \(section.name)  \(section.count) items, preview \(section.preview.count)")
            }
            print("bubble in use: \(try await client.currentChatBubbleId(ndcId: 0) ?? "default")")
        }

    case "resolve":
        // amino resolve <url>: where a share link or ndc:// link leads
        let url = URL(string: arg(0, "url"))!
        if let link = AppLink(url) { print("deep link: \(link)") } else { print("server: \(String(describing: try await client.resolveLink(url)))") }

    case "share":
        // amino share <ndcId> <objectType> <objectId>: a share link
        print(String(describing: try await client.shareLink(objectId: arg(2, "objectId"), objectType: intArg(1, "objectType"), ndcId: intArg(0, "ndcId"))))

    case "get":
        // amino get <path> [key=value ...]: raw GET, prints the JSON (read-only, for exploring the API)
        guard let path = args.first else { fail("usage: amino get <path> [key=value ...]") }
        let query = args.dropFirst().compactMap { pair -> (String, String)? in
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }
        let value: JSONValue = try await client.perform(.whole(path, query: Array(query)))
        let data = try JSONEncoder.pretty.encode(value)
        print(String(decoding: data, as: UTF8.self))

    case "bubble":
        // amino bubble <bubbleId>: fetches a bubble skin and lists its pack
        guard let id = args.first else { fail("usage: amino bubble <bubbleId>") }
        let bubble = try await client.chatBubble(id)
        print("\(bubble.name)  custom \(bubble.isCustom)  color \(bubble.textColor ?? "-")  insets \(bubble.contentInsets)  zoom \(bubble.zoomPoint)")
        if let url = bubble.resourceURL {
            let (data, _) = try await URLSession.shared.data(from: url)
            let zip = try ZipReader(data)
            for (name, file) in zip.entries.sorted(by: { $0.key < $1.key }) { print("  \(name)  \(file.count) bytes") }
        }

    case "posts":
        let page = try await client.latestPosts(ndcId: intArg(0, "ndcId"), size: 5)
        for p in page.posts {
            print("\(p.author?.nickname ?? "?"): \(p.title.prefix(40))  ♥\(p.likes) 💬\(p.commentsCount)  cover \(p.cover != nil)  \(PostMarkup.plain(p.content).prefix(50))")
        }

    case "community":
        // amino community <ndcId>: the front page as the app reads it (read-only)
        let ndc = intArg(0, "ndcId")
        async let info = client.community(ndc)
        async let featured = client.featuredPosts(ndcId: ndc, size: 20)
        async let activity = client.activity(ndcId: ndc)
        async let leaders = client.members(.leaders, ndcId: ndc)
        async let board = client.leaderboard(.activeToday, ndcId: ndc, size: 3)
        let community = try await info
        let layout = community.layout ?? .standard
        print("\(community.name)  \(community.membersCount) members  theme \(community.themeColor ?? "-")  layout from server \(community.layout != nil)")
        print("tabs: \(layout.homeTabs.map(\.title)), start \(layout.startTab.title)")
        print("menu: \(layout.menu.map(\.title))  more: \(layout.moreMenu.map(\.title))")
        print("leaderboards: \(layout.leaderboards.map { "\($0.title) \($0.subtitle)" })")
        for entry in try await featured { print("  \(entry.isPinned ? "📌" : "★") \(entry.post.title.prefix(40))  cover \(entry.post.cover != nil)") }
        for topic in try await activity { print("  \(topic.kind.title): \(topic.count)") }
        let staff = try await leaders
        print("leaders: \(staff.count) \(staff.people.map(\.nickname).joined(separator: ", ").prefix(80))")
        for row in try await board { print("  #\(row.profile.nickname.prefix(20))  \(row.activeSeconds / 60) min") }
        for chat in try await client.liveNow(size: 5) {
            print("  live: \(chat.thread.title ?? "?")  \(chat.community?.name ?? "x\(chat.thread.ndcId)")  \(chat.thread.membersCount)  kind \(chat.thread.liveKind)")
        }

    case "stickers":
        for c in try await client.stickerCollections(ndcId: intArg(0, "ndcId")) {
            print("\(c.collectionId)  \(c.name)  \(c.stickers.count) stickers  first \(c.stickers.first?.icon?.absoluteString ?? "-")")
        }

    case "wikis":
        // amino wikis <ndcId> [categoryId]: the catalog's folders and one folder's entries (read-only)
        let ndc = intArg(0, "ndcId")
        let catalog = try await client.wikiCatalog(ndcId: ndc)
        let folder = args.count > 1 ? args[1] : WikiCategory.rootId
        for c in catalog.children(of: folder) { print("📁 \(c.label)  \(c.itemsCount) entries  \(c.subcategoriesCount) folders  \(c.categoryId)") }
        if let all = catalog.allEntries { print("📚 \(all.label)  \(all.itemsCount)") }
        for w in try await client.wikis(ndcId: ndc, categoryId: folder, start: Int(ProcessInfo.processInfo.environment["START"] ?? "0") ?? 0,
                                         size: Int(ProcessInfo.processInfo.environment["SIZE"] ?? "5") ?? 5).posts {
            print("• \(w.postId)  \(w.title)  by \(w.author?.nickname ?? "?")  ♥\(w.likes)  props \(w.props.map { "\($0.title)=\($0.value)(\($0.kind))" })  keywords \(w.keywords)  cover \(w.cover != nil)")
        }

    case "checkin":
        // amino checkin <ndcId>: checks in (already checked in today = nothing happens)
        do {
            let r = try await client.checkIn(ndcId: intArg(0, "ndcId"))
            print(r.map { "checked in: +\($0.claimedCoins) coins, +\($0.reputation) rep, streak \($0.streak), lucky draw \($0.canPlayLuckyDraw.map(String.init) ?? "?")" } ?? "already checked in today")
        } catch {
            print("ERROR \(error)")
        }

    case "playlist":
        // amino playlist <ndcId> <threadId>: a running screening room's playlist, raw (read-only)
        let ndcId = intArg(0, "ndcId"), threadId = arg(1, "threadId")
        await session.start()
        for _ in 0..<100 where session.realtimeState != .online { try await Task.sleep(for: .milliseconds(100)) }
        await session.realtime.enterThread(ndcId: ndcId, threadId: threadId)
        do {
            let playlist = try await session.realtime.screeningPlaylist(ndcId: ndcId, threadId: threadId)
            print("status \(playlist.status), current \(playlist.currentIndex.map(String.init) ?? "-"), \(playlist.items.count) items")
            for (index, item) in playlist.items.enumerated() {
                let mark = index == playlist.currentIndex ? "▶" : (item.isDone ? "✓" : " ")
                print("\(mark) \(item.kind) \(Int(item.duration))s  \(item.title)  \(item.author ?? "")  \(item.youtubeId ?? "")")
            }
        } catch {
            print("ERROR \(error)")
        }
        await session.realtime.leaveThread(ndcId: ndcId, threadId: threadId)

    case "youtube":
        // amino youtube <link or id>: the server's copy of a YouTube video for screening rooms
        guard let videoId = ScreeningItem.youtubeId(in: arg(0, "link")) else { fail("not a YouTube link") }
        for attempt in 1...20 {
            let video = try await client.youTubeVideo(id: videoId)
            print("\(attempt): \(video)")
            if case .pending = video { try await Task.sleep(for: .seconds(3)) } else { break }
        }

    case "live-now":
        // amino live-now: live chats across communities, with their kind (read-only)
        for chat in try await client.liveNow(size: 50) {
            print("\(chat.thread.liveKind)  x\(chat.thread.ndcId) \(chat.thread.threadId)  \(chat.thread.title ?? "?")  \(chat.community?.name ?? "")  \(chat.thread.membersCount) members")
        }

    case "checkin-all":
        // amino checkin-all: the server's bulk check-in (checks in everywhere not done today)
        let r = try await client.checkInToAll()
        print("+\(r.coins) coins, +\(r.reputation) rep, remaining \(r.remaining)")
        for i in r.items { print("  x\(i.ndcId) \(i.status) streak \(i.streak)") }

    case "checkin-status":
        // amino checkin-status <ndcId>: today's check-in and Lucky Draw state (read-only)
        let s = try await client.checkInStatus(ndcId: intArg(0, "ndcId"))
        print("checked in today \(s.hasCheckedInToday)  streak \(s.streak)  lucky draw open \(s.canPlayLuckyDraw.map(String.init) ?? "?")")

    case "wiki":
        // amino wiki <ndcId> <itemId>: one entry (read-only)
        guard args.count > 1 else { fail("usage: amino wiki <ndcId> <itemId>") }
        let w = try await client.post(ndcId: intArg(0, "ndcId"), id: args[1], kind: .wiki)
        print("\(w.title) [\(w.kind)]  by \(w.author?.nickname ?? "?")  ♥\(w.likes) 💬\(w.commentsCount)  media \(w.media.count)  bg \(w.backgroundColor ?? "-")  bgImage \(w.backgroundImage != nil)  curated \(w.isCurated)  inMyFavorites \(w.inMyFavorites.map(String.init) ?? "-")")
        print(ProcessInfo.processInfo.environment["FULL"] != nil ? w.content : String(w.content.prefix(200)))
        for c in try await client.postComments(ndcId: w.ndcId, id: w.postId, kind: .wiki, size: 3) { print("  💬 \(c.author?.nickname ?? "?"): \(c.content.prefix(60))") }

    case "pack":
        // amino pack <ndcId> <collectionId>: one sticker pack, its price and whether you have it (read-only)
        guard args.count > 1 else { fail("usage: amino pack <ndcId> <collectionId>") }
        let p = try await client.stickerCollection(args[1], ndcId: intArg(0, "ndcId"))
        print("\(p.name) by \(p.authorName ?? "?")  \(p.stickersCount) stickers (\(p.stickers.count) loaded)  price \(p.price)  owned \(p.isOwned)  active \(p.isActivated)")

    case "notifications":
        for n in try await client.notifications(ndcId: args.isEmpty ? 0 : intArg(0, "ndcId"), size: 8) {
            print("\(n.createdTime.formatted())  \(n.who?.nickname ?? "?") \(n.summary)  \(n.objectText ?? "")")
        }

    case "profile":
        // amino profile <ndcId> <uid>: profile and the newest wall comments (read-only)
        let ndc = intArg(0, "ndcId")
        guard args.count > 1 else { fail("usage: amino profile <ndcId> <uid>") }
        let p = try await client.profile(uid: args[1], ndcId: ndc)
        print("\(p.nickname)  LV\(p.level)  rep \(p.reputation)  following \(p.followingCount)  followers \(p.followersCount)  wall \(p.wallCount)  streak \(p.checkInStreak)  followStatus \(p.followingStatus)  bg \(p.background?.absoluteString ?? "-")")
        for c in try await client.wall(uid: args[1], ndcId: ndc, size: 5) {
            print("  \(c.author?.nickname ?? "?"): \(c.content.prefix(50))  ♥\(c.votes)\(c.isLiked ? " (liked)" : "")")
        }

    case "suggested":
        for c in try await client.suggestedCommunities(size: 15) {
            print(String(format: "%7d  %@  (%d members)", c.ndcId, c.name, c.membersCount))
        }

    case "communities":
        for c in try await client.joinedCommunities() {
            print(String(format: "%7d  %@  theme %@", c.ndcId, c.name, c.themeColor ?? "-"))
        }

    case "chats":
        let ndc = intArg(0, "ndcId")
        for t in try await client.joinedChats(ndcId: ndc) {
            let last = t.lastMessage?.content.map { String($0.prefix(40)) } ?? "-"
            print("\(t.hasUnread ? "●" : " ") \(t.threadId)  \(t.displayTitle(me: session.uid))  — \(last)")
        }

    case "messages":
        let page = try await client.messages(ndcId: intArg(0, "ndcId"), threadId: arg(1, "threadId"), size: 25)
        for m in page.messages.reversed() { print(line(m)) }
        print("(older page token: \(page.nextPageToken == nil ? "none" : "yes"))")

    case "send":
        let text = args.dropFirst(2).joined(separator: " ")
        guard !text.isEmpty else { fail("missing <text>") }
        let ref = AminoClient.makeClientRefId()
        let sent = try await client.sendText(text, ndcId: intArg(0, "ndcId"), threadId: arg(1, "threadId"), clientRefId: ref)
        print("sent \(sent.messageId)  clientRefId echoed: \(sent.clientRefId == ref)")

    case "listen":
        let seconds = args.first.flatMap(Int.init) ?? 60
        await session.start()
        let watcher = session.subscribe { core in
                guard case .realtime(let event) = core else { return }
                switch event {
                case .state(let s): print("[state] \(s)")
                case .message(let m): print("[message x\(m.ndcId) \(m.threadId.prefix(8))] \(line(m))")
                case .chatNotification(let ndc, let tid, let kind): print("[notification x\(ndc)] thread \(tid ?? "-") kind \(kind)")
                case .typing(_, let tid, let users, let started): print("[typing \(tid.prefix(8))] \(users.map(\.nickname)) \(started ? "started" : "stopped")")
                case .live(let live): print("[live \(live.threadId.prefix(8))] \(live)")
                case .other(let t, _): print("[t \(t)]")
                }
        }
        try await Task.sleep(for: .seconds(seconds))
        watcher.cancel()
        try await Task.sleep(for: .seconds(seconds))

    case "room":
        await session.start()
        let room = session.chatRoom(ndcId: intArg(0, "ndcId"), threadId: arg(1, "threadId"))
        room.isVisible = true
        await room.load()
        if let error = room.state.error { fail("couldn't open the chat: \(error.message)") }
        print("— \(room.thread?.displayTitle(me: session.uid) ?? room.threadId), \(room.entries.count) messages —")
        for e in room.entries.suffix(15) { print(line(e.message)) }
        var shown = Set(room.entries.map(\.id))
        var delivery: [String: ChatRoom.Delivery] = [:]
        // Print changes as the room updates.
        Task { @MainActor in
            while true {
                for e in room.entries {
                    if !shown.contains(e.id) {
                        shown.insert(e.id)
                        print(line(e.message) + (e.delivery == .sent ? "" : "  (sending…)"))
                    } else if delivery[e.id] != e.delivery, delivery[e.id] != nil || e.delivery != .sent {
                        switch e.delivery {
                        case .sent: print("  ✓ delivered: \(e.message.messageId)")
                        case .failed(let why): print("  ✗ failed: \(why)")
                        case .sending: break
                        }
                    }
                    delivery[e.id] = e.delivery
                }
                if !room.typingUsers.isEmpty { print("  … \(room.typingUsers.map(\.nickname).joined(separator: ", ")) typing") }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        print("Type a message and press return to send. Ctrl-D quits.")
        while true {
            let line: String? = await Task.detached { readLine() }.value
            guard let line else { break }
            await room.send(line)
        }

    case "live":
        let ndcId = intArg(0, "ndcId"), threadId = arg(1, "threadId")
        let seconds = args.count > 2 ? Int(args[2]) ?? 5 : 5
        await session.start()
        for _ in 0..<100 where session.realtimeState != .online { try await Task.sleep(for: .milliseconds(100)) }
        guard session.realtimeState == .online else { fail("the websocket didn't connect") }
        let watcher = session.subscribe { core in
            switch core {
            case .realtime(.live(let live)): print("[live] \(live)")
            case .realtime(.other(let t, let o)) where t != 116 && t != 117: print("[t \(t)] \(o)")
            default: break
            }
        }
        await session.realtime.enterThread(ndcId: ndcId, threadId: threadId)
        let members = try await session.realtime.liveMembers(ndcId: ndcId, threadId: threadId)
        let status = session.lives.status(threadId: threadId)
        print("live members: \(members.count)")
        for m in members { print("  \(m.role) \(m.profile.nickname) (\(m.uid)) channelUid \(m.channelUid) crc \(LiveMember.channelUid(forUid: m.uid))") }
        try await Task.sleep(for: .seconds(seconds))
        print("status: \(session.lives.status(threadId: threadId).kind), was \(status.kind)")
        await session.realtime.leaveThread(ndcId: ndcId, threadId: threadId)
        watcher.cancel()

    default:
        print(usage)
    }
}

do {
    try await run()
} catch let error as AminoError {
    fail("error: \(error.message) \(error.code.map { "(code \($0))" } ?? "")")
}
