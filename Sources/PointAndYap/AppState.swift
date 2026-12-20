import AppKit
import AVFoundation
import SwiftUI

struct SessionRow: Identifiable, Equatable {
    var id: String { dir.path }
    var dir: URL
    var date: Date
    var duration: Int
    var points: Int
    var title: String
    var status = ""     // open, in_progress, done; empty when nothing was said
    var by: String?
    var note: String?
    var noSpeech = false
}

@MainActor
final class AppState: ObservableObject {
    enum Phase: Equatable { case idle, recording(Date), processing }

    @Published var copying = false
    @Published var autoFullCopy = UserDefaults.standard.bool(forKey: "autoFullCopy") {
        didSet { UserDefaults.standard.set(autoFullCopy, forKey: "autoFullCopy") }
    }
    @Published var menuOnly = UserDefaults.standard.object(forKey: "menuOnly") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(menuOnly, forKey: "menuOnly")
            NSApp.setActivationPolicy(menuOnly ? .accessory : .regular)
        }
    }
    @Published var phase: Phase = .idle
    @Published var sessions: [SessionRow] = []
    @Published var toast: String?
    @Published var mic = false
    @Published var screen = false
    @Published var ax = false
    @Published var showSettings = false
    /// The how-it-works card: until Got it once, and whenever How it works is pressed.
    @Published var showWelcome = !UserDefaults.standard.bool(forKey: "welcomeSeen")

    func dismissWelcome() {
        UserDefaults.standard.set(true, forKey: "welcomeSeen")
        showWelcome = false
    }
    /// A new version downloaded and ready to install (Updater).
    @Published var updateReady: String?
    /// The coding agents found on this Mac, while the first-run question is open.
    @Published var askAgents: [String] = []

    let feedback = Feedback()
    private var recorder: Recorder?
    @Published var microphoneUID = UserDefaults.standard.string(forKey: "microphoneUID") ?? "" {
        didSet { UserDefaults.standard.set(microphoneUID, forKey: "microphoneUID") }
    }
    var activeInput: AudioRecorder.Input? { recorder?.audio.openedInput }
    var onRecordingChanged: ((Bool) -> Void)?
    /// The pill's frame in global top-left points: clicks there are not points.
    var ownUI: (() -> CGRect?)?

    var allowed: Bool { mic && screen && ax }

    func refreshAccess() {
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        screen = CGPreflightScreenCaptureAccess()
        ax = AXProbe.trusted
    }

    func askMic() { Task { _ = await AudioRecorder.askForAccess(); refreshAccess() } }
    func askScreen() {
        Relaunch.armForGrant()
        if !CGRequestScreenCaptureAccess() { openSettings("Privacy_ScreenCapture") }
        refreshAccess()
    }
    func askAX() { Relaunch.armForGrant(); AXProbe.askForTrust(); openSettings("Privacy_Accessibility") }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    func start() {
        guard phase == .idle else { return }
        let r = Recorder()
        r.ignore = { [weak self] in self?.ownUI?() }
        do { try r.start(uid: microphoneUID) } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
            say("Couldn't start: \(error.localizedDescription)")
            return
        }
        recorder = r
        feedback.start(r.audio.monitor)
        phase = .recording(Date())
        Sounds.play("start")
        onRecordingChanged?(true)
    }

    /// Esc while recording: stop and keep nothing.
    func cancel() {
        guard case .recording = phase, let r = recorder else { return }
        feedback.stop()
        recorder = nil
        r.cancel()
        phase = .idle
        onRecordingChanged?(false)
        if Prefs.sounds { NSSound(named: "Pop")?.play() }
    }

    /// Double Control: start when idle, stop while recording.
    func toggle() {
        switch phase {
        case .idle: if allowed { start() } else { NSApp.activate(ignoringOtherApps: true); NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil); say("Recording blocked. Check microphone, screen and accessibility access."); NSSound(named: "Basso")?.play() }
        case .recording: stop()
        case .processing: break
        }
    }

    func stop() {
        guard case .recording = phase, let r = recorder else { return }
        feedback.stop()
        recorder = nil
        phase = .processing
        onRecordingChanged?(false)
        Task {
            let dir = await r.stop()
            _ = await Process.run(dir: dir)
            phase = .idle
            if NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { loadSessions() }
            if autoFullCopy { copyAll(dir) }
            else { copyPointer(dir); say("Copied for your agent") }
            Sounds.play("done")
        }
    }

    /// Two lines an agent can act on: what is new, and how to get it.
    static func pointer(_ dir: URL) -> String {
        let title = Items.items(in: dir, state: nil).items.first?.title ?? "a recording"
        return "New in Point and Yap: \"\(title)…\"\n"
            + "Use pointandyap MCP get_session with id \(dir.lastPathComponent) and images=false first. Fix all open items via get_open_items (limit 1, images false), fetch crops via get_session as needed and mark_done each verified fix. Release blocked items and skip them. "
            + "Without the MCP: \(QueueCLI.binary) --items, and --done <id> --note \"what changed\"."
    }

    private func copyPointer(_ dir: URL) { copy(Self.pointer(dir)) }

    func copy(_ row: SessionRow) {
        copyPointer(row.dir)
        say("Copied")
    }

    /// The user marks a recording done themself, or opens it again.
    func toggleDone(_ row: SessionRow) {
        let ids = Items.items(in: row.dir, state: Items.readState(row.dir)).items.map(\.id)
        guard !ids.isEmpty else { return }
        _ = Items.set(ids, status: row.status == "done" ? "open" : "done", agent: "you", note: nil)
        loadSessions()
        say(row.status == "done" ? "Open again" : "Marked done")
    }

    /// The first-run answer: Connect registers the MCP and skill now and on later launches; Skip touches nothing.
    func answerAgents(_ yes: Bool) {
        UserDefaults.standard.set(yes, forKey: "connectAgents")
        UserDefaults.standard.set(true, forKey: "agentsAsked")
        askAgents = []
        if yes {
            DispatchQueue.global(qos: .userInitiated).async { AgentInstall.run() }
            say("Connected")
        }
    }

    func open(_ row: SessionRow) { NSWorkspace.shared.open(row.dir) }

    private func copy(_ text: String) {
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(text, forType: .string)
    }

    func showToast(_ s: String) { say(s) }

    private func say(_ s: String) {
        toast = s
        Task { try? await Task.sleep(nanoseconds: 2_000_000_000); if toast == s { toast = nil } }
    }

    func loadSessions() {
        let fm = FileManager.default
        let dirs = ((try? fm.contentsOfDirectory(at: Paths.root, includingPropertiesForKeys: nil)) ?? [])
            .filter(\.hasDirectoryPath).sorted { $0.lastPathComponent > $1.lastPathComponent }
        // The newest 20 with speech, and the ones without speech between them (hidden unless Settings shows them).
        struct Summary: Decodable {
            struct Point: Decodable {}
            let started: Date
            let duration: Double
            let points: [Point]
        }
        var rows: [SessionRow] = []
        for row in dirs.lazy.compactMap({ dir -> SessionRow? in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("events.json")),
                  let e = try? JSONDecoder.iso.decode(Summary.self, from: data) else { return nil }
            var title = "No speech"
            if let w = try? Data(contentsOf: dir.appendingPathComponent("transcript.json")),
               let words = try? JSONDecoder().decode([Word].self, from: w), !words.isEmpty {
                title = words.prefix(9).map(\.text).joined(separator: " ")
            } else if self.phase == .processing {
                title = "Processing…"
            }
            let item = Items.readState(dir)?.items["1"]
            var status = item?.status ?? (title == "No speech" ? "" : "open")
            if let item, status == "taken" || status == "in_progress" {
                status = Date().timeIntervalSince(item.at) > Items.lease ? "open" : "in_progress"
            }
            return SessionRow(dir: dir, date: e.started, duration: Int(e.duration.rounded()), points: e.points.count,
                              title: title, status: status, by: item?.by, note: item?.note,
                              noSpeech: title == "No speech")
        }) {
            rows.append(row)
            if rows.filter({ !$0.noSpeech }).count == 20 { break }
        }
        if sessions != rows { sessions = rows }
    }
}

extension AppState {
    func copyAll(_ dir: URL, folder: Bool = false) {
        guard phase == .idle, !copying else { return }
        copying = true
        let change = NSPasteboard.general.changeCount
        Task {
            defer { copying = false }
            do {
                let payload = try await Task.detached(priority: .userInitiated) {
                    try RecordingCopy.prepare(dir)
                }.value
                guard change == NSPasteboard.general.changeCount, phase == .idle else {
                    say("Clipboard changed. Try Copy all again.")
                    return
                }
                guard RecordingCopy.write(payload.text, files: folder ? [dir] : payload.files) else { throw CocoaError(.fileWriteUnknown) }
                say(folder ? "Copied recording folder" : "Copied transcript and \(payload.files.count - 1) images")
            } catch {
                say("Couldn’t copy this recording. Check its folder.")
                NSSound.beep()
            }
        }
    }

    func latestComplete() -> URL? {
        Items.sessionDirs().last
    }
}
