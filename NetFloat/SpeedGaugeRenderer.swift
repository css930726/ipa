//
//  SpeedGaugeRenderer.swift
//  把「实时速率」画成一张圆形仪表图，并封装成画中画可用的 CMSampleBuffer。
//

import UIKit
import CoreVideo
import CoreMedia

final class SpeedGaugeRenderer {

    private let pixelSize: Int

    init(pixelSize: Int = 360) {
        self.pixelSize = pixelSize
    }

    // MARK: - 对外：生成一帧

    func makeSampleBuffer(download: Double, upload: Double) -> CMSampleBuffer? {
        guard let image = makeImage(download: download, upload: upload),
              let cgImage = image.cgImage,
              let pixelBuffer = makePixelBuffer(from: cgImage) else { return nil }

        var format: CMFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                          imageBuffer: pixelBuffer,
                                                          formatDescriptionOut: &format) == noErr,
              let description = format else { return nil }

        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)

        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                      imageBuffer: pixelBuffer,
                                                      formatDescription: description,
                                                      sampleTiming: &timing,
                                                      sampleBufferOut: &sampleBuffer) == noErr,
              let buffer = sampleBuffer else { return nil }

        markDisplayImmediately(buffer)
        return buffer
    }

    // MARK: - 数值格式化

    /// 把字节/秒拆成「数字 + 单位」，例如 (1.2, "MB/s")
    static func split(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        let value = max(bytesPerSecond, 0)

        if value < 1024 * 1024 * 0.9995 {                 // < 1 MB/s
            let kb = value / 1024
            let text = kb >= 100 ? String(format: "%.0f", kb) : String(format: "%.1f", kb)
            return (text, "KB/s")
        }
        if value < 1024 * 1024 * 1024 {                   // < 1 GB/s
            return (String(format: "%.1f", value / (1024 * 1024)), "MB/s")
        }
        return (String(format: "%.2f", value / (1024 * 1024 * 1024)), "GB/s")
    }

    // MARK: - 绘图

    func makeImage(download: Double, upload: Double) -> UIImage? {
        let side = CGFloat(pixelSize)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1          // 保证输出就是 360x360 像素，不随屏幕倍率变化
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side),
                                               format: format)

        return renderer.image { context in
            let cg = context.cgContext
            let full = CGRect(x: 0, y: 0, width: side, height: side)

            // 底色：深色铺满，画中画窗口是圆角矩形，四角与底色融为一体
            cg.setFillColor(UIColor(red: 0.043, green: 0.055, blue: 0.075, alpha: 1).cgColor)
            cg.fill(full)

            // 外圈轨道
            let inset = side * 0.075
            let ringRect = full.insetBy(dx: inset, dy: inset)
            let lineWidth = side * 0.062

            cg.setLineWidth(lineWidth)
            cg.setLineCap(.round)
            cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.10).cgColor)
            cg.strokeEllipse(in: ringRect)

            // 进度弧：按对数刻度映射 1B/s ~ 10MB/s
            let fraction = Self.progressFraction(for: download + upload)
            if fraction > 0.004 {
                let start = -CGFloat.pi / 2
                let end = start + fraction * 2 * .pi
                cg.setStrokeColor(UIColor(red: 0.16, green: 0.84, blue: 0.72, alpha: 1).cgColor)
                cg.addArc(center: CGPoint(x: side / 2, y: side / 2),
                          radius: ringRect.width / 2,
                          startAngle: start,
                          endAngle: end,
                          clockwise: false)
                cg.strokePath()
            }

            // 文字
            let main = Self.split(download)
            let secondary = Self.split(upload)

            let numberAttributes: [NSAttributedString.Key: Any] = [
                .font: Self.roundedMonospacedFont(size: side * 0.185, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            let unitAttributes: [NSAttributedString.Key: Any] = [
                .font: Self.roundedMonospacedFont(size: side * 0.070, weight: .medium),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.57)
            ]
            let secondaryAttributes: [NSAttributedString.Key: Any] = [
                .font: Self.roundedMonospacedFont(size: side * 0.062, weight: .medium),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.43)
            ]

            let numberText = NSAttributedString(string: main.value, attributes: numberAttributes)
            let unitText = NSAttributedString(string: main.unit, attributes: unitAttributes)
            let secondaryText = NSAttributedString(string: "↑ " + secondary.value + " " + secondary.unit,
                                                   attributes: secondaryAttributes)

            Self.drawCentered(numberText, centerY: side * 0.452, canvasWidth: side)
            Self.drawCentered(unitText, centerY: side * 0.575, canvasWidth: side)
            Self.drawCentered(secondaryText, centerY: side * 0.663, canvasWidth: side)
        }
    }

    private static func drawCentered(_ text: NSAttributedString, centerY: CGFloat, canvasWidth: CGFloat) {
        let size = text.size()
        text.draw(at: CGPoint(x: (canvasWidth - size.width) / 2, y: centerY - size.height / 2))
    }

    /// 对数刻度：1 B/s -> 0，10 MB/s -> 1
    private static func progressFraction(for bytesPerSecond: Double) -> CGFloat {
        let value = max(bytesPerSecond, 1)
        let exponent = log10(value)
        let fraction = exponent / 7.0
        return CGFloat(min(max(fraction, 0), 1))
    }

    private static func roundedMonospacedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    // MARK: - 像素缓冲

    private func makePixelBuffer(from cgImage: CGImage) -> CVPixelBuffer? {
        let width = pixelSize
        let height = pixelSize

        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault,
                                        width,
                                        height,
                                        kCVPixelFormatType_32BGRA,
                                        attributes as CFDictionary,
                                        &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                     width: width,
                                     height: height,
                                     bitsPerComponent: 8,
                                     bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private func markDisplayImmediately(_ sampleBuffer: CMSampleBuffer) {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,
                                                                         createIfNecessary: true),
              CFArrayGetCount(attachments) > 0 else { return }

        let raw = CFArrayGetValueAtIndex(attachments, 0)
        let dictionary = unsafeBitCast(raw, to: CFMutableDictionary.self)
        CFDictionarySetValue(dictionary,
                             Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
}
