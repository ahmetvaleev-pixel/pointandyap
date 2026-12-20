import AppKit

enum RecordingCopy {
    static func markdown(_ dir: URL) throws -> String {
        let fm = FileManager.default
        var text = try String(contentsOf: dir.appendingPathComponent("session.md"), encoding: .utf8)
        let data = try Data(contentsOf: dir.appendingPathComponent("events.json"), options: .mappedIfSafe)
        struct Sources: Decodable {
            struct Point: Decodable { let url: String?; let app: String?; let window: String? }
            let points: [Point]
            let frames: [Frame]
        }
        let sources = try JSONDecoder().decode(Sources.self, from: data)
        var seen = Set<String>()
        text += "\n## Sources\n"
        for point in sources.points {
            let line = [point.app, point.window, point.url].compactMap { $0 }.joined(separator: " · ")
            if !line.isEmpty && seen.insert(line).inserted { text += "- \(line)\n" }
        }
        text += "\n## Files on this Mac\n"
        let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        for file in files.sorted(by: { $0.path < $1.path }) where !file.hasDirectoryPath {
            text += "- [\(file.lastPathComponent)](\(file.absoluteString))\n"
        }
        var times = [String: String]()
        for frame in sources.frames { times[frame.file] = String(format: "%.2f s", frame.t) }
        for folder in ["frames", "crops"] {
            let url = dir.appendingPathComponent(folder)
            guard fm.fileExists(atPath: url.path) else { continue }
            let images = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            text += "\n### \(folder == "frames" ? "Screenshots" : "Point details")\n"
            for file in images.sorted(by: { $0.path < $1.path }) where !file.hasDirectoryPath {
                let key = folder + "/" + file.lastPathComponent
                text += "\n![\(times[key] ?? key)](\(file.absoluteString))\n"
            }
        }
        return text
    }

    @MainActor static func write(_ text: String, dir: URL, to board: NSPasteboard = .general) -> Bool {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string),
              item.setString(dir.absoluteString, forType: .fileURL) else { return false }
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]) else { return false }
        return board.string(forType: .fileURL) == dir.absoluteString && board.string(forType: .string) == text
    }
}
