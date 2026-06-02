import SwiftUI
import AppKit

struct PerformView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var midi: MIDIManager
    @EnvironmentObject var follower: AudioFollower
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            stage
            if state.showTabs { tabsPanel }
        }
        .background(Color(red: 0.027, green: 0.031, blue: 0.035))
        .onAppear { installKeys() }
        .onDisappear { removeKeys() }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { exit() } label: { Label("Edit", systemImage: "chevron.left") }.buttonStyle(.borderless)
            Text(transportLabel).font(.system(size: 13, weight: .semibold))
            Spacer()
            if state.syncMode == .listen {
                Text(follower.heard.suffix(40).isEmpty ? follower.status : "…\(follower.heard.suffix(40))")
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary).lineLimit(1)
            }
            pill(state.syncMode.label)
            if state.syncMode == .listen { pill(follower.status) }
            else { pill(midi.nextTrig != nil ? "switch ✓" : "no switch") }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .overlay(Divider(), alignment: .bottom)
    }

    private var stage: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: geo.size.height * 0.42)
                        ForEach(state.rows) { row in
                            rowView(row).id(row.id)
                        }
                        Color.clear.frame(height: geo.size.height * 0.42)
                    }
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: state.currentLine) { _ in scroll(proxy) }
                .onAppear { scroll(proxy, animated: false) }
            }
        }
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.16),
            .init(color: .black, location: 0.84), .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {
        switch row.kind {
        case .blank:
            Color.clear.frame(height: 22 * state.fontScale)
        case .section(let label):
            Text(label.uppercased())
                .font(.system(size: 14 * state.fontScale, weight: .bold, design: .monospaced))
                .tracking(2).foregroundColor(Color(white: 0.5))
                .padding(.vertical, 10)
        case .lyric(let line):
            let isCur = state.lyricRowIDs.firstIndex(of: row.id) == state.currentLine
            let isNext = state.lyricRowIDs.firstIndex(of: row.id) == state.currentLine + 1
            FlowLayout(spacing: 0) {
                ForEach(line.segments) { seg in
                    VStack(alignment: .leading, spacing: 2) {
                        if state.showChords {
                            Text(seg.chord ?? " ")
                                .font(.system(size: 15 * state.fontScale, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(red: 0.34, green: 0.82, blue: 0.77))
                                .frame(height: 18 * state.fontScale, alignment: .leading)
                        }
                        Text(seg.text)
                    }
                }
            }
            .font(.system(size: 34 * state.fontScale, weight: .heavy))
            .foregroundColor(isCur ? .orange : (isNext ? Color(white: 0.55) : Color(white: 0.32)))
            .padding(.vertical, 12)
            .animation(.easeInOut(duration: 0.25), value: state.currentLine)
        }
    }

    private var tabsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("TABS / NOTES").font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(2).foregroundColor(Color(white: 0.5))
                Text(state.tabsText.isEmpty ? "(none)" : state.tabsText)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(Color(red: 0.34, green: 0.82, blue: 0.77))
                    .textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
        .frame(maxHeight: 220)
        .background(Color.black.opacity(0.4))
        .overlay(Divider(), alignment: .top)
    }

    private func pill(_ t: String) -> some View {
        Text(t).font(.system(size: 12)).foregroundColor(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Color.black.opacity(0.4)).clipShape(Capsule())
    }

    private var transportLabel: String {
        switch state.syncMode {
        case .tempo: return state.playing ? "Playing" : "Paused — Space to start"
        case .listen: return follower.enabled ? "Following" : "Listen paused"
        case .manual: return "Line \(state.currentLine + 1) / \(max(1, state.lineCount))"
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool = true) {
        guard let id = state.currentRowID else { return }
        if animated { withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .center) } }
        else { proxy.scrollTo(id, anchor: .center) }
    }

    private func exit() {
        follower.stop(); state.pause(); state.performing = false
    }

    // MARK: keyboard

    private func installKeys() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            switch ev.keyCode {
            case 53: exit(); return nil                       // esc
            case 49:                                          // space
                if state.syncMode == .tempo { state.togglePlay() } else { advance(1) }; return nil
            case 124: advance(1); return nil                  // →
            case 123: advance(-1); return nil                 // ←
            case 15: state.restart(); follower.realign(to: 0); return nil   // R
            case 8:  state.showChords.toggle(); return nil    // C
            case 17: state.showTabs.toggle(); return nil      // T
            case 24, 69: state.fontScale = min(2.6, state.fontScale + 0.12); return nil  // + / =
            case 27, 78: state.fontScale = max(0.6, state.fontScale - 0.12); return nil  // - / _
            case 3: toggleFull(); return nil                  // F
            default: return ev
            }
        }
    }
    private func removeKeys() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil } }
    private func advance(_ d: Int) { state.goto(state.currentLine + d); follower.realign(to: state.currentLine) }
    private func toggleFull() { NSApp.keyWindow?.toggleFullScreen(nil) }
}

// MARK: - Flow layout so chord+lyric chunks wrap naturally (macOS 13+)

struct FlowLayout: Layout {
    var spacing: CGFloat = 0
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW == .infinity ? x : maxW, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = bounds.width
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        // center each row
        var rowStart = 0
        var rows: [[Int]] = []
        var cur: [Int] = []
        var widths: [CGFloat] = []
        var cx: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if cx + s.width > maxW, !cur.isEmpty { rows.append(cur); widths.append(cx - spacing); cur = []; cx = 0 }
            cur.append(i); cx += s.width + spacing
        }
        if !cur.isEmpty { rows.append(cur); widths.append(cx - spacing) }
        _ = rowStart
        for (r, idxs) in rows.enumerated() {
            x = bounds.minX + max(0, (maxW - widths[r]) / 2)
            rowH = 0
            for i in idxs {
                let v = subviews[i]; let s = v.sizeThatFits(.unspecified)
                v.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(s))
                x += s.width + spacing; rowH = max(rowH, s.height)
            }
            y += rowH + spacing
        }
    }
}
