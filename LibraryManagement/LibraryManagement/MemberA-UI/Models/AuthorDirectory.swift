import Foundation

/// Only IDs are persisted as book credits. Names and years are display/search hints.
struct AuthorDirectory {
    private let byID: [String: Author]
    private let byName: [String: [Author]]
    let active: [Author]

    init(_ authors: [Author] = []) {
        byID = Dictionary(uniqueKeysWithValues: authors.map { ($0.id, $0) })
        byName = Dictionary(grouping: authors) { CategoryName.clean($0.name).lowercased() }
        active = authors.filter { $0.active && !$0.id.isEmpty && !CategoryName.clean($0.name).isEmpty }
            .sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                if order != .orderedSame { return order == .orderedAscending }
                if $0.birthYear != $1.birthYear { return ($0.birthYear ?? 0) < ($1.birthYear ?? 0) }
                return $0.id < $1.id
            }
    }

    func matches(_ name: String, year: Int64?) -> [Author] {
        (byName[CategoryName.clean(name).lowercased()] ?? []).filter { $0.birthYear == year }
    }

    func canUse(_ ids: [String]) -> Bool {
        !ids.isEmpty && Set(ids).count == ids.count && ids.allSatisfy { byID[$0]?.active == true }
    }

    func label(_ id: String, showYear: Bool = true) -> String {
        guard let person = byID[id] else { return "#" + id }
        let others = byName[CategoryName.clean(person.name).lowercased()] ?? []
        var label = person.name
        if showYear || others.count > 1 {
            if let year = person.birthYear { label += " (\(year))" }
            let peers = others.filter { $0.birthYear == person.birthYear }
            if peers.count > 1 {
                let short = String(id.suffix(8))
                let ambiguous = peers.contains { $0.id != id && $0.id.hasSuffix(short) }
                label += " · #" + (ambiguous ? id : short)
            }
        }
        return label
    }

    func byline(_ ids: [String], showYears: Bool = false) -> String {
        ids.map { label($0, showYear: showYears) }.joined(separator: ", ")
    }

    func search(_ text: String) -> [Author] {
        let key = CategoryName.clean(text)
        if key.isEmpty { return active }
        return active.filter { (label($0.id) + " " + $0.id).localizedStandardContains(key) }
    }
}
