import Foundation
import AVFoundation
import Speech

/// Experimental: listens to the mic, runs on-device speech recognition,
/// and slides a pointer through the known lyric words to drive auto-scroll.
/// Works best with a clear/forward vocal (you singing, a scratch vocal, or a
/// spoken guide pass). Heavy full-band backing degrades recognition.
final class AudioFollower: NSObject, ObservableObject {

    @Published var enabled = false
    @Published var status = "Off"
    @Published var heard = ""
    @Published var localeID = "en-US"          // also offer "sv-SE"
    @Published var authorized = false

    var onLine: ((Int) -> Void)?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    private var words: [(w: String, line: Int)] = []
    private var ptr = 0
    private var lastTokenCount = 0

    static let locales = ["en-US", "en-GB", "sv-SE"]

    // MARK: lyric data

    /// Provide the flat (word, lineIndex) list whenever lyrics change.
    func setLyrics(_ flat: [(String, Int)]) {
        words = flat.map { (Self.normalize($0.0), $0.1) }
        ptr = 0; lastTokenCount = 0
    }

    /// When the user advances manually, snap the pointer to that line.
    func realign(to line: Int) {
        if let idx = words.firstIndex(where: { $0.line >= line }) { ptr = idx }
        else { ptr = words.count }
    }

    // MARK: control

    func toggle() { enabled ? stop() : start() }

    func start() {
        requestPermission { ok in
            guard ok else { DispatchQueue.main.async { self.status = "Permission denied"; self.enabled = false }; return }
            DispatchQueue.main.async { self.beginSession() }
        }
    }

    func stop() {
        enabled = false
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        status = "Off"
    }

    // MARK: internals

    private func requestPermission(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { auth in
            guard auth == .authorized else { done(false); return }
            AVCaptureDevice.requestAccess(for: .audio) { mic in done(mic) }
        }
    }

    private func beginSession() {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID))
        guard let recognizer, recognizer.isAvailable else { status = "Recognizer unavailable"; return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        lastTokenCount = 0

        let node = engine.inputNode
        let fmt = node.outputFormat(forBus: 0)
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
            self?.request?.append(buf)
        }
        engine.prepare()
        do { try engine.start() } catch { status = "Audio engine error"; return }

        enabled = true
        status = recognizer.supportsOnDeviceRecognition ? "Listening (on-device)" : "Listening"

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let result {
                DispatchQueue.main.async { self.heard = result.bestTranscription.formattedString }
                self.handle(result.bestTranscription.formattedString)
            }
            if error != nil || (result?.isFinal ?? false) {
                // Keep following continuously across recognizer resets.
                if self.enabled { self.restart() }
            }
        }
    }

    private func restart() {
        task = nil
        request?.endAudio(); request = nil
        let savedPtr = ptr
        beginSession()
        ptr = savedPtr
    }

    private func handle(_ transcript: String) {
        let toks = transcript.split(whereSeparator: { !$0.isLetter }).map { Self.normalize(String($0)) }.filter { !$0.isEmpty }
        guard toks.count > lastTokenCount else { return }
        let fresh = Array(toks[lastTokenCount...])
        lastTokenCount = toks.count
        for t in fresh { advance(with: t) }
    }

    private func advance(with token: String) {
        guard !words.isEmpty else { return }
        let window = 16
        let end = min(words.count, ptr + window)
        var i = ptr
        while i < end {
            if fuzzy(words[i].w, token) {
                ptr = i + 1
                let line = words[i].line
                DispatchQueue.main.async { self.onLine?(line) }
                return
            }
            i += 1
        }
        // No match within the look-ahead window — treat as a mishear and ignore.
    }

    // MARK: matching helpers

    static func normalize(_ s: String) -> String {
        s.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) }.map(String.init).joined()
    }

    private func fuzzy(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        if a.count >= 4 && b.count >= 4 && a.prefix(4) == b.prefix(4) { return true }
        if min(a.count, b.count) >= 5 && levenshtein(a, b) <= 1 { return true }
        return false
    }

    private func levenshtein(_ a: String, _ b: String) -> Int {
        let s = Array(a), t = Array(b)
        if s.isEmpty { return t.count }
        if t.isEmpty { return s.count }
        var prev = Array(0...t.count)
        var cur = [Int](repeating: 0, count: t.count + 1)
        for i in 1...s.count {
            cur[0] = i
            for j in 1...t.count {
                let cost = s[i-1] == t[j-1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j-1] + 1, prev[j-1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[t.count]
    }
}
