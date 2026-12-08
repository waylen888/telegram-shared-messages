import Foundation

/// The two local accounts share this journal. Its array positions are revision numbers.
public struct DinnerRevision: Codable, Equatable {
    public let author: String
    public let text: String
    public let date: Date
}

public enum DinnerRevisionError: LocalizedError {
    case conflict, empty
    public var errorDescription: String? {
        switch self {
        case .conflict: return "This notice has changed. Open the latest version and try again."
        case .empty: return "Enter the dinner notice before saving."
        }
    }
}

public final class DinnerRevisionLog {
    private let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    private func read() throws -> [DinnerRevision] {
        do {
            return try JSONDecoder().decode([DinnerRevision].self, from: Data(contentsOf: url))
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
    }

    public func history() throws -> [DinnerRevision] {
        lock.lock()
        defer { lock.unlock() }
        return try read()
    }

    public func append(author: String, text: String, basedOn: Int) throws -> [DinnerRevision] {
        lock.lock()
        defer { lock.unlock() }
        var revisions = try read()
        guard revisions.count == basedOn else { throw DinnerRevisionError.conflict }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DinnerRevisionError.empty }
        revisions.append(DinnerRevision(author: author, text: text, date: Date()))
        try JSONEncoder().encode(revisions).write(to: url, options: .atomic)
        return revisions
    }
}
