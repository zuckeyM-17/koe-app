// アプリアイコンを各サイズで描き、.iconset フォルダに書き出す。
// 使い方は scripts/make-icon.sh を参照。
import AppKit
import CoreText

let tileRatio: CGFloat = 824.0 / 1024.0 // macOS のアイコンは、周囲に余白を取った角丸の四角に描く
let unit: CGFloat = 130 // 意匠を決めたときの座標系（左上原点、130 四方）

let navy = CGColor(red: 0x1B / 255, green: 0x2A / 255, blue: 0x4A / 255, alpha: 1)
let wave = CGColor(red: 0x6F / 255, green: 0xA8 / 255, blue: 0xFF / 255, alpha: 1)
let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("使い方: make-icon <出力先.iconset>\n".utf8))
    exit(1)
}
let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

func render(pixels: Int) throws -> Data {
let canvas = CGFloat(pixels)
let tile = canvas * tileRatio
let context = CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

let margin = (canvas - tile) / 2
context.translateBy(x: margin, y: margin)
context.scaleBy(x: tile / unit, y: tile / unit)

// 地
context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: unit, height: unit), cornerWidth: 29, cornerHeight: 29, transform: nil))
context.setFillColor(navy)
context.fillPath()

// 文字。`centerX` と `baseline` は左上原点で指定する
func drawLetter(_ letter: String, centerX: CGFloat, baseline: CGFloat) {
    let font = NSFont.systemFont(ofSize: 50, weight: .medium)
    let line = CTLineCreateWithAttributedString(NSAttributedString(
        string: letter, attributes: [.font: font, .foregroundColor: NSColor(cgColor: white)!]
    ))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    context.textPosition = CGPoint(x: centerX - width / 2, y: unit - baseline)
    CTLineDraw(line, context)
}
drawLetter("k", centerX: 36, baseline: 81)
drawLetter("e", centerX: 102, baseline: 81)

// o の位置に置く波形（x, 上端, 高さ）
context.setFillColor(wave)
for (x, top, height) in [(53.0, 60.0, 12.0), (61.0, 52.0, 28.0), (69.0, 46.0, 40.0), (77.0, 54.0, 24.0)] {
    let bar = CGRect(x: x, y: Double(unit) - top - height, width: 5, height: height)
    context.addPath(CGPath(roundedRect: bar, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
    context.fillPath()
}

return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

// iconutil が求めるファイル名と画素数
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try render(pixels: points * scale).write(to: outputDirectory.appendingPathComponent(name))
}
