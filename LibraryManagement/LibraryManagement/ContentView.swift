import SwiftUI
import FirebaseAuth
import FirebaseFirestore

struct ContentView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var status = "Chưa kiểm tra kết nối"
    @State private var books: [String] = []
    @State private var isTesting = false

    var body: some View {
        Form {
            Section("Firebase Connection Test") {
                TextField("Email", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)

                SecureField("Password", text: $password)

                Button("Test Connection") {
                    Task {
                        await testConnection()
                    }
                }
                .disabled(isTesting || email.isEmpty || password.isEmpty)
            }

            Section("Connection Status") {
                Text(status)
            }

            Section("Books from Firestore") {
                ForEach(books, id: \.self) { book in
                    Text(book)
                }
            }
        }
    }

    @MainActor
    private func testConnection() async {
        isTesting = true
        books = []

        defer {
            isTesting = false
            password = ""
        }

        var step = "Authentication"

        do {
            status = "Đang đăng nhập..."

            // Kiểm tra Firebase Authentication
            try await Auth.auth().signIn(
                withEmail: email,
                password: password
            )

            step = "Firestore"
            status = "Đăng nhập thành công. Đang đọc database..."

            // Đọc dữ liệu trực tiếp từ Firestore
            let snapshot = try await Firestore.firestore()
                .collection("books")
                .getDocuments(source: .server)

            books = snapshot.documents.map { document in
                document.data()["title"] as? String
                    ?? document.documentID
            }

            status = """
            Authentication: SUCCESS
            Firestore: SUCCESS
            Total books: \(snapshot.documents.count)
            """

            print(status)

        } catch {
            status = "\(step) ERROR: \(error.localizedDescription)"
            print(status)
        }
    }
}
