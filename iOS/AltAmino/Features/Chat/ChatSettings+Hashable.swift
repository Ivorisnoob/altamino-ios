import AltAminoCore

extension ChatSettings: @retroactive Hashable {
    public nonisolated static func == (a: ChatSettings, b: ChatSettings) -> Bool { a === b }
    public nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
