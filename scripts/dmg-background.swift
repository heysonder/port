// Draws the picture behind Port's disk image window: a pale pixel seaside, with a dotted path and a little boat
// sailing from Port to Applications. Light, because Finder writes the icons' names in black over a picture.
// swift scripts/dmg-background.swift <out.png> <scale>   (1 or 2)
import AppKit

let out = CommandLine.arguments[1], scale = CGFloat(Double(CommandLine.arguments[2]) ?? 1)
// Drawn on a 640 by 400 plan and shrunk to three quarters: the window is 480 by 300 points, the icons at x 128
// and 352, y 142. Three quarters keeps the 4-point pixel grid whole (3 points, 6 pixels on Retina).
let W: CGFloat = 640, H: CGFloat = 400, shrink: CGFloat = 0.75
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * shrink * scale), pixelsHigh: Int(H * shrink * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let c = NSGraphicsContext.current!.cgContext
c.scaleBy(x: scale * shrink, y: scale * shrink)
c.interpolationQuality = .none
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
/// y counted from the top, as Finder places the icons.
func up(_ y: CGFloat) -> CGFloat { H - y }

// Sky: pale blue at the top into cream.
let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(214, 234, 248), rgb(250, 246, 236)] as CFArray, locations: [0, 1])!
c.drawLinearGradient(sky, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 60), options: [.drawsAfterEndLocation])

// Pixel art on a 4-point grid.
let px: CGFloat = 4
func pixels(_ rows: [String], at x: CGFloat, _ yTop: CGFloat, _ colors: [Character: CGColor]) {
    for (row, line) in rows.enumerated() {
        for (col, ch) in line.enumerated() {
            guard let color = colors[ch] else { continue }
            c.setFillColor(color)
            c.fill(CGRect(x: x + CGFloat(col) * px, y: up(yTop + CGFloat(row + 1) * px), width: px, height: px))
        }
    }
}

// Clouds.
let cloud = ["...WWWW.....",
             ".WWWWWWWW...",
             "WWWWWWWWWWW.",
             ".WWWWWWWWWWW",
             "..SSSSSSSSS."]
let cloudColors: [Character: CGColor] = ["W": rgb(255, 255, 255, 0.95), "S": rgb(226, 236, 246)]
pixels(cloud, at: 48, 44, cloudColors)
pixels(cloud, at: 520, 70, cloudColors)
pixels(Array(cloud.dropFirst()), at: 300, 30, cloudColors)

// Waves along the bottom: three bands of pastel blue with a pixel crest.
let bands: [(CGFloat, CGColor)] = [(342, rgb(178, 220, 240)), (358, rgb(150, 204, 234)), (374, rgb(128, 188, 226))]
for (index, band) in bands.enumerated() {
    c.setFillColor(band.1)
    c.fill(CGRect(x: 0, y: 0, width: W, height: up(band.0)))
    // crest: little steps every 32 points, shifted per band
    c.setFillColor(index == 0 ? rgb(236, 248, 252) : band.1)
    var x = CGFloat(index) * 12 - 16
    while x < W {
        c.fill(CGRect(x: x, y: up(band.0), width: 12, height: px))
        c.fill(CGRect(x: x + 4, y: up(band.0 - px), width: 4, height: px))
        x += 32
    }
}

// The path: pixel dots along a low arc between the icons, and a pixel arrowhead into Applications.
let start = CGPoint(x: 256, y: 196), end = CGPoint(x: 372, y: 196), bend = CGPoint(x: 314, y: 168)   // from the top
c.setFillColor(rgb(110, 150, 190, 0.7))
var t: CGFloat = 0
while t <= 1 {
    let x = (1 - t) * (1 - t) * start.x + 2 * (1 - t) * t * bend.x + t * t * end.x
    let y = (1 - t) * (1 - t) * start.y + 2 * (1 - t) * t * bend.y + t * t * end.y
    let gx = (x / px).rounded() * px, gy = (y / px).rounded() * px
    c.fill(CGRect(x: gx, y: up(gy + px), width: px, height: px))
    t += 0.075
}
pixels(["X...",
        ".X..",
        "..X.",
        ".X..",
        "X..."], at: end.x + 2, end.y - 8, ["X": rgb(110, 150, 190, 0.7)])

// A little pixel sailboat at the top of the arc.
let boat = ["....R.....",
            "....RW....",
            "....RWW...",
            "....RWWW..",
            "....RWWWW.",
            "....R.....",
            "BBBBBBBBBB",
            ".BBBBBBBB.",
            "..bbbbbb.."]
pixels(boat, at: 314 - 20, 182 - 32, ["R": rgb(196, 70, 90), "W": rgb(255, 255, 255), "B": rgb(222, 150, 80), "b": rgb(184, 112, 58)])

// A friendly line under the icons.
let font = NSFont.systemFont(ofSize: 17, weight: .semibold)   // 13 points once shrunk
let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 17) } ?? font
let words = NSAttributedString(string: "Drag Port to Applications", attributes: [.font: rounded, .foregroundColor: NSColor(red: 0.3, green: 0.42, blue: 0.55, alpha: 0.9)])
words.draw(at: CGPoint(x: (W - words.size().width) / 2, y: up(320)))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
