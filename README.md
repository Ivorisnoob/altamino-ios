# AltAmino for iOS (and later macOS)

A native client for AltAmino, built from scratch.

## Install

Add this source in SideStore or AltStore (Sources → +), then install AltAmino from it:

```
https://raw.githubusercontent.com/Ivorisnoob/altamino-ios/main/source.json
```

New versions show up there as updates. The IPA is also attached to each
[release](https://github.com/Ivorisnoob/altamino-ios/releases).

## Layout

- `Core/`: a Swift package shared by every app.
  - **AminoKit** talks to the servers: request signing and device IDs, sessions that renew
    themselves, the API calls, the models, and the realtime websocket. No UI, no app state.
  - **AltAminoCore** is the app state on top of it: `AminoSession` (sign-in, launch restore,
    realtime), `ChatInbox` (every community's chats), `ChatList`, `ChatRoom` (+ `ChatSettings`),
    `ProfileModel`, `PostFeed`/`PostModel`, `NotificationList` and `StickerLibrary`. All
    `@Observable` and `@MainActor`, so SwiftUI on iOS and macOS can use them directly.
  - **amino** is a command line tool over the core, for checking it against the live server from a Mac.
- `iOS/`: the iPhone app (UI only; everything else comes from Core).

## Core design

- **Sessions.** Signing in returns a sid (lasts a day) and a login secret (90 days, renewed with
  every sid). The client stores the secret, never the password, and renews the sid on its own
  when a call gets "session expired" (105). Concurrent calls share one renewal. If the server
  rejects the secret (password changed, ban), the session ends and the app goes to sign-in.
- **Clock.** Signed bodies carry a timestamp the server only accepts within 5 minutes. The client
  follows the server's clock (from `api:timestamp`) when the device clock is off, and re-signs
  once if a request still comes back "expired" (10501).
- **Retries.** Reads (GET) retry twice on dropped connections and 502/503/504. Writes never
  retry on their own, so a message can't be sent twice.
- **Realtime.** One websocket while signed in, with backoff and jitter on reconnect, pings
  every 25 s, and session renewal when the server closes it for an expired sid. After a
  reconnect, open chats and chat lists reload so nothing missed stays missing.
- **Sending.** A message shows at once as "sending" and is swapped for the server's copy by
  its `clientRefId`, whether the send call or the websocket answers first. Failed messages
  stay with a retry.
- **Cache.** The last good answer for joined communities, chat lists and each chat's newest
  messages is kept on disk per account (cleared on sign out), so screens open instantly and
  refresh behind.
- **Lenient decoding.** The server is a reimplementation and field types vary, so models read
  every field leniently and lists skip items that don't decode instead of failing.

## Command line

```sh
cd Core
swift run amino suggested               # works signed out
swift run amino login you@example.com   # asks for the password
swift run amino communities
swift run amino chats <ndcId>
swift run amino room <ndcId> <threadId> # live chat in the terminal
swift run amino profile <ndcId> <uid>    # profile and wall
swift run amino posts <ndcId>            # newest posts
swift run amino stickers <ndcId>         # your sticker packs
swift run amino notifications [ndcId]
swift run amino bubble <bubbleId>        # a chat bubble skin and its pack
swift run amino get <path> [k=v ...]     # raw GET, prints JSON
```

The CLI keeps its session in `~/Library/Application Support/AltAmino/cli-session.json`.

## The app

Tabs: Discover, Communities, Chats, Store. Building an IPA for sideloading: `scripts/build-ipa.sh [out.ipa]`.

- **Discover:** suggested communities and search; community pages with join/leave.
- **Communities:** the grid with unread counts and "Check in to all".
- **Community page:** a posts feed (read, like, comment, write with photos), your chats and public chats.
- **Chats:** a rail of Recent, Global and each community, plus a button to start a private or group chat.
- **Chat:**
  - live messages, typing and read receipts;
  - text, photos, stickers and voice notes; replies, reactions, delete, links;
  - YouTube and video cards, a full-screen photo viewer;
  - name colours, LV badges and role tags, and store bubble skins;
  - jump to the newest message, and a Join button for public chats you haven't joined.
- **Chat settings:** members, Do Not Disturb, Pin, Change Background (hosts), Leave.
- **Profile:** effects, follow, chat, wall with likes, follower lists, Edit Profile, Settings.
- **Notifications:** from every community, opening the chat or person.

- **Voice chats:** listen as soon as you open a live chat, go on stage, hosts' controls; LIVE tags in every chat list.
- **Also:** wikis, the Store, avatar frames, AltMark formatting in posts, bios and chats.

Not built yet: video, avatar and screening rooms, quizzes and polls, push notifications.
