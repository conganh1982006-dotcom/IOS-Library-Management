// Reference for the iOS target. Requires FirebaseAuth and FirebaseFirestore via Swift Package Manager.
import Foundation
import FirebaseAuth
import FirebaseFirestore

enum LibraryError: Error { case signInRequired, invalidCart, staleIntent, inconsistentData }

enum DateHelper {
    static func libraryDay(_ now: Date = Date()) -> Int64 {
        Int64(floor((now.timeIntervalSince1970 + 25_200) / 86_400))
    }
}

enum FineCalculator {
    static func overdueVND(due: Int64, today: Int64, tierDays: Int64, first: Int64, next: Int64) -> Int64 {
        let days = max(0, today - due)
        return min(days, tierDays) * first + max(0, days - tierDays) * next
    }
}

enum IDGenerator {
    // Create and persist once per user intent, before a transaction retry callback.
    static func command() -> String { UUID().uuidString.lowercased() }
}

struct ScannedCopy {
    let copyID: String
    let bookID: String
}

final class DirectLoanService {
    private let db: Firestore
    init(database: Firestore = Firestore.firestore()) { db = database }

    private func ref(_ collection: String, _ id: String) -> DocumentReference {
        db.collection(collection).document(id)
    }

    private func event(_ action: String, _ target: String, _ uid: String,
                       before: Int64? = nil, after: Int64? = nil) -> [String: Any] {
        let absent: Any = NSNull()
        return ["action": action, "actorUid": uid, "targetId": target,
                "createdAt": FieldValue.serverTimestamp(), "note": absent,
                "beforeDue": before.map { $0 as Any } ?? absent,
                "afterDue": after.map { $0 as Any } ?? absent]
    }

    // ordered scans match the repeated title IDs on the approved request.
    func checkout(borrower: String, scans: [ScannedCopy], requestID: String?, command: String) async throws {
        guard let actor = Auth.auth().currentUser?.uid else { throw LibraryError.signInRequired }
        let copies = scans.map(\.copyID)
        let books = scans.map(\.bookID)
        guard (1...2).contains(scans.count), Set(copies).count == scans.count else { throw LibraryError.invalidCart }
        let ticket = ref("loanTickets", command)
        let receipt = ref("auditLogs", command)
        func committed() async throws -> Bool {
            guard let prior = try await receipt.getDocument(source: .server).data() else { return false }
            let stored = try await ticket.getDocument(source: .server).data()
            guard prior["actorUid"] as? String == actor, prior["action"] as? String == "CHECKOUT",
                  prior["targetId"] as? String == command, stored?["borrowerId"] as? String == borrower,
                  stored?["requestId"] as? String == requestID, stored?["copyIds"] as? [String] == copies,
                  stored?["bookIds"] as? [String] == books else { throw LibraryError.staleIntent }
            return true
        }
        if try await committed() { return }
        guard let policy = try await ref("settings","default").getDocument(source: .server).data(),
              let term = policy["loanDays"] as? NSNumber else { throw LibraryError.inconsistentData }
        let day = DateHelper.libraryDay(), due = day + term.int64Value
        let batch = db.batch()
        batch.setData(event("CHECKOUT",command,actor), forDocument: receipt)
        let reqValue: Any = requestID.map { $0 as Any } ?? NSNull()
        batch.setData(["borrowerId":borrower,"requestId":reqValue,"issuedBy":actor,
                       "createdAt":FieldValue.serverTimestamp(),"issuedDay":day,"policy":policy,
                       "copyIds":copies,"bookIds":books,"lastOp":command], forDocument: ticket)
        for (slot, scan) in scans.enumerated() {
            let itemID = "\(command)_\(slot)"
            batch.setData(["ticketId":command,"slot":slot,"copyId":scan.copyID,"bookId":scan.bookID,
                           "borrowerId":borrower,"originalDueDay":due,"dueDay":due,"state":"ACTIVE",
                           "renewals":0,"closedDay":NSNull(),"closedBy":NSNull(),"closeMode":NSNull(),
                           "lastOp":command], forDocument: ref("loanItems",itemID))
            batch.updateData(["status":"BORROWED","activeLoanItemId":itemID,"lastOp":command],
                             forDocument: ref("copies",scan.copyID))
        }
        if let requestID {
            batch.updateData(["status":"FULFILLED","ticketId":command,"lastOp":command],
                             forDocument: ref("borrowRequests",requestID))
        }
        do { try await batch.commit() }
        catch {
            // A prior attempt could already have committed before its acknowledgement arrived.
            if try await committed() { return }
            throw error
        }
    }

    func renew(itemID: String, expectedDue: Int64, command: String) async throws -> Int64 {
        guard let actor = Auth.auth().currentUser?.uid else { throw LibraryError.signInRequired }
        @Sendable func matchingDue(_ prior: [String: Any]) throws -> NSNumber {
            guard prior["actorUid"] as? String == actor, prior["action"] as? String == "RENEW",
                  prior["targetId"] as? String == itemID,
                  (prior["beforeDue"] as? NSNumber)?.int64Value == expectedDue,
                  let after = prior["afterDue"] as? NSNumber else { throw LibraryError.staleIntent }
            return after
        }
        let result: Any?
        do {
            result = try await db.runTransaction { [self] tx, errorPointer -> Any? in
                do {
                    let receipt = ref("auditLogs",command)
                    if let prior = try tx.getDocument(receipt).data() {
                        return try matchingDue(prior)
                    }
                    let item = ref("loanItems",itemID)
                    guard let old = try tx.getDocument(item).data(), old["state"] as? String == "ACTIVE",
                          (old["dueDay"] as? NSNumber)?.int64Value == expectedDue, DateHelper.libraryDay() <= expectedDue,
                          let renewals = old["renewals"] as? NSNumber, let ticket = old["ticketId"] as? String,
                          let snapshot = try tx.getDocument(ref("loanTickets",ticket)).data()?["policy"] as? [String:Any],
                          let days = snapshot["renewalDays"] as? NSNumber else { throw LibraryError.staleIntent }
                    let due = expectedDue + days.int64Value
                    tx.setData(event("RENEW",itemID,actor,before:expectedDue,after:due), forDocument:receipt)
                    tx.updateData(["dueDay":due,"renewals":renewals.int64Value + 1,"lastOp":command],forDocument:item)
                    return NSNumber(value:due)
                } catch { errorPointer?.pointee = error as NSError; return nil }
            }
        } catch {
            // A concurrent commit may result in permissionDenied before SDK conflict retry.
            let prior = try await ref("auditLogs",command).getDocument(source: .server).data()
            guard let prior else { throw error }
            return try matchingDue(prior).int64Value
        }
        guard let due = result as? NSNumber else { throw LibraryError.inconsistentData }
        return due.int64Value
    }
}
