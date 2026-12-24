import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum ImageProcessorError: LocalizedError, Sendable {
    case unreadableImage
    case unsupportedOutputFormat(ImageOutputFormat)
    case encodeFailed(String)
    case contextCreationFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "Unable to decode image data."
        case .unsupportedOutputFormat(let format):
            return "This Mac cannot encode \(format.displayName) images directly."
        case .encodeFailed(let reason):
            return "Image encoding failed: \(reason)"
        case .contextCreationFailed:
            return "Failed to allocate graphics rendering context."
        }
    }
}

public enum ImageProcessor {
    public static func supportedWritableFormats() -> Set<ImageOutputFormat> {
        let identifiers = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let idSet = Set(identifiers)
        var result = Set<ImageOutputFormat>()
        for format in ImageOutputFormat.allCases {
            if idSet.contains(format.utType.identifier) {
                result.insert(format)
            }
        }
        return result
    }

    public static func detectFormat(from data: Data) -> ImageOutputFormat {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let typeID = CGImageSourceGetType(source) as String?,
              let uti = UTType(typeID) else {
            return .png
        }
        if uti.conforms(to: .jpeg) { return .jpeg }
        if uti.conforms(to: .heic) { return .heic }
        if uti.conforms(to: .tiff) { return .tiff }
        return .png
    }

    public static func resolveWritableFormat(_ desired: ImageOutputFormat) -> (format: ImageOutputFormat, didFallback: Bool) {
        let supported = supportedWritableFormats()
        if supported.contains(desired) {
            return (desired, false)
        }
        if desired.isLossy && supported.contains(.jpeg) {
            return (.jpeg, true)
        }
        return (.png, true)
    }

    public static func stripMetadata(
        from data: Data,
        targetFormat: ImageOutputFormat? = nil,
        quality: Double = 0.92
    ) throws -> (data: Data, format: ImageOutputFormat, strippedKeys: [String], didFallback: Bool) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageProcessorError.unreadableImage
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var strippedKeys: [String] = []
        var orientation: Int?

        if let props {
            if let exif = props[kCGImagePropertyExifDictionary] as? NSDictionary, exif.count > 0 {
                strippedKeys.append("EXIF")
            }
            if let gps = props[kCGImagePropertyGPSDictionary] as? NSDictionary, gps.count > 0 {
                strippedKeys.append("GPS")
            }
            if let tiff = props[kCGImagePropertyTIFFDictionary] as? NSDictionary, tiff.count > 0 {
                strippedKeys.append("TIFF")
            }
            if let iptc = props[kCGImagePropertyIPTCDictionary] as? NSDictionary, iptc.count > 0 {
                strippedKeys.append("IPTC")
            }
            if let exifAux = props[kCGImagePropertyExifAuxDictionary] as? NSDictionary, exifAux.count > 0 {
                strippedKeys.append("EXIF Aux")
            }
            if let maker = props[kCGImagePropertyMakerAppleDictionary] as? NSDictionary, maker.count > 0 {
                strippedKeys.append("MakerApple")
            }
            if let orientValue = props[kCGImagePropertyOrientation] as? Int {
                orientation = orientValue
            } else if let orientNum = props[kCGImagePropertyOrientation] as? NSNumber {
                orientation = orientNum.intValue
            }
        }

        let preferredFormat = targetFormat ?? detectFormat(from: data)
        let resolved = resolveWritableFormat(preferredFormat)

        let imageToEncode: CGImage
        if resolved.format == .jpeg && hasAlphaChannel(cgImage) {
            imageToEncode = try flattenOntoWhite(cgImage)
        } else {
            imageToEncode = cgImage
        }

        // Bake clean pixels with zero EXIF/GPS/TIFF/IPTC dictionaries; preserve orientation only when needed.
        var cleanOptions: [CFString: Any] = [:]
        if let orientation, orientation != 1 {
            cleanOptions[kCGImagePropertyOrientation] = orientation
        }
        if resolved.format.isLossy {
            cleanOptions[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
        }

        // Force fresh stripped container by omitting kCGImageDestinationMergeMetadata and source dictionaries.
        let encoded = try encode(image: imageToEncode, as: resolved.format, options: cleanOptions)
        return (encoded, resolved.format, strippedKeys, resolved.didFallback)
    }

    public static func convert(
        data: Data,
        to targetFormat: ImageOutputFormat,
        quality: Double = 0.88
    ) throws -> (data: Data, usedFormat: ImageOutputFormat, didFallback: Bool) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let original = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageProcessorError.unreadableImage
        }
        // The output has no orientation tag, so turn the pixels instead.
        let cgImage = orientation(of: source) == 1
            ? original
            : try orientedThumbnail(from: source, maxPixelSize: max(original.width, original.height))

        let resolved = resolveWritableFormat(targetFormat)
        let imageToEncode: CGImage
        if resolved.format == .jpeg && hasAlphaChannel(cgImage) {
            imageToEncode = try flattenOntoWhite(cgImage)
        } else {
            imageToEncode = cgImage
        }

        var options: [CFString: Any] = [:]
        if resolved.format.isLossy {
            options[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
        }

        let encoded = try encode(image: imageToEncode, as: resolved.format, options: options)
        return (encoded, resolved.format, resolved.didFallback)
    }

    public static func resize(
        data: Data,
        maxDimension: Int,
        preserveAspect: Bool = true,
        targetFormat: ImageOutputFormat? = nil,
        quality: Double = 0.90
    ) throws -> (data: Data, width: Int, height: Int, format: ImageOutputFormat) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let originalImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageProcessorError.unreadableImage
        }

        let boundedMax = max(1, min(16_384, maxDimension))
        let srcW = originalImage.width
        let srcH = originalImage.height
        let preferredFormat = targetFormat ?? detectFormat(from: data)
        let resolved = resolveWritableFormat(preferredFormat)

        // The output is re-encoded without metadata, so an EXIF orientation tag would be lost.
        // Bake any non-default orientation into the pixels instead of leaving the image sideways.
        let longest = max(srcW, srcH)
        let needsOrientationTransform = orientation(of: source) != 1

        let resizedImage: CGImage
        if preserveAspect {
            if longest <= boundedMax && !needsOrientationTransform {
                resizedImage = originalImage
            } else {
                resizedImage = try orientedThumbnail(from: source, maxPixelSize: min(longest, boundedMax))
            }
        } else {
            let side = boundedMax
            let upright = try needsOrientationTransform
                ? orientedThumbnail(from: source, maxPixelSize: longest)
                : originalImage
            resizedImage = try redraw(upright, targetSize: CGSize(width: side, height: side), preserveAspect: false)
        }

        let imageToEncode: CGImage
        if resolved.format == .jpeg && hasAlphaChannel(resizedImage) {
            imageToEncode = try flattenOntoWhite(resizedImage)
        } else {
            imageToEncode = resizedImage
        }

        var options: [CFString: Any] = [:]
        if resolved.format.isLossy {
            options[kCGImageDestinationLossyCompressionQuality] = max(0.1, min(1.0, quality))
        }

        let encoded = try encode(image: imageToEncode, as: resolved.format, options: options)
        return (encoded, resizedImage.width, resizedImage.height, resolved.format)
    }

    public static func frameScreenshot(
        data: Data,
        palette: FramePalette,
        padding: Int = 72,
        cornerRadius: Int = 18,
        shadowRadius: Int = 32
    ) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ImageProcessorError.unreadableImage
        }

        let sourceProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let maxSourceSide = max(
            (sourceProps?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0,
            (sourceProps?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        )

        let cgImage: CGImage
        if maxSourceSide > 0 {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSourceSide
            ]
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) {
                cgImage = oriented
            } else if let direct = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                cgImage = direct
            } else {
                throw ImageProcessorError.unreadableImage
            }
        } else if let direct = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            cgImage = direct
        } else {
            throw ImageProcessorError.unreadableImage
        }

        let clampedPadding = CGFloat(max(0, min(400, padding)))
        let clampedCorner = CGFloat(max(0, min(140, cornerRadius)))
        let clampedShadow = CGFloat(max(0, min(140, shadowRadius)))

        let imageWidth = CGFloat(cgImage.width)
        let imageHeight = CGFloat(cgImage.height)
        let canvasWidth = Int((imageWidth + clampedPadding * 2).rounded())
        let canvasHeight = Int((imageHeight + clampedPadding * 2).rounded())

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: max(1, canvasWidth),
                height: max(1, canvasHeight),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ImageProcessorError.contextCreationFailed
        }

        let fullRect = CGRect(x: 0, y: 0, width: CGFloat(canvasWidth), height: CGFloat(canvasHeight))

        // 1. Multi-stop diagonal gradient studio backdrop
        let gradientColors = [
            makeCGColor(palette.startColor),
            makeCGColor(palette.midColor),
            makeCGColor(palette.endColor)
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.52, 1.0]
        if let linearGradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors, locations: locations) {
            context.drawLinearGradient(
                linearGradient,
                start: CGPoint(x: 0, y: fullRect.maxY),
                end: CGPoint(x: fullRect.maxX, y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // 2. Subtle off-center radial studio light bloom
        let glowCenter = CGPoint(x: fullRect.width * 0.28, y: fullRect.height * 0.76)
        let glowClear = RGBAColor(r: palette.glowColor.r, g: palette.glowColor.g, b: palette.glowColor.b, a: 0.0)
        let glowColors = [makeCGColor(palette.glowColor), makeCGColor(glowClear)] as CFArray
        let glowLocations: [CGFloat] = [0.0, 1.0]
        if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: glowLocations) {
            let maxRadius = hypot(fullRect.width, fullRect.height) * 0.65
            context.drawRadialGradient(
                radial,
                startCenter: glowCenter,
                startRadius: 0,
                endCenter: glowCenter,
                endRadius: maxRadius,
                options: [.drawsAfterEndLocation]
            )
        }

        // 3. Rounded screenshot geometry
        let imageRect = CGRect(
            x: clampedPadding,
            y: clampedPadding,
            width: imageWidth,
            height: imageHeight
        )
        let effectiveCorner = min(clampedCorner, min(imageWidth, imageHeight) / 2.0)
        let roundedPath = CGPath(
            roundedRect: imageRect,
            cornerWidth: effectiveCorner,
            cornerHeight: effectiveCorner,
            transform: nil
        )

        // 4. Deep ambient shadow cast downward (negative Y in CoreGraphics bottom-left coords)
        if clampedShadow > 0 {
            context.saveGState()
            let shadowAlpha: CGFloat = palette.isLight ? 0.24 : 0.56
            let shadowColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: shadowAlpha)
            context.setShadow(
                offset: CGSize(width: 0, height: -clampedShadow * 0.36),
                blur: clampedShadow,
                color: shadowColor
            )
            context.addPath(roundedPath)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1.0))
            context.fillPath()
            context.restoreGState()
        }

        // 5. Clipped screenshot surface
        context.saveGState()
        context.addPath(roundedPath)
        context.clip()
        context.interpolationQuality = .high
        context.draw(cgImage, in: imageRect)
        context.restoreGState()

        // 6. Crisp specular rim highlight around screenshot edge
        context.saveGState()
        context.addPath(roundedPath)
        let rimColor = palette.isLight
            ? CGColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 0.12)
            : CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.18)
        context.setStrokeColor(rimColor)
        context.setLineWidth(1.25)
        context.strokePath()
        context.restoreGState()

        guard let outputImage = context.makeImage() else {
            throw ImageProcessorError.contextCreationFailed
        }

        return try encode(image: outputImage, as: .png, options: [:])
    }

    // MARK: - Private Helpers

    /// EXIF/TIFF orientation of the first image (1 = upright when absent).
    private static func orientation(of source: CGImageSource) -> Int {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return 1
        }
        if let value = props[kCGImagePropertyOrientation] as? Int { return value }
        if let number = props[kCGImagePropertyOrientation] as? NSNumber { return number.intValue }
        return 1
    }

    /// Decodes the first image with its orientation transform applied, capped at `maxPixelSize`.
    private static func orientedThumbnail(from source: CGImageSource, maxPixelSize: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize)
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageProcessorError.encodeFailed("Thumbnail downsampling failed.")
        }
        return thumbnail
    }

    private static func makeCGColor(_ rgba: RGBAColor) -> CGColor {
        CGColor(
            srgbRed: CGFloat(rgba.r),
            green: CGFloat(rgba.g),
            blue: CGFloat(rgba.b),
            alpha: CGFloat(rgba.a)
        )
    }

    private static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            return true
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        @unknown default:
            return false
        }
    }

    private static func flattenOntoWhite(_ image: CGImage) throws -> CGImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw ImageProcessorError.contextCreationFailed
        }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        guard let result = context.makeImage() else {
            throw ImageProcessorError.contextCreationFailed
        }
        return result
    }

    private static func redraw(_ image: CGImage, targetSize: CGSize, preserveAspect: Bool) throws -> CGImage {
        let width = max(1, Int(targetSize.width.rounded()))
        let height = max(1, Int(targetSize.height.rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ImageProcessorError.contextCreationFailed
        }

        context.interpolationQuality = .high
        let drawRect: CGRect
        if preserveAspect {
            let scale = min(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
            let drawW = CGFloat(image.width) * scale
            let drawH = CGFloat(image.height) * scale
            drawRect = CGRect(
                x: (CGFloat(width) - drawW) / 2.0,
                y: (CGFloat(height) - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
        } else {
            drawRect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        }

        context.draw(image, in: drawRect)
        guard let output = context.makeImage() else {
            throw ImageProcessorError.contextCreationFailed
        }
        return output
    }

    private static func encode(image: CGImage, as format: ImageOutputFormat, options: [CFString: Any]) throws -> Data {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageProcessorError.unsupportedOutputFormat(format)
        }

        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessorError.encodeFailed("Could not finalize \(format.displayName) stream.")
        }
        return mutableData as Data
    }
}
