// Draws the app icon: a record half out of a red sleeve.   swift icon.swift <icon.png>
import AppKit
let side = 1024.0, space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
func disc(_ x: Double, _ y: Double, _ r: Double) -> CGRect { CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2) }
c.setFillColor(colour(0.945, 0.945, 0.955)); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -18), blur: 50, color: colour(0, 0, 0, 0.28))
c.setFillColor(colour(0.075, 0.07, 0.10)); c.fillEllipse(in: disc(640, 512, 290)); c.restoreGState()
c.setLineWidth(3)
for r in stride(from: 130.0, through: 270, by: 20) { c.setStrokeColor(colour(1, 1, 1, 0.13)); c.strokeEllipse(in: disc(640, 512, r)) }
c.setFillColor(colour(0.98, 0.80, 0.55)); c.fillEllipse(in: disc(640, 512, 96))
c.setFillColor(colour(0.945, 0.945, 0.955)); c.fillEllipse(in: disc(640, 512, 16))
c.saveGState(); c.setShadow(offset: CGSize(width: 12, height: -18), blur: 50, color: colour(0, 0, 0, 0.35))
c.setFillColor(colour(0.90, 0.13, 0.23)); c.addPath(CGPath(roundedRect: CGRect(x: 118, y: 222, width: 500, height: 580), cornerWidth: 72, cornerHeight: 72, transform: nil)); c.fillPath(); c.restoreGState()
let line = NSAttributedString(string: "m", attributes: [.font: NSFont.systemFont(ofSize: 380, weight: .heavy), .foregroundColor: NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)])
NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
let run = CTLineCreateWithAttributedString(line), box = CTLineGetImageBounds(run, c)
c.textPosition = CGPoint(x: 368 - box.midX, y: 512 - box.midY); CTLineDraw(run, c)
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
