// Draws Port's app icon: the "wineglass.fill" SF Symbol in white on a near-black tile.
// Usage: swift scripts/make-icon.swift out.png        (a 1024-point image; build.sh turns it into Port.icns)
import AppKit

let canvas: CGFloat = 1024
let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()
let context = NSGraphicsContext.current!.cgContext

// macOS app tile: an 824-point rounded square centred in the canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
context.addPath(CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil))
context.clip()
let shades = [CGColor(red: 0.14, green: 0.14, blue: 0.15, alpha: 1), CGColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 1)]
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shades as CFArray, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

let configuration = NSImage.SymbolConfiguration(pointSize: 430, weight: .medium)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
guard let symbol = NSImage(systemSymbolName: "wineglass.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration) else { fatalError("the wineglass.fill symbol is unavailable") }
let size = symbol.size
symbol.draw(in: NSRect(x: (canvas - size.width) / 2, y: (canvas - size.height) / 2, width: size.width, height: size.height))

image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
