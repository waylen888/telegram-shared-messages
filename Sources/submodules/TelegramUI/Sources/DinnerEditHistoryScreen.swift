import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import WallpaperBackgroundNode
import ChatMessageItem

/// Read-only Edit History page for the local demo's shared notice. It is built from the parts a channel's Recent
/// Actions uses: a rotated chat list over the chat wallpaper, service messages naming who changed the notice, and
/// stock bubbles that quote the previous version. It has no input panel.
final class DinnerEditHistoryScreen: ViewController {
    private let context: AccountContext
    private let presentationData: PresentationData
    private let revisions: [DinnerRevision]
    private let peers: [EnginePeer]

    private var historyNode: DinnerEditHistoryNode {
        return self.displayNode as! DinnerEditHistoryNode
    }

    init(context: AccountContext, revisions: [DinnerRevision], peers: [EnginePeer]) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.revisions = revisions
        self.peers = peers
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.title = "Edit History"
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = DinnerEditHistoryNode(context: self.context, presentationData: self.presentationData, revisions: self.revisions, peers: self.peers)
        self.displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.historyNode.update(layout: layout, navigationHeight: self.navigationLayout(layout: layout).navigationFrame.maxY, transition: transition)
    }
}

private final class DinnerEditHistoryNode: ASDisplayNode {
    private let backgroundNode: WallpaperBackgroundNode
    private let listNode: ListViewImpl
    private var items: [ListViewItem] = []
    private var didInsertItems = false

    init(context: AccountContext, presentationData: PresentationData, revisions: [DinnerRevision], peers: [EnginePeer]) {
        self.backgroundNode = createWallpaperBackgroundNode(context: context, forChatDisplay: true)
        self.backgroundNode.isUserInteractionEnabled = false
        self.backgroundNode.update(wallpaper: presentationData.chatWallpaper, animated: false)
        self.backgroundNode.updateBubbleTheme(bubbleTheme: presentationData.theme, bubbleCorners: presentationData.chatBubbleCorners)

        // Like a chat, the list is rotated: index 0 is the newest row, at the bottom.
        self.listNode = ListViewImpl()
        self.listNode.transform = CATransform3DMakeRotation(CGFloat(Double.pi), 0.0, 0.0, 1.0)
        self.listNode.verticalScrollIndicatorColor = presentationData.theme.list.scrollIndicatorColor

        super.init()
        self.setViewBlock { UITracingLayerView() }
        self.backgroundColor = presentationData.theme.list.plainBackgroundColor
        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.listNode)

        if let shared = context.sharedContext as? SharedAccountContextImpl {
            self.items = dinnerHistoryItems(context: context, shared: shared, presentationData: presentationData, revisions: revisions, peers: peers, backgroundNode: self.backgroundNode).reversed()
        }
    }

    func update(layout: ContainerViewLayout, navigationHeight: CGFloat, transition: ContainedViewLayoutTransition) {
        let bounds = CGRect(origin: CGPoint(), size: layout.size)
        transition.updateFrame(node: self.backgroundNode, frame: bounds)
        self.backgroundNode.updateLayout(size: layout.size, displayMode: .aspectFill, transition: transition)
        transition.updateBounds(node: self.listNode, bounds: bounds)
        transition.updatePosition(node: self.listNode, position: bounds.center)

        // Rotated list: its top inset is the screen's bottom edge.
        let bottomInset = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom) + 10.0
        let insets = UIEdgeInsets(top: bottomInset, left: layout.safeInsets.right, bottom: navigationHeight + 6.0, right: layout.safeInsets.left)
        let (duration, curve) = listViewAnimationDurationAndCurve(transition: transition)
        let sizeAndInsets = ListViewUpdateSizeAndInsets(size: layout.size, insets: insets, duration: duration, curve: curve)

        var insertions: [ListViewInsertItem] = []
        if !self.didInsertItems {
            self.didInsertItems = true
            insertions = self.items.enumerated().map { ListViewInsertItem(index: $0.offset, previousIndex: nil, item: $0.element, directionHint: nil) }
        }
        self.listNode.transaction(deleteIndices: [], insertIndicesAndItems: insertions, updateIndicesAndItems: [], options: [.Synchronous, .LowLatency], scrollToItem: nil, additionalScrollDistance: 0.0, updateSizeAndInsets: sizeAndInsets, stationaryItemRange: nil, updateOpaqueState: nil, completion: { _ in })
    }
}

/// For each version, in time order: a service message with the version number, author, time and the change, then the
/// version's text in a stock bubble with the changed words in bold and, after the first version, the previous version
/// quoted below it with the replaced words struck through.
private func dinnerHistoryItems(context: AccountContext, shared: SharedAccountContextImpl, presentationData: PresentationData, revisions: [DinnerRevision], peers: [EnginePeer], backgroundNode: ASDisplayNode) -> [ListViewItem] {
    let chatPeerId = LocalDinnerDemo.partner(context.account.id)
    var peerMap = EngineSimpleDictionary<EnginePeer.Id, EngineRawPeer>()
    for peer in peers {
        peerMap[peer.id] = peer._asPeer()
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateStyle = .medium
    formatter.timeStyle = .short

    func makeMessage(stableId: UInt32, author: EngineRawPeer?, text: String, entities: [MessageTextEntity], date: Date, edited: Bool, media: [EngineRawMedia]) -> EngineRawMessage {
        var attributes: [EngineMessage.Attribute] = []
        if !entities.isEmpty {
            attributes.append(TextEntitiesMessageAttribute(entities: entities))
        }
        if edited {
            attributes.append(EditedMessageAttribute(date: Int32(date.timeIntervalSince1970), isHidden: false))
        }
        let incoming = author?.id != context.account.peerId
        return EngineRawMessage(stableId: stableId, stableVersion: 0, id: EngineMessage.Id(peerId: chatPeerId, namespace: Namespaces.Message.Cloud, id: Int32(stableId)), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: Int32(date.timeIntervalSince1970), flags: incoming || !media.isEmpty ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: author, text: text, attributes: attributes, media: media, peers: peerMap, associatedMessages: EngineSimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
    }

    var items: [ListViewItem] = []
    for (index, revision) in revisions.enumerated() {
        let author = peerMap[LocalDinnerDemo.authorPeer(revision.author)]
        let previous = index > 0 ? revisions[index - 1] : nil
        let diff = previous.map { dinnerDiff(from: $0.text, to: revision.text) }

        // Service message: "Version 2 · Bob edited the message", the time, and the change.
        let action = index == 0 ? "posted the original message" : "edited the message"
        var header = "Version \(index + 1) · \(revision.author) \(action)\n\(formatter.string(from: revision.date))"
        if let diff {
            header += "\n" + diff.summary
        }
        let nameStart = ("Version \(index + 1) · " as NSString).length
        let headerEntities = [MessageTextEntity(range: nameStart ..< nameStart + (revision.author as NSString).length, type: .Bold)]
        let service = makeMessage(stableId: UInt32(1000 + index * 2), author: author, text: "", entities: [], date: revision.date, edited: false, media: [TelegramMediaAction(action: .customText(text: header, entities: headerEntities, additionalAttributes: nil))])
        items.append(shared.makeDinnerHistoryItem(context: context, message: EngineMessage(service), presentationData: presentationData, backgroundNode: backgroundNode, additionalContent: nil))

        // The version itself, with the previous version quoted under it.
        let added = diff?.added.map { MessageTextEntity(range: $0.location ..< $0.location + $0.length, type: .Bold) } ?? []
        let bubble = makeMessage(stableId: UInt32(1001 + index * 2), author: author, text: revision.text, entities: added, date: revision.date, edited: index > 0, media: [])
        var additionalContent: ChatMessageItemAdditionalContent?
        if let previous, let diff {
            let removed = diff.removed.map { MessageTextEntity(range: $0.location ..< $0.location + $0.length, type: .Strikethrough) }
            // The quote is the bubble's last part, so its message also sets the bubble's time and status: give it the
            // current version's author and time. Only its text and entities are shown.
            let previousMessage = makeMessage(stableId: UInt32(5000 + index), author: author, text: previous.text, entities: removed, date: revision.date, edited: false, media: [])
            additionalContent = .eventLogPreviousMessage(previousMessage)
        }
        items.append(shared.makeDinnerHistoryItem(context: context, message: EngineMessage(bubble), presentationData: presentationData, backgroundNode: backgroundNode, additionalContent: additionalContent))
    }
    return items
}

struct DinnerDiff {
    /// Ranges in the old text (UTF-16) of words that were replaced or removed.
    var removed: [NSRange]
    /// Ranges in the new text (UTF-16) of words that were added.
    var added: [NSRange]
    /// A one-line description such as `Changed "6" → "7"`.
    var summary: String
}

/// A word-level diff of two versions, from their longest common subsequence of words.
func dinnerDiff(from old: String, to new: String) -> DinnerDiff {
    func words(_ text: String) -> [(String, NSRange)] {
        let string = text as NSString
        let regex = try! NSRegularExpression(pattern: "\\S+")
        return regex.matches(in: text, range: NSRange(location: 0, length: string.length)).map { (string.substring(with: $0.range), $0.range) }
    }
    let a = words(old), b = words(new)
    var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in stride(from: a.count - 1, through: 0, by: -1) {
        for j in stride(from: b.count - 1, through: 0, by: -1) {
            table[i][j] = a[i].0 == b[j].0 ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
        }
    }
    var keptA = Set<Int>(), keptB = Set<Int>()
    var i = 0, j = 0
    while i < a.count && j < b.count {
        if a[i].0 == b[j].0 {
            keptA.insert(i)
            keptB.insert(j)
            i += 1
            j += 1
        } else if table[i + 1][j] >= table[i][j + 1] {
            i += 1
        } else {
            j += 1
        }
    }
    // Runs of consecutive changed words, so a phrase is marked as one range.
    func runs(_ list: [(String, NSRange)], kept: Set<Int>) -> [(text: String, range: NSRange)] {
        var result: [(text: String, range: NSRange)] = []
        var index = 0
        while index < list.count {
            if kept.contains(index) {
                index += 1
                continue
            }
            var end = index
            while end + 1 < list.count && !kept.contains(end + 1) {
                end += 1
            }
            let range = NSUnionRange(list[index].1, list[end].1)
            result.append((list[index ... end].map { $0.0 }.joined(separator: " "), range))
            index = end + 1
        }
        return result
    }
    let removed = runs(a, kept: keptA), added = runs(b, kept: keptB)
    func clip(_ text: String) -> String {
        return text.count > 28 ? String(text.prefix(27)) + "…" : text
    }
    let summary: String
    if removed.isEmpty && added.isEmpty {
        summary = "No change"
    } else if removed.isEmpty {
        summary = "Added \"\(clip(added.map { $0.text }.joined(separator: " … ")))\""
    } else if added.isEmpty {
        summary = "Removed \"\(clip(removed.map { $0.text }.joined(separator: " … ")))\""
    } else {
        summary = "Changed \"\(clip(removed.map { $0.text }.joined(separator: " … ")))\" → \"\(clip(added.map { $0.text }.joined(separator: " … ")))\""
    }
    return DinnerDiff(removed: removed.map { $0.range }, added: added.map { $0.range }, summary: summary)
}
