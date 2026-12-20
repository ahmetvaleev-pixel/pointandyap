import AppKit
import AVFoundation
import Accelerate

final class Monitor {
    private let lock = NSLock()
    private var peak: Float = 0
    private var samples = [Float]()
    private var rate = 48000
    private var received = false
    private var failed = false

    init() { samples.reserveCapacity(48000 * 6) }

    func push(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        var best: Float = 0, index = 0
        for c in 0..<Int(buffer.format.channelCount) {
            var rms: Float = 0
            vDSP_rmsqv(channels[c], 1, &rms, vDSP_Length(count))
            if rms > best { best = rms; index = c }
        }
        guard lock.try() else { return }
        defer { lock.unlock() }
        received = true
        rate = Int(buffer.format.sampleRate)
        peak = max(peak, best)
        if samples.count < rate * 5 {
            samples.append(contentsOf: UnsafeBufferPointer(start: channels[index], count: count))
        }
    }

    func fail() { lock.lock(); failed = true; lock.unlock() }

    func read() -> (Float, Bool, Bool, [Float], Int) {
        lock.lock()
        defer { lock.unlock() }
        let chunk = samples.count >= rate * 5 ? samples : []
        if !chunk.isEmpty { samples = []; samples.reserveCapacity(rate * 6) }
        defer { peak = 0; received = false }
        return (peak, received, failed, chunk, rate)
    }

    static func detect(_ data: [Float], rate: Int) throws -> String {
        let base = Bundle.main.resourceURL!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: url) }
        let wav = url.appendingPathComponent("clip.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(data.count))!
        buffer.frameLength = buffer.frameCapacity
        data.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: data.count) }
        let file = try AVAudioFile(forWriting: wav, settings: [AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
        try file.write(from: buffer)
        file.close()
        let task = Foundation.Process(), pipe = Pipe()
        task.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("whisper-cli")
        task.arguments = ["-m", base.appendingPathComponent("base.bin").path, "-dl", "-f", wav.path]
        task.standardError = pipe
        task.standardOutput = FileHandle.nullDevice
        try task.run()
        let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        guard task.terminationStatus == 0, let line = log.components(separatedBy: "auto-detected language: ").dropFirst().first,
              let score = Float(line.components(separatedBy: "p = ").last!.prefix(while: { $0 != ")" })) else { return "Check unavailable" }
        if line.hasPrefix("ru ") { return score >= 0.55 ? "Russian · switch to EN" : "Russian? · use EN" }
        if score < 0.55 { return "Speak English" }
        return line.hasPrefix("en ") ? "English" : "Check language · EN"
    }
}

@MainActor
final class Feedback: ObservableObject {
    @Published var level = 0
    @Published var message = "Speak English"
    @Published var warning = false
    private var timer: Timer?
    private var language = "Speak English"
    private var lastSound = Date(), lastData = Date()
    private var token = UUID()
    private var busy = false
    private var lastAlert = ""

    func stop() { timer?.invalidate(); timer = nil; token = UUID() }

    func start(_ monitor: Monitor) {
        stop()
        language = "Speak English"; level = 0; message = language; warning = false
        busy = false; lastAlert = ""; lastSound = Date(); lastData = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(monitor) }
        }
    }

    private func update(_ monitor: Monitor) {
        let (rms, received, failed, chunk, rate) = monitor.read()
        if received { lastData = Date() }
        if rms > 0.003 { lastSound = Date() }
        level = max(0, min(12, Int((20 * log10(max(rms, 0.00001)) + 60) / 4)))
        if !chunk.isEmpty && !busy && -lastSound.timeIntervalSinceNow < 4 {
            busy = true
            let id = token
            Task {
                let result = await Task.detached(priority: .utility) {
                    (try? Monitor.detect(chunk, rate: rate)) ?? "Check unavailable"
                }.value
                guard token == id else { return }
                busy = false
                language = result
            }
        }
        if failed { message = "Audio save failed" }
        else if -lastData.timeIntervalSinceNow > 1.5 { message = "No mic input" }
        else if -lastSound.timeIntervalSinceNow > 3 { message = "Quiet · check mic" }
        else { message = language }
        warning = message != "English" && message != "Speak English"
        if warning && lastAlert != message && Prefs.sounds { NSSound(named: "Basso")?.play() }
        lastAlert = warning ? message : ""
    }
}

extension Monitor {
    static func check(_ input: String) throws {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: input))
        let monitor = Monitor()
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
        while file.framePosition < file.length {
            try file.read(into: buffer)
            if buffer.frameLength == 0 { break }
            monitor.push(buffer)
        }
        let (level, received, failed, samples, rate) = monitor.read()
        precondition(received && !failed && monitor.read().1 == false)
        monitor.fail()
        precondition(monitor.read().2)
        print(level < 0.003 ? "Quiet" : try detect(samples, rate: rate))
    }
}
