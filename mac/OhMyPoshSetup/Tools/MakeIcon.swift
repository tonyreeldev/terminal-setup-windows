// Dibuja el icono de la app (PNG 1024×1024 con fondo transparente).
// Uso: swiftc Tools/MakeIcon.swift -o /tmp/makeicon && /tmp/makeicon icono.png
// build.sh lo ejecuta y convierte el PNG a AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                    bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Coordenadas con origen arriba a la izquierda (más cómodo para diseñar)
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// ── Fondo: rectángulo redondeado de la retícula de iconos de macOS ──
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: color(0x000000, 0.45))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x0d1222))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

let background = CGGradient(colorsSpace: space,
                            colors: [color(0x2a3863), color(0x0d1222)] as CFArray,
                            locations: [0, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

let glow = CGGradient(colorsSpace: space,
                      colors: [color(0x5b8cff, 0.30), color(0x5b8cff, 0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 300, y: 380), startRadius: 0,
                       endCenter: CGPoint(x: 300, y: 380), endRadius: 520, options: [])

// ── Barra de título de la terminal ──
for (i, hex) in [UInt32(0xff5f57), 0xfebc2e, 0x28c840].enumerated() {
    ctx.setFillColor(color(hex))
    ctx.fillEllipse(in: CGRect(x: 190 + CGFloat(i) * 46 - 15, y: 195 - 15, width: 30, height: 30))
}
ctx.setFillColor(color(0xffffff, 0.08))
ctx.fill(CGRect(x: 100, y: 250, width: 824, height: 3))

// ── Segmentos del prompt (estilo powerline) ──
let top: CGFloat = 370, bottom: CGFloat = 500, mid = (top + bottom) / 2
let tip: CGFloat = 62
let separator = color(0x141b30)

func segment(from x0: CGFloat, to x1: CGFloat, roundedLeft: Bool) -> CGPath {
    let p = CGMutablePath()
    if roundedLeft {
        let r = (bottom - top) / 2
        p.move(to: CGPoint(x: x0 + r, y: top))
    } else {
        p.move(to: CGPoint(x: x0, y: top))
    }
    p.addLine(to: CGPoint(x: x1, y: top))
    p.addLine(to: CGPoint(x: x1 + tip, y: mid))
    p.addLine(to: CGPoint(x: x1, y: bottom))
    if roundedLeft {
        let r = (bottom - top) / 2
        p.addLine(to: CGPoint(x: x0 + r, y: bottom))
        p.addArc(center: CGPoint(x: x0 + r, y: mid), radius: r,
                 startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
    } else {
        p.addLine(to: CGPoint(x: x0, y: bottom))
    }
    p.closeSubpath()
    return p
}

// Se dibujan de derecha a izquierda para que cada flecha tape el inicio del siguiente
let segments: [(CGFloat, CGFloat, UInt32, Bool)] = [
    (600, 760, 0xec4899, false),   // rosa
    (400, 600, 0x8b5cf6, false),   // violeta
    (190, 400, 0x3b82f6, true),    // azul
]
for (x0, x1, hex, rounded) in segments {
    let path = segment(from: x0, to: x1, roundedLeft: rounded)
    ctx.addPath(path)
    ctx.setFillColor(color(hex))
    ctx.fillPath()
    ctx.addPath(path)
    ctx.setStrokeColor(separator)
    ctx.setLineWidth(12)
    ctx.setLineJoin(.miter)
    ctx.strokePath()
}

// Glifos en blanco dentro de cada segmento
ctx.setStrokeColor(color(0xffffff))
ctx.setFillColor(color(0xffffff))
ctx.setLineCap(.round)
ctx.setLineJoin(.round)

// Carpeta (segmento azul)
let folder = CGMutablePath()
folder.addRoundedRect(in: CGRect(x: 262, y: 410, width: 96, height: 62), cornerWidth: 9, cornerHeight: 9)
folder.addRoundedRect(in: CGRect(x: 262, y: 398, width: 42, height: 24), cornerWidth: 7, cornerHeight: 7)
ctx.addPath(folder)
ctx.fillPath()

// Rama de git (segmento violeta)
ctx.setLineWidth(10)
ctx.strokeEllipse(in: CGRect(x: 478 - 13, y: 403 - 13, width: 26, height: 26))
ctx.strokeEllipse(in: CGRect(x: 478 - 13, y: 470 - 13, width: 26, height: 26))
ctx.strokeEllipse(in: CGRect(x: 540 - 13, y: 418 - 13, width: 26, height: 26))
ctx.move(to: CGPoint(x: 478, y: 416)); ctx.addLine(to: CGPoint(x: 478, y: 457))
ctx.strokePath()
ctx.move(to: CGPoint(x: 540, y: 431))
ctx.addCurve(to: CGPoint(x: 486, y: 460), control1: CGPoint(x: 540, y: 452), control2: CGPoint(x: 505, y: 452))
ctx.strokePath()

// Marca de verificación (segmento rosa)
ctx.setLineWidth(16)
ctx.move(to: CGPoint(x: 676, y: 437))
ctx.addLine(to: CGPoint(x: 704, y: 466))
ctx.addLine(to: CGPoint(x: 756, y: 409))
ctx.strokePath()

// ── Segunda línea: símbolo del prompt y cursor ──
ctx.setStrokeColor(color(0x34d399))
ctx.setLineWidth(24)
ctx.move(to: CGPoint(x: 205, y: 580))
ctx.addLine(to: CGPoint(x: 252, y: 618))
ctx.addLine(to: CGPoint(x: 205, y: 656))
ctx.strokePath()

ctx.setFillColor(color(0xffffff, 0.92))
ctx.addPath(CGPath(roundedRect: CGRect(x: 290, y: 578, width: 50, height: 80),
                   cornerWidth: 7, cornerHeight: 7, transform: nil))
ctx.fillPath()

// Líneas tenues de "salida" de la terminal
ctx.setFillColor(color(0xffffff, 0.10))
for (y, w) in [(CGFloat(722), CGFloat(420)), (768, 300), (814, 360)] {
    ctx.addPath(CGPath(roundedRect: CGRect(x: 190, y: y, width: w, height: 20),
                       cornerWidth: 10, cornerHeight: 10, transform: nil))
    ctx.fillPath()
}

ctx.restoreGState()

// Borde interior sutil
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(3)
ctx.strokePath()

// ── Guardar PNG ──
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
