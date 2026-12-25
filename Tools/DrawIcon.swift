import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import ImageIO

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    func component(_ shift: UInt32) -> CGFloat { CGFloat((hex >> shift) & 255) / 255 }
    return CGColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: alpha)
}

func gradient(_ context: CGContext, path: CGPath, colors: [CGColor], from: CGPoint, to: CGPoint) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    let gradient = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

func icon(_ size: Int) -> CGImage {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                      space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: 0, y: 1024)
    c.scaleBy(x: 1, y: -1)

    let tile = CGPath(roundedRect: CGRect(x: 92, y: 91, width: 840, height: 840),
                      cornerWidth: 188, cornerHeight: 188, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -19), blur: 29, color: color(0x451d08, alpha: 0.4))
    c.addPath(tile)
    c.setFillColor(color(0x8c320b))
    c.fillPath()
    c.restoreGState()
    gradient(c, path: tile, colors: [color(0xffaf52), color(0xe3641c), color(0x8e300c)],
             from: CGPoint(x: 170, y: 96), to: CGPoint(x: 830, y: 930))
    c.addPath(tile)
    c.setStrokeColor(color(0xffdfb8, alpha: 0.55))
    c.setLineWidth(7)
    c.strokePath()

    // Paths follow the swallow used in the other Bluebird Tools icons.
    let bird = CGMutablePath()
    bird.move(to: CGPoint(x: 217, y: 380))
    bird.addCurve(to: CGPoint(x: 455, y: 415), control1: CGPoint(x: 300, y: 345), control2: CGPoint(x: 407, y: 355))
    bird.addCurve(to: CGPoint(x: 692, y: 633), control1: CGPoint(x: 535, y: 506), control2: CGPoint(x: 535, y: 613))
    bird.addCurve(to: CGPoint(x: 307, y: 628), control1: CGPoint(x: 531, y: 733), control2: CGPoint(x: 447, y: 590))
    bird.addCurve(to: CGPoint(x: 580, y: 642), control1: CGPoint(x: 422, y: 540), control2: CGPoint(x: 481, y: 656))
    bird.addCurve(to: CGPoint(x: 217, y: 380), control1: CGPoint(x: 398, y: 593), control2: CGPoint(x: 451, y: 363))
    bird.closeSubpath()
    bird.move(to: CGPoint(x: 622, y: 596))
    bird.addCurve(to: CGPoint(x: 808, y: 371), control1: CGPoint(x: 498, y: 469), control2: CGPoint(x: 612, y: 228))
    bird.addCurve(to: CGPoint(x: 622, y: 596), control1: CGPoint(x: 692, y: 382), control2: CGPoint(x: 600, y: 459))
    bird.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 2, height: -9), blur: 16, color: color(0x502100, alpha: 0.5))
    c.addPath(bird)
    c.setFillColor(color(0x48a0fa))
    c.fillPath()
    c.restoreGState()
    gradient(c, path: bird, colors: [color(0x9cebff), color(0x377cf6)],
             from: CGPoint(x: 275, y: 330), to: CGPoint(x: 640, y: 691))

    let badge = CGPath(ellipseIn: CGRect(x: 641, y: 642, width: 243, height: 243), transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -8), blur: 13, color: color(0x482000, alpha: 0.45))
    c.setFillColor(color(0xb44511))
    c.addPath(badge)
    c.fillPath()
    c.restoreGState()
    gradient(c, path: badge, colors: [color(0xffb05b), color(0xbb4810)],
             from: CGPoint(x: 650, y: 660), to: CGPoint(x: 870, y: 875))
    c.setStrokeColor(color(0xffdfb3))
    c.setLineWidth(8)
    c.addPath(badge)
    c.strokePath()
    c.translateBy(x: 698, y: 703)
    bubble(c, width: 130, stroke: 11, ink: color(0xfff9ef))
    return c.makeImage()!
}

func bubble(_ c: CGContext, width: CGFloat, stroke: CGFloat, ink: CGColor) {
    let h = width * 0.72
    let shape = CGMutablePath()
    shape.move(to: CGPoint(x: width * 0.32, y: h))
    shape.addLine(to: CGPoint(x: width * 0.14, y: h * 1.21))
    shape.addLine(to: CGPoint(x: width * 0.14, y: h))
    shape.addQuadCurve(to: CGPoint(x: 0, y: h * 0.78), control: CGPoint(x: 0, y: h))
    shape.addLine(to: CGPoint(x: 0, y: h * 0.2))
    shape.addQuadCurve(to: CGPoint(x: width * 0.15, y: 0), control: .zero)
    shape.addLine(to: CGPoint(x: width * 0.85, y: 0))
    shape.addQuadCurve(to: CGPoint(x: width, y: h * 0.2), control: CGPoint(x: width, y: 0))
    shape.addLine(to: CGPoint(x: width, y: h * 0.78))
    shape.addQuadCurve(to: CGPoint(x: width * 0.85, y: h), control: CGPoint(x: width, y: h))
    shape.closeSubpath()
    c.setStrokeColor(ink)
    c.setLineJoin(.round)
    c.setLineCap(.round)
    c.setLineWidth(stroke)
    c.addPath(shape)
    c.move(to: CGPoint(x: width * 0.25, y: h * 0.37))
    c.addLine(to: CGPoint(x: width * 0.75, y: h * 0.37))
    c.move(to: CGPoint(x: width * 0.25, y: h * 0.63))
    c.addLine(to: CGPoint(x: width * 0.60, y: h * 0.63))
    c.strokePath()
}

func write(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination))
}

let iconset = output.appending(path: "AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let marker = scale == 1 ? "" : "@2x"
        write(icon(size * scale), to: iconset.appending(path: "icon_\(size)x\(size)\(marker).png"))
    }
}
for scale in [1, 2] {
    let size = 18 * scale
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    context.translateBy(x: 2, y: -15)
    bubble(context, width: 14, stroke: 1.3, ink: color(0x000000))
    write(context.makeImage()!, to: output.appending(path: scale == 1 ? "MenuIcon.png" : "MenuIcon@2x.png"))
}

func bigEndian(_ number: Int) -> Data {
    var bytes = UInt32(number).bigEndian
    return withUnsafeBytes(of: &bytes) { Data($0) }
}

var records = Data()
let scales = [
    ("icp4", "icon_16x16.png"), ("ic11", "icon_16x16@2x.png"),
    ("icp5", "icon_32x32.png"), ("ic12", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"), ("ic13", "icon_128x128@2x.png"),
    ("ic08", "icon_256x256.png"), ("ic14", "icon_256x256@2x.png"),
    ("ic09", "icon_512x512.png"), ("ic10", "icon_512x512@2x.png")
]
for (type, name) in scales {
    let png = try Data(contentsOf: iconset.appending(path: name))
    records.append(Data(type.utf8))
    records.append(bigEndian(png.count + 8))
    records.append(png)
}
let icns = Data("icns".utf8) + bigEndian(records.count + 8) + records
try icns.write(to: output.appending(path: "AppIcon.icns"))
