// Draws the whole grid with one instanced call. Only rows that changed are built again; the rest are kept from the last frame.
import AppKit
import Metal
import QuartzCore
import ScintoraCore

struct Sprite { var place: SIMD2<Float>, size: SIMD2<Float>, from: SIMD2<Float>, span: SIMD2<Float>, colour: UInt32, kind: UInt32 }

public struct RenderStyle: Equatable, Sendable {
    public var padding: CGFloat = 8, focused = true, cursorShown = true, ligatures = true
    public var boldFont = true, blinkingShown = true
    /// How solid the background is, from 0 to 1. Text and coloured places stay solid.
    public var opacity = 1.0
    /// Text that stands out less from its background becomes black or white. Up to 3 this is only done on coloured places.
    public var contrast = 3.0
    /// Existing theme tokens forwarded for discreet command-block hairlines and selection wash (no new palette tokens).
    public var blockBorder: UInt32 = 0xffffff
    public var blockBorderAlpha: Double = 0.08
    public var blockAccent: UInt32 = 0x22d3ee
    public init(padding: CGFloat = 8, focused: Bool = true, cursorShown: Bool = true, ligatures: Bool = true) { self.padding = padding; self.focused = focused; self.cursorShown = cursorShown; self.ligatures = ligatures }
}
public struct RenderFailure: Error, CustomStringConvertible { public let description: String }

/// Used from one thread at a time.
public final class CellRenderer: @unchecked Sendable {
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Sprite { float2 place, size, from, span; uint colour, kind; };
    struct Point { float4 at [[position]]; float2 uv; float4 colour [[flat]]; uint kind [[flat]]; };
    vertex Point cellVertex(uint v [[vertex_id]], uint i [[instance_id]], const device Sprite *all [[buffer(0)]], constant float2 &screen [[buffer(1)]], constant float &scrollY [[buffer(2)]]) {
        Sprite s = all[i]; float2 c = float2(v & 1, v >> 1), pos = s.place + c * s.size; pos.y -= scrollY;
        float2 p = pos / screen * 2 - 1;
        Point o; o.at = float4(p.x, -p.y, 0, 1); o.uv = s.from + c * s.span; o.colour = unpack_unorm4x8_to_float(s.colour); o.kind = s.kind; return o;
    }
    fragment float4 cellFragment(Point p [[stage_in]], texture2d<float> mask [[texture(0)]], texture2d<float> colour [[texture(1)]]) {
        if (p.kind == 0) return float4(p.colour.rgb * p.colour.a, p.colour.a);
        if (p.kind == 2) return colour.read(uint2(p.uv)) * p.colour.a;
        float a = mask.read(uint2(p.uv)).r * p.colour.a; return float4(p.colour.rgb * a, a);
    }
    """
    public let device: any MTLDevice
    private let commands: any MTLCommandQueue, pipeline: any MTLRenderPipelineState, free = DispatchSemaphore(value: 3)
    private var buffers: [(any MTLBuffer)?] = [nil, nil, nil], turn = 0
    private var atlas: GlyphAtlas, rows: [[Sprite]] = [], age = -1, last: (cursor: FrameCursor?, style: RenderStyle, colors: TerminalColors)?
    public var font: TerminalFont { atlas.font }
    public var scale: CGFloat { atlas.scale }
    /// In points, rounded to whole pixels of the screen it is on.
    public var cell: CGSize { CGSize(width: CGFloat(atlas.width) / atlas.scale, height: CGFloat(atlas.height) / atlas.scale) }
    /// For checks: rows built in the last frame, and shapes in the atlas.
    public private(set) var builtRows = 0
    public var shapes: Int { atlas.count }
    public private(set) var spritesDrawn = 0

    public init(font: TerminalFont, scale: CGFloat, device: (any MTLDevice)? = nil) throws {
        guard let d = device ?? MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let a = GlyphAtlas(d, font: font, scale: scale) else { throw RenderFailure(description: "Metal is not available on this Mac.") }
        self.device = d; commands = q; atlas = a
        let l = try d.makeLibrary(source: Self.shader, options: nil), p = MTLRenderPipelineDescriptor(); p.vertexFunction = l.makeFunction(name: "cellVertex"); p.fragmentFunction = l.makeFunction(name: "cellFragment")
        let o = p.colorAttachments[0]!; o.pixelFormat = .bgra8Unorm; o.isBlendingEnabled = true
        o.rgbBlendOperation = .add; o.alphaBlendOperation = .add; o.sourceRGBBlendFactor = .one; o.destinationRGBBlendFactor = .oneMinusSourceAlpha; o.sourceAlphaBlendFactor = .one; o.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try d.makeRenderPipelineState(descriptor: p)
    }
    public func use(font: TerminalFont, scale: CGFloat) { if let a = GlyphAtlas(device, font: font, scale: scale) { atlas = a; rows = []; last = nil } }
    public func grid(for size: CGSize, padding: CGFloat = 8) -> (columns: Int, rows: Int) { (max(2, Int(((size.width - 2 * padding) / cell.width).rounded(.down))), max(1, Int(((size.height - 2 * padding) / cell.height).rounded(.down)))) }

    // MARK: Drawing

    /// Draws a frame and marks its rows as done.
    public func draw(_ f: inout ScreenFrame, to drawable: any CAMetalDrawable, _ s: RenderStyle) { encode(&f, drawable.texture, s) { $0.present(drawable) } }
    /// A picture of the frame, for renders and checks.
    public func image(_ f: inout ScreenFrame, size: CGSize, _ s: RenderStyle = RenderStyle()) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale), t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(1, w), height: max(1, h), mipmapped: false); t.usage = [.renderTarget]; t.storageMode = .shared
        guard let x = device.makeTexture(descriptor: t), let b = encode(&f, x, s, { _ in }) else { return nil }; b.waitUntilCompleted()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        x.getBytes(c.data!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0); return c.makeImage()
    }
    @discardableResult private func encode(_ f: inout ScreenFrame, _ target: any MTLTexture, _ s: RenderStyle, _ finish: (any MTLCommandBuffer) -> Void) -> (any MTLCommandBuffer)? {
        build(f, s); f.changed.removeAll(keepingCapacity: true)
        let scrollY = f.scrollOffset > 0 ? f.scrollOffset * Float(scale) : 0
        let guardTop: [Sprite] = (scrollY > 0 && f.guardAbove != nil) ? rowSprites(f.guardAbove!, y: -1, f: f, s: s) : []
        let guardBot: [Sprite] = (scrollY > 0 && f.guardBelow != nil) ? rowSprites(f.guardBelow!, y: f.rows, f: f, s: s) : []
        let (blockUnder, blockOver) = blockSprites(f, targetWidth: target.width, s)
        let n = blockUnder.count + guardTop.count + rows.reduce(0) { $0 + $1.count } + guardBot.count + blockOver.count
        spritesDrawn = n
        free.wait(); turn = (turn + 1) % 3; let bytes = max(1, n) * MemoryLayout<Sprite>.stride
        if (buffers[turn]?.length ?? 0) < bytes { buffers[turn] = device.makeBuffer(length: bytes * 3 / 2, options: .storageModeShared) }
        let pass = MTLRenderPassDescriptor(), (r, g, b) = Shade.parts(f.colors.back); pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store; pass.colorAttachments[0].clearColor = MTLClearColor(red: r * s.opacity, green: g * s.opacity, blue: b * s.opacity, alpha: s.opacity)
        guard let buffer = buffers[turn], let c = commands.makeCommandBuffer(), let e = c.makeRenderCommandEncoder(descriptor: pass) else { free.signal(); return nil }
        var at = buffer.contents().assumingMemoryBound(to: Sprite.self)
        func append(_ list: [Sprite]) {
            guard !list.isEmpty else { return }
            list.withUnsafeBufferPointer { if let p = $0.baseAddress { at.update(from: p, count: $0.count); at += $0.count } }
        }
        append(blockUnder)
        append(guardTop)
        for r in rows { append(r) }
        append(guardBot)
        append(blockOver)
        if n > 0 {
            if scrollY > 0 {
                let padPx = min(target.width / 2, min(target.height / 2, max(0, Int((s.padding * scale).rounded()))))
                let scH = max(1, target.height - 2 * padPx)
                e.setScissorRect(MTLScissorRect(x: 0, y: padPx, width: target.width, height: scH))
            }
            var screen = SIMD2<Float>(Float(target.width), Float(target.height))
            var sy = scrollY
            e.setRenderPipelineState(pipeline); e.setVertexBuffer(buffer, offset: 0, index: 0); e.setVertexBytes(&screen, length: 8, index: 1); e.setVertexBytes(&sy, length: 4, index: 2)
            e.setFragmentTexture(atlas.textures.0, index: 0); e.setFragmentTexture(atlas.textures.1, index: 1); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n)
        }
        e.endEncoding(); finish(c); let free = free; c.addCompletedHandler { _ in free.signal() }; c.commit(); return c
    }
    deinit { for _ in 0..<3 { free.wait() }; for _ in 0..<3 { free.signal() } } // the GPU is done with the buffers first

    // MARK: Command Blocks

    private func blockSprites(_ f: ScreenFrame, targetWidth: Int, _ s: RenderStyle) -> (under: [Sprite], over: [Sprite]) {
        guard !f.onAlternateScreen, !f.blocks.isEmpty else { return ([], []) }
        let cw = Float(atlas.width), ch = Float(atlas.height), pad = Float((s.padding * scale).rounded())
        let fullW = max(Float(f.columns) * cw, Float(targetWidth) - 2 * pad)
        func box(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ c: UInt32, _ a: Double) -> Sprite {
            Sprite(place: [x, y], size: [w, h], from: .zero, span: .zero, colour: Self.pack(c, a), kind: 0)
        }
        var under: [Sprite] = [], over: [Sprite] = []
        // Subtle hairline separators strictly between real command blocks (never on a single/fresh prompt).
        if f.blocks.count >= 2 {
            let lineH = max(1, Float((0.5 * scale).rounded()))
            let lineAlpha = min(0.28, max(0.05, s.blockBorderAlpha * 0.75))
            let firstRow = f.blocks[0].promptStartRow
            for blk in f.blocks where blk.promptStartRow > firstRow {
                let relY = blk.promptStartRow - f.offset
                guard relY >= 0 && relY <= f.rows else { continue }
                let y = pad + Float(relY) * ch
                over.append(box(pad, y, fullW, lineH, s.blockBorder, lineAlpha))
            }
        }
        // Selected block highlight: faint ~7% accent wash + 2 pt left accent bar.
        if let selID = f.selectedBlockID, let blk = f.blocks.first(where: { $0.id == selID }) {
            let startY = max(-1, blk.promptStartRow - f.offset)
            let endY = min(f.rows, blk.endRow - f.offset)
            if startY <= endY {
                let top = pad + Float(startY) * ch
                let height = Float(endY - startY + 1) * ch
                let barW = max(2, Float((2.0 * scale).rounded()))
                let barX = max(0, pad - barW - Float((2.0 * scale).rounded()))
                under.append(box(barX, top, fullW + (pad - barX), height, s.blockAccent, 0.07))
                over.append(box(barX, top, barW, height, s.blockAccent, 0.85))
            }
        }
        return (under, over)
    }

    // MARK: Rows

    func build(_ f: ScreenFrame, _ s: RenderStyle) {
        builtRows = 0
        for _ in 0..<3 { // a full atlas moves everything, so the rows are then made once more
            var need = f.changed
            if rows.count != f.lines.count || age != atlas.age || last?.style != s || last?.colors != f.colors { rows = [[Sprite]](repeating: [], count: f.lines.count); need = Set(f.lines.indices) }
            else if last?.cursor != f.cursor { for y in [last?.cursor?.row, f.cursor?.row] { if let y { need.insert(y) } } }
            age = atlas.age; last = (f.cursor, s, f.colors)
            for y in need where y < f.lines.count { rows[y] = rowSprites(f.lines[y], y: y, f: f, s: s); builtRows += 1 }
            if age == atlas.age { return }
        }
    }
    private static func pack(_ v: UInt32, _ a: Double = 1) -> UInt32 { v >> 16 & 255 | v & 0xff00 | (v & 255) << 16 | UInt32(a * 255) << 24 }
    private static let joiners = Set("!#$%&*+-./:;<=>?@\\^|~_".unicodeScalars.map(\.value))

    private func rowSprites(_ frameRow: FrameRow, y: Int, f: ScreenFrame, s: RenderStyle) -> [Sprite] {
        let cells = frameRow.cells, picked = frameRow.selected, cw = Float(atlas.width), ch = Float(atlas.height), pad = Float((s.padding * scale).rounded()), top = pad + Float(y) * ch
        let cursor = (y >= 0 && y < f.rows && s.cursorShown && f.cursor?.row == y) ? f.cursor : nil, solid = cursor != nil && cursor!.shape == .block && s.focused
        var under: [Sprite] = [], over: [Sprite] = []; over.reserveCapacity(cells.count)
        func box(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ c: UInt32, _ a: Double = 1) -> Sprite { Sprite(place: [x, y], size: [w, h], from: .zero, span: .zero, colour: Self.pack(c, a), kind: 0) }
        func put(_ k: GlyphAtlas.Key, _ x: Float, _ c: UInt32, _ a: Double) { let g = atlas.slot(k); if g.w > 0 { over.append(Sprite(place: [x + g.left, top + g.top], size: [g.w, g.h], from: [g.x, g.y], span: [g.w, g.h], colour: Self.pack(c, a), kind: g.colour ? 2 : 1)) } }
        // Grounds, joined where the colour goes on.
        var x = 0
        while x < cells.count {
            let g = picked?.contains(x) == true ? f.colors.selected : cells[x].ground; var e = x + 1
            while e < cells.count, (picked?.contains(e) == true ? f.colors.selected : cells[e].ground) == g { e += 1 }
            if g != f.colors.back { under.append(box(pad + Float(x) * cw, top, Float(e - x) * cw, ch, g)) }; x = e
        }
        if let c = cursor {
            let cx = pad + Float(c.column) * cw, w = c.wide ? 2 * cw : cw, t = max(1, Float(scale.rounded()))
            switch s.focused ? c.shape : .hollow {
            case .block: under.append(box(cx, top, w, ch, f.colors.cursor)); case .bar: over.append(box(cx, top, 2 * t, ch, f.colors.cursor)); case .underline: over.append(box(cx, top + ch - 2 * t, w, 2 * t, f.colors.cursor))
            case .hollow: over += [box(cx, top, w, t, f.colors.cursor), box(cx, top + ch - t, w, t, f.colors.cursor), box(cx, top + t, t, ch - 2 * t, f.colors.cursor), box(cx + w - t, top + t, t, ch - 2 * t, f.colors.cursor)]
            }
        }
        x = 0
        while x < cells.count {
            let c = cells[x], left = pad + Float(x) * cw, here = solid && cursor!.column == x, face: Face = c.marks.contains(.bold) && s.boldFont ? (c.marks.contains(.italic) ? .both : .bold) : c.marks.contains(.italic) ? .italic : .plain
            var ink = c.ink, next = x + 1
            if here { ink = f.colors.onCursor } else if !(0xe0b0...0xe0d4).contains(c.scalar) {
                if c.marks.contains(.ground) || s.contrast > 3 { ink = Shade.readable(ink, on: c.ground, s.contrast) }; if c.marks.contains(.faint) { ink = Shade.faint(ink, on: c.ground) }
            }
            let alpha = 1.0, unseen = c.marks.contains(.hidden) || (c.marks.contains(.blink) && !s.blinkingShown)
            if c.width > 0, c.scalar > 32, !unseen {
                if let t = c.cluster { put(.text(t, face, c.width), left, ink, alpha) }
                else {
                    var run = ""
                    if s.ligatures, !here, Self.joiners.contains(c.scalar) {
                        var e = x; while e < cells.count, e - x < 8, cells[e].cluster == nil, Self.joiners.contains(cells[e].scalar), cells[e].ink == c.ink, cells[e].ground == c.ground, cells[e].marks == c.marks, !(solid && cursor!.column == e) { run.unicodeScalars.append(Unicode.Scalar(cells[e].scalar)!); e += 1 }
                        if e - x > 1, atlas.joins(run, face) { put(.text(run, face, UInt8(e - x)), left, ink, alpha); next = e } else { run = "" }
                    }
                    if run.isEmpty {
                        let icon = (0xe000...0xf8ff).contains(c.scalar) || c.scalar >= 0xf0000, roomy = icon && x + 1 < cells.count && cells[x + 1].scalar <= 32 && c.width == 1
                        put(.letter(c.scalar, face, roomy ? 2 : c.width), left, ink, alpha)
                    }
                }
            }
            for i in x..<next where !cells[i].marks.contains(.hidden) {
                let d = cells[i], at = pad + Float(i) * cw, t = max(1, Float(scale.rounded())); if d.underline != .none { put(.line(d.underline), at, i == x && here ? ink : d.lineInk == d.ink ? ink : d.lineInk, alpha) }
                if d.marks.contains(.strike) { over.append(box(at, top + (ch * 0.54).rounded(), cw, t, ink, alpha)) }; if d.marks.contains(.overline) { over.append(box(at, top, cw, t, ink, alpha)) }
            }
            x = next
        }
        return under + over
    }
}
