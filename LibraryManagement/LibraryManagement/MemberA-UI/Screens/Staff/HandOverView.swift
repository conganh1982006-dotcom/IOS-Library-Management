import SwiftUI

/// Yêu cầu đã duyệt, chờ người mượn tới lấy sách.
struct HandOverView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""

    var body: some View {
        let requests = store.approvedRequests.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("Hand over", "Giao sách")) {
            PersonSearch(text: $search).rises(1)
            ForEach(Array(requests.enumerated()), id: \.element.id) { order, request in
                Card {
                    PersonLine(person: store.person(request.personID))
                    if let day = request.approvedOn?.dayLabel {
                        SoftText(t("Approved \(day)", "Duyệt ngày \(day)"))
                    }
                    RequestBooks(request: request)
                    CrayonButton(t("Choose copies and hand over", "Chọn cuốn và giao"), isSmall: true) {
                        router.show(.chooseCopies(request))
                    }
                }
                .departs(request.id)
                .rises(order + 2)
            }
            if store.approvedRequests.isEmpty {
                EmptyPage(drawing: "d-basket", title: t("Nothing to hand over", "Chưa có sách cần giao"),
                          message: t("Approved requests move here.", "Yêu cầu đã duyệt sẽ chuyển sang đây."))
            } else if requests.isEmpty {
                NobodyMatches()
            }
        }
    }
}
