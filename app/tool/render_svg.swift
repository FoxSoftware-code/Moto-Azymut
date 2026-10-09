// Renderuje SVG do PNG przez AppKit: swift render_svg.swift in.svg out.png szer [wys]
import AppKit
let a = CommandLine.arguments
let w = Int(a[3])!
let h = a.count > 4 ? Int(a[4])! : w
guard let img = NSImage(contentsOfFile: a[1]) else { fatalError("nie da sie wczytac \(a[1])") }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
