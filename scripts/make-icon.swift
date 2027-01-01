// Erzeugt aus scripts/icon.svg alle Größen des App-Icons im AppIcon-Set.
// Aufruf: swift scripts/make-icon.swift
import AppKit

guard let image = NSImage(contentsOfFile: "scripts/icon.svg") else {
    fatalError("scripts/icon.svg nicht lesbar, bitte aus dem Projektordner aufrufen")
}
let set = URL(fileURLWithPath: "WingDeck/Assets.xcassets/AppIcon.appiconset")
var entries: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let target = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: target)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        try! target.representation(using: .png, properties: [:])!.write(to: set.appending(path: name))
        entries.append(["idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)", "filename": name])
    }
}
let contents: [String: Any] = ["images": entries, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.appending(path: "Contents.json"))
print("Icon geschrieben: \(entries.count) Größen")
