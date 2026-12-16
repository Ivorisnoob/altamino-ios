import Foundation

/// Something sold in the store: an avatar frame, a chat bubble or a sticker pack.
public struct StoreItem: Sendable, Hashable, Identifiable, Decodable {
    public enum Kind: Int, Sendable {
        case stickerPack = 114, chatBubble = 116, avatarFrame = 122

        /// The store's sectionGroupId for this kind.
        public var groupId: String {
            switch self {
            case .stickerPack: "sticker"
            case .chatBubble: "chat-bubble"
            case .avatarFrame: "avatar-frame"
            }
        }
    }

    /// How it can be had (itemRestrictionInfo.restrictType).
    public enum Price: Sendable, Hashable {
        case free
        case coins(Int)
        case aminoPlus
    }

    public let objectId: String
    public let kind: Kind
    public var name: String
    public var icon: URL?
    public var price: Price
    /// Percent off for Amino+ members (discountStatus 1), 0 when none.
    public var plusDiscount: Int
    public var isOwned: Bool
    /// For bubbles: switched on in the user's list of bubbles.
    public var isActivated: Bool
    public var isNew: Bool
    /// Set for avatar frames: what to draw around an avatar.
    public var frame: UserProfile.AvatarFrame?
    /// Set for chat bubbles.
    public var bubble: ChatBubble?

    public var id: String { objectId }

    /// The price in coins (0 when free), nil for Amino+ only items.
    public var coinPrice: Int? {
        switch price {
        case .free: 0
        case .coins(let amount): amount
        case .aminoPlus: nil
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("refObjectId"), let kind = c.int("refObjectType").flatMap(Kind.init) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "store item without object"))
        }
        objectId = id
        self.kind = kind
        let basic = c.object("itemBasicInfo")
        let ref = c.object("refObject")
        name = basic?.nonEmptyString("name") ?? ref?.nonEmptyString("name") ?? ""
        icon = basic?.url("icon") ?? ref?.url("icon") ?? ref?.url("coverImage")
        let restriction = c.object("itemRestrictionInfo") ?? ref?.object("restrictionInfo")
        switch restriction?.int("restrictType") ?? 1 {
        case 4: price = .coins(restriction?.int("restrictValue") ?? 0)
        case 2: price = .aminoPlus
        default: price = .free
        }
        plusDiscount = restriction?.int("discountStatus") == 1 ? (restriction?.int("discountValue") ?? 0) : 0
        isOwned = ref?.object("ownershipInfo") != nil
        isActivated = ref?.bool("isActivated") ?? false
        isNew = ref?.bool("isNew") ?? false
        frame = kind == .avatarFrame ? c.value("refObject", UserProfile.AvatarFrame.self) : nil
        bubble = kind == .chatBubble ? c.value("refObject", ChatBubble.self) : nil
    }
}

/// A row of the store's front page.
public struct StoreSection: Sendable, Hashable, Identifiable, Decodable {
    public var name: String
    public var groupId: String
    public var count: Int
    public var preview: [StoreItem]

    public var id: String { groupId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let group = c.nonEmptyString("sectionGroupId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "section without group"))
        }
        groupId = group
        name = c.string("name") ?? group
        count = c.int("allItemsCount") ?? 0
        preview = c.value("previewStoreItemList", LossyArray<StoreItem>.self)?.items ?? []
    }
}
