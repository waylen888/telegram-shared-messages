import Foundation
import Postbox
import SwiftSignalKit

public enum LocalDinnerDemo {
    public static var enabled: Bool {
        #if targetEnvironment(simulator)
        return CommandLine.arguments.contains("--local-dinner-demo")
        #else
        return false
        #endif
    }

    public static let ann = AccountRecordId(rawValue: 79001)
    public static let bob = AccountRecordId(rawValue: 79002)
    private static let queue = DispatchQueue(label: "local.dinner.projection")
    private static var databases: [(id: AccountRecordId, postbox: Postbox)] = []
    private static var journal: DinnerRevisionLog?

    public static func peer(_ record: AccountRecordId) -> PeerId {
        PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(record.int64))
    }

    public static func partner(_ record: AccountRecordId) -> PeerId {
        peer(record == ann ? bob : ann)
    }

    /// The peer of a journal author name ("Ann" or "Bob").
    public static func authorPeer(_ name: String) -> PeerId {
        peer(name == "Ann" ? ann : bob)
    }

    public static func configure(root: String, manager: AccountManager<TelegramAccountManagerTypes>) -> Signal<Void, NoError> {
        journal = DinnerRevisionLog(url: URL(fileURLWithPath: root).appendingPathComponent("dinner-versions.json"))
        return manager.transaction { transaction in
            for id in [ann, bob] {
                transaction.updateRecord(id) { existing in
                    existing ?? AccountRecord(id: id, attributes: [], temporarySessionId: nil)
                }
            }
            if transaction.getCurrent() == nil { transaction.setCurrentId(ann) }
            let _ = updateProxySettingsInteractively(transaction: transaction) { _ in
                let server = ProxyServerSettings(host: "127.0.0.1", port: 1, connection: .socks5(username: nil, password: nil))
                return ProxySettings(enabled: true, servers: [server], activeServer: server, useForCalls: false)
            }
        }
    }

    static func seed(_ transaction: Transaction, id: AccountRecordId) -> AuthorizedAccountState {
        for record in [ann, bob] {
            let user = TelegramUser(id: peer(record), accessHash: nil, firstName: record == ann ? "Ann" : "Bob", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
            transaction.updatePeersInternal([user]) { _, new in new }
        }
        for hole in transaction.allChatListHoles(groupId: .root) {
            transaction.replaceChatListHole(groupId: .root, index: hole.index, hole: nil)
        }
        transaction.updatePeerChatListInclusion(partner(id), inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
        transaction.removeHole(peerId: partner(id), threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... (Int32.max - 1))
        let greeting = makeMessage(id: id, number: 1, author: bob, text: "Where should we meet for dinner?", timestamp: Int32(Date().timeIntervalSince1970) - 60)
        let _ = transaction.addMessages([greeting], location: .UpperHistoryBlock)
        return AuthorizedAccountState(isTestingEnvironment: false, masterDatacenterId: 2, peerId: peer(id), state: nil, invalidatedChannels: [])
    }

    private static func makeMessage(id: AccountRecordId, number: Int32, author: AccountRecordId, text: String, timestamp: Int32) -> StoreMessage {
        StoreMessage(id: MessageId(peerId: partner(id), namespace: Namespaces.Message.Cloud, id: number), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: timestamp, flags: author == id ? [] : [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: peer(author), text: text, attributes: [], media: [])
    }

    static func register(id: AccountRecordId, postbox: Postbox) {
        queue.sync {
            // Telegram can open more than one Postbox for an account; update each so every live view refreshes.
            databases.append((id, postbox))
            NSLog("LocalDinnerDemo: registered account %lld (%d open databases)", id.int64, databases.count)
            // Chat history waits for the partner's cached profile, which normally comes from the server.
            let _ = postbox.transaction { transaction in
                transaction.updatePeerCachedData(peerIds: [partner(id)]) { _, current in
                    let cached = current as? CachedUserData ?? CachedUserData()
                    if case .known = cached.businessIntro { return cached }
                    return cached.withUpdatedBusinessIntro(nil)
                }
            }.startStandalone()
            if let history = try? journal?.history() { project(history, id: id, postbox: postbox) }
        }
    }

    private static func project(_ history: [DinnerRevision], id: AccountRecordId, postbox: Postbox) {
        guard let first = history.first, let last = history.last else { return }
        NSLog("LocalDinnerDemo: projecting revision %d into account %lld", history.count, id.int64)
        let messageId = MessageId(peerId: partner(id), namespace: Namespaces.Message.Cloud, id: 2)
        var message = makeMessage(id: id, number: 2, author: ann, text: last.text, timestamp: Int32(first.date.timeIntervalSince1970))
        if history.count > 1 {
            message = message.withUpdatedAttributes([EditedMessageAttribute(date: Int32(last.date.timeIntervalSince1970), isHidden: false)])
        }
        let _ = postbox.transaction { transaction in
            if transaction.getMessage(messageId) == nil {
                // Mark message 1 as the proven top so Postbox does not open a gap under the projected notice.
                transaction.setMessageHistoryAnchor(peerId: partner(id), namespace: Namespaces.Message.Cloud, anchor: .id(1))
                let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
            } else {
                transaction.updateMessage(messageId) { _ in .update(message) }
            }
            // The demo chat has no server to fill gaps, so keep its whole local history visible.
            transaction.removeHole(peerId: partner(id), threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... (Int32.max - 1))
            transaction.setMessageHistoryAnchor(peerId: partner(id), namespace: Namespaces.Message.Cloud, anchor: .id(2))
        }.startStandalone()
    }

    /// Re-reads the journal and updates every open copy of the notice, for example after a conflict.
    public static func refresh() {
        queue.sync {
            guard let history = try? journal?.history() else { return }
            for database in databases { project(history, id: database.id, postbox: database.postbox) }
        }
    }

    public static func history() throws -> [DinnerRevision] {
        guard let journal else { throw CocoaError(.fileNoSuchFile) }
        return try journal.history()
    }

    public static func save(id: AccountRecordId, text: String, version: Int) throws {
        try queue.sync {
            guard let journal else { throw CocoaError(.fileNoSuchFile) }
            let history = try journal.append(author: id == ann ? "Ann" : "Bob", text: text, basedOn: version)
            for database in databases { project(history, id: database.id, postbox: database.postbox) }
        }
    }
}
