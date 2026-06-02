# LyricSync

A lyrics teleprompter that scrolls in sync while you record songs in **GarageBand on Mac**.
Paste lyrics (with optional chords/tabs), then drive the scroll by footswitch, phone,
tempo, or a one-time calibration pass — and big, readable running text follows along
on a second screen while you play.

> tool to sync lyrics when recording songs with garageband on mac

It's a single HTML file plus a tiny Python relay — no build step, no dependencies,
no account. Runs locally on your own machine.

---

## What's in here

| File | What it is |
|------|------------|
| `lyricsync.html` | The teleprompter. Open in **Chrome** on the Mac. Editor + full-screen perform view. |
| `remote.html` | A phone "pedal" page — big NEXT / PREV / START / TOP buttons. Open on your iPhone. |
| `serve.py` | A ~120-line Python **standard-library** relay. Serves the files and forwards phone taps to the teleprompter. No `pip install`. |

There's also an experimental **native macOS app** (SwiftUI) discussed below.

---

## Quick start

You need **Python 3** (preinstalled on macOS) and **Google Chrome** (Safari has no Web MIDI).

```bash
# 1. clone
git clone https://github.com/12an93/lyricssync.git
cd lyricssync

# 2. run the relay from the repo folder
python3 serve.py            # HTTPS on port 8000 (needed for the phone mic)
                            # python3 serve.py 8080   → custom port
                            # python3 serve.py --http  → plain HTTP, buttons only
```

It prints two URLs (HTTPS by default):

```
Teleprompter — open in Chrome on this Mac:
    https://localhost:8000/lyricsync.html

Phone remote — open in Safari on your iPhone (same Wi-Fi):
    https://192.168.x.x:8000/remote.html
```

3. Open the **teleprompter** URL in Chrome, paste your lyrics, hit **Perform**.
4. (Optional) Open the **phone remote** URL on your iPhone — must be on the **same Wi-Fi**,
   and use the `192.168.x.x` address, not `localhost`. The teleprompter shows `remote ✓`
   when the phone connects.

> **Why HTTPS?** iOS Safari blocks microphone access on plain `http://`, so *Listen & follow*
> needs HTTPS. `serve.py` auto-generates a self-signed certificate (via `openssl`, preinstalled
> on macOS) and writes `lyricsync-cert.pem` / `lyricsync-key.pem` in the folder. The first time
> you open each URL you'll see a "Not Private" warning — tap **Show Details → visit / proceed**.
> That's expected for a self-signed cert on your own network. The NEXT/PREV/START **buttons**
> work over plain HTTP too; only the mic needs HTTPS.

> You can also just double-click `lyricsync.html` to open it as a file — paste, tempo,
> keyboard, and calibration all work. You only need `serve.py` for the **phone remote**
> and for **MIDI** (browsers block both on `file://`).

---

## Sync modes

Pick one in the editor under **Sync mode**.

- **Manual** — advance with `Space` / `→`, go back with `←`, or a learned MIDI footswitch,
  or the phone. Most reliable; works while GarageBand is the focused, recording window.
- **Auto-timed** — the headline feature. Either:
  - **Calibrate**: in Perform, hit Calibrate → press **Start** the instant the song begins →
    tap `Space`/footswitch/phone on each new line → **Stop**. The app records the real
    timestamp of every line and auto-scrolls every replay to your performance.
  - **Spread evenly**: enter a song length (e.g. `3:30`) and it distributes lines evenly —
    a quick fallback when you haven't calibrated.
  - **Edit timings**: a table of every line's start time you can hand-tweak afterward.
- **Tempo** — a self-running clock (BPM × beats-per-line). Approximate; drifts on uneven phrasing.
- **MIDI clock** — follows incoming MIDI clock + Start/Stop (see the GarageBand note below).

### Listen & follow (phone mic, experimental)

The **phone remote** has a *Listen & follow* panel. The phone listens through its mic,
shows a live level meter, and detects when a **new vocal phrase starts after a gap**. Each
detection sends a "phrase" nudge to the teleprompter.

It's designed as **calibration-leads, voice-corrects**: your recorded timing drives the
scroll, and a detected phrase only nudges the line forward when the timeline says you're
already lagging — it never lets the mic jump ahead of the plan. So in a noisy room it
degrades gracefully to plain calibrated playback.

Tuning, right on the phone:
- **Sensitivity** — gain on the meter so quiet vocals still register.
- **Threshold** — drag the orange line just above the room's noise floor.
- **Gap (ms)** — how much silence counts as a break between phrases.

Honest limit: if the mic hears the whole room (vocal + backing track from speakers), it
can't separate your voice from the drums and will over-trigger. It works cleanly when the
mic mostly hears the **vocal** (phone near you, monitoring on headphones). Use the live
meter to find what works in your setup.

Timing is saved per song automatically (keyed to the lyrics) and is included when you
**Export** a set to `.json`.

---

## Using a MIDI footswitch (optional)

Plug a USB/Bluetooth MIDI footswitch into the Mac (or turn on the **IAC Driver** in
*Audio MIDI Setup* for a software switch). In the teleprompter: **Connect MIDI** →
pick the input → **Learn** under *Next* → press the pedal. Repeat for *Prev*.

MIDI requires running via `serve.py` / `localhost` in Chrome — browsers block Web MIDI
on `file://` and Safari doesn't support it at all.

### Using your iPhone as the pedal

The phone remote (`remote.html`) sends taps over Wi-Fi to the relay — **no MIDI, no app,
works in Safari**. Same Wi-Fi as the Mac, use the Mac's `192.168.x.x` address.
"Add to Home Screen" for a full-screen pedal; it keeps the screen awake.

---

## Keyboard shortcuts (Perform view)

| Key | Action |
|-----|--------|
| `Space` | Next (manual) · Play/Pause (tempo) · Start/Stop (auto) · tap line (calibrating) |
| `→` / `←` | Next / previous line |
| `R` | Restart to top |
| `C` | Toggle chords |
| `T` | Toggle tabs / notes panel |
| `+` / `−` | Text size |
| `F` | Fullscreen |
| `Esc` | Back to editor |

---

## Lyrics & chord format

Plain text. Sections like `[Chorus]` or `Verse 1:` are auto-detected. Chords work two ways:

- **Inline ChordPro:** `[G]Twinkle twinkle [C]little [G]star`
- **Chord line above the lyric** (Ultimate-Guitar style):
  ```
  G          C        G
  Twinkle twinkle little star
  ```

The **search buttons** (Genius / AZLyrics / Lyrics.com) open the song page in your browser
so you can copy-paste. Auto-fetching isn't supported — those sites block scraping and the
lyrics are copyrighted; this tool never stores or redistributes them.

---

## The honest limitations

- **There is no way to read GarageBand's playhead from a browser.** Desktop GarageBand
  exposes no playhead position and no MIDI clock out. So "follow the actual audio" is
  achieved by *you* — the calibration pass becomes the timeline. It stays in sync only if
  each take starts on the same downbeat and runs at the same tempo. The footswitch/keys
  stay live in auto mode so you can re-anchor on the fly.
- **Tempo mode** assumes equal beats per line and will drift on free phrasing.
- **Wi-Fi remote** adds ~10–30 ms latency — invisible for line changes. If the phone won't
  connect: same Wi-Fi? using the `192.168.x.x` address? macOS firewall allowing Python?

---

## Experimental: native macOS app

A SwiftUI version (`/native`, if included) adds a real window — no Chrome/localhost — and an
extra **Listen & follow** mode that uses Apple's on-device Speech framework to hear a vocal
and follow the words. It works best with a clear/scratch vocal; loud full-band backing
reduces accuracy. Build it in Xcode (macOS 13+); see that folder's README. The lyrics
situation is unchanged (paste, not scrape).

---

## License

[GPL-3.0](LICENSE) © 12an93
