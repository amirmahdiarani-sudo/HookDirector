import Foundation

enum HookLibrary {
    static let templates: [HookTemplate] = [
        HookTemplate(
            category: "Contrarian",
            title: "Stop Doing [Common Advice]",
            formula: "Stop [common action] if you want [desired outcome] — here is what actually works.",
            example: "Stop posting every day if you want more clients — here is the 3-video system that actually converts.",
            whyItWorks: "Triggers an instant pattern interrupt by challenging a belief the viewer already holds."
        ),
        HookTemplate(
            category: "Mistake / Warning",
            title: "The #1 Mistake Costing You...",
            formula: "This one mistake is quietly costing you [specific loss] every single [timeframe].",
            example: "This one framing mistake is quietly costing you 70% of your Reel views in the first two seconds.",
            whyItWorks: "Loss aversion is 2x stronger than gain — viewers stay to make sure they aren't making the mistake."
        ),
        HookTemplate(
            category: "Curiosity Gap",
            title: "Nobody Talks About This",
            formula: "Nobody in [industry] talks about this, but [unexpected truth]...",
            example: "Nobody in marketing talks about this, but your first 5 words matter more than your entire camera setup.",
            whyItWorks: "Creates an open information loop that the brain demands to close."
        ),
        HookTemplate(
            category: "Specific Proof",
            title: "How I Went From X to Y",
            formula: "I tested [specific number] of [thing] so you don't have to — only [small number] worked.",
            example: "I analyzed 100 viral founder Reels so you don't have to — only 3 hook styles actually held past 3 seconds.",
            whyItWorks: "Concrete numbers signal high effort and instant distilled value."
        ),
        HookTemplate(
            category: "Direct Callout",
            title: "If You Are [Target Audience]...",
            formula: "If you're a [specific audience] struggling with [pain point], watch the next 20 seconds.",
            example: "If you're a business owner who freezes when the red light turns on, watch the next 20 seconds.",
            whyItWorks: "Self-selects the exact ideal viewer and tells the Instagram algorithm who to push the Reel to."
        ),
        HookTemplate(
            category: "Secret Framework",
            title: "Steal My 3-Step Framework",
            formula: "Steal the exact [number]-step [framework] I use to [result] in [short time].",
            example: "Steal the exact 3-step hook formula I use to film a week of high-converting Reels in 25 minutes.",
            whyItWorks: "'Steal' + exact step count promises a tangible, saveable takeaway (boosts saves & shares)."
        )
    ]

    static let weakOpeners: [String] = [
        "hey guys",
        "hi guys",
        "hello everyone",
        "what's up guys",
        "welcome back",
        "so today i want to",
        "in this video",
        "i just wanted to",
        "um so",
        "alright guys",
        "good morning everyone"
    ]

    static let powerTriggers: [String] = [
        "stop", "never", "secret", "mistake", "nobody", "truth", "actually",
        "steal", "exact", "why", "how", "don't", "warning", "tested",
        "million", "thousand", "seconds", "minutes", "days", "free",
        "you", "your", "here's", "this is why", "most people", "ruining"
    ]

    static let fillerWords: [String] = [
        "um", "uh", "erm", "like", "you know", "basically", "literally", "sort of", "kind of", "so yeah"
    ]
}
