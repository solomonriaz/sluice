import XCTest
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SluiceCore

final class ImageProcessorTests: XCTestCase {
    private func makeTestImageData(
        width: Int,
        height: Int,
        withMetadata: Bool = false,
        format: UTType = .jpeg,
        orientation: Int? = nil
    ) throws -> Data {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            XCTFail("Failed to allocate test CGContext")
            throw ImageProcessorError.contextCreationFailed
        }

        ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.45, blue: 0.09, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw ImageProcessorError.contextCreationFailed
        }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, format.identifier as CFString, 1, nil) else {
            throw ImageProcessorError.encodeFailed("Destination creation failed")
        }

        var props: [CFString: Any] = [:]
        if withMetadata {
            props[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifUserComment: "Secret Camera Note",
                kCGImagePropertyExifLensModel: "Studio 50mm"
            ]
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: 37.7749,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 122.4194,
                kCGImagePropertyGPSLongitudeRef: "W"
            ]
            props[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFMake: "TestCam",
                kCGImagePropertyTIFFModel: "Model-X"
            ]
        }

        if let orientation {
            props[kCGImagePropertyOrientation] = orientation
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testStripMetadataRemovesExifAndGPS() throws {
        let dirtyJPEG = try makeTestImageData(width: 64, height: 64, withMetadata: true, format: .jpeg)

        // Confirm metadata was embedded first
        let srcBefore = try XCTUnwrap(CGImageSourceCreateWithData(dirtyJPEG as CFData, nil))
        let propsBefore = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(srcBefore, 0, nil) as? [CFString: Any])
        XCTAssertNotNil(propsBefore[kCGImagePropertyExifDictionary] as? NSDictionary)
        XCTAssertNotNil(propsBefore[kCGImagePropertyGPSDictionary] as? NSDictionary)

        let result = try ImageProcessor.stripMetadata(from: dirtyJPEG)
        XCTAssertTrue(result.strippedKeys.contains("EXIF"))
        XCTAssertTrue(result.strippedKeys.contains("GPS"))

        let srcAfter = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        let propsAfter = (CGImageSourceCopyPropertiesAtIndex(srcAfter, 0, nil) as? [CFString: Any]) ?? [:]
        // macOS ImageIO always emits structural ColorSpace/PixelXDimension/PixelYDimension keys for fresh JPEGs.
        if let exifAfter = propsAfter[kCGImagePropertyExifDictionary] as? [String: Any] {
            let structuralKeys: Set<String> = ["ColorSpace", "PixelXDimension", "PixelYDimension"]
            let remainingSensitive = Set(exifAfter.keys).subtracting(structuralKeys)
            XCTAssertTrue(remainingSensitive.isEmpty, "Unexpected EXIF keys remained: \(remainingSensitive)")
        }
        if let tiffAfter = propsAfter[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            XCTAssertNil(tiffAfter[kCGImagePropertyTIFFMake])
            XCTAssertNil(tiffAfter[kCGImagePropertyTIFFModel])
        }
        XCTAssertNil(propsAfter[kCGImagePropertyGPSDictionary] as? NSDictionary)
        XCTAssertNil(propsAfter[kCGImagePropertyIPTCDictionary] as? NSDictionary)
    }

    func testResizeDownsamplesAndPreservesAspect() throws {
        let png = try makeTestImageData(width: 200, height: 100, format: .png)
        let resized = try ImageProcessor.resize(data: png, maxDimension: 100, preserveAspect: true)
        XCTAssertEqual(resized.width, 100)
        XCTAssertEqual(resized.height, 50)

        // Smaller image should not upscale
        let small = try makeTestImageData(width: 64, height: 32, format: .png)
        let unchanged = try ImageProcessor.resize(data: small, maxDimension: 512, preserveAspect: true)
        XCTAssertEqual(unchanged.width, 64)
        XCTAssertEqual(unchanged.height, 32)
    }

    func testResizeBakesOrientationWhenNotDownscaling() throws {
        // 40×20 pixels tagged orientation 6 (rotate 90° CW) displays as 20×40.
        let rotated = try makeTestImageData(width: 40, height: 20, format: .jpeg, orientation: 6)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(rotated as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, 6)

        // No downscale needed, but the orientation tag is dropped on re-encode, so it must be baked in.
        let resized = try ImageProcessor.resize(data: rotated, maxDimension: 2400, preserveAspect: true)
        XCTAssertEqual(resized.width, 20)
        XCTAssertEqual(resized.height, 40)

        let outSrc = try XCTUnwrap(CGImageSourceCreateWithData(resized.data as CFData, nil))
        let outProps = (CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [CFString: Any]) ?? [:]
        let outOrientation = (outProps[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        XCTAssertEqual(outOrientation, 1)
        XCTAssertEqual((outProps[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 20)
        XCTAssertEqual((outProps[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 40)
    }

    func testConvertPNGToJPEGAndTIFF() throws {
        let png = try makeTestImageData(width: 64, height: 64, format: .png)
        let jpegResult = try ImageProcessor.convert(data: png, to: .jpeg, quality: 0.85)
        XCTAssertEqual(jpegResult.usedFormat, .jpeg)
        XCTAssertEqual(FileInspector.sniffKind(bytes: jpegResult.data), .jpeg)

        let tiffResult = try ImageProcessor.convert(data: png, to: .tiff)
        XCTAssertEqual(tiffResult.usedFormat, .tiff)
        XCTAssertEqual(FileInspector.sniffKind(bytes: tiffResult.data), .tiff)
    }

    func testFrameScreenshotExpandsCanvasWithValidPNG() throws {
        let png = try makeTestImageData(width: 80, height: 60, format: .png)
        let framed = try ImageProcessor.frameScreenshot(
            data: png,
            palette: .obsidian,
            padding: 20,
            cornerRadius: 8,
            shadowRadius: 10
        )

        XCTAssertEqual(FileInspector.sniffKind(bytes: framed), .png)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(framed as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 120)
        XCTAssertEqual((props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 100)
    }

    func testConvertKeepsRotatedPhotosUpright() throws {
        // Phones save an upright photo on its side, with a tag that says how to turn it.
        let sideways = try makeTestImageData(width: 80, height: 40, format: .jpeg, orientation: 6)
        for format in [ImageOutputFormat.png, .jpeg] {
            let result = try ImageProcessor.convert(data: sideways, to: format)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual([image.width, image.height], [40, 80])
        }
    }
}
