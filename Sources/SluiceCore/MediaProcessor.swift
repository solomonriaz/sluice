import Foundation
import AVFoundation
import CoreMedia
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum MediaProcessorError: LocalizedError, Sendable {
    case missingVideoTrack
    case missingAudioTrack
    case unsupportedPreset(String)
    case exportFailed(String)
    case exportCancelled
    case invalidDuration

    public var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "The input file does not contain a video track."
        case .missingAudioTrack:
            return "The input file does not contain an audio track to extract."
        case .unsupportedPreset(let message):
            return message
        case .exportFailed(let reason):
            return "Media export failed: \(reason)"
        case .exportCancelled:
            return "Media export was cancelled."
        case .invalidDuration:
            return "Could not determine media duration."
        }
    }
}

public enum MediaProcessor {
    public static func transcode(
        inputURL: URL,
        outputURL: URL,
        preset: VideoPreset
    ) async throws -> String {
        let asset = AVURLAsset(url: inputURL)

        if preset.isAudioOnly {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            guard !audioTracks.isEmpty else {
                throw MediaProcessorError.missingAudioTrack
            }
        } else {
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard !videoTracks.isEmpty else {
                throw MediaProcessorError.missingVideoTrack
            }
        }

        let desiredPreset = preset.avPresetName
        let isCompatible = await isPresetCompatible(
            presetName: desiredPreset,
            asset: asset,
            outputFileType: preset.avFileType
        )

        let selectedPreset: String
        var note = preset.displayName
        if isCompatible {
            selectedPreset = desiredPreset
        } else {
            let fallbackPreset = preset.isAudioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetMediumQuality
            let fallbackCompatible = await isPresetCompatible(
                presetName: fallbackPreset,
                asset: asset,
                outputFileType: preset.avFileType
            )
            guard fallbackCompatible else {
                throw MediaProcessorError.unsupportedPreset(
                    "No compatible macOS export preset found for \(preset.displayName)."
                )
            }
            selectedPreset = fallbackPreset
            note = "\(preset.displayName) (fallback preset)"
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: selectedPreset) else {
            throw MediaProcessorError.unsupportedPreset("Could not create export session for \(selectedPreset).")
        }

        session.outputURL = outputURL
        session.outputFileType = preset.avFileType
        if preset.avFileType == .mp4 || preset.avFileType == .m4a {
            session.shouldOptimizeForNetworkUse = true
        }

        // Uses exportAsynchronously wrapped in continuation for full macOS 14.0+ compatibility.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously {
                switch session.status {
                case .completed:
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: MediaProcessorError.exportCancelled)
                case .failed:
                    let message = session.error?.localizedDescription ?? "Unknown AVFoundation export error."
                    continuation.resume(throwing: MediaProcessorError.exportFailed(message))
                default:
                    continuation.resume(
                        throwing: MediaProcessorError.exportFailed("Unexpected export status: \(session.status.rawValue).")
                    )
                }
            }
        }

        return note
    }

    public static func videoToGIF(
        inputURL: URL,
        outputURL: URL,
        fps: Double = 12,
        maxWidth: Int = 640,
        maxSeconds: Double = 12
    ) async throws -> Int {
        let asset = AVURLAsset(url: inputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw MediaProcessorError.missingVideoTrack
        }

        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds.isFinite && totalSeconds > 0 else {
            throw MediaProcessorError.invalidDuration
        }

        let clampedFPS = max(1.0, min(30.0, fps))
        let clampedMaxSeconds = max(0.5, min(60.0, maxSeconds))
        let clampedWidth = max(120, min(1920, maxWidth))
        let clipDuration = min(totalSeconds, clampedMaxSeconds)
        let frameCount = max(1, Int((clipDuration * clampedFPS).rounded()))
        let frameDelay = 1.0 / clampedFPS

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: CGFloat(clampedWidth), height: CGFloat(clampedWidth))
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            frameCount,
            nil
        ) else {
            throw MediaProcessorError.exportFailed("Unable to initialize GIF encoder.")
        }

        let gifFileProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(destination, gifFileProperties as CFDictionary)

        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay,
                kCGImagePropertyGIFDelayTime: frameDelay
            ]
        ]

        var writtenFrames = 0
        for index in 0..<frameCount {
            let seconds = Double(index) * frameDelay
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            do {
                let (cgImage, _) = try await generator.image(at: time)
                CGImageDestinationAddImage(destination, cgImage, frameProperties as CFDictionary)
                writtenFrames += 1
            } catch {
                // Skip isolated decode hiccups unless zero frames succeeded.
                if writtenFrames == 0 && index == frameCount - 1 {
                    throw MediaProcessorError.exportFailed(error.localizedDescription)
                }
            }
        }

        guard writtenFrames > 0 else {
            throw MediaProcessorError.exportFailed("No video frames could be decoded.")
        }

        guard CGImageDestinationFinalize(destination) else {
            throw MediaProcessorError.exportFailed("Failed to finalize animated GIF.")
        }

        return writtenFrames
    }

    private static func isPresetCompatible(
        presetName: String,
        asset: AVAsset,
        outputFileType: AVFileType?
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            AVAssetExportSession.determineCompatibility(
                ofExportPreset: presetName,
                with: asset,
                outputFileType: outputFileType
            ) { compatible in
                continuation.resume(returning: compatible)
            }
        }
    }
}
