# LyricSync — native macOS app

A teleprompter for running lyrics that scrolls in sync while you record in
GarageBand. Three sync modes:

1. **Footswitch / manual** — a MIDI footswitch or keyboard advances lines.
   Rock solid. Works while GarageBand is the focused, recording window.
2. **Tempo** — a self-running clock (set BPM + beats-per-line). No hands.
   Approximate; drifts on uneven phrasing.
3. **Listen & follow** *(experimental)* — uses on-device speech recognition
   to hear the words and slide through the lyrics automatically.

---

## Build it (≈4 minutes, needs Xcode + macOS 13 Ventura or newer)

1. Open **Xcode** → **File → New → Project… → macOS → App** → Next.
   - Product Name: **LyricSync**
   - Interface: **SwiftUI**, Language: **Swift**
   - Save it anywhere.
2. In the new project Xcode created a `LyricSyncApp.swift` and `ContentView.swift`.
   **Delete both** (move to Trash) in the Project navigator.
3. Drag these files from the `LyricSync/LyricSync/` folder into the project
   (tick *"Copy items if needed"* and add to the **LyricSync** target):
   - `LyricSyncApp.swift`
   - `Model.swift`
   - `MIDIManager.swift`
   - `AudioFollower.swift`
   - `EditView.swift`
   - `PerformView.swift`
4. Add the two privacy strings (or the app crashes when it asks for the mic):
   - Select the **LyricSync** target → **Info** tab → hover a row → **+** and add:
     - `Privacy - Microphone Usage Description` → *LyricSync listens to your performance to follow along with the lyrics.*
     - `Privacy - Speech Recognition Usage Description` → *LyricSync matches recognized words to your lyrics to auto-scroll.*
   - (These are also in `Info-keys.plist` for reference.)
5. Sandbox / capabilities — select target → **Signing & Capabilities**:
   - If **App Sandbox** is present, enable **Audio Input** under it.
   - Leave signing on "Automatically manage" with your free personal team.
6. Press **⌘R** to build and run.

First launch: macOS will ask for **Microphone** and **Speech Recognition**
permission the first time you start *Listen & follow*. Allow both.

---

## Using it with GarageBand

The app never connects *to* GarageBand — they just run side by side.
Put LyricSync on a second monitor or Space; keep GarageBand focused and
recording. CoreMIDI and the listener both keep running in the background.

**Footswitch mode (most reliable):**
- Plug in a USB/Bluetooth MIDI footswitch (or use the IAC software switch).
- Sync mode = *Footswitch*, pick the input, click **Learn** under "Next",
  press the pedal. Tap through lines hands-free during the take.

**Listen & follow (hands-free, experimental):**
- Sync mode = *Listen & follow*, pick the language (sv-SE is there for you).
- Hit **Perform**. It listens and scrolls to the words it recognizes.
- Best results: a clear vocal, a scratch/guide vocal, or speaking the lyrics.
  Loud full-band backing will reduce accuracy — the footswitch is your
  fallback (Space / arrows / pedal still work and re-anchor the listener).

## Keyboard (in Perform)
- `Space` — next line (or play/pause in Tempo)
- `→ / ←` — next / previous
- `R` restart · `C` chords · `T` tabs panel · `+/−` text size · `F` fullscreen · `Esc` back

## Lyrics format
- Plain text. Sections like `[Chorus]` or `Verse 1:` auto-detected.
- Chords either inline ChordPro `[Am]two[G]words`, or a chord line sitting
  directly above the lyric line (Ultimate-Guitar style).
- The search buttons open Genius / AZLyrics / Lyrics.com so you copy-paste.
  Auto-fetching isn't possible (the sites block it; lyrics are copyrighted).

## Known limits
- Tempo mode assumes equal beats per line, so free phrasing drifts.
- Listen mode degrades with loud backing; it's a best-effort follower, not
  studio-grade alignment. Keep a footswitch mapped as backup.
