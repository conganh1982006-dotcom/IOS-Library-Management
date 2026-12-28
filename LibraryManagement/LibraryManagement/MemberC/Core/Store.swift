import Foundation

/// Kiểu dữ liệu trung gian, không phụ thuộc Firebase → logic nghiệp vụ test được bằng Swift thuần.
nonisolated enum DBValue: Equatable {
    case string(String), int(Int64), bool(Bool), date(Date)
    case array([DBValue]), map([String: DBValue]), null, serverTime

    static func opt(_ s: String?) -> DBValue { s.map { .string($0) } ?? .null }
    static func opt(_ i: Int64?) -> DBValue { i.map { .int($0) } ?? .null }
    static func strings(_ a: [String]) -> DBValue { .array(a.map { .string($0) }) }
}
typealias Fields = [String: DBValue]

nonisolated extension Dictionary where Key == String, Value == DBValue {
    func str(_ k: String) -> String? { if case .string(let v)? = self[k] { return v }; return nil }
    func int(_ k: String) -> Int64? { if case .int(let v)? = self[k] { return v }; return nil }
    func bool(_ k: String) -> Bool? { if case .bool(let v)? = self[k] { return v }; return nil }
    func map(_ k: String) -> Fields? { if case .map(let v)? = self[k] { return v }; return nil }
    func strings(_ k: String) -> [String] {
        guard case .array(let a)? = self[k] else { return [] }
        return a.compactMap { if case .string(let s) = $0 { return s }; return nil }
    }
}

/// Quy tắc Firestore: mọi lệnh đọc phải nằm TRƯỚC lệnh ghi.
nonisolated protocol StoreTransaction {
    func get(_ collection: String, _ id: String) throws -> Fields?
    func create(_ collection: String, _ id: String, _ data: Fields) throws
    func update(_ collection: String, _ id: String, _ data: Fields) throws
}

nonisolated protocol DocumentStore: AnyObject {
    func get(_ collection: String, _ id: String) async throws -> Fields?
    func query(_ collection: String, where equals: Fields) async throws -> [(id: String, data: Fields)]
    func transaction(_ body: @escaping (StoreTransaction) throws -> Void) async throws
}
