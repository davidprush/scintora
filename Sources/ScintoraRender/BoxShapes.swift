// Lines, blocks, braille and prompt separators drawn from their geometry, so that they meet exactly at any size and line height.
import CoreGraphics

enum BoxShapes {
    static func has(_ v: UInt32) -> Bool { (0x2500...0x259f).contains(v) || (0x2801...0x28ff).contains(v) || [0xe0b0, 0xe0b1, 0xe0b2, 0xe0b3, 0xe0b4, 0xe0b6].contains(v) }
    /// Left, up, right, down for each character from U+2500: 0 none, 1 light, 2 heavy, 3 double.
    private static let arms: [Character] = Array("1010 2020 0101 0202 1010 2020 0101 0202 1010 2020 0101 0202 0011 0021 0012 0022 1001 2001 1002 2002 0110 0120 0210 0220 1100 2100 1200 2200 0111 0121 0211 0112 0212 0221 0122 0222 1101 2101 1201 1102 1202 2201 2102 2202 1011 2011 1021 2021 1012 2012 1022 2022 1110 2110 1120 2120 1210 2210 1220 2220 1111 2111 1121 2121 1211 1112 1212 2211 1221 2112 1122 2221 2122 2212 1222 2222 1010 2020 0101 0202 3030 0303 0031 0013 0033 3001 1003 3003 0130 0310 0330 3100 1300 3300 0131 0313 0333 3101 1303 3303 3031 1013 3033 3130 1310 3330 3131 1313 3333 0000 0000 0000 0000 0000 0000 0000 1000 0100 0010 0001 2000 0200 0020 0002 1020 0102 2010 0201".filter { $0 != " " })
    static func arm(_ v: UInt32) -> [Int] { let i = Int(v - 0x2500) * 4; return arms[i..<i + 4].map { $0.wholeNumberValue! } }

    /// Draws in white into a context of w by h pixels, with its origin at the bottom left.
    static func draw(_ v: UInt32, _ c: CGContext, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat) {
        c.setFillColor(gray: 1, alpha: 1); c.setStrokeColor(gray: 1, alpha: 1)
        switch v { case 0x2500...0x257f: lines(v, c, w, h, scale); case 0x2580...0x259f: blocks(v, c, w, h); case 0x2800...0x28ff: dots(v, c, w, h); default: separator(v, c, w, h, scale) }
    }
    private static func lines(_ v: UInt32, _ c: CGContext, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat) {
        let light = max(1, (scale * 1.0).rounded()), heavy = light * 2, gap = max(light, (scale * 1.5).rounded())
        let cx = ((w - light) / 2).rounded(.down) + light / 2, cy = ((h - light) / 2).rounded(.down) + light / 2
        func bar(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) { c.fill(CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))) }
        if let dashes = [0x2504: 3, 0x2505: 3, 0x2506: 3, 0x2507: 3, 0x2508: 4, 0x2509: 4, 0x250a: 4, 0x250b: 4, 0x254c: 2, 0x254d: 2, 0x254e: 2, 0x254f: 2][v] {
            let t = v % 2 == 1 ? heavy : light, across = v < 0x254c ? v & 2 == 0 : v < 0x254e, long = across ? w : h, step = long / CGFloat(dashes)
            for i in 0..<dashes { let a = (CGFloat(i) * step + step * 0.2).rounded(), b = (CGFloat(i + 1) * step - step * 0.2).rounded(); if across { bar(a, cy - t / 2, b, cy + t / 2) } else { bar(cx - t / 2, a, cx + t / 2, b) } }
            return
        }
        c.setLineWidth(light)
        switch v {
        case 0x256d...0x2570: // round corners
            let right = v == 0x256d || v == 0x2570, down = v == 0x256d || v == 0x256e, r = min(w, h) / 2, ex: CGFloat = right ? w : 0, ey: CGFloat = down ? 0 : h
            c.move(to: CGPoint(x: cx, y: ey)); c.addLine(to: CGPoint(x: cx, y: down ? cy - r : cy + r)); c.addQuadCurve(to: CGPoint(x: right ? min(w, cx + r) : max(0, cx - r), y: cy), control: CGPoint(x: cx, y: cy)); c.addLine(to: CGPoint(x: ex, y: cy)); c.strokePath(); return
        case 0x2571, 0x2572, 0x2573:
            if v != 0x2572 { c.move(to: .zero); c.addLine(to: CGPoint(x: w, y: h)) }; if v != 0x2571 { c.move(to: CGPoint(x: 0, y: h)); c.addLine(to: CGPoint(x: w, y: 0)) }; c.strokePath(); return
        default: break
        }
        let a = arm(v)
        // side: 0 left, 1 up, 2 right, 3 down. Each arm runs from its edge past the middle of the line it meets, so the two never leave a half-covered pixel.
        for side in 0..<4 where a[side] > 0 {
            let across = side % 2 == 0, out: CGFloat = side == 2 || side == 1 ? 1 : -1, mid = across ? cx : cy, edge: CGFloat = out > 0 ? (across ? w : h) : 0
            let plus = across ? a[1] : a[2], minus = across ? a[3] : a[0], opposite = a[(side + 2) % 4], thick = a[side] == 2 ? heavy : light
            func strip(_ offset: CGFloat, _ from: CGFloat) { let o = (across ? cy : cx) + offset; if across { bar(from, o - thick / 2, edge, o + thick / 2) } else { bar(o - thick / 2, from, o + thick / 2, edge) } }
            if a[side] == 3 {
                for s in [gap, -gap] {
                    let near = s > 0 ? plus : minus, far = s > 0 ? minus : plus
                    strip(s, near == 3 ? mid + out * (gap - light / 2) : far == 3 ? mid - out * (gap + light / 2) : mid - out * light / 2)
                }
            } else {
                let widest = max(plus == 2 || minus == 2 ? heavy : light, light) / 2
                let from: CGFloat = plus == 3 && minus == 3 && opposite == 0 ? mid + out * (gap - light / 2) : (plus == 3 || minus == 3) && opposite == 0 ? mid - out * (gap + light / 2) : mid - out * widest
                strip(0, from)
            }
        }
    }
    private static func blocks(_ v: UInt32, _ c: CGContext, _ w: CGFloat, _ h: CGFloat) {
        func part(_ x: CGFloat, _ y: CGFloat, _ pw: CGFloat, _ ph: CGFloat) { let x0 = (x * w).rounded(), y0 = (y * h).rounded(); c.fill(CGRect(x: x0, y: y0, width: ((x + pw) * w).rounded() - x0, height: ((y + ph) * h).rounded() - y0)) }
        switch v {
        case 0x2580: part(0, 0.5, 1, 0.5); case 0x2581...0x2588: part(0, 0, 1, CGFloat(v - 0x2580) / 8); case 0x2589...0x258f: part(0, 0, CGFloat(0x2590 - v) / 8, 1); case 0x2590: part(0.5, 0, 0.5, 1)
        case 0x2591...0x2593: c.setFillColor(gray: CGFloat(v - 0x2590) / 4, alpha: 1); part(0, 0, 1, 1)
        case 0x2594: part(0, 0.875, 1, 0.125); case 0x2595: part(0.875, 0, 0.125, 1)
        default: // quarters: upper left 1, upper right 2, lower left 4, lower right 8
            let q = [4, 8, 1, 13, 9, 7, 11, 2, 6, 14][Int(v - 0x2596)]; if q & 1 != 0 { part(0, 0.5, 0.5, 0.5) }; if q & 2 != 0 { part(0.5, 0.5, 0.5, 0.5) }; if q & 4 != 0 { part(0, 0, 0.5, 0.5) }; if q & 8 != 0 { part(0.5, 0, 0.5, 0.5) }
        }
    }
    private static func dots(_ v: UInt32, _ c: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let r = min(w / 4, h / 8) * 0.72
        for b in 0..<8 where v >> b & 1 != 0 { let x = b < 3 || b == 6 ? 0 : 1, y = b < 6 ? b % 3 : 3; c.fillEllipse(in: CGRect(x: w * (CGFloat(x) * 0.5 + 0.25) - r, y: h * (1 - (CGFloat(y) * 0.25 + 0.125)) - r, width: 2 * r, height: 2 * r)) }
    }
    private static func separator(_ v: UInt32, _ c: CGContext, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat) {
        let left = v == 0xe0b2 || v == 0xe0b3 || v == 0xe0b6, a: CGFloat = left ? w : 0, b: CGFloat = left ? 0 : w
        switch v {
        case 0xe0b0, 0xe0b2: c.move(to: CGPoint(x: a, y: 0)); c.addLine(to: CGPoint(x: b, y: h / 2)); c.addLine(to: CGPoint(x: a, y: h)); c.closePath(); c.fillPath()
        case 0xe0b1, 0xe0b3: c.setLineWidth(scale); c.move(to: CGPoint(x: a, y: 0)); c.addLine(to: CGPoint(x: b, y: h / 2)); c.addLine(to: CGPoint(x: a, y: h)); c.strokePath()
        default: c.fillEllipse(in: CGRect(x: left ? 0 : -w, y: 0, width: 2 * w, height: h))
        }
    }
}
