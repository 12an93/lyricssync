import SwiftUI
import Combine

// MARK: - Model types

struct ChordSeg: Identifiable {
    let id = UUID()
    let chord: String?   // nil = no chord above this chunk
    let text: String
}

struct LyricLine {
    let segments: [ChordSeg]
    let words: [String]
}

enum RowKind {
    case lyric(LyricLine)
    case section(String)
    case blank
}

struct Row: Identifiable {
    let id: Int          // index in the rows array (stable for scrolling)
    let kind: RowKind
}

enum SyncMode: String, CaseIterable, Identifiable {
    case manual, tempo, listen
    var id: String { rawValue }
    var label: String {
        switch self {
        case .manual: return "Footswitch / manual"
        case .tempo:  return "Tempo"
        case .listen: return "Listen & follow"
        }
    }
}

// MARK: - Parser

enum LyricParser {
    // Compiled once.
    private static let chordRE = try! NSRegularExpression(
        pattern: #"^(N\.?C\.?|[A-G][#b]?(maj|min|m|dim|aug|sus|add|M)?[0-9]{0,2}(\([^)]*\))?(/[A-G][#b]?)?)$"#)
    private static let sectionRE = try! NSRegularExpression(
        pattern: #"^\[?\s*(intro|verse|chorus|bridge|outro|pre[- ]?chorus|hook|solo|refrain|interlude|tag|coda|ending|instrumental|break)\b[^\]]*\]?\s*:?\s*$"#,
        options: [.caseInsensitive])

    private static func full(_ s: String, _ re: NSRegularExpression) -> Bool {
        let r = NSRange(s.startIndex..<s.endIndex, in: s)
        return re.firstMatch(in: s, range: r) != nil
    }
    static func isChord(_ t: String) -> Bool { full(t, chordRE) }

    private static func isChordLine(_ line: String) -> Bool {
        let toks = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard !toks.isEmpty, toks.count <= 14 else { return false }
        return toks.allSatisfy(isChord)
    }
    private static func isSection(_ line: String) -> Bool {
        full(line.trimmingCharacters(in: .whitespaces), sectionRE) && !isChordLine(line)
    }

    /// Returns the rows, the row-id for each lyric index, and a flat word→lyricIndex map.
    static func parse(_ text: String) -> (rows: [Row], lyricRowIDs: [Int], flatWords: [(String, Int)]) {
        var rows: [Row] = []
        var lyricRowIDs: [Int] = []
        var flat: [(String, Int)] = []
        var pendingChords: String? = nil
        var lyricIndex = 0
        var id = 0

        let lines = text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        for raw in lines {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty {
                pendingChords = nil
                rows.append(Row(id: id, kind: .blank)); id += 1
                continue
            }
            if isSection(raw) {
                pendingChords = nil
                let label = raw.trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "[", with: "")
                    .replacingOccurrences(of: "]", with: "")
                    .replacingOccurrences(of: ":", with: "")
                rows.append(Row(id: id, kind: .section(label))); id += 1
                continue
            }
            if isChordLine(raw) { pendingChords = raw; continue }

            // Lyric line — extract inline [Chord] markers.
            var chords: [(sym: String, idx: Int)] = []
            var txt = ""
            var i = raw.startIndex
            while i < raw.endIndex {
                if raw[i] == "[" , let close = raw[i...].firstIndex(of: "]") {
                    let inner = String(raw[raw.index(after: i)..<close])
                    if isChord(inner) {
                        chords.append((inner, txt.count))
                    } else {
                        txt += "[" + inner + "]"
                    }
                    i = raw.index(after: close)
                } else {
                    txt.append(raw[i]); i = raw.index(after: i)
                }
            }

            // Chord-above alignment from a pending chord line.
            if let cl = pendingChords {
                let chars = Array(cl)
                var j = 0
                while j < chars.count {
                    if chars[j] == " " || chars[j] == "\t" { j += 1; continue }
                    var k = j
                    while k < chars.count && chars[k] != " " && chars[k] != "\t" { k += 1 }
                    let sym = String(chars[j..<k])
                    if isChord(sym) {
                        var idx = min(j, txt.count)
                        let t = Array(txt)
                        while idx > 0 && idx <= t.count && (idx == t.count || t[idx-1] != " ") { idx -= 1 }
                        chords.append((sym, max(0, idx)))
                    }
                    j = k
                }
                pendingChords = nil
            }

            chords.sort { $0.idx < $1.idx }
            let segs = buildSegments(txt, chords)
            let words = txt.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            for w in words { flat.append((w, lyricIndex)) }

            rows.append(Row(id: id, kind: .lyric(LyricLine(segments: segs, words: words))))
            lyricRowIDs.append(id)
            id += 1; lyricIndex += 1
        }

        // Trim leading / trailing blanks.
        while let f = rows.first, case .blank = f.kind { rows.removeFirst() }
        while let l = rows.last, case .blank = l.kind { rows.removeLast() }

        return (rows, lyricRowIDs, flat)
    }

    private static func buildSegments(_ text: String, _ chords: [(sym: String, idx: Int)]) -> [ChordSeg] {
        let t = Array(text)
        if chords.isEmpty { return [ChordSeg(chord: nil, text: text.isEmpty ? " " : text)] }
        var segs: [ChordSeg] = []
        if chords[0].idx > 0 {
            segs.append(ChordSeg(chord: nil, text: String(t[0..<min(chords[0].idx, t.count)])))
        }
        for (n, c) in chords.enumerated() {
            let start = min(c.idx, t.count)
            let end = (n + 1 < chords.count) ? min(chords[n+1].idx, t.count) : t.count
            let chunk = start <= end ? String(t[start..<end]) : ""
            segs.append(ChordSeg(chord: c.sym, text: chunk.isEmpty ? " " : chunk))
        }
        return segs
    }
}

// MARK: - AppState

final class AppState: ObservableObject {
    @AppStorage("lyricsText") var lyricsText: String = "" { didSet { reparse() } }
    @AppStorage("tabsText")   var tabsText: String = ""
    @AppStorage("bpm")        var bpm: Double = 120
    @AppStorage("beatsPerLine") var beatsPerLine: Double = 4
    @AppStorage("showChords") var showChords: Bool = true
    @AppStorage("fontScale")  var fontScale: Double = 1.0
    @AppStorage("syncModeRaw") var syncModeRaw: String = SyncMode.manual.rawValue

    @Published var rows: [Row] = []
    @Published var lyricRowIDs: [Int] = []
    @Published var flatWords: [(String, Int)] = []
    @Published var currentLine: Int = 0
    @Published var performing = false
    @Published var playing = false
    @Published var showTabs = false

    private var tempoTimer: Timer?

    var syncMode: SyncMode {
        get { SyncMode(rawValue: syncModeRaw) ?? .manual }
        set { syncModeRaw = newValue.rawValue }
    }
    var lineCount: Int { lyricRowIDs.count }
    var currentRowID: Int? {
        guard currentLine >= 0, currentLine < lyricRowIDs.count else { return lyricRowIDs.first }
        return lyricRowIDs[currentLine]
    }

    init() { reparse() }

    func reparse() {
        let r = LyricParser.parse(lyricsText)
        rows = r.rows; lyricRowIDs = r.lyricRowIDs; flatWords = r.flatWords
        if currentLine >= lineCount { currentLine = max(0, lineCount - 1) }
    }

    func next() { goto(currentLine + 1) }
    func prev() { goto(currentLine - 1) }
    func restart() { goto(0) }
    func goto(_ i: Int) {
        guard lineCount > 0 else { return }
        currentLine = max(0, min(lineCount - 1, i))
    }

    // Tempo transport
    func play() {
        guard syncMode == .tempo else { return }
        playing = true
        scheduleTempo()
    }
    func pause() { playing = false; tempoTimer?.invalidate() }
    func togglePlay() { playing ? pause() : play() }

    private func scheduleTempo() {
        tempoTimer?.invalidate()
        let interval = (60.0 / max(1, bpm)) * max(0.25, beatsPerLine)
        tempoTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.playing else { return }
            if self.currentLine + 1 >= self.lineCount { self.pause() }
            else { self.next() }
        }
    }
}
