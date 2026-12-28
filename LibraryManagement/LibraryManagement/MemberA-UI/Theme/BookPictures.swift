import SwiftUI

/// Bìa sách. Tỉ lệ luôn là 1 : 1,4 nên chỉ cần chiều rộng.
struct CoverView: View {
    let book: LibraryBook
    let width: CGFloat

    var body: some View {
        Group {
            switch book.cover {
            case .picture(let name):
                Image("cover-\(name)").resizable()
            case .printed(let cloth, let emblem):
                PrintedCover(title: book.title, author: book.author, cloth: cloth, emblem: emblem)
                    .scaleEffect(width / PrintedCover.size.width)
            }
        }
        .frame(width: width, height: width * 1.4)
        .clipShape(.rect(cornerRadius: width > 100 ? 3 : 2))
        .shadow(color: .black.opacity(0.27), radius: 3, y: 2)
        .accessibilityHidden(true)
    }
}

struct SpineView: View {
    let book: LibraryBook
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Group {
            switch book.cover {
            case .picture(let name):
                Image("spine-\(name)").resizable()
            case .printed(let cloth, _):
                PrintedSpine(title: book.title, author: book.author, cloth: cloth)
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 2))
        .accessibilityHidden(true)
    }
}

private extension ClothColor {
    var gradient: LinearGradient {
        LinearGradient(colors: [Color(hex: shades.light), Color(hex: shades.dark)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private let coverInk = Color(hex: 0xFFF1DA)

/// Bìa in cho sách admin vừa thêm: màu vải, khung, hình ở giữa, tên và tác giả.
/// Luôn vẽ ở cỡ 200 x 280 rồi phóng to, thu nhỏ theo chỗ dùng.
struct PrintedCover: View {
    let title: String
    let author: String
    let cloth: ClothColor
    let emblem: Emblem
    static let size = CGSize(width: 200, height: 280)

    var body: some View {
        ZStack {
            Rectangle().fill(cloth.gradient)
            Rectangle().strokeBorder(coverInk.opacity(0.75), lineWidth: 1).padding(13)
            VStack(spacing: 8) {
                Text(title)
                    .font(LibraryFont.cover(25))
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .frame(height: 92)
                Image(systemName: emblem.symbol)
                    .font(.system(size: 66, weight: .light))
                    .frame(maxHeight: .infinity)
                Text(author.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(coverInk)
            .padding(24)
            // nếp gấp ở gáy sách
            LinearGradient(colors: [.black.opacity(0.3), .white.opacity(0.2), .black.opacity(0.2), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 22)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

private struct PrintedSpine: View {
    let title: String
    let author: String
    let cloth: ClothColor

    var body: some View {
        ZStack {
            Rectangle().fill(cloth.gradient)
            LinearGradient(colors: [.black.opacity(0.45), .white.opacity(0.22), .black.opacity(0.45)],
                           startPoint: .leading, endPoint: .trailing)
            VStack(spacing: 6) {
                Rectangle().fill(coverInk).frame(height: 1)
                Text(title)
                    .font(LibraryFont.cover(16))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: 200, height: 30)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 30, height: 200)
                    .frame(maxHeight: .infinity)
                Rectangle().fill(coverInk).frame(height: 1)
                Text(author.split(separator: " ").last.map { $0.uppercased() } ?? "")
                    .font(.system(size: 7, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .foregroundStyle(coverInk)
            .padding(.horizontal, 5)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Dòng sách dùng lại

/// Bìa nhỏ bên trái, tên sách và nội dung bên phải.
struct BookRow<Detail: View>: View {
    let book: LibraryBook
    var coverWidth: CGFloat = 56
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 14) {
            CoverView(book: book, width: coverWidth)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(LibraryFont.title(17))
                detail
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Danh sách tên sách trong một yêu cầu.
struct RequestBooks: View {
    let request: LibraryRequest
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ForEach(request.bookIDs, id: \.self) { id in
            HStack(spacing: 14) {
                CoverView(book: store.book(id), width: 40)
                Text(store.book(id).title).font(LibraryFont.bold())
            }
        }
    }
}

struct AvailabilityText: View {
    let book: LibraryBook
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let free = store.freeCopies(of: book.id).count
        if free > 0 {
            StatusText(t("\(free) available", "Còn \(free) cuốn"), .ok)
        } else {
            StatusText(t("Out of stock", "Hết sách"), .warn)
        }
    }
}
