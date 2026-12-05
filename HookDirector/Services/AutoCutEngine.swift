import Foundation
import AVFoundation
import Photos

/// Powers HookDirector's two 10x creator workflows in crisp 1080p social-ready quality:
/// 1. Zero-Stumble "Keep Rolling, Say 'Again'" Auto-Cut: removes stumbled attempts, trigger words, and dead air.
/// 2. 3-Hook Rapid-Fire UGC Pack: stitches 3 distinct hooks + 1 body into 3 separate, loudness-normalized MP4s.
final class AutoCutEngine {
    struct ClipSpec {
        let label: String
        let url: URL
        let transcript: String
        let firstWordDelay: Double?
        let lastWordEnd: Double?
        let avgRMSDB: Float?
    }

    struct ZeroStumbleResult {
        let outputURL: URL
        let stumblesRemoved: Int
        let finalDurationSeconds: Double
    }

    // MARK: - 1. Zero-Stumble "Say 'Again'" Auto-Cut

    func buildZeroStumbleCut(
        sourceURL: URL,
        spokenWords: [SpokenWord],
        avgRMSDB: Float?,
        destinationURL: URL
    ) async throws -> ZeroStumbleResult {
        let asset = AVURLAsset(url: sourceURL)
        let totalDur = CMTimeGetSeconds(try await asset.load(.duration))
        guard totalDur > 0.4 else {
            return ZeroStumbleResult(outputURL: sourceURL, stumblesRemoved: 0, finalDurationSeconds: totalDur)
        }

        let (keepRanges, stumblesRemoved) = computeCleanKeepRanges(
            words: spokenWords,
            totalDuration: totalDur
        )

        guard !keepRanges.isEmpty else {
            return ZeroStumbleResult(outputURL: sourceURL, stumblesRemoved: 0, finalDurationSeconds: totalDur)
        }

        let composition = AVMutableComposition()
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let srcVideo = videoTracks.first,
              let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return ZeroStumbleResult(outputURL: sourceURL, stumblesRemoved: 0, finalDurationSeconds: totalDur)
        }
        compVideo.preferredTransform = try await srcVideo.load(.preferredTransform)

        let compAudio = audioTracks.first.flatMap { _ in
            composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        }

        var cursor = CMTime.zero
        for range in keepRanges {
            let cmRange = CMTimeRange(
                start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                duration: CMTime(seconds: max(0.15, range.upperBound - range.lowerBound), preferredTimescale: 600)
            )
            try compVideo.insertTimeRange(cmRange, of: srcVideo, at: cursor)
            if let srcAudio = audioTracks.first, let compAudio {
                try compAudio.insertTimeRange(cmRange, of: srcAudio, at: cursor)
            }
            cursor = CMTimeAdd(cursor, cmRange.duration)
        }

        let audioMix = makeLoudnessMix(track: compAudio, measuredRMS: avgRMSDB)
        try await export1080pMP4(composition: composition, audioMix: audioMix, to: destinationURL)

        return ZeroStumbleResult(
            outputURL: destinationURL,
            stumblesRemoved: stumblesRemoved,
            finalDurationSeconds: CMTimeGetSeconds(cursor)
        )
    }

    /// Splits spoken words into natural clauses; whenever the creator says "again" / "redo" / "retake",
    /// drops the stumbled clause immediately before it and removes awkward >0.75s silences.
    private func computeCleanKeepRanges(
        words: [SpokenWord],
        totalDuration: Double
    ) -> ([ClosedRange<Double>], Int) {
        guard !words.isEmpty else {
            return ([0.0...totalDuration], 0)
        }

        var clauses: [[SpokenWord]] = []
        var currentClause: [SpokenWord] = []
        var stumblesRemoved = 0

        for word in words {
            let clean = word.text.lowercased().trimmingCharacters(in: .punctuationCharacters)

            if SpeechCoachEngine.retakeTriggerWords.contains(clean) {
                // Drop the stumbled attempt right before "again"/"redo"
                if !currentClause.isEmpty {
                    currentClause.removeAll()
                    stumblesRemoved += 1
                } else if !clauses.isEmpty {
                    clauses.removeLast()
                    stumblesRemoved += 1
                }
                continue
            }

            if let prev = currentClause.last, (word.startTime - prev.endTime) > 0.75 {
                clauses.append(currentClause)
                currentClause = [word]
            } else {
                currentClause.append(word)
            }
        }

        if !currentClause.isEmpty {
            clauses.append(currentClause)
        }

        guard !clauses.isEmpty else {
            return ([0.0...totalDuration], stumblesRemoved)
        }

        // Convert surviving clean clauses into tight time ranges with 0.10s natural breathing padding
        var ranges: [ClosedRange<Double>] = []
        for clause in clauses {
            guard let first = clause.first, let last = clause.last else { continue }
            let start = max(0, first.startTime - 0.10)
            let end = min(totalDuration, last.endTime + 0.16)
            if end - start >= 0.18 {
                if let prev = ranges.last, start <= prev.upperBound + 0.12 {
                    ranges[ranges.count - 1] = prev.lowerBound...max(prev.upperBound, end)
                } else {
                    ranges.append(start...end)
                }
            }
        }

        return (ranges, stumblesRemoved)
    }

    // MARK: - 2. 3-Hook Rapid-Fire UGC Pack Stitcher

    func buildThreeHookUGCPack(hooks: [ClipSpec], body: ClipSpec) async throws -> UGCPackResult {
        var variations: [UGCVariation] = []
        let bodyAsset = AVURLAsset(url: body.url)
        let bodyRange = try await tightRange(for: bodyAsset, firstWord: body.firstWordDelay, lastWord: body.lastWordEnd)

        for (index, hook) in hooks.enumerated() {
            let hookAsset = AVURLAsset(url: hook.url)
            let hookRange = try await tightRange(for: hookAsset, firstWord: hook.firstWordDelay, lastWord: hook.lastWordEnd)

            let composition = AVMutableComposition()
            guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                continue
            }
            let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)

            // Insert Hook
            if let hVideo = try await hookAsset.loadTracks(withMediaType: .video).first {
                try compVideo.insertTimeRange(hookRange, of: hVideo, at: .zero)
                compVideo.preferredTransform = try await hVideo.load(.preferredTransform)
            }
            if let hAudio = try await hookAsset.loadTracks(withMediaType: .audio).first, let compAudio {
                try compAudio.insertTimeRange(hookRange, of: hAudio, at: .zero)
            }

            // Insert Body immediately after Hook
            let insertAt = hookRange.duration
            if let bVideo = try await bodyAsset.loadTracks(withMediaType: .video).first {
                try compVideo.insertTimeRange(bodyRange, of: bVideo, at: insertAt)
            }
            if let bAudio = try await bodyAsset.loadTracks(withMediaType: .audio).first, let compAudio {
                try compAudio.insertTimeRange(bodyRange, of: bAudio, at: insertAt)
            }

            let outURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("HookDirector_UGC_Var\(index + 1)_\(UUID().uuidString.prefix(5)).mp4")
            let audioMix = makeLoudnessMix(track: compAudio, measuredRMS: hook.avgRMSDB ?? body.avgRMSDB)
            try await export1080pMP4(composition: composition, audioMix: audioMix, to: outURL)

            variations.append(UGCVariation(
                label: "Variation \(index + 1) (\(hook.label))",
                hookTranscript: hook.transcript.isEmpty ? hook.label : hook.transcript,
                videoURL: outURL
            ))
        }

        return UGCPackResult(variations: variations)
    }

    func saveAllToPhotos(_ variations: [UGCVariation]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "HookDirector", code: 403, userInfo: [NSLocalizedDescriptionKey: "Photos permission denied. Enable it in Settings."])
        }
        try await PHPhotoLibrary.shared().performChanges {
            for item in variations {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: item.videoURL)
            }
        }
    }

    // MARK: - Helpers

    private func tightRange(for asset: AVURLAsset, firstWord: Double?, lastWord: Double?) async throws -> CMTimeRange {
        let total = CMTimeGetSeconds(try await asset.load(.duration))
        let start = (firstWord ?? 0) > 0.22 ? max(0, min((firstWord ?? 0) - 0.10, total - 0.4)) : 0
        let end: Double
        if let lw = lastWord, lw > start + 0.4, lw + 0.22 < total {
            end = min(total, lw + 0.22)
        } else {
            end = total
        }
        return CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: max(0.35, end - start), preferredTimescale: 600)
        )
    }

    private func makeLoudnessMix(track: AVMutableCompositionTrack?, measuredRMS: Float?) -> AVMutableAudioMix? {
        guard let track else { return nil }
        let rms = measuredRMS ?? -22.0
        let gainDB = max(0, min(8.0, -14.0 - rms))
        guard gainDB > 0.8 else { return nil }
        let linear = min(2.5, pow(10.0, gainDB / 20.0))
        let params = AVMutableAudioMixInputParameters(track: track)
        params.setVolume(linear, at: .zero)
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    private func export1080pMP4(composition: AVMutableComposition, audioMix: AVMutableAudioMix?, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1920x1080)
                ?? AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw NSError(domain: "HookDirector", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unable to create 1080p exporter."])
        }
        exporter.outputURL = url
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        if let audioMix { exporter.audioMix = audioMix }

        await exporter.export()
        if exporter.status != .completed {
            throw exporter.error ?? NSError(domain: "HookDirector", code: 500, userInfo: [NSLocalizedDescriptionKey: "1080p MP4 export failed."])
        }
    }
}
