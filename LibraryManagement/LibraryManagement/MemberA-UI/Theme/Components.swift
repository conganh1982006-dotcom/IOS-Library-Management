import SwiftUI

// MARK: - Nút

/// Nút bấm xuống thì nhỏ lại và nghiêng nhẹ.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .rotationEffect(.degrees(configuration.isPressed ? -1 : 0))
            .animation(.hop, value: configuration.isPressed)
    }
}

struct CrayonButton: View {
    let title: String
    let fill: CrayonFill
    let isSmall: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, _ fill: CrayonFill = .sun, isSmall: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.fill = fill
        self.isSmall = isSmall
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(LibraryFont.title(isSmall ? 15 : 18))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: isSmall ? 46 : 52)
                .crayonBox(fill)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .opacity(isEnabled ? 1 : 0.5)
    }
}

/// Nút tròn nhỏ: quay lại, sách trước, sách sau.
struct RoundButton: View {
    let symbol: String              // tên SF Symbol
    let label: String
    var fill: CrayonFill = .paper
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .heavy))
                .frame(width: 48, height: 48)
                .crayonBox(fill, isRound: true)
                .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// Nút chọn nhỏ, dùng trong hàng lọc và trong hộp thoại.
struct Chip: View {
    let title: String
    var count: Int?
    let isOn: Bool
    var onFill: CrayonFill = .sun
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(LibraryFont.hand())
                if let count { Text("\(count)").font(LibraryFont.title(15)) }
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .crayonBox(isOn ? onFill : .paper)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Hàng nút lọc kéo ngang được.
struct ChipRow<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    var count: ((Option) -> Int)?
    let label: (Option) -> String

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(options, id: \.self) { option in
                    Chip(title: label(option), count: count?(option), isOn: option == selection) {
                        withAnimation(.hop) { selection = option }
                    }
                }
            }
            .padding(.horizontal, Palette.margin)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Palette.margin)
    }
}

/// Các lựa chọn trong hộp thoại, tự xuống dòng theo cặp.
struct ChoiceGrid<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option?
    var onFill: CrayonFill = .sun
    let label: (Option) -> String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 10)], spacing: 10) {
            ForEach(options, id: \.self) { option in
                Chip(title: label(option), isOn: option == selection, onFill: onFill) { selection = option }
            }
        }
    }
}

// MARK: - Ô nhập chữ

struct CrayonField: View {
    enum Kind { case text, email, password, number, long(ClosedRange<Int>) }

    let prompt: String
    @Binding var text: String
    var kind = Kind.text
    var title: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(LibraryFont.bold(14)).padding(.leading, 4)
            }
            input
                .font(LibraryFont.bold())
                .focused($isFocused)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 52)
                .crayonBox(.paper)
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(Palette.sun, lineWidth: 3)
                        .padding(-7)
                        .opacity(isFocused ? 1 : 0)
                        .allowsHitTesting(false)
                }
        }
    }

    private var hint: Text { Text(prompt).foregroundStyle(Palette.soft) }

    @ViewBuilder
    private var input: some View {
        switch kind {
        case .text:
            TextField(title ?? prompt, text: $text, prompt: hint).autocorrectionDisabled()
        case .email:
            TextField(title ?? prompt, text: $text, prompt: hint)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .password:
            SecureField(title ?? prompt, text: $text, prompt: hint)
        case .number:
            TextField(title ?? prompt, text: $text, prompt: hint).keyboardType(.numberPad)
        case .long(let lines):
            TextField(title ?? prompt, text: $text, prompt: hint, axis: .vertical).lineLimit(lines)
        }
    }
}

// MARK: - Trang và thẻ

/// Khung chung của mọi trang: tiêu đề, nội dung cuộn, chừa chỗ cho thanh tab.
struct LibraryPage<Content: View>: View {
    let title: String
    var back: (() -> Void)?
    @ViewBuilder var content: Content
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    if let back {
                        RoundButton(symbol: "arrow.left", label: t("Back", "Quay lại"), action: back)
                    }
                    PageTitle(title)
                }
                .frame(minHeight: 48)
                .padding(.bottom, -6)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Palette.margin)
            .padding(.top, 8)
            .padding(.bottom, Palette.tabBarHeight + 34)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh() }
    }
}

/// Tiêu đề trang. Chữ dài thì tự thu nhỏ cho vừa một dòng.
struct PageTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HoppingText(text, size: 34)
            HoppingText(text, size: 27)
            Text(text).font(LibraryFont.title(23)).foregroundStyle(Palette.ink)
        }
        .id(text)       // đổi ngôn ngữ thì chữ nhảy vào lại
    }
}

struct Card<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .crayonBox(.paper)
    }
}

struct EmptyPage<Actions: View>: View {
    let drawing: String
    let title: String
    var message = ""
    var width: CGFloat = 120
    var height: CGFloat = 120
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 6) {
            Drawing(drawing, width, height).sways()
            Text(title).font(LibraryFont.title(24)).foregroundStyle(Palette.ink).padding(.top, 10)
            if !message.isEmpty {
                Text(message).font(LibraryFont.body()).foregroundStyle(Palette.soft)
            }
            actions.frame(maxWidth: 220).padding(.top, 18)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .rises(1)
    }
}

extension EmptyPage where Actions == EmptyView {
    init(drawing: String, title: String, message: String = "") {
        self.init(drawing: drawing, title: title, message: message) { EmptyView() }
    }
}

// MARK: - Chữ

struct StatusText: View {
    let text: String
    let tone: Tone
    init(_ text: String, _ tone: Tone) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text).font(LibraryFont.hand(14)).foregroundStyle(Palette.tone(tone))
    }
}

struct SoftText: View {
    let text: String
    var size: CGFloat = 16
    init(_ text: String, size: CGFloat = 16) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text).font(LibraryFont.body(size)).foregroundStyle(Palette.soft)
    }
}

/// Tên và mã của một người: "Lan Nguyen B1031".
struct PersonLine: View {
    let person: Person
    var amount: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(person.name).font(LibraryFont.title(20))
            Text(person.id).font(LibraryFont.heavy()).tracking(0.6).foregroundStyle(Palette.soft)
            Spacer(minLength: 0)
            if let amount {
                Text(amount.vnd).font(LibraryFont.title(19)).foregroundStyle(Palette.tone(.bad))
            }
        }
    }
}

/// Một cột nhỏ: nhãn ở trên, giá trị ở dưới.
struct Fact: View {
    let label: String
    let value: String
    var tone: Tone?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SoftText(label, size: 13)
            Text(value)
                .font(LibraryFont.title(16))
                .foregroundStyle(tone.map { Palette.tone($0) } ?? Palette.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

struct DashedLine: View {
    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.move(to: CGPoint(x: 0, y: 1))
            line.addLine(to: CGPoint(x: size.width, y: 1))
            context.stroke(line, with: .color(Palette.soft.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

// MARK: - Tìm người mượn

/// Ô tìm theo mã hoặc tên, dùng cho các trang của staff và admin.
struct PersonSearch: View {
    @Binding var text: String

    var body: some View {
        CrayonField(prompt: t("Borrower ID or name", "Mã hoặc tên người mượn"), text: $text)
    }
}

extension Person {
    func matches(_ search: String) -> Bool {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        return word.isEmpty || "\(id) \(name) \(phone ?? "")".lowercased().contains(word)
    }
}

/// Không có ai khớp với chữ đang tìm.
struct NobodyMatches: View {
    var body: some View {
        EmptyPage(drawing: "d-find", title: t("Nobody matches", "Không có ai khớp"),
                  message: t("Check the ID and try again.", "Kiểm tra lại mã nhé."))
    }
}
