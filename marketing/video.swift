// Renders the marketing video. Usage: video frames <from> <to> (raw BGRA on stdout) | video audio <file.wav> | video still <second> <file.png>
import AppKit

let name = "EdgePad"
let W = 1920, H = 1080, fps = 60.0, duration = 30.0

// MARK: Helpers

func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
func ease(_ t: Double, _ a: Double, _ b: Double) -> Double { let x = clamp((t - a) / (b - a)); return x * x * (3 - 2 * x) }
func pop(_ t: Double, _ a: Double) -> Double { t < a ? 0 : 1 - exp(-7 * (t - a)) * cos(9 * (t - a)) }
func window(_ t: Double, _ a: Double, _ b: Double, _ fade: Double = 0.35) -> Double { ease(t, a, a + fade) * (1 - ease(t, b - fade, b)) }
func mix(_ a: Double, _ b: Double, _ x: Double) -> Double { a + (b - a) * x }
func gray(_ w: Double, _ a: Double = 1) -> NSColor { NSColor(srgbRed: w, green: w, blue: w * 1.01, alpha: a) }
func rgb(_ hex: Int, _ a: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a)
}
func rounded(_ r: NSRect, _ radius: Double) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

var cg: CGContext { NSGraphicsContext.current!.cgContext }
func layer(alpha: Double, scale: Double = 1, around c: NSPoint = .zero, dy: Double = 0, _ draw: () -> Void) {
    guard alpha > 0.003 else { return }
    cg.saveGState()
    cg.setAlpha(min(1, alpha))
    cg.translateBy(x: c.x, y: c.y + dy); cg.scaleBy(x: scale, y: scale); cg.translateBy(x: -c.x, y: -c.y)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    draw()
    cg.endTransparencyLayer()
    cg.restoreGState()
}
func shadowed(_ blur: Double, _ a: Double, _ draw: () -> Void) {
    cg.saveGState(); cg.setShadow(offset: CGSize(width: 0, height: -blur / 3), blur: blur, color: gray(0, a).cgColor); draw(); cg.restoreGState()
}

enum Align { case left, center }
func text(_ s: String, _ size: Double, _ weight: NSFont.Weight, _ color: NSColor, at p: NSPoint, _ align: Align = .left, rounded: Bool = false) {
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    if rounded, let d = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: d, size: size) ?? font }
    let line = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: size > 40 ? -size * 0.02 : 0])
    let box = line.size()
    line.draw(at: NSPoint(x: align == .left ? p.x : p.x - box.width / 2, y: p.y - box.height / 2))
}

var symbols: [String: NSImage] = [:]
func symbol(_ name: String, _ size: Double, _ color: NSColor, at c: NSPoint) {
    let key = "\(name)\(size)\(color)"
    let image = symbols[key] ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
        .init(pointSize: size, weight: .medium).applying(.init(paletteColors: [color])))
    symbols[key] = image
    guard let image else { return }
    let r = NSRect(x: c.x - image.size.width / 2, y: c.y - image.size.height / 2, width: image.size.width, height: image.size.height)
    image.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

// MARK: Icon

func ridges(center: NSPoint, unit: Double, lit: Double, gaps: Bool = true) {
    let cuts: [[ClosedRange<Double>]] = [[], [30...37], [41...48, 57...64], [35...42], [44...51, 63...70]]
    for k in 0..<5 {
        let appear = clamp(lit - Double(k) * 0.55)
        guard appear > 0 else { continue }
        let rx = (10 + 12 * Double(k)) * unit * mix(0.86, 1, appear), ry = (15 + 12.5 * Double(k)) * unit * mix(0.86, 1, appear)
        let path = NSBezierPath()
        var pen = false
        for s in 0...360 {
            let place = Double(s) / 3.6, a = place / 100 * 2 * .pi
            if gaps, cuts[k].contains(where: { $0.contains(place) }) { pen = false; continue }
            let p = NSPoint(x: center.x + rx * cos(a), y: center.y + ry * sin(a))
            if pen { path.line(to: p) } else { path.move(to: p); pen = true }
        }
        path.lineWidth = 6.5 * unit; path.lineCapStyle = .round; path.lineJoinStyle = .round
        (k < 3 ? gray(1, appear) : rgb(0x4A4A52, appear)).setStroke()
        path.stroke()
    }
}
func icon(_ r: NSRect, lit: Double) {
    let tile = rounded(r, r.width * 0.225)
    shadowed(50, 0.6) { rgb(0x17171A).setFill(); tile.fill() }
    cg.saveGState(); tile.addClip()
    ridges(center: NSPoint(x: r.maxX, y: r.midY), unit: r.width / 100, lit: lit)
    cg.restoreGState()
    gray(1, 0.12).setStroke(); tile.lineWidth = 1.5; tile.stroke()
}

// MARK: Device

let screen = NSRect(x: 850, y: 96, width: 930, height: 560)
let pad = NSRect(x: 1067, y: 714, width: 496, height: 301)
let mm = pad.width / 122
func onPad(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: pad.minX + x * mm, y: pad.maxY - y * mm) }

func wallpaper() {
    NSGradient(starting: rgb(0x23315E), ending: rgb(0x6C4A86))!.draw(in: screen, angle: 90)
    for (k, c) in [0x8B5C93, 0xC9708A, 0xEE9A7D].enumerated() {
        let y = screen.minY + 300 + Double(k) * 88
        let p = NSBezierPath()
        p.move(to: NSPoint(x: screen.minX, y: y + 40))
        p.curve(to: NSPoint(x: screen.maxX, y: y - 30), controlPoint1: NSPoint(x: screen.minX + 300, y: y - 130 + Double(k) * 60), controlPoint2: NSPoint(x: screen.minX + 600, y: y + 130))
        p.line(to: NSPoint(x: screen.maxX, y: screen.maxY)); p.line(to: NSPoint(x: screen.minX, y: screen.maxY)); p.close()
        rgb(c).setFill(); p.fill()
    }
}
func device(dim: Double, content: () -> Void) {
    shadowed(60, 0.6) { rgb(0x050506).setFill(); rounded(screen.insetBy(dx: -14, dy: -14), 34).fill() }
    gray(1, 0.16).setStroke(); let rim = rounded(screen.insetBy(dx: -14, dy: -14), 34); rim.lineWidth = 1.5; rim.stroke()
    cg.saveGState()
    rounded(screen, 22).addClip()
    wallpaper()
    gray(0, dim).setFill(); screen.fill()
    content()
    gray(0).setFill(); rounded(NSRect(x: screen.midX - 72, y: screen.minY - 20, width: 144, height: 44), 11).fill()
    cg.restoreGState()
}

/// `edge`: strip from one point to another in millimeters, with how lit it is.
func trackpad(edge: (NSPoint, NSPoint)?, lit: Double, finger: NSPoint?, press: Double = 0, fingerAlpha: Double = 1) {
    shadowed(40, 0.5) { rgb(0x26262B).setFill(); rounded(pad, 26).fill() }
    let outline = rounded(pad, 26); gray(1, 0.2).setStroke(); outline.lineWidth = 1.5; outline.stroke()
    if let edge {
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: 26, color: gray(1, 0.8 * lit).cgColor)
        let p = NSBezierPath(); p.move(to: edge.0); p.line(to: edge.1); p.lineWidth = 13; p.lineCapStyle = .round
        gray(1, 0.12 + 0.75 * lit).setStroke(); p.stroke()
        cg.restoreGState()
    }
    if let finger, fingerAlpha > 0 {
        gray(1, 0.2 * fingerAlpha).setFill(); NSBezierPath(ovalIn: NSRect(x: finger.x - 38, y: finger.y - 38, width: 76, height: 76)).fill()
        shadowed(12, 0.5 * fingerAlpha) { gray(1, fingerAlpha).setFill(); NSBezierPath(ovalIn: NSRect(x: finger.x - 21, y: finger.y - 21, width: 42, height: 42)).fill() }
        if press > 0 {
            let ring = NSBezierPath(); ring.appendArc(withCenter: finger, radius: 48, startAngle: -90, endAngle: -90 + 360 * press)
            ring.lineWidth = 5; ring.lineCapStyle = .round; gray(1, fingerAlpha).setStroke(); ring.stroke()
        }
    }
}

// MARK: Indicators, as they look in the app

func card(_ r: NSRect, _ radius: Double) {
    shadowed(26, 0.35) { rgb(0x2A2A30, 0.9).setFill(); rounded(r, radius).fill() }
    gray(1, 0.2).setStroke(); let p = rounded(r, radius); p.lineWidth = 1; p.stroke()
}
func level(_ sym: String, _ title: String, _ value: Double) {
    let r = NSRect(x: screen.midX - 185, y: screen.minY + 42, width: 370, height: 80)
    card(r, 34)
    symbol(sym, 27, gray(1), at: NSPoint(x: r.minX + 48, y: r.midY))
    text(title, 17, .semibold, gray(1), at: NSPoint(x: r.minX + 88, y: r.minY + 27))
    let number = "\(Int((value * 100).rounded()))"
    text(number, 17, .semibold, gray(0.72), at: NSPoint(x: r.maxX - 42, y: r.minY + 27), .center, rounded: true)
    let track = NSRect(x: r.minX + 88, y: r.minY + 48, width: 254, height: 11)
    gray(1, 0.18).setFill(); rounded(track, 5.5).fill()
    gray(1).setFill(); rounded(NSRect(x: track.minX, y: track.minY, width: max(11, track.width * value), height: 11), 5.5).fill()
}
func awake(_ position: Double) {
    let labels = ["∞", "15m", "30m", "1h", "2h", "4h", "8h"], full = ["Siempre", "15 min", "30 min", "1 h", "2 h", "4 h", "8 h"]
    let index = Int(position.rounded())
    let r = NSRect(x: screen.midX - 225, y: screen.minY + 42, width: 450, height: 84)
    card(r, 34)
    symbol("cup.and.saucer.fill", 27, gray(1), at: NSPoint(x: r.minX + 48, y: r.midY))
    text("Mac activa: " + full[index], 17, .semibold, gray(1), at: NSPoint(x: r.minX + 92, y: r.minY + 26))
    let x = { (i: Double) in r.minX + 116 + i * 49 }
    gray(1, 0.24).setFill(); rounded(NSRect(x: x(position) - 24, y: r.minY + 44, width: 48, height: 27), 13.5).fill()
    for (i, l) in labels.enumerated() { text(l, 15.5, i == index ? .bold : .medium, gray(i == index ? 1 : 0.68), at: NSPoint(x: x(Double(i)), y: r.minY + 57), .center, rounded: true) }
}

let apps: [(String, String, Int)] = [
    ("Calendario", "/System/Applications/Calendar.app", 0xE0564F), ("Mail", "/System/Applications/Mail.app", 0x3B8BE8), ("Notas", "/System/Applications/Notes.app", 0xE9B93C),
    ("Fotos", "/System/Applications/Photos.app", 0xD4537E), ("Música", "/System/Applications/Music.app", 0xF0476A), ("Mapas", "/System/Applications/Maps.app", 0x45A86B), ("Recordatorios", "/System/Applications/Reminders.app", 0x7F77DD),
]
let icons = apps.map { NSWorkspace.shared.icon(forFile: $0.1) }
func switcher(_ position: Double) {
    let index = Int(position.rounded()), app = apps[index]
    let glass = { (r: NSRect, radius: Double) in
        gray(1, 0.13).setFill(); rounded(r, radius).fill()
        gray(1, 0.5).setStroke(); let p = rounded(r, radius); p.lineWidth = 1.2; p.stroke()
    }
    let top = NSRect(x: screen.midX - 210, y: screen.minY + 48, width: 420, height: 322)
    glass(top, 28)
    let w = NSRect(x: top.minX + 18, y: top.minY + 18, width: 384, height: 246)
    shadowed(20, 0.35) { gray(0.98).setFill(); rounded(w, 12).fill() }
    cg.saveGState(); rounded(w, 12).addClip()
    gray(0.92).setFill(); NSRect(x: w.minX, y: w.minY, width: 112, height: w.height).fill()
    for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() { rgb(c).setFill(); NSBezierPath(ovalIn: NSRect(x: w.minX + 13 + Double(i) * 17, y: w.minY + 13, width: 10, height: 10)).fill() }
    for i in 0..<6 { (i == index % 6 ? rgb(app.2, 0.85) : gray(0.8)).setFill(); rounded(NSRect(x: w.minX + 14, y: w.minY + 44 + Double(i) * 27, width: 60 + Double((i * 37 + index * 13) % 26), height: 11), 5.5).fill() }
    rgb(app.2, 0.8).setFill(); rounded(NSRect(x: w.minX + 132, y: w.minY + 24, width: 232, height: 92), 10).fill()
    for i in 0..<4 { gray(0.86).setFill(); rounded(NSRect(x: w.minX + 132, y: w.minY + 136 + Double(i) * 25, width: 232 - Double((i * 53 + index * 29) % 90), height: 11), 5.5).fill() }
    cg.restoreGState()
    shadowed(8, 0.6) { text(app.0, 22, .semibold, gray(1), at: NSPoint(x: top.midX, y: top.maxY - 28), .center) }

    let slot = 86.0, shelf = NSRect(x: screen.midX - slot * 3.5 - 16, y: screen.maxY - 136, width: slot * 7 + 32, height: 98)
    glass(shelf, 28)
    for (i, image) in icons.enumerated() {
        let near = max(0, 1 - abs(position - Double(i)) * 1.7), size = 60 + 28 * near
        let c = NSPoint(x: shelf.minX + 16 + slot * (Double(i) + 0.5), y: shelf.midY - 17 * near)
        image.draw(in: NSRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 0.82 + 0.18 * near, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }
}

func caption(_ t: Double, _ a: Double, _ b: Double, _ lines: [String], _ detail: String) {
    layer(alpha: window(t, a, b), dy: 26 * (1 - ease(t, a, a + 0.6)) - 18 * ease(t, b - 0.35, b)) {
        for (i, l) in lines.enumerated() { text(l, 78, .bold, gray(1), at: NSPoint(x: 120, y: 470 + Double(i) * 88)) }
        text(detail, 30, .regular, gray(0.66), at: NSPoint(x: 124, y: 470 + Double(lines.count) * 88 + 4))
    }
}
/// A value that rests on whole steps and moves quickly between them.
func stepped(_ x: Double) -> Double { let f = x - x.rounded(.down); return x.rounded(.down) + ease(f, 0.3, 0.7) }

// MARK: Scenes

func frame(_ t: Double) {
    rgb(0x0C0C0E).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    let glowX = mix(960, 1315, ease(t, 3.2, 4.4) * (1 - ease(t, 22.1, 22.9)))
    let glow = NSGradient(starting: rgb(0x2B2B3A, 0.8), ending: rgb(0x0C0C0E, 0))!
    glow.draw(fromCenter: NSPoint(x: glowX , y: 480), radius: 0, toCenter: NSPoint(x: glowX, y: 480), radius: 900, options: [])

    // Opening: the ridges light up from the edge of the picture.
    layer(alpha: 1 - ease(t, 3.2, 3.7)) {
        ridges(center: NSPoint(x: Double(W), y: 540), unit: 7.4, lit: clamp(t / 1.9) * 3.4)
        layer(alpha: window(t, 0.35, 1.95), dy: 20 * (1 - ease(t, 0.35, 0.9))) { text("Tu trackpad tiene orillas.", 88, .bold, gray(1), at: NSPoint(x: 120, y: 540)) }
        layer(alpha: ease(t, 1.95, 2.3), dy: 20 * (1 - ease(t, 1.95, 2.5))) { text("Es hora de usarlas.", 88, .bold, gray(1), at: NSPoint(x: 120, y: 540)) }
    }

    // Volume, brightness, switcher, keep awake: the same Mac all along.
    layer(alpha: window(t, 3.5, 22.5, 0.5), scale: mix(0.95, 1, ease(t, 3.5, 4.4)), around: NSPoint(x: 1315, y: 540)) {
        let volume = 0.22 + 0.5 * ease(t, 5.0, 6.0) + 0.06 * clamp((t - 6.3) / 1.5)
        let bright = 0.3 + 0.65 * ease(t, 9.5, 10.9)
        let apps = stepped(1 + 4 * clamp((t - 13.5) / 2.9))
        let time = stepped(3 * clamp((t - 19.7) / 1.7))
        let dark = 0.5 * window(t, 8.7, 22.5, 0.4) * (1 - ease(t, 9.5, 10.9))
        device(dim: dark) {
            let under = NSPoint(x: screen.midX, y: screen.minY + 40)
            layer(alpha: window(t, 4.7, 8.6, 0.25), scale: 1.4 * mix(0.7, 1, pop(t, 4.7)), around: under) { level("speaker.wave.3.fill", "Volumen", volume) }
            layer(alpha: window(t, 9.2, 12.0, 0.25), scale: 1.4 * mix(0.7, 1, pop(t, 9.2)), around: under) { level("sun.max.fill", "Brillo de pantalla", bright) }
            layer(alpha: window(t, 12.9, 17.2, 0.25), scale: mix(0.94, 1, pop(t, 12.9)), around: NSPoint(x: screen.midX, y: screen.midY)) { switcher(apps) }
            layer(alpha: window(t, 19.1, 22.3, 0.25), scale: 1.4 * mix(0.7, 1, pop(t, 19.1)), around: under) { awake(time) }
        }
        if t < 8.7 {
            let y = mix(16, 47, ease(t, 5.0, 6.0)) + 8 * clamp((t - 6.3) / 1.5)
            trackpad(edge: (onPad(118.6, 14), onPad(118.6, 60)), lit: window(t, 4.4, 8.5), finger: onPad(118.6, y), fingerAlpha: window(t, 4.5, 8.3, 0.25))
        } else if t < 12.2 {
            trackpad(edge: (onPad(3.4, 14), onPad(3.4, 60)), lit: window(t, 8.8, 12.1), finger: onPad(3.4, mix(18, 56, ease(t, 9.5, 10.9))), fingerAlpha: window(t, 9.0, 11.9, 0.25))
        } else if t < 17.4 {
            trackpad(edge: (onPad(16, 3.4), onPad(106, 3.4)), lit: window(t, 12.4, 17.3), finger: onPad(mix(32, 92, clamp((t - 13.5) / 2.9)), 3.4), fingerAlpha: window(t, 12.7, 17.0, 0.25))
        } else {
            let x = mix(114, 80, ease(t, 19.7, 21.4))
            trackpad(edge: (onPad(110, 3.4), onPad(118.6, 3.4)), lit: window(t, 17.7, 22.4), finger: onPad(x, mix(8, 14, ease(t, 19.7, 21.4))), press: ease(t, 18.4, 19.1) * (1 - ease(t, 19.3, 19.6)), fingerAlpha: window(t, 18.0, 22.2, 0.25))
        }
    }
    caption(t, 4.0, 8.6, ["Volumen", "en la punta", "del dedo."], "Despacio, ajustas fino.")
    caption(t, 8.8, 12.1, ["Brillo", "al instante."], "Pantalla y teclado.")
    caption(t, 12.5, 17.3, ["Cambia", "de app", "sin buscar."], "Ves la ventana antes de elegirla.")
    caption(t, 17.6, 22.4, ["Mac activa,", "el tiempo", "que quieras."], "Mantén la esquina y desliza.")

    // All the zones.
    layer(alpha: window(t, 22.5, 26.5, 0.4)) {
        text("Cuatro bordes. Cuatro esquinas.", 74, .bold, gray(1), at: NSPoint(x: 960, y: 150), .center)
        layer(alpha: ease(t, 23.0, 23.5)) { text("Tú decides qué hace cada uno.", 32, .regular, gray(0.66), at: NSPoint(x: 960, y: 226), .center) }
        let r = NSRect(x: 510, y: 310, width: 900, height: 600)
        shadowed(50, 0.6) { rgb(0x1D1D21).setFill(); rounded(r, 44).fill() }
        gray(1, 0.2).setStroke(); let p = rounded(r, 44); p.lineWidth = 1.5; p.stroke()
        let c = 116.0, g = 14.0, b = 84.0
        let zones: [(NSRect, String, String)] = [
            (NSRect(x: r.minX + g, y: r.minY + g, width: c, height: c), "rectangle.3.group.fill", ""),
            (NSRect(x: r.minX + c + 2 * g, y: r.minY + g, width: r.width - 2 * c - 4 * g, height: b), "keyboard.fill", "Brillo de teclado"),
            (NSRect(x: r.maxX - c - g, y: r.minY + g, width: c, height: c), "camera.viewfinder", ""),
            (NSRect(x: r.maxX - b - g, y: r.minY + c + 2 * g, width: b, height: r.height - 2 * c - 4 * g), "speaker.wave.3.fill", ""),
            (NSRect(x: r.maxX - c - g, y: r.maxY - c - g, width: c, height: c), "cup.and.saucer.fill", ""),
            (NSRect(x: r.minX + c + 2 * g, y: r.maxY - b - g, width: r.width - 2 * c - 4 * g, height: b), "macwindow.on.rectangle", "Cambiar de app"),
            (NSRect(x: r.minX + g, y: r.maxY - c - g, width: c, height: c), "playpause.fill", ""),
            (NSRect(x: r.minX + g, y: r.minY + c + 2 * g, width: b, height: r.height - 2 * c - 4 * g), "sun.max.fill", ""),
        ]
        for (i, z) in zones.enumerated() {
            let start = 22.9 + Double(i) * 0.16, light = ease(t, start, start + 0.12) * (1 - 0.8 * ease(t, start + 0.2, start + 0.75))
            layer(alpha: ease(t, start - 0.1, start + 0.12), scale: mix(0.88, 1, pop(t, start - 0.1)), around: NSPoint(x: z.0.midX, y: z.0.midY)) {
                gray(1, 0.09 + 0.75 * light).setFill(); rounded(z.0, 24).fill()
                let ink = gray(mix(1, 0.08, ease(light, 0.35, 0.6)))
                if z.2.isEmpty { symbol(z.1, 34, ink, at: NSPoint(x: z.0.midX, y: z.0.midY)) } else {
                    symbol(z.1, 28, ink, at: NSPoint(x: z.0.midX - 118, y: z.0.midY)); text(z.2, 26, .semibold, ink, at: NSPoint(x: z.0.midX + 22, y: z.0.midY), .center)
                }
            }
        }
        layer(alpha: ease(t, 24.3, 24.7)) {
            text("Más de 25 acciones", 46, .bold, gray(1), at: NSPoint(x: 960, y: 590), .center)
            text("Apps, atajos, capturas, música y más", 27, .regular, gray(0.66), at: NSPoint(x: 960, y: 645), .center)
        }
    }

    // Closing.
    layer(alpha: ease(t, 26.5, 26.9) * (1 - ease(t, 29.5, 30))) {
        let s = 250 * mix(0.85, 1, pop(t, 26.5))
        icon(NSRect(x: 960 - s / 2, y: 390 - s / 2, width: s, height: s), lit: clamp((t - 26.6) / 0.9) * 3.4)
        layer(alpha: ease(t, 27.0, 27.4), dy: 16 * (1 - ease(t, 27.0, 27.5))) { text(name, 104, .bold, gray(1), at: NSPoint(x: 960, y: 620), .center) }
        layer(alpha: ease(t, 27.4, 27.8)) { text("Dale trabajo a las orillas de tu trackpad.", 36, .regular, gray(0.7), at: NSPoint(x: 960, y: 716), .center) }
    }
}

func render(_ t: Double, _ ctx: CGContext) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: Double(H)); ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    frame(t)
    ctx.restoreGState()
}

// MARK: Music, synthesized here

func audio(to path: String) throws {
    let rate = 48000.0, n = Int(rate * duration), beat = 60 / 100.0
    var left = [Float](repeating: 0, count: n), right = left
    let chords: [[Double]] = [[57, 64, 67, 72, 76], [53, 60, 64, 69, 72], [48, 55, 64, 67, 71], [55, 62, 66, 69, 74]]
    func hz(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }
    func add(_ start: Double, _ length: Double, _ pan: Double, _ wave: (Double) -> Double) {
        let a = max(0, Int(start * rate)), b = min(n, Int((start + length) * rate))
        guard a < b else { return }
        for i in a..<b { let v = wave(Double(i) / rate - start); left[i] += Float(v * (1 - pan)); right[i] += Float(v * pan) }
    }
    let bar = beat * 4
    for k in 0..<Int(ceil(duration / bar)) {
        let chord = chords[k % 4], start = Double(k) * bar
        for (j, m) in chord.enumerated() {
            let f = hz(m)
            add(start, bar + 0.8, 0.3 + 0.1 * Double(j)) { x in
                let env = min(1, x / 0.5) * min(1, max(0, (bar + 0.8 - x) / 0.8))
                return 0.035 * env * (sin(2 * .pi * f * x) + 0.4 * sin(2 * .pi * f * 1.003 * x) + 0.18 * sin(4 * .pi * f * x))
            }
        }
        for e in 0..<8 {
            let at = start + Double(e) * beat / 2
            guard at >= 3.5, at < 28 else { continue }
            let f = hz(chord[[0, 2, 4, 3, 1, 3, 4, 2][e]] + 12)
            add(at, 0.7, e % 2 == 0 ? 0.35 : 0.65) { x in 0.075 * min(1, x / 0.004) * exp(-7 * x) * (sin(2 * .pi * f * x) + 0.3 * sin(4 * .pi * f * x)) }
        }
        for q in 0..<4 {
            let at = start + Double(q) * beat
            guard at >= 3.5, at < 26.5 else { continue }
            add(at, 0.3, 0.5) { x in 0.32 * min(1, x / 0.003) * exp(-13 * x) * sin(2 * .pi * (48 * x + 3.2 * (1 - exp(-28 * x)))) }
        }
        add(start, bar, 0.5) { x in start < 3.4 || start > 26 ? 0 : 0.11 * min(1, x / 0.02) * exp(-0.9 * x) * sin(2 * .pi * hz(chord[0] - 12) * x) }
    }
    // Soft ticks where the picture has a step.
    var ticks = [4.7, 9.2, 12.9, 19.1, 26.5]
    for k in 0..<4 { ticks.append(13.5 + (Double(k) + 0.5) * 2.9 / 4) }
    for k in 0..<3 { ticks.append(19.7 + (Double(k) + 0.5) * 1.7 / 3) }
    for k in 0..<8 { ticks.append(22.9 + Double(k) * 0.16) }
    for at in ticks {
        add(at, 0.08, 0.5) { x in 0.12 * exp(-70 * x) * sin(2 * .pi * 1900 * x) }
    }
    var data = Data()
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    data.append("RIFF".data(using: .ascii)!); put(UInt32(36 + n * 4)); data.append("WAVEfmt ".data(using: .ascii)!)
    put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(UInt32(48000)); put(UInt32(192000)); put(UInt16(4)); put(UInt16(16))
    data.append("data".data(using: .ascii)!); put(UInt32(n * 4))
    for i in 0..<n {
        let fade = min(1, Double(i) / rate / 0.3) * min(1, (duration - Double(i) / rate) / 1.8)
        for v in [left[i], right[i]] { put(Int16(tanh(Double(v) * 1.5 * fade) * 30000)) }
    }
    try data.write(to: URL(fileURLWithPath: path))
}

// MARK: Command line

let args = CommandLine.arguments
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
switch args.count > 1 ? args[1] : "" {
case "frames":
    for i in Int(args[2])!..<Int(args[3])! {
        autoreleasepool { render(Double(i) / fps, ctx); FileHandle.standardOutput.write(Data(bytesNoCopy: ctx.data!, count: W * H * 4, deallocator: .none)) }
    }
case "audio": try audio(to: args[2])
case "still":
    render(Double(args[2])!, ctx)
    try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
default: print("video frames <from> <to> | audio <file.wav> | still <second> <file.png>")
}
