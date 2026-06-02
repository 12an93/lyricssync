import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        if state.performing { PerformView() } else { EditView() }
    }
}

struct EditView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var midi: MIDIManager
    @EnvironmentObject var follower: AudioFollower
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                HStack(alignment: .top, spacing: 18) {
                    lyricsCard.frame(maxWidth: .infinity)
                    VStack(spacing: 18) { syncCard; midiCard; displayCard }
                        .frame(width: 320)
                }
            }
            .padding(24)
        }
        .background(Color(red: 0.05, green: 0.055, blue: 0.07))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text("Lyric").font(.system(size: 22, weight: .heavy)) + Text("Sync").font(.system(size: 22, weight: .heavy)).foregroundColor(.orange)
            Text("native · MIDI + listen").foregroundColor(.secondary).font(.system(size: 13))
            Spacer()
            Button { startPerform() } label: {
                Label("Perform", systemImage: "play.fill")
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
    }

    private var lyricsCard: some View {
        Card("Lyrics") {
            Text("Paste plain text. Chords optional — inline [Am] ChordPro, or a chord line above the lyric. Sections like [Chorus] or “Verse 1:” are auto-detected.")
                .cardHint()
            TextEditor(text: $state.lyricsText)
                .font(.system(size: 13, design: .monospaced))
                .frame(minHeight: 300)
                .scrollContentBackground(.hidden)
                .padding(8).background(Color.black.opacity(0.35)).cornerRadius(10)
            HStack(spacing: 8) {
                TextField("Find lyrics: artist + song…", text: $query)
                    .textFieldStyle(.plain).padding(8)
                    .background(Color.black.opacity(0.35)).cornerRadius(8)
                site("Genius", "https://genius.com/search?q=")
                site("AZLyrics", "https://search.azlyrics.com/search.php?q=")
                site("Lyrics", "https://www.lyrics.com/serp.php?st=", suffix: "&qtype=1")
            }
            Text("These open the song page in your browser — copy the lyrics there, paste above. (Auto-fetch isn’t possible: the sites block it and the lyrics are copyrighted.)")
                .cardHint()
        }
    }

    private func site(_ title: String, _ base: String, suffix: String = "") -> some View {
        Button(title) {
            let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let u = URL(string: base + q + suffix) { NSWorkspace.shared.open(u) }
        }.buttonStyle(.bordered)
    }

    private var syncCard: some View {
        Card("Sync mode") {
            Picker("", selection: Binding(get: { state.syncMode }, set: { state.syncMode = $0 })) {
                ForEach(SyncMode.allCases) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()

            switch state.syncMode {
            case .manual:
                Text("Advance with a learned footswitch, or Space / → in Perform.").cardHint()
            case .tempo:
                HStack {
                    field("BPM", value: $state.bpm)
                    field("Beats/line", value: $state.beatsPerLine)
                }
                Text("Self-running clock. Start it the instant you start recording. Uneven line lengths will drift — footswitch is more precise.").cardHint()
            case .listen:
                Picker("Language", selection: $follower.localeID) {
                    ForEach(AudioFollower.locales, id: \.self) { Text($0).tag($0) }
                }
                Text("Experimental. Listens to your mic and follows the words. Best with a clear vocal or a spoken guide pass; loud full-band backing reduces accuracy.").cardHint()
            }
        }
    }

    private var midiCard: some View {
        Card("MIDI footswitch") {
            if !midi.available || midi.sources.isEmpty {
                Text("Plug in a USB/Bluetooth MIDI footswitch or open the IAC Driver, then it appears here.").cardHint()
            }
            Picker("Input", selection: Binding(
                get: { midi.selectedID ?? midi.sources.first?.id },
                set: { if let v = $0 { midi.connect(v) } })) {
                ForEach(midi.sources) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                learnButton("Next", target: .next, trig: midi.nextTrig)
                learnButton("Prev", target: .prev, trig: midi.prevTrig)
            }
            Text("last: \(midi.lastMessage)").font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
        }
    }

    private func learnButton(_ title: String, target: MIDIManager.LearnTarget, trig: MIDIManager.Trigger?) -> some View {
        Button {
            midi.startLearn(target)
        } label: {
            VStack(spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(midi.learning == target ? "press a switch…" : (trig?.label ?? "—"))
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
            }.frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(midi.learning == target ? .orange : nil)
    }

    private var displayCard: some View {
        Card("Display") {
            Toggle("Show chords", isOn: $state.showChords)
            Text("Tabs / notes (panel in Perform — toggle with T)").cardHint()
            TextEditor(text: $state.tabsText)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .padding(8).background(Color.black.opacity(0.35)).cornerRadius(10)
        }
    }

    private func field(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundColor(.secondary)
            TextField("", value: value, format: .number).textFieldStyle(.roundedBorder).frame(width: 80)
        }
    }

    private func startPerform() {
        state.reparse()
        follower.setLyrics(state.flatWords)
        state.currentLine = 0
        state.performing = true
        if state.syncMode == .listen { follower.start() }
    }
}

// MARK: - small UI helpers

struct Card<Content: View>: View {
    let title: String; let content: Content
    init(_ title: String, @ViewBuilder _ content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .bold))
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.086, green: 0.102, blue: 0.129))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.06)))
    }
}

extension Text {
    func cardHint() -> some View {
        self.font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
