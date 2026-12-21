// 從正式圖示產生 Beta App 圖示：在左上角加一條斜的 BETA 緞帶（位置、寬度、字級照 purrdr ADR-0035），
// 並把圖形等比縮小、往右下移，讓緞帶不壓到圖形。
//
// 用法：swift tool/make-beta-icon.swift
// 只用 macOS 內建的 CoreGraphics／CoreText，不需要安裝任何套件。
// 正式圖示改了就重跑一次，產物連同這支程式一起提交；
// test/platform/beta_app_icon_configuration_test.dart 檢查產物齊全、尺寸與 alpha 通道一致。

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 緞帶怎麼畫。
enum Style {
    /// 橘色緞帶、白字（一般與深色外觀）。
    case color
    /// 白色緞帶、深灰字（iOS tinted 外觀：系統只取亮度再上色）。
    case tinted
    /// 緞帶實心、字鏤空（Android monochrome：系統只看 alpha）。
    case knockout
}

/// 圖示的可見範圍。
enum Canvas {
    /// 整張圖都看得到（iOS、Android 舊版 launcher 圖）。緞帶位置、寬度、字級對齊 purrdr。
    case square
    /// Android adaptive icon：108dp 畫布只露出中間 72dp，再被遮罩裁成圓形或圓角方形。
    /// 緞帶比 square 再往內收一點，BETA 字才落得進 66dp（直徑）的安全區。
    case adaptive

    /// 緞帶中線離（可見）角落的距離，沿對角線、以可見方形邊長為單位。
    /// square 對齊 purrdr 的 0.29；adaptive 為了安全區收到 0.34
    /// （照 0.29 的話字的外端會超出 66dp 圓，約 35dp > 33dp）。
    var ribbonFromCorner: CGFloat { self == .square ? 0.29 : 0.34 }
    /// 緞帶寬度（不變）與 BETA 字高（對齊 purrdr 約 0.082；Helvetica-Bold 大寫高約為字級的 0.72）。
    var thickness: CGFloat { 0.121 }
    var fontSize: CGFloat { 0.114 }

    /// 圖形（圖釘）等比縮小的比例，以畫布中心為基準；
    /// 目的是讓緞帶內緣與圖形之間留出至少 20px（以 1024 畫布計）的距離，由測試鎖住。
    var shapeScale: CGFloat { self == .square ? 0.86 : 0.76 }
    /// 縮小後再往右下平移（x、y 各移這麼多，以可見方形邊長為單位）。
    var shapeShift: CGFloat { self == .square ? 0.010 : 0.030 }
}

let ribbonOrange = CGColor(srgbRed: 0xF2 / 255, green: 0x8C / 255, blue: 0x28 / 255, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let darkGray = CGColor(srgbRed: 0.15, green: 0.15, blue: 0.15, alpha: 1)

func load(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("讀不到 \(path)") }
    return image
}

func save(_ image: CGImage, _ path: String) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("寫不了 \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("寫不了 \(path)") }
}

/// 不透明來源的底色（取右下角像素，緞帶在左上角不會蓋到）；有透明的來源回傳 nil。
func cornerColor(_ image: CGImage) -> CGColor? {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let ctx = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("建不了取色畫布") }
    ctx.draw(image, in: CGRect(x: -CGFloat(image.width - 1), y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
    guard pixel[3] == 255 else { return nil }
    return CGColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
}

func makeBeta(from input: String, to output: String, canvas: Canvas, style: Style) {
    let source = load(input)
    let size = CGFloat(source.width)
    let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(source.alphaInfo)
    // 沒有 alpha 的來源（iOS 1024 圖示）輸出也不能有 alpha，App Store 會退件。
    let alpha: CGImageAlphaInfo = hasAlpha ? .premultipliedLast : .noneSkipLast
    guard let ctx = CGContext(
        data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue
    ) else { fatalError("建不了畫布") }

    ctx.interpolationQuality = .high
    // 以可見方形的邊長為單位描述緞帶與圖形，兩種畫布共用同一組比例。
    let visible = canvas == .square ? size : size * 72 / 108
    let center = size / 2

    // 先把底色填滿（不透明來源取右下角像素；有透明的來源保持透明），
    // 再把正式圖示的圖形等比縮小、往右下移，給左上角的緞帶讓路。
    if let background = cornerColor(source) {
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    }
    let scale = canvas.shapeScale
    let shift = canvas.shapeShift * visible
    // CGContext 預設 y 往上；往右下 ＝ x 加、y 減。
    ctx.draw(source, in: CGRect(
        x: center - size * scale / 2 + shift, y: center - size * scale / 2 - shift,
        width: size * scale, height: size * scale
    ))

    // 改成左上角為原點、y 往下，和設計稿座標一致。
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)

    // 緞帶中線到圖示中心的距離（可見方形的半條對角線 − 離角落的距離）。
    let distance = visible * (CGFloat(0.5).squareRoot() - canvas.ribbonFromCorner)
    let thickness = visible * canvas.thickness
    let fontSize = visible * canvas.fontSize

    // 緞帶中線上的點（沿左上對角線），緞帶垂直於對角線。
    let offset = distance / sqrt(2)
    let mid = CGPoint(x: center - offset, y: center - offset)

    ctx.saveGState()
    ctx.translateBy(x: mid.x, y: mid.y)
    ctx.rotate(by: -.pi / 4)
    let band = CGRect(x: -size, y: -thickness / 2, width: size * 2, height: thickness)
    let bandColor: CGColor
    let textColor: CGColor
    switch style {
    case .color: (bandColor, textColor) = (ribbonOrange, white)
    case .tinted: (bandColor, textColor) = (white, darkGray)
    case .knockout: (bandColor, textColor) = (white, white)
    }
    ctx.setFillColor(bandColor)
    ctx.fill(band)

    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor,
        NSAttributedString.Key(kCTKernAttributeName as String): fontSize * 0.08,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "BETA", attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    // 目前 y 往下；CoreText 要 y 往上，再翻一次。
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
    if style == .knockout { ctx.setBlendMode(.clear) }
    CTLineDraw(line, ctx)
    ctx.restoreGState()

    guard let result = ctx.makeImage() else { fatalError("產生不了 \(output)") }
    save(result, output)
}

// 從 repo 根目錄跑。
let ios = "ios/Runner/Assets.xcassets"
let fm = FileManager.default
try? fm.createDirectory(atPath: "\(ios)/AppIconBeta.appiconset", withIntermediateDirectories: true)
if fm.fileExists(atPath: "\(ios)/AppIconBeta.appiconset/Contents.json") {
    try fm.removeItem(atPath: "\(ios)/AppIconBeta.appiconset/Contents.json")
}
try fm.copyItem(atPath: "\(ios)/AppIcon.appiconset/Contents.json", toPath: "\(ios)/AppIconBeta.appiconset/Contents.json")
for (name, style) in [
    ("Icon-App-1024x1024@1x.png", Style.color),
    ("Icon-App-1024x1024-dark@1x.png", .color),
    ("Icon-App-1024x1024-tinted@1x.png", .tinted),
] {
    makeBeta(from: "\(ios)/AppIcon.appiconset/\(name)", to: "\(ios)/AppIconBeta.appiconset/\(name)", canvas: .square, style: style)
}

let mainRes = "android/app/src/main/res"
let betaRes = "android/app/src/beta/res"
for density in ["mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"] {
    let dir = "mipmap-\(density)"
    makeBeta(from: "\(mainRes)/\(dir)/ic_launcher.png", to: "\(betaRes)/\(dir)/ic_launcher.png", canvas: .square, style: .color)
    makeBeta(from: "\(mainRes)/\(dir)/ic_launcher_foreground.png", to: "\(betaRes)/\(dir)/ic_launcher_foreground.png", canvas: .adaptive, style: .color)
    makeBeta(from: "\(mainRes)/\(dir)/ic_launcher_monochrome.png", to: "\(betaRes)/\(dir)/ic_launcher_monochrome.png", canvas: .adaptive, style: .knockout)
}
print("Beta 圖示已產生：\(ios)/AppIconBeta.appiconset、\(betaRes)/mipmap-*")
