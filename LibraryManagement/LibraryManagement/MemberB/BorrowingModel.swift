import Foundation
import Observation

@MainActor @Observable
final class BorrowingModel {
    private let service: LibraryService
    private(set) var profile: LibraryAccount?
    private(set) var catalog = Catalog()
    private(set) var cart = BorrowCart()
    private(set) var queue: [BorrowRequest] = []
    private(set) var history: LoanHistory?
    private(set) var borrower = ""
    private(set) var busy = false
    private(set) var message = ""
    private(set) var pending: LoanCommand?
    var staff: Bool { profile?.staff == true }

    init(uid: String) { service = LibraryService(uid: uid) }
    func add(_ book: BookDetail) {
        do { try cart.add(book) } catch { message = error.localizedDescription }
    }
    func remove(_ id: String) { cart.remove(id) }

    func refresh(for selected: String? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = ""
        await load(selected ?? borrower)
    }

    private func load(_ selected: String) async {
        history = nil
        queue = []
        profile = nil
        do {
            let account = try await service.account()
            profile = account
            borrower = account.staff ? selected : (account.borrowerId ?? "")
            catalog = try await service.catalog()
            queue = try await service.requests()
            if !borrower.isEmpty { history = try await service.history(borrower: borrower) }
        } catch {
            message += " Tải dữ liệu thất bại. " + error.localizedDescription
        }
    }

    func perform(_ action: LoanAction) async {
        guard pending == nil, !busy else { return }
        pending = LoanCommand(uid: service.uid, action: action)
        await retry()
    }
    func retry() async {
        guard let command = pending, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let id = try await service.execute(command)
            pending = nil
            var selected = borrower
            switch command.action {
            case .submit: cart.clear()
            case .checkout(let b, _, _, let request):
                selected = b
                if request == nil { cart.clear() }
            default: break
            }
            message = "Đã ghi nhận " + id
            await load(selected)
        } catch {
            message = error.localizedDescription
            if let problem = error as? LoanProblem, problem != .stale { pending = nil }
        }
    }
    func discardAfterReview() {
        if !busy { pending = nil }
    }
}
