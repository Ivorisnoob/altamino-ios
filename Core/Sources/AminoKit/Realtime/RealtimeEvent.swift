import Foundation

public enum RealtimeState: Sendable, Equatable {
    case offline
    case connecting
    case online
}

/// Something the server pushed over the websocket.
public enum RealtimeEvent: Sendable {
    /// The connection went up or down. After `.online`, re-send any subscriptions.
    case state(RealtimeState)
    /// A new chat message (t 1000), including ones this account sent.
    case message(ChatMessage)
    /// A chat notification (t 10), e.g. a message in a chat that isn't open.
    case chatNotification(ndcId: Int, threadId: String?, kind: Int)
    /// Who is typing in a chat (t 400 on a users-*-typing-at topic). Needs a typing subscription.
    case typing(ndcId: Int, threadId: String, users: [UserProfile], started: Bool)
    /// Anything else, raw.
    case other(type: Int, payload: JSONValue)
}

/// Parses incoming frames.
enum FrameParser {
    private struct Header: Decodable { let t: Int }

    private struct MessageFrame: Decodable {
        let o: Payload
        struct Payload: Decodable {
            let ndcId: Int?
            let chatMessage: ChatMessage
        }
    }

    private struct TopicFrame: Decodable {
        let o: Payload
        struct Payload: Decodable {
            let ndcId: Int?
            let topic: String
            let userProfileList: LossyArray<UserProfile>?
        }
    }

    static func parse(_ data: Data) -> RealtimeEvent? {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { return nil }
        switch header.t {
        case 1000:
            guard let frame = try? decoder.decode(MessageFrame.self, from: data) else { break }
            var message = frame.o.chatMessage
            if let ndc = frame.o.ndcId { message.ndcId = ndc }
            return .message(message)
        case 10:
            guard let raw = try? decoder.decode(JSONValue.self, from: data), let o = raw["o"] else { break }
            return .chatNotification(
                ndcId: o["ndcId"]?.int ?? 0,
                threadId: o["threadId"]?.string,
                kind: o["payload"]?["notifType"]?.int ?? 0
            )
        case 400:
            guard let frame = try? decoder.decode(TopicFrame.self, from: data),
                  let typing = TypingTopic(frame.o.topic) else { break }
            return .typing(
                ndcId: frame.o.ndcId ?? typing.ndcId,
                threadId: typing.threadId,
                users: frame.o.userProfileList?.items ?? [],
                started: typing.started
            )
        default:
            break
        }
        let payload = (try? decoder.decode(JSONValue.self, from: data))?["o"] ?? .null
        return .other(type: header.t, payload: payload)
    }
}

/// "ndtopic:x123:users-start-typing-at:<threadId>" and friends.
struct TypingTopic {
    let ndcId: Int
    let threadId: String
    let started: Bool

    init?(_ topic: String) {
        let parts = topic.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "ndtopic" else { return nil }
        switch parts[2] {
        case "users-start-typing-at": started = true
        case "users-end-typing-at": started = false
        default: return nil
        }
        ndcId = parts[1] == "g" ? 0 : Int(parts[1].dropFirst()) ?? 0
        threadId = String(parts[3])
    }

    static func name(ndcId: Int, threadId: String, started: Bool) -> String {
        let scope = ndcId == 0 ? "g" : "x\(ndcId)"
        return "ndtopic:\(scope):users-\(started ? "start" : "end")-typing-at:\(threadId)"
    }
}
