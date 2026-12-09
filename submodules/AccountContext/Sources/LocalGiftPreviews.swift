import Foundation
import SwiftSignalKit
import TelegramCore

public struct LocalGiftPreview: Codable, Equatable {
    public enum Content: Codable, Equatable {
        case gift(StarGift.UniqueGift)
        case premium(months: Int32, animation: TelegramMediaFile?)

        public var animation: TelegramMediaFile? {
            switch self {
            case let .gift(gift):
                for attribute in gift.attributes {
                    if case let .model(_, file, _, _) = attribute {
                        return file
                    }
                }
                return nil
            case let .premium(_, animation):
                return animation
            }
        }
    }

    public let id: Int32
    public let timestamp: Int32
    public let content: Content
}

/// Private to the main app's container. Use on the main queue.
public final class LocalGiftPreviews {
    public enum Currency: String {
        case stars = "Telegram Stars"
        case gram = "Gram"
    }

    public struct State: Codable, Equatable {
        public fileprivate(set) var stars = "0"
        public fileprivate(set) var gram = "0"
        public fileprivate(set) var collection: [LocalGiftPreview] = []
        fileprivate var chats: [String: [LocalGiftPreview]] = [:]
        fileprivate var lastId: Int32 = 0

        public func previews(in chat: ChatLocation) -> [LocalGiftPreview] {
            guard let key = LocalGiftPreviews.key(for: chat) else {
                return []
            }
            return self.chats[key] ?? []
        }
    }

    private static var accounts: [String: LocalGiftPreviews] = [:]
    private let file: URL
    private let value: ValuePromise<State>
    public private(set) var current: State

    public var state: Signal<State, NoError> {
        return self.value.get()
    }

    public static func forAccount(_ account: Account) throws -> LocalGiftPreviews {
        let key = "\(account.testingEnvironment ? "test" : "production")-\(account.peerId.toInt64())"
        if let store = self.accounts[key] {
            return store
        }
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var directory = support.appendingPathComponent("LocalGiftPreviews", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)
        let store = try LocalGiftPreviews(file: directory.appendingPathComponent(key + ".plist"))
        self.accounts[key] = store
        return store
    }

    private init(file: URL) throws {
        self.file = file
        let state: State
        if FileManager.default.fileExists(atPath: file.path) {
            state = try PropertyListDecoder().decode(State.self, from: Data(contentsOf: file))
        } else {
            state = State()
        }
        self.current = state
        self.value = ValuePromise(state, ignoreRepeated: true)
    }

    /// Canonical decimal text avoids rounding and machine-integer limits.
    public static func balance(from input: String, decimalSeparator: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.replacingOccurrences(of: decimalSeparator, with: ".").split(separator: ".", omittingEmptySubsequences: false)
        guard (1 ... 2).contains(parts.count), parts.contains(where: { !$0.isEmpty }) else {
            return nil
        }
        var digits: [String] = []
        for part in parts {
            var normalized = ""
            for character in part {
                guard character.isNumber, let digit = character.wholeNumberValue, (0 ... 9).contains(digit) else {
                    return nil
                }
                normalized.append(String(digit))
            }
            digits.append(normalized)
        }
        let integer = String(digits[0].drop(while: { $0 == "0" }))
        let whole = integer.isEmpty ? "0" : integer
        if digits.count == 2 {
            let fraction = String(digits[1].reversed().drop(while: { $0 == "0" }).reversed())
            if !fraction.isEmpty {
                return whole + "." + fraction
            }
        }
        return whole
    }

    public func setBalances(stars: String, gram: String, decimalSeparator: String) throws {
        guard let stars = Self.balance(from: stars, decimalSeparator: decimalSeparator), let gram = Self.balance(from: gram, decimalSeparator: decimalSeparator) else {
            throw CocoaError(.formatting)
        }
        var state = self.current
        state.stars = stars
        state.gram = gram
        try self.save(state)
    }

    public func record(_ content: LocalGiftPreview.Content, in chat: ChatLocation?) throws {
        var state = self.current
        let (id, overflow) = state.lastId.addingReportingOverflow(1)
        guard !overflow else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        state.lastId = id
        let entry = LocalGiftPreview(id: id, timestamp: Int32(clamping: Int64(Date().timeIntervalSince1970)), content: content)
        if let chat {
            guard let key = Self.key(for: chat) else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            state.chats[key, default: []].append(entry)
        } else {
            state.collection.append(entry)
        }
        try self.save(state)
    }

    private func save(_ state: State) throws {
        try PropertyListEncoder().encode(state).write(to: self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        self.current = state
        self.value.set(state)
    }

    private static func key(for chat: ChatLocation) -> String? {
        let chat = chat.normalized
        guard let peerId = chat.peerId else {
            return nil
        }
        let thread = chat.threadId.map { String($0) } ?? "main"
        return "\(peerId.toInt64()):\(thread)"
    }
}
