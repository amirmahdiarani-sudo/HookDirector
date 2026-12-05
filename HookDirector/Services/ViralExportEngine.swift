import Foundation
import AVFoundation
import Photos

/// Transforms a raw camera take into a straight-to-Instagram/TikTok postable viral cut:
/// 1. Auto-trims awkward dead air before Word #1 and after the final word (reaching for Stop).
/// 2. Normalizes voice loudness toward broadcast Reels/TikTok levels.
/// 3. Exports a network-optimized, highest-quality 9:16 MP4 ready for direct sharing or Photos.
final class ViralExportEngine {
    enum ExportError: LocalizedError {
        case missingSource
        case compositionFailed
        case exportFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingSource: return "Original video file could not be found."
            case .compositionFailed: return "Could not prepare viral trim composition."
            case .exportFailed(let msg): return msg
            }
        }
    }

    func prepareViralPostableMP4(
        for report: HookScoreReport,
        autoTrimDeadAir: Bool = true,
        boostVoiceLoudness: Bool = true
    ) async throws -> URL {
        guard let sourceURL = report.resolvedVideoURL,
              FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw ExportError.missingSource
        }

        let asset = AVURLAsset(url: sourceURL)
        let assetDuration = try await asset.load(.duration)
        let totalSec = CMTimeGetSeconds(assetDuration)
        guard totalSec > 0.3 else { throw ExportError.compositionFailed }

        // Compute tight viral trim window (cut dead air before word #1 & reach-to-stop tail)
        var startSec: Double = 0
        var endSec: Double = totalSec

        if autoTrimDeadAir {
            if let firstWord = report.firstWordDelaySeconds, firstWord > 0.22 {
                startSec = max(0, min(firstWord - 0.12, totalSec - 0.5))
            }
            if let lastWord = report.lastWordEndSeconds, lastWord > startSec + 0.5, lastWord + 0.35 < totalSec {
                endSec = min(totalSec, lastWord + 0.35)
            }
        }

        let timeRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 600),
            duration: CMTime(seconds: max(0.4, endSec - startSec), preferredTimescale: 600)
        )

        let composition = AVMutableComposition()

        // Video track
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let srcVideo = videoTracks.first,
              let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.compositionFailed
        }
        try compVideo.insertTimeRange(timeRange, of: srcVideo, at: .zero)
        compVideo.preferredTransform = try await srcVideo.load(.preferredTransform)

        // Audio track + broadcast loudness boost
        var audioMix: AVMutableAudioMix? = nil
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        if let srcAudio = audioTracks.first,
           let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compAudio.insertTimeRange(timeRange, of: srcAudio, at: .zero)

            if boostVoiceLoudness {
                let measuredRMS = report.avgRMSDB ?? -22.0
                // Target ~ -14 dB RMS for punchy Reels/TikTok playback, capped safely at +8 dB gain
                let neededGainDB = max(0, min(8.0, -14.0 - measuredRMS))
                if neededGainDB > 0.8 {
                    let linearGain = pow(10.0, neededGainDB / 20.0)
                    let params = AVMutableAudioMixInputParameters(track: compAudio)
                    params.setVolume(min(2.5, linearGain), at: .zero)
                    let mix = AVMutableAudioMix()
                    mix.inputParameters = [params]
                    audioMix = mix
                }
            }
        }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("HookDirector_Viral_\(UUID().uuidString.prefix(6)).mp4")
        try? FileManager.default.removeItem(at: outURL)

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.exportFailed("Unable to create highest-quality exporter.")
        }
        exporter.outputURL = outURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        if let audioMix {
            exporter.audioMix = audioMix
        }

        await exporter.export()

        if exporter.status == .completed {
            return outURL
        } else {
            throw ExportError.exportFailed(exporter.error?.localizedDescription ?? "Export failed.")
        }
    }

    func saveMP4ToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExportError.exportFailed("Photos permission denied. Enable it in Settings.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
