import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var state: AppState
    @LocalViewState private var recentExpanded = false
    @AppStorage("showNoSpeech") private var showNoSpeech = false

    var body: some View {
        if state.showSettings { SettingsView(state: state) }
        else if !state.askAgents.isEmpty { AgentsQuestion(state: state) }
        else { main }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppTitle()
                Spacer()
                Button { state.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(SmallButton()).help("Settings (⌘,)")
            }
            .padding(.bottom, 20)

            if !state.allowed { AccessRows(state: state).padding(.bottom, 16) }

            if let v = state.updateReady {
                HStack {
                    Circle().fill(Ink.gold).frame(width: 7, height: 7)
                    Text("Point and Yap \(v) is ready").font(.geist(13)).foregroundStyle(Ink.primary)
                    Spacer()
                    Button("Restart") { Updater.shared.restart() }.buttonStyle(SmallButton(dark: true))
                }
                .padding(.horizontal, 12).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Ink.field))
                .padding(.bottom, 16)
            }

            if state.showWelcome && state.allowed && state.phase == .idle {
                WelcomeCard(state: state).padding(.bottom, 16)
            }

            HStack {
                Text("Microphone").font(.geist(15, .medium)).foregroundStyle(Ink.primary)
                Spacer()
                Toggle("Menu bar only", isOn: $state.menuOnly)
                    .toggleStyle(.switch).controlSize(.small).font(.geist(14)).tint(Ink.accent)
                    .help("Hide the Dock icon. Use the waveform in the menu bar to reopen.")
            }.padding(.bottom, 8)
            MicrophoneLabel(state: state, compact: false)
                .padding(.bottom, 10)
            Button(action: state.start) {
                HStack(spacing: 8) {
                    if state.phase == .processing {
                        ProgressView().controlSize(.small).tint(.white)
                        Text("Writing instructions…")
                    } else {
                        Image(systemName: "waveform").font(.system(size: 18, weight: .semibold))
                        Text("Start recording")
                    }
                }
            }
            .buttonStyle(DarkButton())
            .disabled(state.phase != .idle || !state.allowed)
            .opacity(state.allowed ? 1 : 0.4)

            HStack {
                Text("Press Control twice to start or stop").font(.geist(14)).foregroundStyle(Ink.muted)
                Spacer()
                Button(state.showWelcome ? "Hide tips" : "How it works") {
                    if state.showWelcome { state.dismissWelcome() } else { state.showWelcome = true; recentExpanded = false }
                }.buttonStyle(.plain).font(.geist(14, .medium)).foregroundStyle(Ink.accent)
            }.padding(.top, 10)

            if let latest = state.sessions.first, !state.showWelcome {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label("Latest recording", systemImage: "waveform").font(.geist(15, .semibold))
                        Spacer()
                        Text(latest.date.formatted(date: .abbreviated, time: .shortened)).font(.geist(13))
                    }.foregroundStyle(Color(hex: 0x11655F))
                    HStack(spacing: 8) {
                        Button { state.copyAll(latest.dir) } label: {
                            Label(state.copying ? "Copying…" : "Copy all", systemImage: "doc.on.doc")
                        }.buttonStyle(SmallButton(dark: true))
                        Button("Copy for agent") { state.copy(latest) }.buttonStyle(SmallButton())
                        RecordingFolder(row: latest, state: state)
                    }.disabled(state.phase != .idle || state.copying)
                    Text("Remote OpenCode? In Folder, copy and paste images, then the transcript into the same message. Send once.")
                        .font(.geist(14)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 15).fill(Color(hex: 0xDFF8F2)))
                .padding(.top, 18)
            }

            let shown = state.sessions.filter { showNoSpeech || !$0.noSpeech }
            Button {
                if state.showWelcome { state.dismissWelcome() }
                recentExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                    Text("Recent recordings").font(.geist(16, .medium))
                    Text(String(shown.count)).font(.geistMono(13))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Ink.field))
                    Spacer()
                    Image(systemName: recentExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Ink.muted)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(recentExpanded ? "Expanded" : "Collapsed")
            .padding(.top, 16)

            if recentExpanded {
                if shown.isEmpty {
                    Text("Nothing recorded yet").font(.geist(13)).foregroundStyle(Ink.muted).padding(.vertical, 10)
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(shown) { row in
                                SessionRowView(row: row, state: state)
                                if row != shown.last { Divider().overlay(Ink.line) }
                            }
                        }
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 480, height: recentExpanded ? min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 16) : nil, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(LinearGradient(colors: [Color(hex: 0xF1EFFF), .white], startPoint: .topLeading, endPoint: .center))
        .overlay(alignment: .bottom) {
            if let t = state.toast {
                Text(t).font(.geist(13)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Ink.primary))
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: state.toast)
    }
}

/// Icon, name and the one line under it.
struct AppTitle: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text("Point and Yap").font(.geist(22, .semibold)).foregroundStyle(Ink.primary)
                Text("Point, talk and share.").font(.geist(15)).foregroundStyle(Ink.muted)
            }
        }
    }
}

/// First run: nothing in an agent's config changes before this yes.
struct AgentsQuestion: View {
    @ObservedObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AppTitle().padding(.bottom, 28)
            Text("Connect your coding agents?").font(.geist(15, .medium)).foregroundStyle(Ink.primary)
            Text("They get a local MCP server and a skill to read your recordings. Each config is backed up first.")
                .font(.geist(12)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6).padding(.bottom, 16)
            VStack(spacing: 0) {
                ForEach(state.askAgents, id: \.self) { name in
                    HStack { Text(name).font(.geist(15)).foregroundStyle(Ink.primary); Spacer() }.frame(height: 40)
                    if name != state.askAgents.last { Divider().overlay(Ink.line) }
                }
            }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Ink.field))
            Button("Connect") { state.answerAgents(true) }.buttonStyle(DarkButton()).padding(.top, 20)
            Button("Skip") { state.answerAgents(false) }.buttonStyle(SmallButton()).frame(maxWidth: .infinity).padding(.top, 10)
            Text("You can change this in Settings.").font(.geist(12)).foregroundStyle(Ink.faint)
                .frame(maxWidth: .infinity).padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 400, height: 590, alignment: .topLeading)
        .background(Color.white)
    }
}

struct AccessRows: View {
    @ObservedObject var state: AppState
    var body: some View {
        VStack(spacing: 0) {
            row("Microphone", ok: state.mic, action: state.askMic)
            Divider().overlay(Ink.line)
            row("Screen recording", ok: state.screen, action: state.askScreen)
            Divider().overlay(Ink.line)
            row("Accessibility", ok: state.ax, action: state.askAX)
        }
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.field))
    }

    private func row(_ name: String, ok: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name).font(.geist(15)).foregroundStyle(Ink.primary)
            Spacer()
            if ok {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.muted)
            } else {
                Button("Allow", action: action).buttonStyle(SmallButton())
            }
        }
        .frame(height: 40)
    }
}

private struct RecordingFolder: View {
    let row: SessionRow
    @ObservedObject var state: AppState
    var body: some View {
        Menu("Folder") {
            Button("Open in Finder") { state.open(row) }
            Section("Remote OpenCode") {
                Button("1. Copy images") { copyRemote(images: true) }
                Button("2. Copy transcript") { copyRemote(images: false) }
            }
            Button("Copy folder") { state.copyAll(row.dir, folder: true) }
        }.fixedSize()
    }

    @MainActor private func copyRemote(images: Bool) {
        guard !state.copying, state.phase == .idle else { return }
        let dir = row.dir
        let board = NSPasteboard.general
        let generation = board.changeCount
        state.copying = true
        Task { @MainActor in
            defer { state.copying = false }
            do {
                let payload = try await Task.detached(priority: .userInitiated) {
                    try RecordingCopy.prepare(dir)
                }.value
                guard state.phase == .idle, board.changeCount == generation else {
                    state.showToast("Clipboard or recording changed. Try again.")
                    return
                }
                if images {
                    let files = payload.files.filter { $0.lastPathComponent != "session.md" }
                    guard !files.isEmpty else { state.showToast("No images to copy"); return }
                    board.prepareForNewContents(with: .currentHostOnly)
                    guard board.writeObjects(files.map { $0 as NSURL }) else { throw CocoaError(.fileWriteUnknown) }
                    state.showToast("Copied \(files.count) images")
                } else {
                    guard let start = payload.text.range(of: "\n## Transcript\n"),
                          let end = payload.text.range(of: "\n## Sources\n", range: start.upperBound..<payload.text.endIndex)
                    else { state.showToast("Transcript unavailable"); return }
                    let text = payload.text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { state.showToast("No speech to copy"); return }
                    board.prepareForNewContents(with: .currentHostOnly)
                    guard board.setString("Transcript:\n" + text, forType: .string) else { throw CocoaError(.fileWriteUnknown) }
                    state.showToast("Copied transcript as text")
                }
            } catch {
                state.showToast("Couldn’t copy this recording")
            }
        }
    }
}

struct SessionRowView: View {
    let row: SessionRow
    @ObservedObject var state: AppState


    private static let time: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM, HH:mm"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(row.title).font(.geist(15, .medium)).foregroundStyle(Ink.primary).lineLimit(1)
                Spacer()
                StatusPill(status: row.status, by: row.by)
            }
            Text("\(Self.time.string(from: row.date)) · \(row.duration) s").font(.geist(13)).foregroundStyle(Ink.muted)
            HStack(spacing: 6) {
                Button("Copy all") { state.copyAll(row.dir) }.buttonStyle(SmallButton(dark: true))
                Button("Copy for agent") { state.copy(row) }.buttonStyle(SmallButton())
                RecordingFolder(row: row, state: state)
                if !row.status.isEmpty {
                    Button(row.status == "done" ? "Reopen" : "Done") { state.toggleDone(row) }.buttonStyle(SmallButton())
                }
            }.disabled(state.phase != .idle || state.copying)
        }.padding(.vertical, 10).help(row.note ?? "Recording details")
    }
}

/// The floating pill while recording: red dot, time, Stop.
private struct MicrophoneLabel: View {
    @ObservedObject var state: AppState
    let compact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let inputs = compact ? [] : AudioRecorder.inputs()
            let input = state.activeInput ?? AudioRecorder.selected(inputs, uid: state.microphoneUID)
            let closed = input?.lidClosed == true
            let name = input?.name ?? (inputs.isEmpty ? "No microphone detected" : "Mic unavailable · choose another")
            let label = HStack(spacing: 7) {
                Image(systemName: closed || input == nil ? "mic.slash.fill" : "mic.fill")
                Text(name).lineLimit(1).truncationMode(.middle).help(name)
                if !compact { Spacer(minLength: 0) }
                if closed {
                    Text("Lid closed").fontWeight(.semibold).fixedSize()
                }
            }
            .font(.system(size: compact ? 13 : 16, weight: .medium))
            .foregroundStyle(closed || input == nil ? Ink.red : Ink.primary)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .padding(.horizontal, 10).frame(height: compact ? 22 : 38)
            .background(RoundedRectangle(cornerRadius: 8).fill(closed || input == nil ? Ink.red.opacity(0.08) : Ink.field))
            .help(closed ? "Open the lid or select an external microphone." : name)
            if compact {
                label
            } else {
                Menu {
                    if inputs.isEmpty { Text("No inputs available") }
                    ForEach(inputs) { device in
                        Button {
                            state.microphoneUID = device.builtIn ? "" : device.uid
                        } label: {
                            let title = device.name + (device.builtIn ? " (Default)" : "")
                            if device.id == input?.id {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                } label: {
                    label
                }
                .menuStyle(.borderlessButton)
                .disabled(state.phase != .idle)
                .accessibilityLabel("Microphone")
                .accessibilityValue(name)
            }
        }
    }
}

struct PillView: View {
    @ObservedObject var feedback: Feedback
    @ObservedObject var state: AppState
    @LocalViewState private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            MicrophoneLabel(state: state, compact: true).padding(.horizontal, 6).padding(.top, 5)
            HStack(spacing: 10) {
                Circle().fill(Ink.red).frame(width: 8, height: 8)
                    .opacity(pulse ? 0.35 : 1)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(at: ctx.date)).font(.geistMono(13)).foregroundStyle(Ink.primary).frame(width: 40, alignment: .leading)
                }
                HStack(spacing: 2) {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule().fill(i < feedback.level ? Color.green : Color.gray.opacity(0.25))
                            .frame(width: 4, height: CGFloat(6 + i))
                    }
                }.accessibilityLabel("Audio level \(feedback.level) of 12")
                Text(feedback.message).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(feedback.warning ? Color.red : Color.primary)
                    .frame(width: 158, alignment: .leading)
                Button(action: state.cancel) { Text("esc").font(.geist(11)).foregroundStyle(Ink.faint) }
                    .buttonStyle(.plain).help("Cancel and keep nothing")
                Button(action: state.stop) { Text("Stop  ") + Text("⌃⌃").font(.system(size: 11)).foregroundColor(Color(hex: 0x9A9DA4)) }.buttonStyle(SmallButton(dark: true))
            }
            .padding(.leading, 14).padding(.trailing, 6)
            .frame(height: 40)
        }
        .frame(width: 465, height: 67)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Ink.line, lineWidth: 1))
        .onAppear { pulse = true }
    }

    private func elapsed(at now: Date) -> String {
        guard case .recording(let s) = state.phase else { return "0:00" }
        let t = max(0, Int(now.timeIntervalSince(s)))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// "To fix" (gold), "In progress · claude-code" (grey) or "Done" (green).
struct StatusPill: View {
    let status: String
    let by: String?
    var body: some View {
        switch status {
        case "open": pill("To fix", 0x6B5414, 0xFFF7E0, 0xF3E3B5)
        case "in_progress": pill("In progress" + (by.map { " · \($0)" } ?? ""), 0x3A3C41, 0xF3F3F5, 0xE3E4E7)
        case "done": pill("Done", 0x2F7A4B, 0xF1FAF4, 0xCFE8D8)
        default: EmptyView()
        }
    }

    private func pill(_ t: String, _ text: UInt32, _ bg: UInt32, _ line: UInt32) -> some View {
        Text(t).font(.geist(11)).foregroundStyle(Color(hex: text)).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color(hex: bg)))
            .overlay(Capsule().strokeBorder(Color(hex: line), lineWidth: 1))
    }
}
typealias LocalViewState<Value> = SwiftUI.State<Value>
