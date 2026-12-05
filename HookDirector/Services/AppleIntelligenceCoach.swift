import Foundation
import NaturalLanguage

#if canImport(FoundationModels)
import FoundationModels
#endif

struct AICoachOutput {
    let archetype: String
    let directorNotes: [String]
    let hookRewrites: [String]
    let usedAppleIntelligence: Bool
}

struct GeneratedHookPack: Identifiable {
    let id = UUID()
    let hooks: [GeneratedHookIdea]
    let onScreenCaptionHook: String
    let usedAppleIntelligence: Bool
}

struct GeneratedHookIdea: Identifiable {
    let id = UUID()
    let style: String
    let hookLine: String
    let deliveryTip: String
}

struct MultiTakeVerdict {
    let winningTakeIndex: Int
    let headline: String
    let rationale: String
    let usedAppleIntelligence: Bool
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct AppleAIViralCritique {
    @Guide(description: "Short 2-3 word label of the hook style used, e.g. Contrarian, Curiosity Gap, Direct Callout, Slow Intro")
    var archetype: String

    @Guide(description: "3 concise, blunt, actionable director notes explaining why viewers would stay or scroll past in the first 3 seconds")
    var directorNotes: [String]

    @Guide(description: "3 punchy, scroll-stopping Instagram Reels talking-head hook rewrites (each under 16 words) on the same topic")
    var hookRewrites: [String]
}

@available(iOS 26.0, *)
@Generable
private struct AppleAIGeneratedHookItem {
    @Guide(description: "Hook style name, e.g. Contrarian, Warning, Curiosity Gap, Specific Proof, Direct Callout")
    var style: String

    @Guide(description: "Spoken opening hook line under 16 words designed for a 0-3 second talking-head Instagram Reel")
    var hookLine: String

    @Guide(description: "One-line physical/vocal delivery cue for the camera (e.g. lean in, drop tone, pause 0.3s before last word)")
    var deliveryTip: String
}

@available(iOS 26.0, *)
@Generable
private struct AppleAIGeneratedHookPack {
    @Guide(description: "5 distinct, scroll-stopping Instagram Reels spoken hooks tailored to the creator's exact topic and audience")
    var hooks: [AppleAIGeneratedHookItem]

    @Guide(description: "A bold 4-to-6 word on-screen text headline to put over the first 3 seconds of the Reel")
    var onScreenCaptionHook: String
}

@available(iOS 26.0, *)
@Generable
private struct AppleAIMultiTakeVerdict {
    @Guide(description: "1-based index of the strongest take to post on Instagram Reels")
    var winningTakeNumber: Int

    @Guide(description: "Short punchy 5-word verdict headline")
    var headline: String

    @Guide(description: "2-3 sentences comparing the takes and explaining specifically why the winning take will hold higher 3-second retention")
    var rationale: String
}
#endif

final class AppleIntelligenceCoach {
    static var isAppleIntelligenceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return true
            }
        }
        #endif
        return false
    }

    static var statusDescription: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return "Apple Intelligence Active (On-Device Neural Engine)"
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled:
                    return "Turn on Apple Intelligence in Settings"
                case .modelNotReady:
                    return "Apple Intelligence Model Downloading..."
                case .deviceNotEligible:
                    return "Requires iPhone 15 Pro / 16 / 17 / 18"
                @unknown default:
                    return "Apple Intelligence Unavailable"
                }
            @unknown default:
                return "Apple Intelligence Unavailable"
            }
        }
        #endif
        return "Requires iOS 26 + iPhone 15 Pro / 16 / 17 / 18"
    }

    // MARK: - 1. Post-Take Viral Hook Critique & Rewrites

    func generateCoaching(
        hookTranscript: String,
        fullTranscript: String,
        telemetry: TakeTelemetry,
        baseArchetype: String,
        baseNotes: [String],
        styleProfile: CreatorStyleProfile = .load(),
        provenWinners: [String] = []
    ) async -> AICoachOutput {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability,
               !hookTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                do {
                    let styleExamples = (styleProfile.referenceHooks + provenWinners).prefix(4).map { "- \"\($0)\"" }.joined(separator: "\n")
                    let instructions = """
                    You are an elite short-form creative director coaching a creator in a \(styleProfile.vibe.rawValue) style.
                    CRITICAL RULE: NEVER write generic AI-guru clichés like "Stop doing X — steal my 3-step framework" or "Unlock your potential".
                    Write like a real, sharp human speaking naturally to a friend on camera. Short, spoken-word phrasing only.
                    """
                    let session = LanguageModelSession(instructions: instructions)
                    let gesturePct = telemetry.totalFramesAnalyzed > 0
                        ? Int((Double(telemetry.gestureActiveFrames) / Double(telemetry.totalFramesAnalyzed)) * 100)
                        : 0
                    let prompt = """
                    Analyze this talking-head take:
                    - First 3.5s Hook: "\(hookTranscript)"
                    - Full Transcript: "\(fullTranscript.prefix(600))"
                    - Speaking Pace: \(Int(telemetry.wordsPerMinute)) WPM
                    - Time to first word: \(String(format: "%.2f", telemetry.firstWordDelaySeconds ?? 0))s
                    - Lens Eye Contact Lock: \(Int(telemetry.eyeContactRatio * 100))%
                    - Facial Microexpression Vitality: \(Int(telemetry.avgMicroexpressionEnergy * 100))%
                    - Enunciation Clarity: \(Int(telemetry.avgEnunciationConfidence * 100))%
                    - Hand Gesture Activity: \(gesturePct)%
                    - Filler Words: \(telemetry.fillerWordCount)
                    \(styleExamples.isEmpty ? "" : "\nCreator's real voice & past winning hooks to match:\n\(styleExamples)")

                    Give 3 blunt director notes and 3 natural, human-sounding hook rewrites (under 15 words each) in the creator's exact voice.
                    """
                    let response = try await session.respond(to: prompt, generating: AppleAIViralCritique.self)
                    let content = response.content
                    if !content.hookRewrites.isEmpty {
                        return AICoachOutput(
                            archetype: content.archetype,
                            directorNotes: Array(content.directorNotes.prefix(4)),
                            hookRewrites: Array(content.hookRewrites.prefix(3)),
                            usedAppleIntelligence: true
                        )
                    }
                } catch {}
            }
        }
        #endif

        let topic = extractCoreTopic(from: fullTranscript.isEmpty ? hookTranscript : fullTranscript)
        let rewrites = synthesizeOfflineRewrites(topic: topic, hook: hookTranscript)
        return AICoachOutput(
            archetype: baseArchetype,
            directorNotes: baseNotes,
            hookRewrites: rewrites,
            usedAppleIntelligence: false
        )
    }

    // MARK: - 2. Pre-Record On-Device Viral Hook Generator (Voice-DNA Conditioned)

    func generateCustomHooks(
        topic: String,
        audience: String,
        styleProfile: CreatorStyleProfile = .load(),
        provenWinners: [String] = []
    ) async -> GeneratedHookPack {
        let cleanTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAudience = audience.trimmingCharacters(in: .whitespacesAndNewlines)

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability, !cleanTopic.isEmpty {
                do {
                    let styleExamples = (styleProfile.referenceHooks + provenWinners).prefix(4).map { "- \"\($0)\"" }.joined(separator: "\n")
                    let instructions = """
                    You are a real, modern short-form creative director writing spoken hooks in a \(styleProfile.vibe.rawValue) tone.
                    NEVER sound like an AI or a fake guru. Zero cliché phrases like "steal my 3-step framework", "nobody talks about this", or "game changer".
                    Every hook must sound like an authentic human mid-conversation, under 15 words, starting directly on tension or specificity.
                    """
                    let session = LanguageModelSession(instructions: instructions)
                    let prompt = """
                    Spoken Idea: \(cleanTopic)
                    \(cleanAudience.isEmpty ? "" : "Audience: \(cleanAudience)")
                    \(styleExamples.isEmpty ? "" : "\nMatch the rhythm & tone of these real winning hooks:\n\(styleExamples)")

                    Generate 5 natural spoken hooks (Direct Observation, Contrarian, Personal Story, Specific Mistake, Casual Callout) + a short camera delivery cue + a 4-word on-screen headline.
                    """
                    let response = try await session.respond(to: prompt, generating: AppleAIGeneratedHookPack.self)
                    let pack = response.content
                    if !pack.hooks.isEmpty {
                        return GeneratedHookPack(
                            hooks: pack.hooks.prefix(5).map {
                                GeneratedHookIdea(style: $0.style, hookLine: $0.hookLine, deliveryTip: $0.deliveryTip)
                            },
                            onScreenCaptionHook: pack.onScreenCaptionHook,
                            usedAppleIntelligence: true
                        )
                    }
                } catch {}
            }
        }
        #endif

        let t = cleanTopic.isEmpty ? "this" : cleanTopic
        return GeneratedHookPack(
            hooks: [
                GeneratedHookIdea(style: "Direct Observation", hookLine: "I tried fixing \(t) the normal way and wasted three weeks — here is what worked.", deliveryTip: "Start mid-breath like you're telling a friend across the table."),
                GeneratedHookIdea(style: "Contrarian", hookLine: "Honestly, almost everything people tell you about \(t) is backwards.", deliveryTip: "Keep your tone calm and matter-of-fact — no shouting."),
                GeneratedHookIdea(style: "Specific Mistake", hookLine: "If \(t) feels way harder than it should, it's probably this one thing.", deliveryTip: "Pause 0.3 seconds before 'this one thing'."),
                GeneratedHookIdea(style: "Personal Story", hookLine: "Something weird happened the second I changed how I handle \(t).", deliveryTip: "Lean in slightly with relaxed shoulders."),
                GeneratedHookIdea(style: "Casual Callout", hookLine: "Quick test if you're dealing with \(t) right now — check this first.", deliveryTip: "Hold natural eye contact on the top lens dot.")
            ],
            onScreenCaptionHook: "THE REAL FIX",
            usedAppleIntelligence: false
        )
    }

    // MARK: - 3. Multi-Take AI Director Best-Take Comparison

    func compareTakes(_ takes: [HookScoreReport]) async -> MultiTakeVerdict? {
        guard takes.count >= 2 else { return nil }
        let subset = Array(takes.prefix(5))

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                do {
                    let instructions = """
                    You are a ruthless viral Reels executive producer deciding which single take to publish.
                    Prioritize 0-3s hook punch, zero dead air, strong eye contact, and natural energy.
                    """
                    let session = LanguageModelSession(instructions: instructions)
                    let summary = subset.enumerated().map { idx, t in
                        """
                        Take \(idx + 1): Score \(t.totalScore)/100 | WPM: \(t.wordsPerMinute) | Start Delay: \(String(format: "%.2f", t.firstWordDelaySeconds ?? 0))s | Archetype: \(t.detectedArchetype) | Hook: "\(t.hookTranscript)"
                        """
                    }.joined(separator: "\n")

                    let prompt = "Compare these takes and pick the single best take to post on Instagram Reels:\n\(summary)"
                    let response = try await session.respond(to: prompt, generating: AppleAIMultiTakeVerdict.self)
                    let v = response.content
                    let clampedIdx = max(0, min(subset.count - 1, v.winningTakeNumber - 1))
                    return MultiTakeVerdict(
                        winningTakeIndex: clampedIdx,
                        headline: v.headline,
                        rationale: v.rationale,
                        usedAppleIntelligence: true
                    )
                } catch {}
            }
        }
        #endif

        if let best = subset.enumerated().max(by: { $0.element.totalScore < $1.element.totalScore }) {
            return MultiTakeVerdict(
                winningTakeIndex: best.offset,
                headline: "Take #\(best.offset + 1) Wins (\(best.element.totalScore)/100)",
                rationale: "Highest combined viral retention score with \(best.element.detectedArchetype) opening and \(best.element.wordsPerMinute) WPM pacing.",
                usedAppleIntelligence: false
            )
        }
        return nil
    }

    // MARK: - Offline NaturalLanguage Helpers

    private func extractCoreTopic(from text: String) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "your Reels" }

        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = cleaned

        var nouns: [String] = []
        let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .omitOther]
        tagger.enumerateTags(in: cleaned.startIndex..<cleaned.endIndex, unit: .word, scheme: .lexicalClass, options: options) { tag, range in
            if tag == .noun {
                let word = String(cleaned[range]).lowercased()
                let stopWords: Set<String> = ["guys", "video", "thing", "stuff", "today", "people", "way", "time", "lot", "kind"]
                if word.count >= 3 && !stopWords.contains(word) && !nouns.contains(word) {
                    nouns.append(word)
                }
            }
            return nouns.count < 2
        }

        if nouns.count >= 2 {
            return "\(nouns[0]) and \(nouns[1])"
        } else if let first = nouns.first {
            return first
        }
        return "this strategy"
    }

    private func synthesizeOfflineRewrites(topic: String, hook: String) -> [String] {
        if hook.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [
                "Stop scrolling — this 15-second fix will double your next Reel's watch time.",
                "Most business owners get this backwards — here is what actually converts.",
                "Nobody talks about this, but your first 3 seconds decide 80% of your views."
            ]
        }

        return [
            "Stop getting \(topic) wrong — this one shift fixes it in 15 seconds.",
            "Nobody talks about this, but most people lose results with \(topic) for one simple reason.",
            "If you're struggling with \(topic), steal the exact 3-step fix I use every day."
        ]
    }
}
