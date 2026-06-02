import SwiftUI

@main
struct LyricSyncApp: App {
    @StateObject private var state = AppState()
    @StateObject private var midi = MIDIManager()
    @StateObject private var follower = AudioFollower()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .environmentObject(midi)
                .environmentObject(follower)
                .frame(minWidth: 720, minHeight: 520)
                .onAppear { wire() }
        }
        .windowStyle(.hiddenTitleBar)
    }

    // Connect MIDI / follower callbacks into the shared state once.
    private func wire() {
        midi.onNext = { state.next(); follower.realign(to: state.currentLine) }
        midi.onPrev = { state.prev(); follower.realign(to: state.currentLine) }
        follower.onLine = { line in state.goto(line) }
    }
}
