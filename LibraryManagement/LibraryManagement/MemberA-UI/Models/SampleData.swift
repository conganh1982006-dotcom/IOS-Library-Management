import Foundation

/// Dữ liệu mẫu để bấm thử app khi chưa nối Firebase.
/// Mọi tài khoản dùng chung mật khẩu 123456.
enum SampleData {
    static let password = "123456"

    static let people = [
        Person(id: "B1024", name: "Minh Tran", email: "borrower@library.example", role: .borrower),
        Person(id: "B1031", name: "Lan Nguyen", email: "lan@library.example", role: .borrower),
        Person(id: "B1047", name: "Huy Pham", email: "huy@library.example", role: .borrower),
        Person(id: "B1052", name: "Mai Le", email: "mai@library.example", role: .borrower),
        Person(id: "S01", name: "Staff Demo", email: "staff@library.example", role: .staff),
        Person(id: "A01", name: "Admin Demo", email: "admin@library.example", role: .admin)
    ]

    static let books = [
        LibraryBook(id: "computing", title: "Computing Machinery and Intelligence", author: "Alan Turing",
             category: "Computing", code: "COM0001",
             summary: "Can a machine think? Turing swaps that hard question for a game: chat with someone you cannot see, then guess whether it is a person or a computer.",
             summaryVi: "Máy móc có biết suy nghĩ không? Turing đổi câu hỏi khó này thành một trò chơi: trò chuyện với người mình không thấy mặt, rồi đoán xem đó là người hay máy tính.",
             tint: 0xB9D9DB, cover: .picture("computing")),
        LibraryBook(id: "time", title: "A Brief History of Time", author: "Stephen Hawking",
             category: "Space", code: "AST0001",
             summary: "Where did the universe come from, and will it ever end? A friendly tour of the Big Bang, black holes and the arrow of time, with almost no equations.",
             summaryVi: "Vũ trụ từ đâu mà có, và có ngày kết thúc không? Một chuyến dạo quanh Big Bang, hố đen và mũi tên thời gian, gần như không có phương trình.",
             tint: 0xCFC3EC, cover: .picture("time")),
        LibraryBook(id: "relativity", title: "The Theory of Relativity", author: "Albert Einstein",
             category: "Physics", code: "THE0001",
             summary: "Einstein explains his own big idea using trains, clocks and rulers. Time can run slower, lengths can shrink, and gravity is the bending of space itself.",
             summaryVi: "Einstein tự giải thích ý tưởng lớn của mình bằng tàu hỏa, đồng hồ và thước đo. Thời gian có thể chậm lại, chiều dài co lại, và trọng lực là không gian bị uốn cong.",
             tint: 0xF6C4AC, cover: .picture("relativity")),
        LibraryBook(id: "principia", title: "Principia Mathematica", author: "Isaac Newton",
             category: "Maths", code: "APP0001",
             summary: "Why does an apple fall while the Moon stays up? Newton shows that one law of gravity and three laws of motion can explain both.",
             summaryVi: "Vì sao quả táo rơi còn Mặt Trăng thì không? Newton cho thấy một định luật hấp dẫn và ba định luật chuyển động giải thích được cả hai.",
             tint: 0xE3D6B4, cover: .picture("principia")),
        LibraryBook(id: "holes", title: "Black Holes and Baby Universes", author: "Stephen Hawking",
             category: "Space", code: "AST0002",
             summary: "Short essays about life, science and the strange idea that tiny new universes might branch off from ours inside a black hole.",
             summaryVi: "Những bài viết ngắn về cuộc sống, khoa học và ý tưởng lạ: các vũ trụ nhỏ có thể tách ra từ vũ trụ của ta ngay trong một hố đen.",
             tint: 0xB4C3EA, cover: .picture("holes"))
    ]

    static let copyCounts = ["computing": 31, "time": 17, "relativity": 21, "principia": 1, "holes": 10]

    /// Những cuốn không nằm trên kệ. Cuốn đang mượn được đánh dấu theo danh sách loans.
    static let brokenCopies: [String: CopyStatus] = [
        "AST0001-002": .damaged, "APP0001-001": .underRepair
    ]

    static var loans: [Loan] {
        [Loan(id: "loan-1", personID: "B1031", bookID: "relativity", copyID: "THE0001-004", dueDate: .inDays(-6)),
         Loan(id: "loan-2", personID: "B1047", bookID: "time", copyID: "AST0001-001", dueDate: .inDays(5)),
         Loan(id: "loan-3", personID: "B1047", bookID: "computing", copyID: "COM0001-003", dueDate: .inDays(9))]
    }

    static var requests: [LibraryRequest] {
        [LibraryRequest(personID: "B1031", bookIDs: ["time"], askedOn: .inDays(-1)),
         LibraryRequest(personID: "B1052", bookIDs: ["holes", "computing"], askedOn: .inDays(0))]
    }

    static var fines: [Fine] {
        [Fine(personID: "B1031", bookID: "holes", amount: 4_000, daysLate: 4, closedOn: .inDays(-12))]
    }

    static var past: [PastLoan] {
        [PastLoan(personID: "B1024", bookID: "holes", ending: .returned, closedOn: .inDays(-22)),
         PastLoan(personID: "B1024", bookID: "principia", ending: .returned, closedOn: .inDays(-36)),
         PastLoan(personID: "B1031", bookID: "holes", ending: .returned, closedOn: .inDays(-12))]
    }
}
