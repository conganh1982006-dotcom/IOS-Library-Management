#if canImport(FirebaseFirestore)
import Foundation
import CoreFoundation
import FirebaseFirestore

nonisolated final class FirestoreStore: DocumentStore {
    private let db: Firestore
    init(db: Firestore = Firestore.firestore()) { self.db = db }

    func get(_ collection: String, _ id: String) async throws -> Fields? {
        let snapshot = try await db.collection(collection).document(id).getDocument(source: .server)
        return snapshot.data().map(Self.decode)
    }
    func query(_ collection: String, where equals: Fields) async throws -> [(id: String, data: Fields)] {
        var query: Query = db.collection(collection)
        for (key, value) in equals { query = query.whereField(key, isEqualTo: Self.encode(value)) }
        let result = try await query.getDocuments(source: .server)
        return result.documents.map { (id: $0.documentID, data: Self.decode($0.data())) }
    }
    func transaction(_ body: @escaping (StoreTransaction) throws -> Void) async throws {
        let db = self.db
        let failure = ErrorBox()      // giữ nguyên LibraryError thay vì NSError
        do {
            _ = try await db.runTransaction({ (transaction, errorPointer) -> Any? in
                failure.error = nil
                do { try body(FirestoreTransaction(db: db, transaction: transaction)) }
                catch { failure.error = error; errorPointer?.pointee = error as NSError }
                return nil
            })
        } catch { throw failure.error ?? error }
    }

    private nonisolated final class ErrorBox { var error: Error? }

    private nonisolated struct FirestoreTransaction: StoreTransaction {
        let db: Firestore
        let transaction: Transaction
        private func ref(_ c: String, _ id: String) -> DocumentReference { db.collection(c).document(id) }
        func get(_ c: String, _ id: String) throws -> Fields? {
            try transaction.getDocument(ref(c, id)).data().map(FirestoreStore.decode)
        }
        func create(_ c: String, _ id: String, _ data: Fields) throws {
            // Firestore uses setData. Services guard unique IDs, and Rules reject overwrites.
            transaction.setData(data.mapValues(FirestoreStore.encode), forDocument: ref(c, id))
        }
        func update(_ c: String, _ id: String, _ data: Fields) throws {
            transaction.updateData(data.mapValues(FirestoreStore.encode), forDocument: ref(c, id))
        }
    }

    // MARK: - DBValue ↔ Firestore
    nonisolated static func encode(_ value: DBValue) -> Any {
        switch value {
        case .string(let s): return s
        case .int(let i): return i
        case .bool(let b): return b
        case .date(let d): return Timestamp(date: d)
        case .array(let a): return a.map(encode)
        case .map(let m): return m.mapValues(encode)
        case .null: return NSNull()
        case .serverTime: return FieldValue.serverTimestamp()
        }
    }
    nonisolated static func decode(_ data: [String: Any]) -> Fields { data.mapValues(value) }
    nonisolated private static func value(_ any: Any) -> DBValue {
        switch any {
        case let s as String: return .string(s)
        case let n as NSNumber:       // NSNumber dùng chung cho Bool và Int
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .int(n.int64Value)
        case let t as Timestamp: return .date(t.dateValue())
        case let a as [Any]: return .array(a.map(value))
        case let m as [String: Any]: return .map(decode(m))
        default: return .null
        }
    }
}
#endif
