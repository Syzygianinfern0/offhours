// Draws the app icon (Ember palette) and writes Resources/AppIcon.icns.
// Run: swift scripts/make-icon.swift
import SwiftUI
import AppKit

struct Icon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.20, green: 0.15, blue: 0.12), Color(red: 0.07, green: 0.055, blue: 0.045)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [Color(red: 0.94, green: 0.55, blue: 0.22).opacity(0.35), .clear],
                                        center: UnitPoint(x: 0.45, y: 0.42), startRadius: 0, endRadius: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
            // Crescent moon
            Circle()
                .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.36), Color(red: 0.90, green: 0.45, blue: 0.35)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 440, height: 440)
                .mask(
                    ZStack {
                        Rectangle()
                        Circle().frame(width: 380, height: 380).offset(x: 130, y: -95).blendMode(.destinationOut)
                    }.compositingGroup()
                )
                .offset(x: -30, y: 25)
            // Two small stars
            Circle().fill(Color(red: 0.98, green: 0.80, blue: 0.55)).frame(width: 34, height: 34).offset(x: 215, y: -175)
            Circle().fill(Color(red: 0.98, green: 0.80, blue: 0.55).opacity(0.7)).frame(width: 20, height: 20).offset(x: 140, y: -255)
        }
        .frame(width: 1024, height: 1024)
    }
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

MainActor.assumeIsolated {
    let r = ImageRenderer(content: Icon())
    r.scale = 1
    guard let cg = r.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    let master = root.appendingPathComponent("build/icon-1024.png")
    try! rep.representation(using: .png, properties: [:])!.write(to: master)
    for s in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let px = s * scale
            let name = scale == 1 ? "icon_\(s)x\(s).png" : "icon_\(s)x\(s)@2x.png"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
            p.arguments = ["-z", "\(px)", "\(px)", master.path, "--out", iconset.appendingPathComponent(name).path]
            p.standardOutput = FileHandle.nullDevice
            try! p.run(); p.waitUntilExit()
        }
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
print("Wrote Resources/AppIcon.icns")
