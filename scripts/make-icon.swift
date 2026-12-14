import AppKit
import CoreGraphics

// grep-pmd icon: a page on the blue-grey drafting desk, with its blue line tab
// and text lines, one of them highlighted as a search hit.
func render(size: CGFloat, mac: Bool, to path: String) {
    let s = size / 1024
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a) }
    // Desk: on macOS the standard 824 rounded square with margins; on iOS full bleed.
    let desk = mac ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let deskPath = CGPath(roundedRect: desk, cornerWidth: mac ? 185 : 0, cornerHeight: mac ? 185 : 0, transform: nil)
    if mac {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(24, 38, 56, 0.35))
        ctx.addPath(deskPath); ctx.setFillColor(rgb(197, 208, 221)); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(deskPath); ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: [rgb(206, 216, 228), rgb(168, 182, 200)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: desk.maxY), end: CGPoint(x: 0, y: desk.minY), options: [])
    ctx.setStrokeColor(rgb(150, 166, 188, 0.45)); ctx.setLineWidth(3)
    var x = desk.minX; while x < desk.maxX { ctx.move(to: CGPoint(x: x, y: desk.minY)); ctx.addLine(to: CGPoint(x: x, y: desk.maxY)); x += 64 }
    var y = desk.minY; while y < desk.maxY { ctx.move(to: CGPoint(x: desk.minX, y: y)); ctx.addLine(to: CGPoint(x: desk.maxX, y: y)); y += 64 }
    ctx.strokePath()
    // Page.
    let pw = desk.width * 0.56, ph = pw * 1.36
    let page = CGRect(x: desk.midX - pw / 2 + desk.width * 0.03, y: desk.midY - ph / 2, width: pw, height: ph)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(24, 38, 56, 0.35))
    ctx.setFillColor(rgb(255, 255, 255)); ctx.fill(page)
    ctx.restoreGState()
    // Text lines.
    let left = page.minX + pw * 0.27, right = page.maxX - pw * 0.12
    var ly = page.maxY - ph * 0.17
    ctx.setFillColor(rgb(24, 38, 56)); ctx.fill(CGRect(x: left, y: ly, width: (right - left) * 0.72, height: ph * 0.05)); ly -= ph * 0.11
    let widths: [CGFloat] = [1, 0.94, 1, 0.62, 0, 1, 0.9, 0.7]
    for (i, w) in widths.enumerated() {
        if w > 0 {
            if i == 2 {
                ctx.setFillColor(rgb(214, 228, 255)); ctx.fill(CGRect(x: left - 8, y: ly - 10, width: (right - left) * 0.5 + 16, height: ph * 0.028 + 20))
                ctx.setFillColor(rgb(31, 95, 200)); ctx.fill(CGRect(x: left - 8, y: ly - 14, width: (right - left) * 0.5 + 16, height: 6))
            }
            ctx.setFillColor(rgb(120, 136, 158)); ctx.fill(CGRect(x: left, y: ly, width: (right - left) * w, height: ph * 0.028))
        }
        ly -= ph * 0.075
    }
    // Line tab hanging from the top edge.
    let tab = CGRect(x: page.minX + pw * 0.06, y: page.maxY - ph * 0.30, width: pw * 0.13, height: ph * 0.30 + 1)
    let tabPath = CGMutablePath()
    tabPath.addRoundedRect(in: tab, cornerWidth: 18, cornerHeight: 18)
    tabPath.addRect(CGRect(x: tab.minX, y: tab.maxY - 30, width: tab.width, height: 30))
    ctx.addPath(tabPath); ctx.setFillColor(rgb(31, 95, 200)); ctx.fillPath()
    ctx.setFillColor(rgb(255, 255, 255, 0.9))
    for k in 0..<3 { ctx.fill(CGRect(x: tab.minX + tab.width * 0.24, y: tab.maxY - 70 - CGFloat(k) * 56, width: tab.width * 0.52, height: 16)) }
    ctx.restoreGState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
render(size: 1024, mac: false, to: "ios-1024.png")
render(size: 1024, mac: true, to: "mac-1024.png")
render(size: 512, mac: true, to: "mac-512.png")
