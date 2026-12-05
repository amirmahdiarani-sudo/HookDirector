import Foundation

final class HookScoringEngine {
    private let aiCoach = AppleIntelligenceCoach()

    func evaluate(
        telemetry: TakeTelemetry,
        savedVideoFileName: String?,
        stumblesRemovedCount: Int = 0,
        provenWinners: [String] = []
    ) async -> HookScoreReport {
        let hook = telemetry.hookTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = telemetry.fullTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerHook = hook.lowercased()

        var notes: [String] = []

        // 1. Hook Pattern & Curiosity (0...25)
        let (hookScore, archetype, hookFeedback, hookNote) = scoreHookContent(lowerHook: lowerHook, rawHook: hook)
        if let hookNote { notes.append(hookNote) }

        // 2. 0–3s Dead-Air & Attack Speed (0...15)
        let (attackScore, attackFeedback, attackNote) = scoreAttackSpeed(delay: telemetry.firstWordDelaySeconds, hasTranscript: !hook.isEmpty)
        if let attackNote { notes.append(attackNote) }

        // 3. Eye Contact & Lens Lock (0...15)
        let eyePct = Int(round(telemetry.eyeContactRatio * 100))
        let eyeScore = Int(round(min(1.0, telemetry.eyeContactRatio / 0.88) * 15.0))
        let eyeFeedback: String
        if eyePct >= 82 {
            eyeFeedback = "Strong lens connection (\(eyePct)% locked on camera)."
        } else if eyePct >= 62 {
            eyeFeedback = "Good eye contact (\(eyePct)%), occasionally glanced at screen."
            notes.append("Keep your eyes glued to the top lens beacon — glancing at yourself breaks trust.")
        } else {
            eyeFeedback = "Eye contact drifted (\(eyePct)%). Look at the lens, not preview."
            notes.append("Look directly into the camera lens during your opening 3 seconds.")
        }

        // 4. Composition & Framing Stability (0...15)
        let lockPct = Int(round(telemetry.framingLockRatio * 100))
        let stabilityWeight = min(1.0, max(0.0, telemetry.avgStability))
        let framingComposite = (telemetry.framingLockRatio * 0.72) + (stabilityWeight * 0.28)
        let framingScore = Int(round(min(1.0, framingComposite / 0.88) * 15.0))
        let framingFeedback: String
        if lockPct >= 80 && stabilityWeight >= 0.75 {
            framingFeedback = "Clean Reels upper-third framing (\(lockPct)% centered, steady)."
        } else if stabilityWeight < 0.65 {
            framingFeedback = "Noticeable camera shake — brace elbows or use a tripod."
            notes.append("Stabilize the phone on a tripod so your framing looks studio-grade.")
        } else {
            framingFeedback = "Centered \(lockPct)% of take — tighten chest-up center framing."
            notes.append("Sit squarely in the center crosshair before hitting record.")
        }

        // 5. Audio Clarity & Mic Health (0...10)
        let snr = telemetry.avgRMSDB - telemetry.avgNoiseFloorDB
        var audioRaw: Double = 7.5
        if telemetry.micSource.isExternal { audioRaw += 1.5 }
        if snr >= 18 { audioRaw += 1.0 }
        else if snr < 10 { audioRaw -= 2.5 }
        if telemetry.clippingEvents > 3 { audioRaw -= 3.0 }
        else if telemetry.clippingEvents > 0 { audioRaw -= 1.0 }
        let audioScore = max(1, min(10, Int(round(audioRaw))))
        let audioFeedback: String
        if telemetry.clippingEvents > 2 {
            audioFeedback = "Audio clipped \(telemetry.clippingEvents)x — lower gain or step back slightly."
            notes.append("Your audio peaked during the take — back off the mic 2 inches.")
        } else if snr < 12 {
            audioFeedback = "High room noise floor (\(Int(telemetry.avgNoiseFloorDB)) dB). Move closer to mic."
            notes.append("Room noise competed with your voice — film closer to the mic or use a lavalier.")
        } else {
            audioFeedback = telemetry.micSource.isExternal
                ? "Crisp external mic audio (\(Int(snr)) dB clean signal-to-noise)."
                : "Clean iPhone mic audio (\(Int(snr)) dB signal-to-noise)."
        }

        // 6. Vocal Tone, Energy & Pacing (0...10)
        let wpm = telemetry.wordsPerMinute
        let dynamics = telemetry.rmsStdDev // Good energetic speech has 5.5–11 dB dynamic spread
        var energyRaw: Double = 6.0
        if wpm >= 140 && wpm <= 190 { energyRaw += 2.5 }
        else if wpm >= 120 && wpm <= 210 { energyRaw += 1.0 }
        else if wpm > 0 { energyRaw -= 1.5 }

        if dynamics >= 5.0 { energyRaw += 1.5 }
        else if dynamics < 3.0 { energyRaw -= 1.5 }

        let energyScore = max(2, min(10, Int(round(energyRaw))))
        let energyFeedback: String
        if wpm == 0 {
            energyFeedback = "No speech pace captured — speak clearly into the mic."
        } else if wpm < 125 {
            energyFeedback = "Pace was slow (\(Int(wpm)) WPM). Aim for 150–180 WPM to hold scrollers."
            notes.append("Pick up your tempo by 15–20% and punch key words harder.")
        } else if wpm > 205 {
            energyFeedback = "Slightly rushed (\(Int(wpm)) WPM). Add micro-pauses after your hook."
        } else if dynamics < 3.5 {
            energyFeedback = "Good speed (\(Int(wpm)) WPM), but tone stayed monotone. Emphasize power words."
            notes.append("Vary your vocal tone — lift energy on the hook and drop pitch on the punchline.")
        } else {
            energyFeedback = "Magnetic vocal tone (\(Int(wpm)) WPM) with strong dynamic inflection."
        }

        // 7. Enunciation, Microexpressions & Charisma (0...10)
        let enunciationPct = Int(round(telemetry.avgEnunciationConfidence * 100))
        let microPct = Int(round(telemetry.avgMicroexpressionEnergy * 100))
        let fillerPenalty = min(4.0, Double(telemetry.fillerWordCount) * 1.2)
        let enunciationComponent = telemetry.avgEnunciationConfidence * 5.0
        let microComponent = min(5.0, (telemetry.avgMicroexpressionEnergy * 3.5) + (telemetry.avgLipArticulation * 1.5))
        let performanceScore = max(2, min(10, Int(round(enunciationComponent + microComponent - fillerPenalty))))

        let performanceFeedback: String
        if telemetry.avgEnunciationConfidence < 0.72 {
            performanceFeedback = "Enunciation was soft (\(enunciationPct)% clarity) — articulate consonants crisply."
            notes.append("Over-enunciate your first 6 words slightly — crisp articulation builds instant authority.")
        } else if telemetry.avgMicroexpressionEnergy < 0.42 {
            performanceFeedback = "Face stayed flat/deadpan (\(microPct)% expressiveness). Lift brows & smile subtly on entry."
            notes.append("Wake up your microexpressions — lift your eyebrows on the hook word and soften your eyes.")
        } else if telemetry.fillerWordCount > 0 {
            let uniqueFillers = Array(Set(telemetry.detectedFillers)).prefix(3).joined(separator: ", ")
            performanceFeedback = "Crisp enunciation (\(enunciationPct)%), expressive face (\(microPct)%), \(telemetry.fillerWordCount) filler(s) (\(uniqueFillers))."
            notes.append("Cut filler words (\(uniqueFillers)) — a 0.2s silent beat sounds 10x more confident.")
        } else {
            performanceFeedback = "Sharp enunciation (\(enunciationPct)% clarity) + magnetic microexpressions (\(microPct)%), zero fillers."
        }

        let dimensions = [
            ScoreDimension(id: "hook", name: "Hook Pattern & Curiosity", score: hookScore, maxScore: 25, feedback: hookFeedback, icon: "bolt.fill"),
            ScoreDimension(id: "attack", name: "0–3s Attack Speed", score: attackScore, maxScore: 15, feedback: attackFeedback, icon: "timer"),
            ScoreDimension(id: "eye", name: "Lens Eye Contact", score: eyeScore, maxScore: 15, feedback: eyeFeedback, icon: "eye.fill"),
            ScoreDimension(id: "framing", name: "Framing & Stability", score: framingScore, maxScore: 15, feedback: framingFeedback, icon: "viewfinder"),
            ScoreDimension(id: "audio", name: "Audio & Mic Clarity", score: audioScore, maxScore: 10, feedback: audioFeedback, icon: "waveform"),
            ScoreDimension(id: "energy", name: "Vocal Tone & Pace", score: energyScore, maxScore: 10, feedback: energyFeedback, icon: "flame.fill"),
            ScoreDimension(id: "performance", name: "Enunciation & Microexpressions", score: performanceScore, maxScore: 10, feedback: performanceFeedback, icon: "face.smiling.inverse")
        ]

        let total = max(0, min(100, dimensions.reduce(0) { $0 + $1.score }))
        let (gradeTitle, gradeSubtitle) = gradeForScore(total)

        if notes.isEmpty {
            notes = [
                "Strong opening energy — post this take and test a bold 3-word on-screen headline.",
                "Your framing, eye contact, and microexpressions stayed locked for viral retention."
            ]
        }

        let aiOutput = await aiCoach.generateCoaching(
            hookTranscript: hook,
            fullTranscript: full,
            telemetry: telemetry,
            baseArchetype: archetype,
            baseNotes: Array(notes.prefix(3)),
            provenWinners: provenWinners
        )

        return HookScoreReport(
            totalScore: total,
            gradeTitle: gradeTitle,
            gradeSubtitle: gradeSubtitle,
            hookTranscript: hook.isEmpty ? "(No speech recognized — check Speech permission or speak louder)" : hook,
            fullTranscript: full,
            detectedArchetype: aiOutput.archetype,
            dimensions: dimensions,
            directorNotes: aiOutput.directorNotes,
            hookRewrites: aiOutput.hookRewrites,
            poweredByAppleIntelligence: aiOutput.usedAppleIntelligence,
            videoFileName: savedVideoFileName,
            durationSeconds: telemetry.durationSeconds,
            wordsPerMinute: Int(round(telemetry.wordsPerMinute)),
            firstWordDelaySeconds: telemetry.firstWordDelaySeconds,
            lastWordEndSeconds: telemetry.lastWordEndSeconds,
            avgRMSDB: telemetry.avgRMSDB,
            stumblesRemovedCount: stumblesRemovedCount
        )
    }

    private func scoreHookContent(lowerHook: String, rawHook: String) -> (Int, String, String, String?) {
        guard !lowerHook.isEmpty else {
            return (8, "Unverified Hook", "No opening speech captured in the first 3.5 seconds.", "Speak immediately when the countdown hits zero so your hook lands in second 1.")
        }

        var score = 12
        var archetype = "Direct Statement"
        var note: String? = nil

        // Penalize slow throat-clearing intros
        let usedWeakOpener = HookLibrary.weakOpeners.first(where: { lowerHook.hasPrefix($0) || lowerHook.contains($0) })
        if let weak = usedWeakOpener {
            score -= 7
            archetype = "Slow Intro"
            note = "Cut \"\(weak)\" — viewers scroll past greetings in 0.8 seconds. Start straight on the tension."
        }

        // Reward viral power triggers
        let triggerHits = HookLibrary.powerTriggers.filter { lowerHook.contains($0) }
        score += min(8, triggerHits.count * 2)

        // Reward direct viewer callout ("you" / "your")
        if lowerHook.contains("you") || lowerHook.contains("your") {
            score += 2
        }

        // Reward specific numbers (e.g. "3 mistakes", "100 reels", "$10k")
        if rawHook.range(of: #"\d+"#, options: .regularExpression) != nil {
            score += 3
            archetype = "Specific Proof"
        }

        // Detect specific viral archetypes
        if lowerHook.contains("stop ") || lowerHook.contains("never ") || lowerHook.contains("don't ") {
            archetype = "Contrarian / Pattern Interrupt"
            score += 2
        } else if lowerHook.contains("mistake") || lowerHook.contains("costing") || lowerHook.contains("ruining") {
            archetype = "Mistake / Loss Aversion"
            score += 2
        } else if lowerHook.contains("nobody") || lowerHook.contains("secret") || lowerHook.contains("truth") {
            archetype = "Curiosity Gap"
            score += 2
        } else if lowerHook.contains("if you") {
            archetype = "Direct Audience Callout"
            score += 2
        } else if lowerHook.contains("?") {
            archetype = "Open Question Hook"
            score += 1
        }

        let clamped = max(3, min(25, score))
        let feedback: String
        if clamped >= 21 {
            feedback = "High-retention \(archetype) hook with strong curiosity & specificity."
        } else if clamped >= 15 {
            feedback = "Solid \(archetype) opener — add a sharper number or contrarian twist."
        } else {
            feedback = "Weak opening tension. Start with a bold claim, warning, or direct 'you' callout."
        }

        return (clamped, archetype, feedback, note)
    }

    private func scoreAttackSpeed(delay: Double?, hasTranscript: Bool) -> (Int, String, String?) {
        guard hasTranscript, let delay else {
            return (6, "Could not measure time-to-first-word.", nil)
        }
        if delay <= 0.45 {
            return (15, "Instant attack (\(String(format: "%.2f", delay))s) — zero dead air.", nil)
        } else if delay <= 0.90 {
            return (11, "Quick start (\(String(format: "%.2f", delay))s), slight trim recommended in edit.", nil)
        } else if delay <= 1.50 {
            return (7, "\(String(format: "%.1f", delay))s dead air before word #1 — viewers drop fast here.", "Start talking the exact instant record triggers (or trim the first \(String(format: "%.1f", delay))s).")
        } else {
            return (3, "\(String(format: "%.1f", delay))s of dead air at the start kills Reels retention.", "Eliminate the \(String(format: "%.1f", delay))s silence before speaking — launch straight into your hook.")
        }
    }

    private func gradeForScore(_ score: Int) -> (String, String) {
        switch score {
        case 86...100:
            return ("Scroll-Stopper", "Viral-ready hook & studio execution — ship this take.")
        case 72...85:
            return ("Strong Take", "High retention potential — one small tweak makes it lethal.")
        case 56...71:
            return ("Needs Punch", "Good bones, but tighten the first 3 seconds before posting.")
        default:
            return ("Reshoot Recommended", "Load an AI hook rewrite into the teleprompter and run it back.")
        }
    }
}
