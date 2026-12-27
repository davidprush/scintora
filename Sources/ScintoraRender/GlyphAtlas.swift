// Every shape is drawn once by Core Text into a texture and reused. Text is stored as coverage only; emoji keep their colours.
import AppKit
import CoreText
import Metal
import ScintoraCore

struct Slot { var x: Float = 0, y: Float = 0, w: Float = 0, h: Float = 0, left: Float = 0, top: Float = 0, colour = false }

final class GlyphAtlas {
    enum Key: Hashable { case letter(UInt32, Face, UInt8), text(String, Face, UInt8), line(Underline) }
    private final class Sheet {
        let texture: any MTLTexture, side: Int; var x = 0, y = 0, tall = 0
        init?(_ d: any MTLDevice, _ side: Int, colour: Bool) { let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: colour ? .bgra8Unorm : .r8Unorm, width: side, height: side, mipmapped: false); t.storageMode = .shared; t.usage = .shaderRead; guard let m = d.makeTexture(descriptor: t) else { return nil }; texture = m; self.side = side }
        func room(_ w: Int, _ h: Int) -> (Int, Int)? { if x + w > side { x = 0; y += tall; tall = 0 }; guard w <= side, y + h <= side else { return nil }; defer { x += w; tall = max(tall, h) }; return (x, y) }
    }
    let font: TerminalFont, scale: CGFloat, width: Int, height: Int
    private let device: any MTLDevice
    private var mask: Sheet, colour: Sheet, slots: [Key: Slot] = [:], joined: [String: Bool] = [:]
    /// Goes up whenever stored places are no longer valid, so rows made before must be made again.
    private(set) var age = 0, drawn = 0
    var textures: (any MTLTexture, any MTLTexture) { (mask.texture, colour.texture) }
    var count: Int { slots.count }

    init?(_ d: any MTLDevice, font: TerminalFont, scale: CGFloat) {
        guard let m = Sheet(d, 1024, colour: false), let c = Sheet(d, 512, colour: true) else { return nil }
        device = d; self.font = font; self.scale = scale; mask = m; colour = c; width = max(1, Int((font.cell.width * scale).rounded())); height = max(1, Int((font.cell.height * scale).rounded()))
    }
    func slot(_ k: Key) -> Slot { if let s = slots[k] { return s }; let s = make(k); slots[k] = s; return s }
    func joins(_ s: String, _ f: Face) -> Bool { let k = "\(f.rawValue)" + s; if let j = joined[k] { return j }; let j = TerminalFont.joins(s, font[f]); joined[k] = j; return j }

    private func store(_ w: Int, _ h: Int, colour isColour: Bool, left: Int, top: Int, _ draw: (CGContext) -> Void) -> Slot {
        guard w > 0, h > 0, w < 4096, h < 4096 else { return Slot() }
        let bytes = isColour ? 4 : 1, pw = w + 1, ph = h + 1 // one empty line between neighbours
        guard let c = isColour ? CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            : CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return Slot() }
        c.translateBy(x: 0, y: 1); draw(c); drawn += 1 // memory rows start at the top, so the empty line is the last one
        var sheet = isColour ? colour : mask, at = sheet.room(pw, ph)
        if at == nil { // full: twice the size, or start again at the largest
            let side = max(min(sheet.side * 2, 8192), min(8192, max(pw, ph))); guard let s = Sheet(device, side, colour: isColour) else { return Slot() }
            slots = [:]; age += 1; sheet = s; if isColour { colour = s } else { mask = s }; at = s.room(pw, ph)
        }
        guard let (x, y) = at else { return Slot() }
        sheet.texture.replace(region: MTLRegionMake2D(x, y, pw, ph), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: pw * bytes)
        return Slot(x: Float(x), y: Float(y), w: Float(w), h: Float(h), left: Float(left), top: Float(top), colour: isColour)
    }
    private func make(_ k: Key) -> Slot {
        switch k {
        case .line(let u): return underline(u)
        case .letter(let v, let f, let cells):
            if BoxShapes.has(v) { return store(width, height, colour: false, left: 0, top: 0) { BoxShapes.draw(v, $0, CGFloat(width), CGFloat(height), scale) } }
            guard let u = Unicode.Scalar(v) else { return Slot() }; return text(String(u), f, Int(cells), ligatures: false, icon: (0xe000...0xf8ff).contains(v) || v >= 0xf0000)
        case .text(let s, let f, let cells): return text(s, f, Int(cells), ligatures: true, icon: false)
        }
    }
    private func text(_ s: String, _ f: Face, _ cells: Int, ligatures: Bool, icon: Bool) -> Slot {
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): font[f], .init(kCTLigatureAttributeName as String): ligatures ? 1 : 0, .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
        var isColour = false, missing = false
        for r in CTLineGetGlyphRuns(line) as! [CTRun] { let g = (CTRunGetAttributes(r) as NSDictionary)[kCTFontAttributeName] as! CTFont; if CTFontGetSymbolicTraits(g).contains(.traitColorGlyphs) { isColour = true }; if (CTFontCopyPostScriptName(g) as String).contains("LastResort") { missing = true } }
        if missing { line = CTLineCreateWithAttributedString(NSAttributedString(string: icon ? "•" : "\u{fffd}", attributes: [.init(kCTFontAttributeName as String): font[f], .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])) }
        var b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds); if isColour || b.isEmpty { b = CTLineGetImageBounds(line, nil); if b.isEmpty || isColour { var a: CGFloat = 0, d: CGFloat = 0; let w = CTLineGetTypographicBounds(line, &a, &d, nil); b = CGRect(x: 0, y: -d, width: w, height: a + d) } }
        guard !b.isEmpty, !b.isInfinite else { return Slot() }
        // Signs and emoji wider than their place are made smaller and centred; letters keep their size.
        let space = font.cell.width * CGFloat(cells); var fit: CGFloat = 1, shift: CGFloat = 0
        if icon || isColour { fit = min(1, space / b.maxX, font.cell.height / b.height); shift = isColour ? max(0, (space - b.maxX * fit) / 2) : 0 }
        let k = scale * fit, x0 = floor(b.minX * k + shift * scale) - 1, y0 = floor(b.minY * k) - 1, x1 = ceil(b.maxX * k + shift * scale) + 1, y1 = ceil(b.maxY * k) + 1
        let base = isColour ? ((CGFloat(height) - b.height * k) / 2 - b.minY * k).rounded() : (font.rise * scale).rounded()
        return store(Int(x1 - x0), Int(y1 - y0), colour: isColour, left: Int(x0), top: height - Int(base) - Int(y1)) { c in
            c.setAllowsFontSmoothing(false); c.setShouldAntialias(font.smooth || isColour); c.setShouldSubpixelPositionFonts(true)
            c.translateBy(x: -x0 + shift * scale, y: -y0); c.scaleBy(x: k, y: k); c.textPosition = .zero; CTLineDraw(line, c)
        }
    }
    private func underline(_ u: Underline) -> Slot {
        let t = max(1, scale.rounded()), w = CGFloat(width), tall = Int(t * 4)
        let low = CGFloat(height) - (font.rise * scale).rounded() + max(t, (1.5 * scale).rounded()), top = min(CGFloat(height) - CGFloat(tall), low.rounded())
        return store(width, tall, colour: false, left: 0, top: Int(top)) { c in
            c.setFillColor(gray: 1, alpha: 1); c.setStrokeColor(gray: 1, alpha: 1); let y = CGFloat(tall) - t
            switch u {
            case .none: break
            case .single: c.fill(CGRect(x: 0, y: y, width: w, height: t))
            case .double: c.fill(CGRect(x: 0, y: y, width: w, height: t)); c.fill(CGRect(x: 0, y: y - 2 * t, width: w, height: t))
            case .dotted: var x: CGFloat = 0; let step = w / max(1, (w / (2 * t)).rounded()); while x < w - 0.5 { c.fill(CGRect(x: x.rounded(), y: y, width: t, height: t)); x += step }
            case .dashed: c.fill(CGRect(x: 0, y: y, width: (w * 0.3).rounded(), height: t)); c.fill(CGRect(x: (w * 0.7).rounded(), y: y, width: w - (w * 0.7).rounded(), height: t))
            case .curly: let mid = CGFloat(tall) / 2, a = mid - t / 2; c.setLineWidth(t); c.move(to: CGPoint(x: -1, y: mid)); var x: CGFloat = 0; while x <= w + 1 { c.addLine(to: CGPoint(x: x, y: mid + a * sin(x / w * 2 * .pi))); x += 0.5 }; c.strokePath()
            }
        }
    }
}
