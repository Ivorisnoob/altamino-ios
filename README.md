# AltAmino for iOS (and later macOS)

A native client for AltAmino, built from scratch.

## Layout

- `Core/`: a Swift package shared by every app.
  - **AminoKit** talks to the servers: request signing and device IDs, sessions that renew
    themselves, the API calls, the models, and the realtime websocket. No UI, no app state.
  - **AltAminoCore** is the app state on top of it: `AminoSession` (sign-in, launch restore,
    realtime), `CommunityList`, `ChatList` and `ChatRoom`. All `@Observable` and
    `@MainActor`, so SwiftUI on iOS and macOS can use them directly.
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
```

The CLI keeps its session in `~/Library/Application Support/AltAmino/cli-session.json`.
