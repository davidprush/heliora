import Foundation

/// The three 1.16.0 panels that had no menu, shortcut, or Flight Deck button in build 29.
public enum DeckFeature: String, CaseIterable, Sendable {
    case expeditions, photoMode, crossNetworkLobby

    public var menuTitle: String {
        switch self {
        case .expeditions: "Exploration Expeditions"
        case .photoMode: "Photo Mode"
        case .crossNetworkLobby: "Cross-Network Co-Op Lobby"
        }
    }

    public var buttonTitle: String { menuTitle }

    /// Menu that holds the item, matching the existing menu bar.
    public var menuName: String {
        switch self {
        case .expeditions: "Explore"
        case .photoMode: "View"
        case .crossNetworkLobby: "Flight"
        }
    }

    /// Lowercase key equivalent. Chosen after auditing Heliora's menu and flight keys.
    public var shortcutKey: String {
        switch self {
        case .expeditions: "e"
        case .photoMode: "p"
        case .crossNetworkLobby: "l"
        }
    }

    public var shortcutLabel: String {
        switch self {
        case .expeditions: "⌥⌘E"
        case .photoMode: "⌥⌘P"
        case .crossNetworkLobby: "⌥⌘L"
        }
    }
}

/// Shortcuts already used by Heliora's menu bar, plus standard macOS command shortcuts.
public enum ShortcutAudit {
    public static let helioraMenu: Set<String> = [
        "⌘,", "⌘H", "⌥⌘H", "⌘Q",
        "⌘N", "⇧⌘N", "⌥⌘N", "⌘D", "⌘R", "⌘P", "⌘T", "⌘K",
        "⇧⌘S",
        "⌥⌘1", "⌥⌘2", "⌥⌘3", "⌥⌘4", "⌥⌘5", "⌥⌘6", "⌥⌘7", "⌥⌘8", "⌥⌘9", "⌥⌘0",
        "⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6",
        "⇧⌘G", "⇧⌘M", "⌃⌘F",
        "⌘M", "⌘W"
    ]
    public static let standardMacOS: Set<String> = [
        "⌘A", "⌘C", "⌘V", "⌘X", "⌘Z", "⇧⌘Z", "⌘S", "⌘O", "⌘F", "⌘G", "⇧⌘G",
        "⌘B", "⌘I", "⌘U", "⌘P", "⇧⌘P", "⌘E", "⌘J", "⌘L",
        "⌘Tab", "⌘Space", "⇧⌘3", "⇧⌘4", "⇧⌘5"
    ]
}
