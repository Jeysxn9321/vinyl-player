import Foundation
import MetricKit
import UIKit

/// Keeps the crash and hang reports the system hands to the app, on this device only.
/// Nothing is sent by the app: the person shares the file themselves, from Settings.
enum CrashReports {
    private static let subscriber = Subscriber()
    private static var started = false
    private static let keep = 10

    static func start() {
        guard !started else { return }
        started = true
        MXMetricManager.shared.add(subscriber)
    }

    private static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Reports", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Newest first. The names are ISO dates, so no file dates need to be read.
    static var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    fileprivate static func save(_ data: Data, date: Date) {
        let stamp = ISO8601DateFormatter().string(from: date).replacingOccurrences(of: ":", with: "-")
        var file = folder.appendingPathComponent("\(stamp).json")
        var n = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = folder.appendingPathComponent("\(stamp)_\(n).json")
            n += 1
        }
        try? data.write(to: file, options: .atomic)
        for old in files.dropFirst(keep) { try? FileManager.default.removeItem(at: old) }
    }

    private static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// One text file: what runs the app, then each report.
    @MainActor private static func combined() -> URL? {
        let info = Bundle.main.infoDictionary ?? [:]
        var text = """
        Lunara \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))
        iOS \(UIDevice.current.systemVersion)
        Device \(model)

        """
        let reports = files
        if reports.isEmpty { text += "No crash was recorded.\n" }
        for f in reports {
            text += "\n--- \(f.deletingPathExtension().lastPathComponent) ---\n"
            text += (try? String(contentsOf: f, encoding: .utf8)) ?? ""
            text += "\n"
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("Lunara-report.txt")
        guard (try? text.write(to: out, atomically: true, encoding: .utf8)) != nil else { return nil }
        return out
    }

    @MainActor static func share(from presenter: UIViewController, source: UIView?) {
        guard let file = combined() else { return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // The iPad shows it as a popover, which must point somewhere.
        if let pop = sheet.popoverPresentationController {
            let view: UIView = source ?? presenter.view
            pop.sourceView = view
            pop.sourceRect = source?.bounds ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            if source == nil { pop.permittedArrowDirections = [] }
        }
        presenter.present(sheet, animated: true)
    }

    private final class Subscriber: NSObject, MXMetricManagerSubscriber {
        func didReceive(_ payloads: [MXDiagnosticPayload]) {
            for p in payloads where !(p.crashDiagnostics ?? []).isEmpty || !(p.hangDiagnostics ?? []).isEmpty {
                CrashReports.save(p.jsonRepresentation(), date: p.timeStampEnd)
            }
        }
    }
}
