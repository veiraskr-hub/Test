import Foundation
import ImageIO
import UIKit

/// 사진 한 장의 촬영 정보(EXIF 요약).
struct PhotoInfo: Equatable, Sendable {
    var cameraModel: String?
    var lens: String?
    var shutter: String?
    var aperture: String?
    var iso: String?
    var focalLength: String?
    var exposureBias: String?
    var captureDate: String?
    var pixelSize: String?
    var fileSize: String?
}

/// 0...1로 정규화한 256칸 히스토그램.
struct Histogram: Equatable, Sendable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
    var luma: [Float]
    /// 하이라이트/섀도가 잘린 비율(0...1). 경고 표시에 씁니다.
    var clippedHighlights: Float
    var clippedShadows: Float
}

enum ImageTools {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "hif", "png", "arw", "dng", "tif", "tiff"]

    static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// 긴 변이 maxPixel 이하인 축소 이미지를 빠르게 만듭니다(회전 정보 반영).
    /// RAW(ARW)는 파일에 들어 있는 미리보기 JPEG을 사용합니다.
    static func downsampled(_ url: URL, maxPixel: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func info(for url: URL) -> PhotoInfo {
        var info = PhotoInfo()
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber {
            info.fileSize = ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return info
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        info.cameraModel = tiff[kCGImagePropertyTIFFModel] as? String
        info.lens = exif[kCGImagePropertyExifLensModel] as? String

        if let t = exif[kCGImagePropertyExifExposureTime] as? Double, t > 0 {
            info.shutter = t >= 1 ? String(format: "%.1fs", t).replacingOccurrences(of: ".0s", with: "s")
                                  : "1/\(Int((1 / t).rounded()))"
        }
        if let f = exif[kCGImagePropertyExifFNumber] as? Double {
            info.aperture = String(format: "f/%.1f", f).replacingOccurrences(of: ".0", with: "")
        }
        if let isoList = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isoList.first {
            info.iso = "ISO \(iso)"
        }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? Double {
            info.focalLength = "\(Int(focal.rounded()))mm"
        }
        if let bias = exif[kCGImagePropertyExifExposureBiasValue] as? Double {
            info.exposureBias = String(format: "%+.1f EV", bias)
        }
        info.captureDate = exif[kCGImagePropertyExifDateTimeOriginal] as? String

        if let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            info.pixelSize = "\(w) × \(h)"
        }
        return info
    }

    static func histogram(of image: CGImage) -> Histogram? {
        let maxSide = 400.0
        let scale = min(1, maxSide / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale))
        let height = max(1, Int(Double(image.height) * scale))
        let bytesPerRow = width * 4

        var red = [Float](repeating: 0, count: 256)
        var green = red, blue = red, luma = red
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

        let ok: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }

        var index = 0
        while index < pixels.count {
            let r = Int(pixels[index]), g = Int(pixels[index + 1]), b = Int(pixels[index + 2])
            red[r] += 1
            green[g] += 1
            blue[b] += 1
            let y = min(255, Int(0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b) + 0.5))
            luma[y] += 1
            index += 4
        }

        let total = Float(width * height)
        let clippedHighlights = luma[255] / total
        let clippedShadows = luma[0] / total

        // 양 끝 칸이 너무 크면 그래프 전체가 눌리므로, 끝 칸을 뺀 최댓값으로 정규화합니다.
        func normalize(_ values: [Float]) -> [Float] {
            let peak = max(values[1..<255].max() ?? 1, 1)
            return values.map { min($0 / peak, 1) }
        }
        return Histogram(
            red: normalize(red),
            green: normalize(green),
            blue: normalize(blue),
            luma: normalize(luma),
            clippedHighlights: clippedHighlights,
            clippedShadows: clippedShadows
        )
    }
}
