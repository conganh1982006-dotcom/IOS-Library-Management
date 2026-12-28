import SwiftUI

/// Màn hình đầu tiên của app: UI của Member A chạy với dữ liệu Firebase.
/// Muốn xem bằng dữ liệu mẫu thì đổi thành RootView().
struct ContentView: View {
    var body: some View {
        RootView(backend: FirebaseBackend())
    }
}
