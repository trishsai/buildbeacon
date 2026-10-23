// swift make-icon.swift  : renders AppIcon.svg into AppIcon.icns
import AppKit
let img = NSImage(contentsOfFile: "AppIcon.svg")!
let set = NSTemporaryDirectory() + "bb.iconset"
try? FileManager.default.removeItem(atPath: set)
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for (n, s) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
  NSGraphicsContext.current!.imageInterpolation = .high
  img.draw(in: NSRect(x: 0, y: 0, width: s, height: s)); NSGraphicsContext.restoreGraphicsState()
  let d = r.representation(using: .png, properties: [:])!
  try! d.write(to: URL(fileURLWithPath: set + "/icon_\(n).png"))
  if s == 1024 { try! d.write(to: URL(fileURLWithPath: "AppIcon-1024.png")) }
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c","icns",set,"-o","AppIcon.icns"]; try! p.run(); p.waitUntilExit()
