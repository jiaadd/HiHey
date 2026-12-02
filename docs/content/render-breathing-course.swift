import Foundation
import AVFoundation
import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import ImageIO

let root = URL(fileURLWithPath: "/private/tmp/hihey-phase14-stock", isDirectory: true)
let output = root.appendingPathComponent("three-minute-breathing-reset-720.mp4")
let thumbnailURL = root.appendingPathComponent("three-minute-breathing-reset-thumbnail.jpg")
let frameDirectory = root.appendingPathComponent("course-qa", isDirectory: true)
try FileManager.default.createDirectory(at: frameDirectory, withIntermediateDirectories: true)
if FileManager.default.fileExists(atPath: output.path) { try FileManager.default.removeItem(at: output) }

let width = 720
let height = 1280
let fps: Int32 = 10
let seconds = 180
let totalFrames = seconds * Int(fps)
let colorSpace = CGColorSpaceCreateDeviceRGB()
let backgroundURL = root.appendingPathComponent("photo-3055497-1200.jpg")
let backgroundSource = CGImageSourceCreateWithURL(backgroundURL as CFURL, nil)!
let background = CGImageSourceCreateImageAtIndex(backgroundSource, 0, nil)!
let cream = NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.90, alpha: 1)
let soft = NSColor(calibratedRed: 0.77, green: 0.85, blue: 0.79, alpha: 1)
let mint = NSColor(calibratedRed: 0.73, green: 0.89, blue: 0.78, alpha: 1)

func topRect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: CGFloat(height) - top - h, width: w, height: h)
}
func rounded(_ context: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: NSColor) {
    context.setFillColor(color.cgColor)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()
}
func label(_ text: String, _ top: CGFloat, _ h: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = cream, _ alignment: NSTextAlignment = .center, _ x: CGFloat = 60, _ w: CGFloat = 600) {
    let style = NSMutableParagraphStyle()
    style.alignment = alignment
    style.lineBreakMode = .byWordWrapping
    style.lineSpacing = 7
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .paragraphStyle: style
    ]
    (text as NSString).draw(in: topRect(x, top, w, h), withAttributes: attributes)
}
func jpeg(_ context: CGContext, _ url: URL) throws {
    guard let image = context.makeImage(), let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.89]) else {
        throw NSError(domain: "CourseRenderer", code: 1)
    }
    try data.write(to: url)
}
func drawFrame(_ context: CGContext, _ time: Double, _ frame: Int) {
    let canvas = CGRect(x: 0, y: 0, width: width, height: height)
    let scale = max(CGFloat(width) / CGFloat(background.width), CGFloat(height) / CGFloat(background.height))
    let dw = CGFloat(background.width) * scale
    let dh = CGFloat(background.height) * scale
    context.draw(background, in: CGRect(x: (CGFloat(width) - dw) / 2, y: (CGFloat(height) - dh) / 2, width: dw, height: dh))
    context.setFillColor(NSColor(calibratedRed: 0.025, green: 0.075, blue: 0.065, alpha: 0.77).cgColor)
    context.fill(canvas)
    rounded(context, topRect(34, 285, 652, 746), 36, NSColor(calibratedRed: 0.04, green: 0.12, blue: 0.10, alpha: 0.60))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    label("THREE-MINUTE\nBREATHING RESET", 67, 110, 36, .semibold)
    label("A quiet pause, at your own pace.", 189, 34, 20, .regular, soft)
    let phase = time < 20 ? "SETTLE" : (time < 150 ? "BREATHE" : "REFLECT")
    rounded(context, topRect(245, 238, 230, 38), 19, NSColor(calibratedRed: 0.55, green: 0.72, blue: 0.59, alpha: 0.20))
    label(phase, 244, 30, 17, .semibold, mint)
    if time < 8 {
        label("Before you begin", 335, 75, 38, .semibold)
        label("Sit comfortably.\nKeep each breath easy\nand unforced.", 445, 160, 30, .regular)
        rounded(context, topRect(80, 662, 560, 210), 26, NSColor(calibratedRed: 0.25, green: 0.32, blue: 0.23, alpha: 0.86))
        label("If you feel dizzy or unwell,\nstop and return to\nyour normal breathing.", 697, 155, 27, .semibold)
        label("You can keep a natural pace\nthroughout this practice.", 924, 76, 22, .regular, soft)
    } else if time < 20 {
        label("Find a\ncomfortable seat", 338, 120, 40, .semibold)
        label("Support your back if you like.\nRest your hands.\nSoften your shoulders.", 515, 195, 30, .regular)
        label("Let your breathing stay natural.", 766, 90, 27, .regular, mint)
        label("A gentle visual rhythm\nbegins in a moment.", 914, 80, 23, .regular, soft)
    } else if time < 150 {
        let cycleTime = (time - 20).truncatingRemainder(dividingBy: 10)
        let inhale = cycleTime < 4
        let phaseLength = inhale ? 4.0 : 6.0
        let phaseTime = inhale ? cycleTime : cycleTime - 4
        let u = min(1.0, max(0.0, phaseTime / phaseLength))
        let eased = 0.5 - cos(u * .pi) * 0.5
        let radius: CGFloat = CGFloat(inhale ? 98 + 40 * eased : 138 - 40 * eased)
        let center = CGPoint(x: 360, y: CGFloat(height) - 640)
        context.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.12).cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: CGRect(x: center.x - 152, y: center.y - 152, width: 304, height: 304))
        context.setFillColor(NSColor(calibratedRed: 0.65, green: 0.85, blue: 0.71, alpha: 0.17).cgColor)
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.setStrokeColor(mint.cgColor)
        context.setLineWidth(3)
        context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        label(inhale ? "Inhale gently" : "Exhale easily", 338, 70, 42, .semibold)
        label(inhale ? "Let a comfortable breath come in." : "Let the breath leave without pushing.", 428, 75, 24, .regular, soft)
        let count = max(1, Int(ceil(phaseLength - phaseTime)))
        label(String(count), 590, 105, 78, .light, cream)
        label(inhale ? "4-second guide" : "6-second guide", 804, 44, 24, .regular, mint)
        let cycle = Int((time - 20) / 10) + 1
        label(String(format: "BREATH %02d OF 13", cycle), 864, 38, 17, .medium, soft)
        label("This rhythm is optional.\nKeep your own comfortable pace.", 932, 74, 22, .regular, soft)
    } else if time < 168 {
        label("Return to\nnormal breathing", 338, 125, 40, .semibold)
        label("Let go of the count.\nNotice the support beneath you.\nTake a moment with\nyour usual breath.", 518, 245, 29, .regular)
        label("Nothing to force.\nNothing to finish perfectly.", 887, 90, 25, .regular, mint)
    } else {
        label("Carry a little\nquiet with you", 338, 125, 40, .semibold)
        label("Notice how you feel.\nMove gently when you are ready.", 558, 160, 29, .regular)
        label("Thank you for taking\nthis three-minute pause.", 843, 100, 27, .regular, mint)
    }
    let remaining = max(0, Int(round(Double(seconds) - time)))
    label(String(format: "%02d:%02d", remaining / 60, remaining % 60), 1080, 42, 27, .medium, cream, .right, 540, 118)
    label("KEEP IT EASY", 1087, 36, 17, .medium, soft, .left, 62, 300)
    rounded(context, topRect(62, 1147, 596, 7), 3.5, NSColor(calibratedWhite: 1, alpha: 0.14))
    let progress = CGFloat(frame + 1) / CGFloat(totalFrames)
    rounded(context, topRect(62, 1147, 596 * progress, 7), 3.5, mint)
    label("Original timed prompts • HiHey", 1185, 27, 15, .regular, soft)
    label("Background: Boris Ulzibat / Pexels", 1219, 26, 14, .regular, soft)
    NSGraphicsContext.restoreGraphicsState()
}

let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
let compression: [String: Any] = [
    AVVideoAverageBitRateKey: 700_000,
    AVVideoExpectedSourceFrameRateKey: Int(fps),
    AVVideoMaxKeyFrameIntervalKey: Int(fps) * 6,
    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
]
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: compression
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let attributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
]
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
writer.add(input)
guard writer.startWriting() else { fatalError("Writer start: \(String(describing: writer.error))") }
writer.startSession(atSourceTime: .zero)
let qaFrames: Set<Int> = [0, 40, 90, 200, 240, 1490, 1500, 1700, 1799]
for frame in 0..<totalFrames {
    while !input.isReadyForMoreMediaData {
        if writer.status == .failed { fatalError("Writer failed: \(String(describing: writer.error))") }
        Thread.sleep(forTimeInterval: 0.002)
    }
    try autoreleasepool {
        var pixelBuffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer = pixelBuffer else { fatalError("No pixel buffer") }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(pixelBuffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer), space: colorSpace, bitmapInfo: info) else { fatalError("No context") }
        let time = Double(frame) / Double(fps)
        drawFrame(context, time, frame)
        if qaFrames.contains(frame) {
            try jpeg(context, frameDirectory.appendingPathComponent(String(format: "frame-%06.1fs.jpg", time)))
        }
        if frame == 90 { try jpeg(context, thumbnailURL) }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        guard adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(frame), timescale: fps)) else {
            fatalError("Append failed: \(String(describing: writer.error))")
        }
    }
    if frame % 300 == 0 { print("Rendered \(frame)/\(totalFrames) frames") }
}
input.markAsFinished()
writer.endSession(atSourceTime: CMTime(value: Int64(seconds), timescale: 1))
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
guard writer.status == .completed else { fatalError("Writer finish: \(String(describing: writer.error))") }
let rendered = AVURLAsset(url: output)
let track = rendered.tracks(withMediaType: .video).first!
let result: [String: Any] = [
    "path": output.path,
    "duration_seconds": CMTimeGetSeconds(rendered.duration),
    "width": track.naturalSize.width,
    "height": track.naturalSize.height,
    "nominal_frame_rate": track.nominalFrameRate,
    "audio_tracks": rendered.tracks(withMediaType: .audio).count,
    "bytes": (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.intValue ?? -1,
    "thumbnail_path": thumbnailURL.path
]
let json = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
try json.write(to: root.appendingPathComponent("course-render-result.json"))
print(String(data: json, encoding: .utf8)!)
