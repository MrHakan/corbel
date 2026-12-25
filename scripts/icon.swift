// Draws the app icon: swift scripts/icon.swift <out.png>
// Full-bleed and opaque, because macOS 26 and later apply their own icon shape.
import AppKit

let side: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func grey(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: w, green: w, blue: w * 1.012, alpha: a) }
func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)! }

// Brushed-aluminium light, falling off downwards.
c.drawLinearGradient(gradient([grey(0.97), grey(0.86), grey(0.70)], [0, 0.45, 1]), start: CGPoint(x: 0, y: side), end: CGPoint(x: side * 0.25, y: 0),
                     options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

/// The island's own outline: flares at the top edge, round corners below.
func island(width: CGFloat, height: CGFloat, flare: CGFloat, radius: CGFloat) -> CGPath {
    let l = (side - width) / 2, r = (side + width) / 2, top = side, bottom = side - height
    let p = CGMutablePath()
    p.move(to: CGPoint(x: l - flare, y: top))
    p.addArc(tangent1End: CGPoint(x: l, y: top), tangent2End: CGPoint(x: l, y: bottom), radius: flare)
    p.addArc(tangent1End: CGPoint(x: l, y: bottom), tangent2End: CGPoint(x: r, y: bottom), radius: radius)
    p.addArc(tangent1End: CGPoint(x: r, y: bottom), tangent2End: CGPoint(x: r, y: top), radius: radius)
    p.addArc(tangent1End: CGPoint(x: r, y: top), tangent2End: CGPoint(x: r + flare, y: top), radius: flare)
    p.closeSubpath()
    return p
}

let shape = island(width: 560, height: 610, flare: 92, radius: 176)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -34), blur: 90, color: grey(0, 0.42))
c.addPath(shape)
c.setFillColor(grey(0.03))
c.fillPath()
c.restoreGState()

c.saveGState()
c.addPath(shape)
c.clip()
c.drawLinearGradient(gradient([grey(0.0), grey(0.13)], [0.35, 1]), start: CGPoint(x: 0, y: side), end: CGPoint(x: 0, y: side - 610), options: [])
c.restoreGState()

// One lit pill: something is going on in there.
let pill = CGRect(x: side / 2 - 130, y: side - 610 + 132, width: 260, height: 74)
c.setShadow(offset: .zero, blur: 70, color: grey(1, 0.55))
c.addPath(CGPath(roundedRect: pill, cornerWidth: 37, cornerHeight: 37, transform: nil))
c.setFillColor(grey(0.98))
c.fillPath()

let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
