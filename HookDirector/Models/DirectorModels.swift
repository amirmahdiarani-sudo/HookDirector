import Foundation
import CoreGraphics

// MARK: - Shoot Modes (The 3 Core Creator Workflows)

enum ShootMode: String, CaseIterable, Identifiable {
    case single = "Single"
    case zeroStumble = "Zero-Stumble"
    case threeHookUGC = "3-Hook UGC"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .single: return "Clean 1-take shoot"
        case .zeroStumble: return "Keep rolling — say \"again\" on any stumble"
        case .threeHookUGC: return "3 hooks + 1 body → 3 ready videos"
        }
    }
}

enum UGCStep: Int, CaseIterable {
    case hookA = 0
    case hookB = 1
    case hookC = 2
    case body = 3

    var title: String {
        switch self {
        case .hookA: return "Hook 1 of 3"
        case .hookB: return "Hook 2 of 3"
        case .hookC: return "Hook 3 of 3"
        case .body: return "Main Body"
        }
    }

    var hint: String {
        switch self {
        case .hookA: return "Deliver your 1st opening hook (3–5s)"
        case .hookB: return "Try a bolder or contrarian angle (3–5s)"
        case .hookC: return "Try a curiosity or story angle (3–5s)"
        case .body: return "Deliver the main body & CTA once"
        }
    }
}

// MARK: - Word-Level Speech Timestamps (Powers Zero-Stumble Auto-Cut)

struct SpokenWord: Codable, Equatable {
    let text: String
    let startTime: Double
    let endTime: Double
    let confidence: Double
}

// MARK: - Creator Voice & Style DNA (Kills Generic AI-Guru Hooks)

enum CreatorVibe: String, CaseIterable, Codable, Identifiable {
    case conversational = "Raw & Conversational"
    case bluntFounder = "Blunt Founder"
    case calmExpert = "Calm Authority"
    case ugcNatural = "Natural UGC Friend"

    var id: String { rawValue }
}

struct CreatorStyleProfile: Codable, Equatable {
    var vibe: CreatorVibe = .conversational
    var referenceHooks: [String] = []
    var nicheNote: String = ""

    private static let storageKey = "com.hookdirector.creatorStyleProfile.v1"

    static func load() -> CreatorStyleProfile {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CreatorStyleProfile.self, from: data) else {
            return CreatorStyleProfile()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - Coaching Severity & Cues

enum CoachingSeverity: Int, Comparable, Codable {
    case good = 0
    case tip = 1
    case warning = 2
    case critical = 3

    static func < (lhs: CoachingSeverity, rhs: CoachingSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct DirectorCue: Equatable, Identifiable {
    let id: String
    let message: String
    let icon: String
    let severity: CoachingSeverity
    let category: CueCategory

    enum CueCategory: String {
        case audio
        case framing
        case lighting
        case eyeContact
        case pacing
        case hardware
    }
}

enum EdgeLightCue: Equatable {
    case lockedGreen
    case nudgeLeft
    case nudgeRight
    case nudgeTop
    case nudgeBottom
    case warningAmber
    case criticalRed
}

// MARK: - Camera Settings

enum CountdownDuration: Int, CaseIterable, Identifiable {
    case off = 0
    case three = 3
    case five = 5

    var id: Int { rawValue }
    var label: String { rawValue == 0 ? "Off" : "\(rawValue)s" }
}

enum VideoResolutionMode: String, CaseIterable, Identifiable {
    case hd1080 = "1080p"
    case uhd4K = "4K"

    var id: String { rawValue }
}

// MARK: - Studio Hardware & Environment Diagnostics

enum MicSourceType: String, Codable {
    case externalWired = "External Wired Mic"
    case externalWireless = "Wireless / Bluetooth Mic"
    case builtIn = "Built-in iPhone Mic"
    case unavailable = "No Mic Detected"

    var isExternal: Bool {
        self == .externalWired || self == .externalWireless
    }

    var icon: String {
        switch self {
        case .externalWired: return "mic.badge.plus"
        case .externalWireless: return "airpodspro"
        case .builtIn: return "iphone.gen3"
        case .unavailable: return "mic.slash.fill"
        }
    }
}

struct DiagnosticItem: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let severity: CoachingSeverity
}

struct AudioMetrics: Equatable {
    var rmsDB: Float = -60
    var peakDB: Float = -60
    var noiseFloorDB: Float = -55
    var isClipping: Bool = false
    var isDeadSignal: Bool = false
    var micSource: MicSourceType = .builtIn
    var micPortName: String = "iPhone Microphone"
    var normalizedLevel: Double = 0.0
}

// MARK: - Vision & ARKit Framing State

struct FramingState: Equatable {
    var faceDetected: Bool = false
    var faceCenter: CGPoint = CGPoint(x: 0.5, y: 0.34)
    var eyeMidpoint: CGPoint = CGPoint(x: 0.5, y: 0.32)
    var faceBounds: CGRect = .zero
    var faceHeightRatio: CGFloat = 0
    var horizontalOffset: CGFloat = 0
    var verticalOffset: CGFloat = 0
    var rollDegrees: Double = 0
    var yawDegrees: Double = 0
    var stabilityScore: Double = 1.0
    var faceBrightness: Double = 0.5
    var backgroundBrightness: Double = 0.5
    var isBacklit: Bool = false
    var faceCaptureQuality: Double = 0.75
    var isLockedIn: Bool = false
    var isLookingAtLens: Bool = true
    var handGestureActive: Bool = false
    var shoulderTiltDegrees: Double = 0
    var microexpressionEnergy: Double = 0.65
    var lipArticulation: Double = 0.5
    var warmthScore: Double = 0.3
    var edgeLightDirection: EdgeLightCue = .lockedGreen
    var trueDepthDistanceCM: Int? = nil
    var isTrueDepthActive: Bool = false
    var activeCue: DirectorCue?
}

// MARK: - Recording Session Telemetry

struct TakeTelemetry {
    var durationSeconds: Double = 0
    var totalFramesAnalyzed: Int = 0
    var lockedInFrames: Int = 0
    var eyeContactFrames: Int = 0
    var gestureActiveFrames: Int = 0
    var avgMicroexpressionEnergy: Double = 0.65
    var avgLipArticulation: Double = 0.55
    var avgWarmthScore: Double = 0.35
    var avgStability: Double = 0.85
    var avgFaceQuality: Double = 0.75
    var clippingEvents: Int = 0
    var avgRMSDB: Float = -22
    var rmsStdDev: Float = 6.5
    var pitchModulationScore: Double = 0.7
    var avgNoiseFloorDB: Float = -52
    var micSource: MicSourceType = .builtIn
    var firstWordDelaySeconds: Double? = nil
    var lastWordEndSeconds: Double? = nil
    var avgEnunciationConfidence: Double = 0.85
    var fullTranscript: String = ""
    var hookTranscript: String = ""
    var spokenWords: [SpokenWord] = []
    var wordsPerMinute: Double = 0
    var fillerWordCount: Int = 0
    var detectedFillers: [String] = []
    var videoURL: URL? = nil
    var shootMode: ShootMode = .single

    var framingLockRatio: Double {
        guard totalFramesAnalyzed > 0 else { return 0.7 }
        return Double(lockedInFrames) / Double(totalFramesAnalyzed)
    }

    var eyeContactRatio: Double {
        guard totalFramesAnalyzed > 0 else { return 0.7 }
        return Double(eyeContactFrames) / Double(totalFramesAnalyzed)
    }
}

// MARK: - Real-World Performance Calibration Log

struct RealPerformanceLog: Codable, Equatable {
    var views: Int?
    var threeSecondHoldPercent: Int?
    var isProvenWinner: Bool
}

// MARK: - Viral Hook Score Report

struct ScoreDimension: Identifiable, Equatable, Codable {
    let id: String
    let name: String
    let score: Int
    let maxScore: Int
    let feedback: String
    let icon: String

    var ratio: Double {
        maxScore > 0 ? Double(score) / Double(maxScore) : 0
    }
}

struct HookScoreReport: Identifiable, Equatable, Codable {
    let id: UUID
    let createdAt: Date
    let totalScore: Int
    let gradeTitle: String
    let gradeSubtitle: String
    let hookTranscript: String
    let fullTranscript: String
    let detectedArchetype: String
    let dimensions: [ScoreDimension]
    let directorNotes: [String]
    let hookRewrites: [String]
    let poweredByAppleIntelligence: Bool
    let videoFileName: String?
    let durationSeconds: Double
    let wordsPerMinute: Int
    let firstWordDelaySeconds: Double?
    let lastWordEndSeconds: Double?
    let avgRMSDB: Float?
    let stumblesRemovedCount: Int
    var realPerformance: RealPerformanceLog?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        totalScore: Int,
        gradeTitle: String,
        gradeSubtitle: String,
        hookTranscript: String,
        fullTranscript: String,
        detectedArchetype: String,
        dimensions: [ScoreDimension],
        directorNotes: [String],
        hookRewrites: [String],
        poweredByAppleIntelligence: Bool,
        videoFileName: String?,
        durationSeconds: Double,
        wordsPerMinute: Int,
        firstWordDelaySeconds: Double?,
        lastWordEndSeconds: Double? = nil,
        avgRMSDB: Float? = nil,
        stumblesRemovedCount: Int = 0,
        realPerformance: RealPerformanceLog? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.totalScore = totalScore
        self.gradeTitle = gradeTitle
        self.gradeSubtitle = gradeSubtitle
        self.hookTranscript = hookTranscript
        self.fullTranscript = fullTranscript
        self.detectedArchetype = detectedArchetype
        self.dimensions = dimensions
        self.directorNotes = directorNotes
        self.hookRewrites = hookRewrites
        self.poweredByAppleIntelligence = poweredByAppleIntelligence
        self.videoFileName = videoFileName
        self.durationSeconds = durationSeconds
        self.wordsPerMinute = wordsPerMinute
        self.firstWordDelaySeconds = firstWordDelaySeconds
        self.lastWordEndSeconds = lastWordEndSeconds
        self.avgRMSDB = avgRMSDB
        self.stumblesRemovedCount = stumblesRemovedCount
        self.realPerformance = realPerformance
    }

    var resolvedVideoURL: URL? {
        guard let videoFileName else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return docs?.appendingPathComponent("Takes", isDirectory: true).appendingPathComponent(videoFileName)
    }
}

// MARK: - 3-Hook UGC Rapid-Fire Output Pack

struct UGCVariation: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let hookTranscript: String
    let videoURL: URL
}

struct UGCPackResult: Identifiable, Equatable {
    let id = UUID()
    let variations: [UGCVariation]
}

// MARK: - Hook Template Model

struct HookTemplate: Identifiable, Hashable {
    let id = UUID()
    let category: String
    let title: String
    let formula: String
    let example: String
    let whyItWorks: String
}
