#if SIRI_PREVIEW && os(macOS) && arch(arm64) && compiler(>=6.4) && canImport(AppIntents, _version: 301.2.12.2)
import AppIntents
import AppKit

@available(macOS 27.3, *)
@AppIntent(.tool)
struct SubtitleStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Subtitle Status"
    static let description = IntentDescription("Check if Auto Subtitle is working, ready to save, saved or idle.")
    static var supportedModes: IntentModes { .foreground }
    @MainActor static weak var owner: AppModel?

    static func status(busy: Bool, ready: Bool, saved: Bool) -> String {
        if busy { return "Working" }
        if saved { return "Saved" }
        return ready ? "Ready to save" : "Idle"
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let message = Self.owner.map {
            Self.status(busy: $0.busy, ready: $0.result != nil, saved: $0.saved != nil)
        } ?? "Status unavailable"
        return .result(value: message, dialog: "\(message)")
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct ExplainSubtitleTimingIntent: AppIntent {
    static let title: LocalizedStringResource = "Explain Subtitle Timing"
    static let description = IntentDescription("Check the latest local alignment for a constant offset or timing drift without changing subtitles.")
    static var supportedModes: IntentModes { .background }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let summary = try await SubtitleReview.load().timing
        return .result(value: summary, dialog: "\(summary)")
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct ShowFastSubtitlesIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Fast Subtitles"
    static let description = IntentDescription("Show reading speed warnings from the completed job, fastest first.")
    static var supportedModes: IntentModes { .foreground }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @MainActor func perform() async throws -> some IntentResult {
        let rows = try await SubtitleReview.load().fast
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil else {
            throw SubtitleReview.Failure.unavailable
        }
        let alert = NSAlert()
        alert.messageText = rows.isEmpty ? "No reading speed warnings" : "Fast subtitles (\(rows.count))"
        if !rows.isEmpty {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 350, height: 250))
            scroll.hasVerticalScroller = true
            let text = NSTextView(frame: scroll.contentView.bounds)
            text.isEditable = false
            text.isVerticallyResizable = true
            text.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
            text.string = rows.joined(separator: "\n")
            scroll.documentView = text
            alert.accessoryView = scroll
        }
        alert.beginSheetModal(for: window) { _ in }
        return .result()
    }
}

@available(macOS 27.3, *)
struct SubtitleReview: Decodable, Sendable {
    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Complete a subtitle job with this preview and reopen its results. Files are unchanged." }
    }
    struct Evidence: Decodable, Sendable {
        struct Transform: Decodable, Sendable { let scale, offset: Double }
        let accepted: Bool
        let transform: Transform
    }
    struct Warning: Decodable, Sendable {
        let startMs, charactersPerSecond: Double?
        let issues: [String]
    }
    let schema: Int
    let output: String
    let evidence: Evidence?
    let warnings: [Warning]

    var timing: String {
        guard let evidence else { return "This job has no timing comparison. Align an existing subtitle file first." }
        guard evidence.accepted else { return "The timing checks disagree. Review playback before assuming a single offset or rate." }
        let shift = evidence.transform.offset
        let rate = evidence.transform.scale - 1
        let direction = shift > 0 ? "later" : "earlier"
        if abs(rate) > 0.00005 {
            return String(format: "Timing drifts. The fitted correction starts at %+.2f seconds and changes by %+.2f seconds per hour.", shift, rate * 3600)
        }
        if abs(shift) <= 0.1 { return "No significant offset or drift detected." }
        return String(format: "Constant offset. The correction moves subtitles %.2f seconds %@.", abs(shift), direction)
    }

    var fast: [String] {
        warnings.compactMap { item -> (Double, Double)? in
            guard let speed = item.charactersPerSecond, let ms = item.startMs, abs(ms) < 1e12 else { return nil }
            return (speed, ms)
        }.sorted { a, b in
            a.0 == b.0 ? a.1 < b.1 : a.0 > b.0
        }.map { speed, ms in
            let time = Int(abs(ms) / 1000)
            return (ms < 0 ? "-" : "") + String(format: "%02d:%02d:%02d.%03d   %.1f characters/sec",
                time / 3600, time / 60 % 60, time % 60, Int(abs(ms)) % 1000, speed)
        }
    }

    @MainActor static func load() async throws -> Self {
        guard let owner = SubtitleStatusIntent.owner, !owner.busy, let path = owner.result?.report,
              let output = owner.result?.output, path == output + ".report.json" else { throw Failure.unavailable }
        let report = await Task.detached(priority: .userInitiated) { () -> Self? in
            let jobs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Auto Subtitle/Jobs")
            let file = URL(fileURLWithPath: path)
            guard file.resolvingSymlinksInPath().path == path,
                  file.deletingLastPathComponent().deletingLastPathComponent().path == jobs.path,
                  let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, let size = info.fileSize, size <= 32 * 1024 * 1024,
                  let data = try? Data(contentsOf: file) else { return nil }
            return try? JSONDecoder().decode(Self.self, from: data)
        }.value
        guard !Task.isCancelled, !owner.busy, owner.result?.report == path, let report,
              report.schema == 1, report.output == output,
              !report.warnings.contains(where: { item in
                  item.charactersPerSecond == nil && item.issues.contains { $0.hasPrefix("Reading speed") }
              }) else { throw Failure.unavailable }
        return report
    }
}
#endif
