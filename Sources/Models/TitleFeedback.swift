import Foundation

/// What a profile said about a title; feeds "Pourrait vous plaire" (ADR 0031).
public enum TitleFeedback: String, Codable, Sendable {
    case liked
    case disliked
}

/// An opinion as the account holds it (ADR 0040): `value` nil means it was withdrawn at `updatedAt`.
public struct RemoteFeedback: Hashable, Sendable {
    public let titleID: String
    public let item: MediaItem?
    public let value: TitleFeedback?
    public let updatedAt: Date

    public init(titleID: String, item: MediaItem?, value: TitleFeedback?, updatedAt: Date) {
        self.titleID = titleID
        self.item = item
        self.value = value
        self.updatedAt = updatedAt
    }
}

/// A profile's opinion of one title. The date is kept so account sync can be added without migrating the data.
public struct FeedbackEntry: Codable, Hashable, Identifiable, Sendable {
    public let item: MediaItem
    public let value: TitleFeedback
    public let updatedAt: Date

    public var id: String { item.id }

    public init(item: MediaItem, value: TitleFeedback, updatedAt: Date) {
        self.item = item
        self.value = value
        self.updatedAt = updatedAt
    }
}
