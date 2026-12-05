import Foundation
import SoundAnalysis
import AVFoundation
import CoreMedia
import Combine

/// Uses Apple's built-in Neural Engine audio classifier (SNClassifySoundRequest)
/// to identify real-world studio hazards in real time: AC/fan hum, traffic, sirens,
/// barking dogs, and copyrighted background music.
final class SoundIntelligenceEngine: NSObject, ObservableObject {
    @Published var detectedHazard: DirectorCue? = nil
    @Published var detectedEnvironmentLabel: String = "Clean Studio"

    private let analysisQueue = DispatchQueue(label: "com.hookdirector.soundanalysis", qos: .utility)
    private var streamAnalyzer: SNAudioStreamAnalyzer?
    private var currentSampleRate: Double = 0
    private var framePosition: AVAudioFramePosition = 0
    private var isConfigured = false

    private let hazardMap: [String: (label: String, message: String, icon: String, severity: CoachingSeverity)] = [
        "music": ("Background Music", "Background music detected — Reels copyright risk!", "music.note.list", .warning),
        "singing": ("Background Music", "Background music/vocals detected — pause playback", "music.note", .warning),
        "siren": ("Siren", "Siren detected outside — hold take for 5 seconds", "light.beacon.max.fill", .warning),
        "emergency_vehicle": ("Siren", "Emergency siren detected — pause take", "light.beacon.max.fill", .warning),
        "dog": ("Dog Barking", "Dog barking detected in background", "pawprint.fill", .warning),
        "bark": ("Dog Barking", "Dog barking detected in background", "pawprint.fill", .warning),
        "traffic_noise": ("Traffic Noise", "Traffic noise detected — close window or move closer to mic", "car.fill", .tip),
        "motor_vehicle_road": ("Traffic Noise", "Road noise detected — move closer to your mic", "car.fill", .tip),
        "air_conditioning": ("AC / Fan Hum", "AC or fan hum detected — switch off for crisp voice", "fan.fill", .tip),
        "mechanical_fan": ("AC / Fan Hum", "Fan hum detected — turn off fan for studio audio", "fan.fill", .tip),
        "typing": ("Keyboard Noise", "Keyboard/tapping noise detected in background", "keyboard", .tip)
    ]

    func processAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee else {
            return
        }

        analysisQueue.async { [weak self] in
            guard let self else { return }

            if !self.isConfigured || abs(self.currentSampleRate - asbd.mSampleRate) > 1.0 {
                self.configureAnalyzer(asbd: asbd)
            }

            guard let analyzer = self.streamAnalyzer,
                  let pcmBuffer = self.makePCMBuffer(from: sampleBuffer, asbd: asbd) else {
                return
            }

            analyzer.analyze(pcmBuffer, atAudioFramePosition: self.framePosition)
            self.framePosition += AVAudioFramePosition(pcmBuffer.frameLength)
        }
    }

    private func configureAnalyzer(asbd: AudioStreamBasicDescription) {
        var mutableASBD = asbd
        guard let format = AVAudioFormat(streamDescription: &mutableASBD) else { return }

        let analyzer = SNAudioStreamAnalyzer(format: format)
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTimeMakeWithSeconds(1.5, preferredTimescale: 48000)
            request.overlapFactor = 0.5
            try analyzer.add(request, withObserver: self)
            self.streamAnalyzer = analyzer
            self.currentSampleRate = asbd.mSampleRate
            self.framePosition = 0
            self.isConfigured = true
        } catch {
            self.isConfigured = false
        }
    }

    private func makePCMBuffer(from sampleBuffer: CMSampleBuffer, asbd: AudioStreamBasicDescription) -> AVAudioPCMBuffer? {
        var mutableASBD = asbd
        guard let format = AVAudioFormat(streamDescription: &mutableASBD) else { return nil }
        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numSamples > 0,
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(numSamples)) else {
            return nil
        }
        pcmBuffer.frameLength = AVAudioFrameCount(numSamples)

        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(numSamples),
            into: pcmBuffer.mutableAudioBufferList
        )
        return status == noErr ? pcmBuffer : nil
    }
}

extension SoundIntelligenceEngine: SNResultsObserving {
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let classificationResult = result as? SNClassificationResult else { return }

        // Check top classifications with high confidence (> 0.52)
        let topMatches = classificationResult.classifications.prefix(5)
        for match in topMatches where match.confidence >= 0.52 {
            if let hazard = hazardMap[match.identifier] {
                let cue = DirectorCue(
                    id: "sound-\(match.identifier)",
                    message: hazard.message,
                    icon: hazard.icon,
                    severity: hazard.severity,
                    category: .audio
                )
                DispatchQueue.main.async { [weak self] in
                    self?.detectedEnvironmentLabel = hazard.label
                    self?.detectedHazard = cue
                }
                return
            }
        }

        // Clear hazard when environment returns clean
        DispatchQueue.main.async { [weak self] in
            if self?.detectedHazard != nil {
                self?.detectedHazard = nil
                self?.detectedEnvironmentLabel = "Clean Studio"
            }
        }
    }
}
