//
//  SpeedGaugeRenderer.swift
//  横条版：把实时速率画成一条宽扁横条，画中画窗口天然就是小尺寸细条。
//

import UIKit
import CoreVideo
import CoreMedia

final class SpeedGaugeRenderer {

    private let width: Int
    private let height: Int

    init(width: Int = 720, height: Int = 180) {
        self.width = width
        self.height = height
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

        if value < 1024 * 1024 * 0.9995 {
            let kb = value / 1024
            let text = kb >= 100 ? String(format: "%.0f", kb) : String(format: "%.1f", kb)
            return (text, "KB/s")
        }
        if value < 1024 * 1024 * 1024 {
            return (String(format: "%.1f", value / (1024 * 1024)), "MB/s")
        }
        return (String(format: "%.2f", value / (1024 * 1024 * 1024)), "GB/s")
    }

    // MARK: - 绘图

    func makeImage(download: Double, upload: Double) -> UIImage? {
        let w = CGFloat(width)
        let h = CGFloat(height)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format)

        return renderer.image { context in
            let cg = context.cgContext

            cg.setFillColor(UIColor(red: 0.043, green: 0.055, blue: 0.075, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: w, height: h))

            // 中间分隔线
            cg.setFillColor(UIColor(white: 1.0, alpha: 0.12).cgColor)
            cg.fill(CGRect(x: w / 2 - 0.5, y: h * 0.26, width: 1, height: h * 0.48))

            // 底部进度线
            let fraction = Self.progressFraction(for: download + upload)
            if fraction > 0.01 {
                let barHeight = max(2, h * 0.022)
                cg.setFillColor(UIColor(red: 0.16, green: 0.84, blue: 0.72, alpha: 1).cgColor)
                cg.fill(CGRect(x: 0, y: h - barHeight, width: w * fraction, height: barHeight))
            }

            let main = Self.split(download)
            let secondary = Self.split(upload)

            let left = Self.item(arrow: "↓",
                                 value: main.value,
                                 unit: main.unit,
                                 numberSize: h * 0.38,
                                 unitSize: h * 0.155,
                                 numberColor: UIColor.white)
            Self.draw(left, in: CGRect(x: 0, y: 0, width: w / 2, height: h))

            let right = Self.item(arrow: "↑",
                                  value: secondary.value,
                                  unit: secondary.unit,
                                  numberSize: h * 0.32,
                                  unitSize: h * 0.145,
                                  numberColor: UIColor(white: 1.0, alpha: 0.78))
            Self.draw(right, in: CGRect(x: w / 2, y: 0, width: w / 2, height: h))
        }
    }

    /// 拼一条「↓ 14.0 KB/s」：箭头小、数字大、单位中等
    private static func item(arrow: String,
                             value: String,
                             unit: String,
                             numberSize: CGFloat,
                             unitSize: CGFloat,
                             numberColor: UIColor) -> NSAttributedString {
        let result = NSMutableAttributedString()

        result.append(NSAttributedString(string: arrow, attributes: [
            .font: roundedMonospacedFont(size: numberSize * 0.62, weight: .semibold),
            .foregroundColor: UIColor(white: 1.0, alpha: 0.45)
        ]))
        result.append(NSAttributedString(string: " " + value, attributes: [
            .font: roundedMonospacedFont(size: numberSize, weight: .semibold),
            .foregroundColor: numberColor
        ]))
        result.append(NSAttributedString(string: " " + unit, attributes: [
            .font: roundedMonospacedFont(size: unitSize, weight: .medium),
            .foregroundColor: UIColor(white: 1.0, alpha: 0.5)
        ]))

        return result
    }

    private static func draw(_ item: NSAttributedString, in rect: CGRect) {
        let size = item.size()
        item.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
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
        let w = width
        let h = height

        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault,
                                        w,
                                        h,
                                        kCVPixelFormatType_32BGRA,
                                        attributes as CFDictionary,
                                        &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                     width: w,
                                     height: h,
                                     bitsPerComponent: 8,
                                     bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return buffer
    }

    private func markDisplayImmediately(_ sampleBuffer: CMSampleBuffer) {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,
                                                                         createIfNecessary: true),
              CFArrayGetCount(attachments) > 0,
              let raw = CFArrayGetValueAtIndex(attachments, 0) else { return }

        let dictionary = Unmanaged<CFMutableDictionary>.fromOpaque(raw).takeUnretainedValue()
        let key = UnsafeRawPointer(Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque())
        let value = UnsafeRawPointer(Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        CFDictionarySetValue(dictionary, key, value)
    }
}
