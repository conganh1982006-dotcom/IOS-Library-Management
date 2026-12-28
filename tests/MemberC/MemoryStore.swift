import Foundation

// MARK: - Kho trong bộ nhớ (demo + test). KHÔNG kiểm tra Security Rules.
nonisolated final class InMemoryStore: DocumentStore {
    typealias Database = [String: [String: Fields]]
    private var db: Database = [:]
    private let lock = NSRecursiveLock()
    var now: () -> Date = { Date() }

    private func locked<T>(_ work: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try work()
    }
    func seed(_ collection: String, _ id: String, _ data: Fields) {
        locked { db[collection, default: [:]][id] = data }
    }
    func get(_ collection: String, _ id: String) async throws -> Fields? {
        locked { db[collection]?[id] }
    }
    func query(_ collection: String, where equals: Fields) async throws -> [(id: String, data: Fields)] {
        locked {
            (db[collection] ?? [:])
                .filter { doc in equals.allSatisfy { doc.value[$0.key] == $0.value } }
                .sorted { $0.key < $1.key }
                .map { (id: $0.key, data: $0.value) }
        }
    }
    func transaction(_ body: @escaping (StoreTransaction) throws -> Void) async throws {
        try locked {
            let tx = MemoryTransaction(db: db, now: now())
            try body(tx)               // ném lỗi → không commit gì cả
            db = tx.db
        }
    }

    private final class MemoryTransaction: StoreTransaction {
        var db: Database
        let now: Date
        var hasWritten = false
        init(db: Database, now: Date) { self.db = db; self.now = now }

        func get(_ c: String, _ id: String) throws -> Fields? {
            guard !hasWritten else { throw LibraryError.invalidState("Read after write in a transaction") }
            return db[c]?[id]
        }
        func create(_ c: String, _ id: String, _ data: Fields) throws {
            guard db[c]?[id] == nil else { throw LibraryError.alreadyExists("\(c)/\(id)") }
            hasWritten = true
            db[c, default: [:]][id] = data.mapValues(resolve)
        }
        func update(_ c: String, _ id: String, _ data: Fields) throws {
            guard var doc = db[c]?[id] else { throw LibraryError.notFound("\(c)/\(id)") }
            hasWritten = true
            for (k, v) in data { doc[k] = resolve(v) }
            db[c]?[id] = doc
        }
        private func resolve(_ v: DBValue) -> DBValue { v == .serverTime ? .date(now) : v }
    }
}
