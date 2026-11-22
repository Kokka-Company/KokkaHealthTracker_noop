import SwiftUI

// MARK: - BrandMark — the Kokka & Company K mark (Kokka fork)
//
// The app's identity glyph, used on onboarding, the report header, the macOS sidebar and as the default
// profile avatar. The K is the brand's own vector (design/logos/svg/k-mark.svg) — its path data is copied
// verbatim below and parsed once, so the mark stays exact and crisp at any size and needs no asset
// catalog (which SwiftPM's command-line build would not compile).
//
// Treatment: light-blue (#81CCFB) K on a midnight-blue (#191970) disc — the fork's dark ground with the brand's
// blue colourway on dark (§4, 8.46:1), and self-contained so it works as an avatar on any canvas. Clear space follows §4 (the K is ~60% of the
// edge), but the K never drops below the brand's 16pt minimum, so small marks (22pt) keep their serifs.

public struct BrandMark: View {

    /// Edge length of the square mark; everything scales from this.
    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    private var kHeight: CGFloat { max(size * 0.6, min(16, size)) }
    private var rimWidth: CGFloat { max(1, size * 0.008) }

    public var body: some View {
        ZStack {
            Circle().fill(Color(hex: "#191970"))                        // midnight blue (Kokka fork ground)
                .overlay(Circle().strokeBorder(StrandPalette.hairline, lineWidth: rimWidth))
            KokkaKMark()
                .fill(Color(hex: "#81CCFB"), style: FillStyle(eoFill: true))
                .frame(width: kHeight * KokkaKMark.aspect, height: kHeight)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Kokka"))
        .accessibilityAddTraits(.isImage)
    }
}

/// The Kokka K as a `Shape`, aspect-fit into its rect. Fill it with `eoFill: true` (the source path is
/// `fill-rule="evenodd"`).
public struct KokkaKMark: Shape {
    /// Width / height of the source viewBox (1427 × 1462).
    public static let aspect: CGFloat = 1427.0 / 1462.0

    public init() {}

    public func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 1427, rect.height / 1462)
        let w = 1427 * scale, h = 1462 * scale
        let t = CGAffineTransform(translationX: rect.midX - w / 2, y: rect.midY - h / 2).scaledBy(x: scale, y: scale)
        return Self.unitPath.applying(t)
    }

    /// The K in viewBox units, parsed once.
    static let unitPath: Path = SVGPathParser.parse(Self.pathData)

    static let pathData = "M553.5.68C368.97 6.09 236.03 38.14 151.32 97.65c-21.73 15.27-50.34 40.73-68.6 61.06C37.1 209.48 12.1 259.12 3.48 316c-2.25 14.82-3.05 45.05-1.55 57.95 4.1 35.09 20.29 64.14 44.61 80.02 18.17 11.86 40.46 13.13 60.12 3.41 14.66-7.24 29.38-24.14 34.41-39.5 3.44-10.5 3.48-28.2.09-38.38-3.57-10.7-8.94-21.49-19.19-38.5-10.49-17.42-16.4-29.5-20.6-42-2.67-8-2.83-9.46-2.79-25 .04-14.6.35-17.63 2.68-26.28 7.15-26.56 25.11-53.1 51.14-75.54 33.24-28.67 76.39-53.2 125.86-71.55 51.35-19.05 112.37-32 179.23-38.03 33.13-2.99 32.75-2.98 32.14-.93-.3 1-30.06 113.88-66.14 250.83-82.34 312.6-92.45 350.47-117.97 442-25.49 91.4-58 199.86-72.44 241.65-13.69 39.6-32.2 70.46-54.59 91.02-22.64 20.8-62.8 37.87-118.13 50.25-8.59 1.92-15.87 3.74-16.18 4.05-.6.61-6.43 45.62-5.97 46.09.16.15 16.03-2.36 35.28-5.59 59.95-10.05 115.1-17.62 156-21.41 54.56-5.07 94.12-4.45 158.27 2.48 68.64 7.4 95.34 9.07 117.78 7.32l8.06-.63 6.23-24c3.43-13.19 6.08-24.15 5.88-24.34s-6.85.14-14.79.75c-40.12 3.05-78.62-3.66-125.74-21.92l-14.31-5.55.64-4.09c3.9-24.8 16.08-79.4 29.44-132.08 12.42-48.95 112.1-428.9 112.68-429.47.26-.26.78-.02 1.16.54.39.55 6.14 8.19 12.79 16.97 43.7 57.73 76.31 112.07 99.89 166.46 21.35 49.28 48.22 122.2 84 228 55.73 164.85 101.92 266.98 153.1 338.53 55.29 77.32 114.55 127.3 185.5 156.46 29.61 12.17 59.64 19.83 94.92 24.2 15.5 1.93 61.92 1.61 79-.53 65.64-8.24 115.26-31.67 158.01-74.6 29.3-29.42 43.83-58.52 44.25-88.56.17-11.94-1.26-18.61-5.99-27.96-3.62-7.17-16.33-19.48-24.06-23.3-26.73-13.24-59.34-4-74.04 20.97-5 8.5-12.15 25.12-19.7 45.79-11.05 30.3-18.89 44.2-33.43 59.34-14.34 14.92-30.62 24.1-51.24 28.89-7.82 1.81-12.33 2.15-28.3 2.14-16.68-.01-20.53-.34-31.56-2.66-25.06-5.28-49.43-15.8-72.94-31.52-38.03-25.42-68.9-57-96.5-98.69-31.48-47.56-63.89-116.67-95.05-202.69-10.52-29.04-16.22-46.16-38.07-114.31-45.66-142.45-80.92-244.4-102.52-296.45-20.86-50.25-51.3-102.92-83.97-145.3l-9.83-12.74 2.72-1.73c109.05-69.11 248.07-176.27 394.72-304.26 45.04-39.3 76.84-65.3 103.36-84.52 49.3-35.7 92.08-55.72 157.07-73.48 10.13-2.77 18.53-5.15 18.67-5.28.13-.14 1.6-5.58 3.24-12.1l3-11.84-4.17.6c-2.3.32-15.64 1.7-29.67 3.07-95.46 9.29-164.29 10.63-255.5 5-24.99-1.55-93.86-7.06-101.25-8.1-2.34-.33-4.25-.4-4.25-.14 0 .25-2.7 12.07-6 26.27s-6 26.36-6 27.03c0 .9 5 1.4 18.75 1.88 48.29 1.7 78.43 4.09 90.75 7.23 8.2 2.08 17.97 6.87 20.45 10.02 5.4 6.87.44 16.91-17.4 35.21-37.96 38.94-161.22 144.82-239.57 205.81-98.25 76.47-187.9 135.2-250.98 164.4-18.3 8.47-34.43 14.93-34.8 13.93-.37-1.01 76.12-291.4 82.45-313.01 9.77-33.36 27.13-83.28 50.85-146.25L669.72 0 616.1.2c-29.49.12-57.66.33-62.61.48"
}

/// A minimal SVG path-data parser covering the commands the brand marks use (M L H V C S Z, absolute and
/// relative), including the compact number syntax SVG minifiers emit ("553.5.68" is 553.5 then .68).
enum SVGPathParser {
    static func parse(_ d: String) -> Path {
        var path = Path()
        let chars = Array(d.utf8)
        var i = 0
        var cmd: UInt8 = 0
        var cur = CGPoint.zero, start = CGPoint.zero, lastCtrl: CGPoint? = nil

        func skipSeparators() {
            while i < chars.count, chars[i] == 32 || chars[i] == 44 || chars[i] == 10 || chars[i] == 13 || chars[i] == 9 { i += 1 }
        }
        func isNumberStart(_ c: UInt8) -> Bool { (c >= 48 && c <= 57) || c == 45 || c == 43 || c == 46 }
        func number() -> CGFloat {
            skipSeparators()
            let s = i
            if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
            var sawDot = false
            while i < chars.count {
                let c = chars[i]
                if c >= 48 && c <= 57 { i += 1 }
                else if c == 46 && !sawDot { sawDot = true; i += 1 }
                else if (c == 101 || c == 69) {                              // exponent
                    i += 1
                    if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
                } else { break }
            }
            return CGFloat(Double(String(decoding: chars[s..<i], as: UTF8.self)) ?? 0)
        }
        func point(_ rel: Bool) -> CGPoint {
            let x = number(), y = number()
            return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
        }

        while true {
            skipSeparators()
            guard i < chars.count else { break }
            let c = chars[i]
            if !isNumberStart(c) { cmd = c; i += 1 }                         // else: implicit repeat
            let rel = cmd >= 97
            switch cmd | 0x20 {                                              // lower-cased
            case 109: // m
                cur = point(rel); start = cur; path.move(to: cur); lastCtrl = nil
                cmd = rel ? 108 : 76                                         // further pairs are lineto
            case 108: // l
                cur = point(rel); path.addLine(to: cur); lastCtrl = nil
            case 104: // h
                let x = number(); cur = CGPoint(x: rel ? cur.x + x : x, y: cur.y); path.addLine(to: cur); lastCtrl = nil
            case 118: // v
                let y = number(); cur = CGPoint(x: cur.x, y: rel ? cur.y + y : y); path.addLine(to: cur); lastCtrl = nil
            case 99:  // c
                let c1 = point(rel), c2 = point(rel), p = point(rel)
                path.addCurve(to: p, control1: c1, control2: c2); lastCtrl = c2; cur = p
            case 115: // s
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = point(rel), p = point(rel)
                path.addCurve(to: p, control1: c1, control2: c2); lastCtrl = c2; cur = p
            case 122: // z
                path.closeSubpath(); cur = start; lastCtrl = nil
            default:
                return path                                                  // unsupported: stop, don't loop
            }
        }
        return path
    }
}

// MARK: - Lockup

/// "Kokka Health Dashboard" in the heading serif over a "POWERED BY NOOP" eyebrow (ink-muted, 0.1em
/// tracking). Proper nouns, so not localized.
public struct KokkaLockup: View {
    public var titleSize: CGFloat
    public var alignment: HorizontalAlignment

    public init(titleSize: CGFloat = 28, alignment: HorizontalAlignment = .center) {
        self.titleSize = titleSize
        self.alignment = alignment
    }

    public var body: some View {
        VStack(alignment: alignment, spacing: titleSize * 0.2) {
            Text(verbatim: "Kokka Health Dashboard")
                .font(StrandFont.serif(titleSize, relativeTo: .title))
                .foregroundStyle(StrandPalette.textPrimary)
            Text(verbatim: "Powered by NOOP")
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .textCase(.uppercase)
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .multilineTextAlignment(alignment == .leading ? .leading : alignment == .trailing ? .trailing : .center)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 22)
        }
        KokkaLockup()
    }
    .padding(48)
    .frame(width: 420, height: 520)
    .background(StrandPalette.surfaceBase)
}
#endif
