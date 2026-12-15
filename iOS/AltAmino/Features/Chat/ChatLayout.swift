import AltAminoCore
import Foundation

/// Turns a room's messages into rows: time separators, system lines and messages, with
/// consecutive messages from one person grouped under a single name and avatar.
enum ChatLayout {
    enum Row: Identifiable {
        case separator(id: String, date: Date)
        case system(id: String, text: String)
        case message(MessageRowModel)

        var id: String {
            switch self {
            case .separator(let id, _), .system(let id, _): id
            case .message(let model): model.id
            }
        }
    }

    /// A gap this long starts a new time separator (and a new group).
    static let separatorGap: TimeInterval = 15 * 60
    /// Messages from one person closer than this share a header.
    static let groupGap: TimeInterval = 5 * 60

    static func rows(_ entries: [ChatRoom.Entry], me: String?, isGroup: Bool) -> [Row] {
        var rows: [Row] = []
        rows.reserveCapacity(entries.count + 8)
        var previous: ChatMessage?
        for (index, entry) in entries.enumerated() {
            let message = entry.message
            let gapBefore = previous.map { message.createdTime.timeIntervalSince($0.createdTime) } ?? .infinity
            if gapBefore >= separatorGap && message.createdTime > .distantPast {
                rows.append(.separator(id: "sep-\(entry.id)", date: message.createdTime))
            }
            if let system = systemText(message) {
                rows.append(.system(id: entry.id, text: system))
                previous = nil
                continue
            }
            guard showsAsMessage(message) else { continue }
            let next = entries.dropFirst(index + 1).first?.message
            let startsGroup = previous == nil || previous?.uid != message.uid || gapBefore >= groupGap
            let endsGroup = next == nil || next?.uid != message.uid || systemText(next!) != nil
                || next!.createdTime.timeIntervalSince(message.createdTime) >= groupGap
            rows.append(.message(MessageRowModel(
                entry: entry,
                isMine: message.uid == me,
                showsHeader: startsGroup && isGroup && message.uid != me,
                showsAvatar: startsGroup,
                isLastInGroup: endsGroup
            )))
            previous = message
        }
        return rows
    }

    private static func showsAsMessage(_ message: ChatMessage) -> Bool {
        message.isRegular
    }

    /// Joins, leaves, calls and other notices, written as Amino writes them.
    static func systemText(_ message: ChatMessage) -> String? {
        let name = message.author?.nickname ?? "Someone"
        if message.isHidden { return "This message was removed." }
        switch message.type {
        case 0, 2, 3, 4: return nil
        case 100: return message.content ?? "This message was removed."
        case 101: return "\(name) joined the conversation."
        case 102: return "\(name) left the conversation."
        case 103: return "\(name) started the conversation."
        case 107: return "\(name) started a voice chat."
        case 108: return "\(name) started a video chat."
        case 109: return "\(name) started an avatar chat."
        case 110: return "Voice chat ended."
        case 111: return "Video chat ended."
        case 112: return "Avatar chat ended."
        case 114: return "\(name) started a screening room."
        case 115: return "Screening room ended."
        default:
            if let content = message.content, !content.isEmpty { return content }
            return nil
        }
    }
}

struct MessageRowModel: Identifiable {
    let entry: ChatRoom.Entry
    let isMine: Bool
    let showsHeader: Bool
    let showsAvatar: Bool
    let isLastInGroup: Bool

    var id: String { entry.id }
    var message: ChatMessage { entry.message }
}
