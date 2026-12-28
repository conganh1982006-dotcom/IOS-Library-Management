import SwiftUI

// MARK: - Nhịp run của nét vẽ

/// Cả app dùng chung một nhịp: 3 bản vẽ thay phiên nhau, mỗi bản 0,45 giây.
@Observable
final class BoilClock {
    static let shared = BoilClock()
    private(set) var frame = 0

    func run() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(450))
            frame = (frame + 1) % 3
        }
    }
}

// MARK: - Hình vẽ sáp

/// Một hình trong Assets có 3 bản: d-book-0, d-book-1, d-book-2.
struct Drawing: View {
    let name: String
    let width: CGFloat
    let height: CGFloat

    init(_ name: String, _ width: CGFloat, _ height: CGFloat? = nil) {
        self.name = name
        self.width = width
        self.height = height ?? width
    }

    var body: some View {
        let current = BoilClock.shared.frame
        ZStack {
            ForEach(0..<3, id: \.self) { index in
                Image("\(name)-\(index)")
                    .resizable()
                    .scaledToFit()
                    .opacity(index == current ? 1 : 0)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Ô vẽ tay

/// Số ngẫu nhiên có hạt giống: cùng hạt giống thì nét vẽ luôn giống nhau.
nonisolated struct SeededRandom {
    private var state: Int
    init(_ seed: Int) { state = max(1, seed) }

    /// Số trong khoảng 0..<1
    mutating func next() -> Double {
        state = (state * 16807) % 2_147_483_647
        return Double(state) / 2_147_483_647
    }

    /// Số trong khoảng -limit..<limit
    mutating func wiggle(_ limit: Double) -> Double { (next() - 0.5) * 2 * limit }
}

/// Khung chữ nhật bo góc (hoặc hình tròn) vẽ hơi lệch tay.
/// `frame` 1 và 2 chỉ lệch khỏi bản 0 tối đa 0,75 điểm, nên nét run rất nhẹ.
nonisolated func wobblyPath(in size: CGSize, isRound: Bool, seed: Int, frame: Int = 0) -> Path {
    let width = Double(size.width), height = Double(size.height)
    guard width > 4, height > 4 else { return Path() }
    var base = SeededRandom(seed), redraw = SeededRandom(seed + frame * 11 + 1)
    let stray = frame == 0 ? 0 : 0.75
    var points: [CGPoint] = []

    func add(_ x: Double, _ y: Double, _ amount: Double = 1) {
        let dx = (base.wiggle(1.8) + redraw.wiggle(stray)) * amount
        let dy = (base.wiggle(1.8) + redraw.wiggle(stray)) * amount
        points.append(CGPoint(x: x + dx, y: y + dy))
    }

    if isRound && abs(width - height) < 4 {
        let count = width < 80 ? 9 : 14
        let reach = 1 / cos(Double.pi / Double(count))
        for index in 0..<count {
            let angle = Double(index) / Double(count) * 2 * Double.pi
            add(width / 2 * (1 + reach * cos(angle)), height / 2 * (1 + reach * sin(angle)))
        }
    } else {
        let radius = isRound ? min(width, height) / 2 : min(18, height / 2.4)
        func side(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
            let steps = max(1, Int((hypot(x1 - x0, y1 - y0) / 70).rounded()))
            for step in 0...steps {
                let part = Double(step) / Double(steps)
                add(x0 + (x1 - x0) * part, y0 + (y1 - y0) * part)
            }
        }
        func corner(_ x: Double, _ y: Double, _ start: Double) {
            for part in [0.25, 0.75] {
                let angle = start + part * Double.pi / 2
                add(x + radius * 1.04 * cos(angle), y + radius * 1.04 * sin(angle), 0.5)
            }
        }
        side(radius, 0, width - radius, 0)
        corner(width - radius, radius, -Double.pi / 2)
        side(width, radius, width, height - radius)
        corner(width - radius, height - radius, 0)
        side(width - radius, height, radius, height)
        corner(radius, height - radius, Double.pi / 2)
        side(0, height - radius, 0, radius)
        corner(radius, radius, Double.pi)
    }

    func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    var path = Path()
    path.move(to: middle(points[points.count - 1], points[0]))
    for index in points.indices {
        path.addQuadCurve(to: middle(points[index], points[(index + 1) % points.count]), control: points[index])
    }
    path.closeSubpath()
    return path
}

/// Phần tô màu: đứng yên.
private struct CrayonInside: View {
    let color: UInt32
    let isRound: Bool
    let seed: Int
    static let bleed: CGFloat = 6       // chỗ trống để nét vẽ không bị cắt

    var body: some View {
        Canvas { context, size in
            let box = CGSize(width: size.width - Self.bleed * 2, height: size.height - Self.bleed * 2)
            var fill = context
            fill.translateBy(x: Self.bleed + 1.5, y: Self.bleed - 1.5)     // màu tô lem ra một chút
            fill.fill(wobblyPath(in: box, isRound: isRound, seed: seed), with: .color(Color(hex: color)))

            var hatch = context
            hatch.translateBy(x: Self.bleed, y: Self.bleed)
            hatch.clip(to: wobblyPath(in: box, isRound: isRound, seed: seed))
            var random = SeededRandom(seed)
            var strokes = Path()
            var x = -box.height
            while x < box.width + box.height {
                strokes.move(to: CGPoint(x: x + random.next() * 3, y: box.height + 6))
                strokes.addQuadCurve(to: CGPoint(x: x + box.height * 0.7, y: -6),
                                     control: CGPoint(x: x + box.height * 0.35, y: box.height * 0.5 + random.next() * 6))
                x += 9
            }
            hatch.stroke(strokes, with: .color(.white.opacity(CrayonFill.isDeep(color) ? 0.05 : 0.24)), lineWidth: 3.5)
        }
        .padding(-Self.bleed)
    }
}

/// Đường viền: đổi qua lại giữa 3 bản vẽ.
private struct CrayonOutline: View {
    let color: Color
    let isRound: Bool
    let seed: Int

    var body: some View {
        let frame = BoilClock.shared.frame
        Canvas { context, size in
            let bleed = CrayonInside.bleed
            let box = CGSize(width: size.width - bleed * 2, height: size.height - bleed * 2)
            var line = context
            line.translateBy(x: bleed, y: bleed)
            line.stroke(wobblyPath(in: box, isRound: isRound, seed: seed, frame: frame), with: .color(color), lineWidth: 2.6)
        }
        .padding(-CrayonInside.bleed)
    }
}

private struct CrayonBox: ViewModifier {
    let fill: CrayonFill
    let isRound: Bool
    @State private var seed = Int.random(in: 5...900)

    func body(content: Content) -> some View {
        let hex = fill.hex(isDark: Look.shared.isDark)
        let isDeep = CrayonFill.isDeep(hex)
        content
            .foregroundStyle(Palette.ink)
            .environment(\.colorScheme, isDeep ? .dark : .light)
            .background {
                ZStack {
                    CrayonInside(color: hex, isRound: isRound, seed: seed)
                    CrayonOutline(color: Color(hex: isDeep ? 0xC9BEE6 : 0x3B2E4A), isRound: isRound, seed: seed)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

extension View {
    /// Tô nền sáp có viền vẽ tay. Màu chữ bên trong tự đổi cho dễ đọc.
    func crayonBox(_ fill: CrayonFill, isRound: Bool = false) -> some View {
        modifier(CrayonBox(fill: fill, isRound: isRound))
    }
}
