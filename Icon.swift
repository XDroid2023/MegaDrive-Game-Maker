import AppKit

let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
func paint(_ hex: Int) {
    NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat(hex >> 8 & 255)/255,
            blue: CGFloat(hex & 255)/255, alpha: 1).setFill()
}
func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat, _ hex: Int) {
    paint(hex)
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill()
}
box(52, 46, 920, 920, 205, 0x008c93)
box(52, 72, 920, 900, 205, 0x46f1d4)
box(148, 294, 728, 470, 62, 0x384358)
box(148, 270, 728, 470, 62, 0x131728)
box(204, 223, 616, 110, 20, 0x131728)
for x in stride(from: 248, through: 750, by: 48) { box(x, 245, 27, 48, 3, 0xffbd62) }
box(273, 365, 478, 375, 18, 0x262d46)
for i in 0..<4 {
    box(167, 449+i*53, 76, 19, 8, 0x384358)
    box(781, 449+i*53, 76, 19, 8, 0x384358)
    box(273, 365+i*18, 478, 18, 0, [0xff626d,0xff9659,0xffce66,0xffeb93][i])
}
let bolt = NSBezierPath()
bolt.move(to: CGPoint(x: 507, y: 702))
for (x,y) in [(638,702),(544,606),(644,606),(435,452),(491,561),(394,561)] {
    bolt.line(to: CGPoint(x: x, y: y))
}
paint(0x46f1d4)
bolt.fill()
image.unlockFocus()
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0,y: 0,width: n,height: n))
        NSGraphicsContext.current = nil
        let path = "Icon.iconset/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
