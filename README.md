# HookDirector — AI Director Camera & Viral Hook Coach (iOS)

**HookDirector** is a native SwiftUI iPhone camera built for **iPhone 15 Pro / 16 / 17 / 18** with **Apple Intelligence (`FoundationModels`)**, **Apple Neural Engine Vision**, **SoundAnalysis**, and **On-Device Speech** — acting as a live visual director and viral hook scoring engine for Instagram Reels talking-head videos.

## Key Capabilities
- **Pre-Flight Studio & Hardware Gatekeeper:**
  - External mic watchdog (USB-C, Lightning, Rode/DJI wireless, Bluetooth) — alerts instantly if your external mic disconnects or goes dead/muted.
  - Real-time segmented VU meter, audio clipping detector (`> -1.5 dBFS`), and room noise-floor monitor.
  - **Apple Neural Engine Sound Classifier (`SoundAnalysis`):** Detects AC/fan hum, traffic noise, sirens, barking dogs, and copyrighted background music in real time.
  - Face-vs-background backlight detector, 9:16 orientation check, storage & battery checks.
- **Live Visual AI Director HUD:**
  - **Vision Face Landmarks + Body Pose + Hand Pose:** Real eye-midpoint alignment to Instagram's upper-third sweet spot, *"Sit in the middle — slide slightly right/left"* directional cues, chest-up distance lock, shoulder posture check, camera stability & lens clarity check.
  - **Lens Gaze Beacon** under the top camera bezel so your eyes stay locked on the lens, not the screen.
  - Toggleable **Instagram Reels Safe-Zone Mask** (right action buttons + bottom caption zone).
  - Live **3.5s Hook Window Countdown**, real-time **WPM Pace**, and **Voice Energy Bar**.
- **On-Device Apple Intelligence (`FoundationModels` on iOS 26+):**
  - **Pre-Record Viral Hook Generator:** Enter any topic & audience and generate 5 custom spoken talking-head hooks + on-screen caption hook on-device.
  - **7-Dimension Viral Hook Score (0–100):** Scores Hook Pattern, 0–3s Attack Speed, Lens Eye Contact, Framing & Stability, Audio Clarity, Vocal Energy & Pace, and Filler Discipline.
  - **Closed-Loop Reshoot:** Tap any of the 3 AI-rewritten hooks to load it directly into the **Near-Lens Teleprompter** and reshoot immediately.
  - **Multi-Take Library & AI Best-Take Verdict:** Records & ranks all your takes, crowns the best take, and lets Apple Intelligence explain which take will win on Instagram Reels.
- **Siri & Action Button (`AppIntents`):** Say *"Start a viral shoot in HookDirector"* or bind it to your iPhone Action Button.

## How to Build the `.ipa`

### Option A: Zero-Xcode Cloud Build (GitHub Actions — Recommended)
1. Push this folder to a GitHub repository.
2. Open the **Actions** tab → **Build HookDirector IPA** → click **Run workflow** (or push to `main`).
3. Download the **`HookDirector-unsigned-ipa`** artifact (~2 minutes).
4. Sideload `HookDirector-unsigned.ipa` onto your iPhone 15 Pro / 16 / 17 / 18 with **AltStore**, **SideStore**, or **Sideloadly**.

### Option B: Local Build (Requires Xcode on Mac)
```bash
chmod +x scripts/build_ipa.sh
./scripts/build_ipa.sh
```
The compiled `.ipa` will be output to `build/HookDirector-unsigned.ipa`. You can also open `HookDirector.xcodeproj` directly in Xcode, select your Apple Team under **Signing & Capabilities**, and press **Run** to deploy directly to your connected iPhone.
