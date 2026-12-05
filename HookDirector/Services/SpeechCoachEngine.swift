import Foundation
import Speech
import CoreMedia
import Combine

final class SpeechCoachEngine: ObservableObject {
    @Published var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()
    @Published var liveTranscript: String = ""
    @Published var hookTranscript: String = ""
    @Published var liveWPM: Double = 0
    @Published var fillerCount: Int = 0
    @Published var retakeMarkerCount: Int = 0
    @Published var isListening: Bool = false

    private let speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var recordingStartTime: Date?
    private var firstWordDelay: Double?
    private var lastWordEnd: Double?
    private var avgEnunciationConfidence: Double = 0.85
    private var latestSpokenWords: [SpokenWord] = []
    private var hookCaptured = false
    private var latestTranscript = ""
    private var latestHookTranscript = ""

    static let retakeTriggerWords: Set<String> = ["again", "redo", "retake", "restart"]

    init(locale: Locale = .current) {
        self.speechRecognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    func requestAuthorization() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                self?.authorizationStatus = status
            }
        }
    }

    func startListeningForTake() {
        stopListening()

        recordingStartTime = Date()
        firstWordDelay = nil
        lastWordEnd = nil
        avgEnunciationConfidence = 0.85
        latestSpokenWords = []
        hookCaptured = false
        latestTranscript = ""
        latestHookTranscript = ""

        DispatchQueue.main.async { [weak self] in
            self?.liveTranscript = ""
            self?.hookTranscript = ""
            self?.liveWPM = 0
            self?.fillerCount = 0
            self?.retakeMarkerCount = 0
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable,
              SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }
        recognitionRequest = request

        DispatchQueue.main.async { [weak self] in
            self?.isListening = true
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let result {
                let text = result.bestTranscription.formattedString
                let now = Date()
                let elapsed = self.recordingStartTime.map { now.timeIntervalSince($0) } ?? 0

                if self.firstWordDelay == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Use the first speech segment's timestamp if available, otherwise elapsed time
                    if let firstSegment = result.bestTranscription.segments.first, firstSegment.timestamp > 0 {
                        self.firstWordDelay = firstSegment.timestamp
                    } else {
                        self.firstWordDelay = elapsed
                    }
                }

                // Extract exact first 3.5 seconds of spoken words, last word timestamp, and enunciation confidence
                let segments = result.bestTranscription.segments
                if !segments.isEmpty {
                    let hookWords = segments
                        .filter { $0.timestamp <= 3.6 }
                        .map { $0.substring }
                    let extractedHook = hookWords.joined(separator: " ")
                    if !extractedHook.isEmpty {
                        self.latestHookTranscript = extractedHook
                    }

                    if let lastSeg = segments.last {
                        self.lastWordEnd = lastSeg.timestamp + max(lastSeg.duration, 0.25)
                    }

                    let confidentSegments = segments.filter { $0.confidence > 0 }
                    if !confidentSegments.isEmpty {
                        let sum = confidentSegments.reduce(0.0) { $0 + Double($1.confidence) }
                        self.avgEnunciationConfidence = sum / Double(confidentSegments.count)
                    }

                    // Store exact word-level timestamps for Zero-Stumble Auto-Cut
                    self.latestSpokenWords = segments.map { seg in
                        SpokenWord(
                            text: seg.substring,
                            startTime: seg.timestamp,
                            endTime: seg.timestamp + max(seg.duration, 0.08),
                            confidence: Double(seg.confidence)
                        )
                    }
                    let retakes = self.latestSpokenWords.filter {
                        Self.retakeTriggerWords.contains($0.text.lowercased().trimmingCharacters(in: .punctuationCharacters))
                    }.count
                    DispatchQueue.main.async {
                        self.retakeMarkerCount = retakes
                    }
                } else if elapsed <= 3.8 {
                    self.latestHookTranscript = text
                }

                self.latestTranscript = text

                let words = text.split(whereSeparator: { $0.isWhitespace })
                let wpm = elapsed >= 1.5 ? (Double(words.count) / elapsed) * 60.0 : 0
                let fillers = Self.findFillers(in: text)

                DispatchQueue.main.async {
                    self.liveTranscript = text
                    self.hookTranscript = self.latestHookTranscript
                    self.liveWPM = wpm
                    self.fillerCount = fillers.count
                }
            }

            if error != nil {
                DispatchQueue.main.async {
                    self.isListening = false
                }
            }
        }
    }

    /// Feeds live PCM buffers directly from AVCaptureAudioDataOutput without creating an AVAudioEngine conflict.
    func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        recognitionRequest?.appendAudioSampleBuffer(sampleBuffer)
    }

    func stopListeningAndCollect() -> (
        fullTranscript: String,
        hookTranscript: String,
        spokenWords: [SpokenWord],
        wpm: Double,
        firstWordDelay: Double?,
        lastWordEnd: Double?,
        enunciationConfidence: Double,
        fillers: [String]
    ) {
        recognitionRequest?.endAudio()

        let elapsed = recordingStartTime.map { Date().timeIntervalSince($0) } ?? 1.0
        let finalFull = latestTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalHook: String
        if !latestHookTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalHook = latestHookTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            finalHook = finalFull.split(separator: " ").prefix(12).joined(separator: " ")
        }

        let wordCount = finalFull.split(whereSeparator: { $0.isWhitespace }).count
        let wpm = elapsed > 0.5 ? (Double(wordCount) / elapsed) * 60.0 : 0
        let fillers = Self.findFillers(in: finalFull)
        let delay = firstWordDelay
        let endTime = lastWordEnd
        let enunciation = avgEnunciationConfidence
        let wordsSnapshot = latestSpokenWords

        stopListening()
        return (finalFull, finalHook, wordsSnapshot, wpm, delay, endTime, enunciation, fillers)
    }

    func stopListening() {
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        DispatchQueue.main.async { [weak self] in
            self?.isListening = false
        }
    }

    static func findFillers(in text: String) -> [String] {
        let lower = " " + text.lowercased().replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ".", with: " ") + " "
        var found: [String] = []
        for filler in HookLibrary.fillerWords {
            let needle = " \(filler) "
            var searchRange = lower.startIndex..<lower.endIndex
            while let range = lower.range(of: needle, range: searchRange) {
                found.append(filler)
                searchRange = range.upperBound..<lower.endIndex
            }
        }
        return found
    }
}
