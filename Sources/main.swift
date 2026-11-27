// Arcane Lantern Bridge (first called Camera Control): a window for the ArcaneLantern open-gate kits (github.com/ArcaneLantern).
// Pick a camera, the app downloads that camera's kit at a known commit and runs the kit's own scripts unchanged
// (runner.sh), showing their output. Nothing here talks to the camera itself. A newer kit on GitHub is offered as an
// update and only replaces the current one after it passes the checks in kit_check.py and its own no-camera tests.
import SwiftUI
import AppKit
import IOKit

/// One camera's kit. `commit` is the version the app was built with; an update the user accepts is recorded beside the
/// kit (cameras/<id>/approved-commit) and used from then on.
struct Camera: Identifiable, Hashable {
    let id: String
    let name: String
    let prefix: String
    let firmware: String
    let commit: String
    var detail = "Records the full sensor area"
    var repo: String { "ArcaneLantern/\(id)-open-gate-test" }
    /// The kit's own page: what works, what to avoid, what is still untested.
    var page: URL { URL(string: "https://github.com/\(repo)#readme")! }
}

let cameras: [Camera] = [
    Camera(id: "zve1", name: "ZV-E1", prefix: "zv", firmware: "2.02", commit: "5a1fa99b270ee3a8672357d3bf87f4c489c1283a",
           detail: "3840 × 2560 at 24p"),
    Camera(id: "a7siii", name: "A7S III", prefix: "s3", firmware: "5.01", commit: "6835a45eb7a2f0a87ad0137d96aedd4a4cd19f06"),
    Camera(id: "fx3", name: "FX3", prefix: "fx3", firmware: "7.02", commit: "489632d92df66d2bc87d08769354e3810d648033"),
    Camera(id: "fx30", name: "FX30", prefix: "fx30", firmware: "6.01", commit: "f1d07a871948cca47458198ac51e152cdc549a66"),
    Camera(id: "fx6", name: "FX6", prefix: "fx6", firmware: "6.02", commit: "6259cd107eaf7817c3550ef656e48bcc2a24b031"),
    Camera(id: "a6700", name: "A6700", prefix: "a6700", firmware: "2.00", commit: "70b65d39a402495b817e37a8b2ced14c0d7a80c1"),
    // FX2: held at this commit on purpose. Newer FX2 kits ask an extra NTSC or PAL question that this app does not answer yet.
    Camera(id: "fx2", name: "FX2", prefix: "fx2", firmware: "1.01", commit: "3ab06831c2b8d8d71e116c098d9bfa4cc697e113"),
]

enum Action: String {
    case install, update, selftest, dry, check, dump, apply, putback, reconnect
    var needsRoot: Bool { self == .check || self == .dump || self == .apply || self == .putback || self == .reconnect }
    var title: String {
        switch self {
        case .install: return "Download"
        case .update: return "Kit update"
        case .selftest: return "Self-test"
        case .dry: return "Dry run"
        case .check: return "Check"
        case .dump: return "Movie-mode check"
        case .apply: return "Apply"
        case .putback: return "Put back"
        case .reconnect: return "Reconnect test"
        }
    }
}

/// What a Sony camera shows as on USB. Read-only: it looks at the I/O Registry and never opens the device.
enum USBState: Equatable {
    case none       // no Sony device
    case drive      // a Sony device with a mass-storage interface: what the kits start from
    case service    // Sony's service mode (054C:02A9 or 0336): a session ran or stopped half way
    case other      // a Sony device that is not a USB drive (another USB Connection Mode, or the brief switch-over)

    static func read() -> USBState {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) == KERN_SUCCESS else { return .none }
        defer { IOObjectRelease(it) }
        var found = USBState.none
        var dev = IOIteratorNext(it)
        while dev != 0 {
            defer { IOObjectRelease(dev); dev = IOIteratorNext(it) }
            guard number(dev, "idVendor") == 0x054C else { continue }
            if [0x02A9, 0x0336].contains(number(dev, "idProduct")) { found = .service; continue }
            var kids: io_iterator_t = 0
            var drive = false
            if IORegistryEntryGetChildIterator(dev, kIOServicePlane, &kids) == KERN_SUCCESS {
                var kid = IOIteratorNext(kids)
                while kid != 0 {
                    if number(kid, "bInterfaceClass") == 8 { drive = true }
                    IOObjectRelease(kid)
                    kid = IOIteratorNext(kids)
                }
                IOObjectRelease(kids)
            }
            if drive { return .drive }
            if found == .none { found = .other }
        }
        return found
    }

    private static func number(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
    }
}

/// The prompt that covers the window whenever the USB cable has to come out and go back in.
struct USBPrompt: Equatable {
    enum Kind: Equatable {
        case replug   // unplug and plug in again; closes by itself once the camera is back as a USB drive
        case movie    // after an apply: unplug, switch to movie mode, plug in, then the user starts the last check
        case checking // the last check is running: keep the cable in
        case done     // finished: safe to unplug, with what to know next
        case advice   // a Check said NOT READY: why, in plain words, and the steps that fix it
    }
    var kind: Kind
    var title: String
    var detail: String
    /// The done card's lines (the first is "You can unplug the camera now").
    var lines: [String] = []
    /// The done card after an apply ends with a caution and a link to the kit's own page.
    var caution = false
    /// Opened by the kit's own "Unplug" line during a run: also closes when the kit moves on to its next step.
    var fromKit = false
    /// The app has seen the camera leave USB (no Sony device at all) since the prompt opened. The ZV-E1's brief switch to
    /// 054C:096F after every session does not count: that is still a Sony device.
    var sawUnplug = false
}

/// Which version of a camera's kit is on this Mac, and the newest one on GitHub.
struct KitInfo: Equatable {
    var installed: String?
    var installedDate: Date?
    var latest: String?
    var latestDate: Date?
    var checking = false
    var checkedAt: Date?
    var unreachable = false
    /// GitHub has a different version that is not older than the one in use.
    var newer: Bool {
        guard let i = installed, let l = latest, i != l else { return false }
        if let a = installedDate, let b = latestDate, b < a { return false }
        return true
    }
}

/// A kit update, while it runs and until its card is closed. `step` counts the steps passed, out of 5.
struct KitUpdate: Equatable {
    var from: Date?
    var to: Date?
    var step = 0
    var failure: String?
    var ended = false
}

/// The one dialog before a run that talks to the camera: the confirmation (Apply, Put back, Reconnect test) and, only when
/// sudo doesn't remember it, the Mac password.
struct RunDialog: Equatable {
    var action: Action
    var needsPassword: Bool
    var error: String?
}

/// Holds the typed password between the field and sudo. Never published, logged or saved; emptied as soon as it is used.
final class PasswordBox { var text = "" }

@MainActor
final class Model: ObservableObject {
    @Published var camera = cameras[0]
    @Published var installed: Set<String> = []
    @Published var typedFirmware: [String: String] = [:]

    @Published var log = ""
    @Published var callout: [String] = []
    @Published var running: Action?
    @Published var status = ""
    @Published var failed = false
    @Published var showDetails = false
    /// The confirmation / password dialog, when one is open.
    @Published var dialog: RunDialog?
    let passwordBox = PasswordBox()

    /// What the Mac sees on USB right now, read from the I/O Registry every 2 seconds. Nothing is sent to the camera.
    @Published var usb: USBState = .none
    /// Cameras whose last Check in this app session said READY. Apply unlocks only for these.
    @Published var ready: Set<String> = []
    /// Step 1's tick boxes (the camera-side steps the app can't see).
    @Published var ticks: Set<Int> = []
    /// The plug / unplug prompt, when one is needed.
    @Published var prompt: USBPrompt?
    /// Why the last Check said NOT READY and what to do, in one line (shown under the buttons until the next Check).
    @Published var notReady: String?
    /// Kit versions, by camera id.
    @Published var kits: [String: KitInfo] = [:]
    /// The kit update card, while an update runs and until it is closed.
    @Published var update: KitUpdate?
    /// Height of everything above the log, measured, so the window can fit it.
    @Published var contentHeight: CGFloat = 0

    @Published var openGate = true
    @Published var screenSteps = true
    @Published var headerHeight = true

    let support: URL
    private let logURL: URL
    private var offset: UInt64 = 0
    private var timer: Timer?
    private var process: Process?
    private var answers: URL?
    private var sawExit = false
    private var demo = false
    private var usbTimer: Timer?
    private var appMovie = false     // the running apply left its closing movie-mode session to the app
    private var serviceSeen = 0      // polls in a row that saw the camera in service mode while nothing ran
    /// The kit asked for a replug. Shown only if the camera hasn't come back 5 seconds later: on the ZV-E1 it always came
    /// back by itself within a few seconds, and the prompt flashing up and away between steps was just noise.
    private var pendingReplug: (since: Date, prompt: USBPrompt)?
    private var movieBeforeCheck: USBPrompt?   // the movie prompt, to put back if the check doesn't start
    private var appliedSteps: Int?             // from the kit's "All N steps passed"
    private var lastSession: String?           // the kit's newest "Session folder:"
    /// What the running Check's report says: places holding open-gate values, places holding stock values, and
    /// identity files that differ from the firmware the kit is for.
    private var seen = (applied: 0, stock: 0, differ: 0)

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        support = base.appendingPathComponent("ArcaneLanternBridge", isDirectory: true)
        // Earlier versions kept everything in "CameraControl", and before that "ZVE1Control": carry that folder over once.
        // The kits and their Python environments move with it (the runner starts each one by its path inside the folder).
        for earlier in ["CameraControl", "ZVE1Control"] {
            let old = base.appendingPathComponent(earlier, isDirectory: true)
            if FileManager.default.fileExists(atPath: old.path), !FileManager.default.fileExists(atPath: support.path) {
                try? FileManager.default.moveItem(at: old, to: support)
            }
        }
        logURL = support.appendingPathComponent("last-run.log")
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        refreshInstalled()
        usb = USBState.read()
        usbTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.demo else { return }
                let now = USBState.read()
                if now != self.usb { self.usb = now }
                self.updatePrompt()
            }
        }
        // Only for looking at the layout (ZVE1_DEMO=idle, run or new): sample text, nothing is run.
        if let mode = ProcessInfo.processInfo.environment["ZVE1_DEMO"] {
            demo = true
            installed = mode == "new" ? [] : ["zve1"]
            usb = mode == "new" ? .none : .drive
            if mode != "new" { typedFirmware["zve1"] = "2.02" }
            let day = { (d: Int) in Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12)) }
            if mode != "new" {
                let have = String(repeating: "a", count: 40)
                kits["zve1"] = KitInfo(installed: have, installedDate: day(26), latest: have, latestDate: day(26), checkedAt: Date())
            }
            if ["update", "updating", "updatefail", "updated"].contains(mode) {
                kits["zve1"]?.latest = String(repeating: "b", count: 40); kits["zve1"]?.latestDate = day(28)
            }
            if mode == "updating" { running = .update; status = "Kit update: running"; update = KitUpdate(from: day(26), to: day(28), step: 3) }
            if mode == "updatefail" {
                status = "Kit not updated"
                update = KitUpdate(from: day(26), to: day(28), step: 2, failure: "the new kit asks different questions (it now also asks \"Type NTSC or PAL:\").", ended: true)
            }
            if mode == "updated" {
                kits["zve1"]?.installed = kits["zve1"]?.latest; kits["zve1"]?.installedDate = day(28); status = "Kit updated"
                update = KitUpdate(from: day(26), to: day(28), step: 5, ended: true)
            }
            if mode == "replug" {
                running = .apply; status = "Step 2 of 6"; usb = .none
                prompt = USBPrompt(kind: .replug, title: "Unplug the cable, then reconnect it",
                                   detail: "Step 2 of 6 is waiting for the camera. Keep the camera on — don't pull the battery.",
                                   fromKit: true, sawUnplug: true)
            }
            if mode == "movie" {
                usb = .none; status = "Apply: finished"
                prompt = USBPrompt(kind: .movie, title: "Switch to movie mode for the last check",
                                   detail: "All steps passed. This final check only reads.", sawUnplug: true)
            }
            if mode == "ready" || mode == "confirm" { ready = ["zve1"]; ticks = [0, 1, 2]; status = "VERDICT READY (stock preflight)" }
            if mode == "confirm" { dialog = RunDialog(action: .apply, needsPassword: true) }
            if mode == "checking" {
                running = .dump; status = "Movie-mode check: running"
                prompt = USBPrompt(kind: .checking, title: "Checking the camera…", detail: "Reads only — keep the cable connected until this finishes.")
            }
            if mode == "notready" { seen = (applied: 107, stock: 30, differ: 0); explainNotReady() }
            if mode == "done" { appliedSteps = 6; status = "Open gate is on"; prompt = appliedDone(", and the camera's own check confirms it.") }
            if mode == "run" {
                running = .apply
                status = "Step 1 of 6"
                showDetails = true
                callout = ["Unplug the USB cable from the camera and plug it in again.",
                           "Do NOT power the camera off or pull the battery: that would leave the steps half done."]
                log = "ZV-E1 2.02, apply: 6 steps\n  1. L13  apply the raw write buffer size dmmwb_zv_v1\n  2. L5  apply the sensor-side design ogsq_zv_v2\n==============================================================================\nStep 1 of 6: L13, apply the raw write buffer size\nWaiting for the camera (Ctrl+C to stop) ..."
            }
        }
        if !demo { refreshKit(camera) }
    }

    // MARK: Kit versions

    /// The kit version to download for a camera: the one an update approved, else the one the app was built with.
    func commit(for c: Camera) -> String {
        let file = dir(c).appendingPathComponent("approved-commit")
        if let text = try? String(contentsOf: file, encoding: .utf8) {
            let sha = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if sha.count == 40, sha.allSatisfy({ $0.isHexDigit }) { return sha }
        }
        return c.commit
    }

    /// Reads which kit version is on this Mac, then asks GitHub for the newest one (at most every 10 minutes, unless
    /// forced). Nothing is downloaded or changed: this only looks.
    func refreshKit(_ c: Camera, force: Bool = false) {
        guard !demo, installed.contains(c.id) else { return }
        var info = kits[c.id] ?? KitInfo()
        let stale = force || info.checkedAt.map { Date().timeIntervalSince($0) > 600 } ?? true
        if stale { info.checking = true }
        kits[c.id] = info
        let kit = dir(c).appendingPathComponent("kit").path, repo = c.repo, id = c.id
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let local = Self.tool("/usr/bin/git", ["-C", kit, "log", "-1", "--format=%H %cI"]).split(separator: " ")
            let sha = local.first.map(String.init)
            let date = local.count > 1 ? ISO8601DateFormatter().date(from: String(local[1])) : nil
            let remote = stale ? Self.latestOnGitHub(repo) : nil
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self else { return }
                    var k = self.kits[id] ?? KitInfo()
                    k.installed = sha
                    k.installedDate = date
                    if stale {
                        k.checking = false
                        k.checkedAt = Date()
                        k.unreachable = remote == nil
                        if let remote { k.latest = remote.sha; k.latestDate = remote.date }
                    }
                    self.kits[id] = k
                }
            }
        }
    }

    /// The newest commit of a kit's repository: from GitHub's API (which also gives its date), or from git when the API
    /// does not answer (then without a date). Sends nothing but the repository's name.
    nonisolated static func latestOnGitHub(_ repo: String) -> (sha: String, date: Date?)? {
        var found: (sha: String, date: Date?)?
        if let url = URL(string: "https://api.github.com/repos/\(repo)/commits/HEAD") {
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("ArcaneLanternBridge", forHTTPHeaderField: "User-Agent")
            let done = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: request) { data, response, _ in
                defer { done.signal() }
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let sha = json["sha"] as? String, sha.count == 40 else { return }
                let when = ((json["commit"] as? [String: Any])?["committer"] as? [String: Any])?["date"] as? String
                found = (sha, when.flatMap { ISO8601DateFormatter().date(from: $0) })
            }.resume()
            _ = done.wait(timeout: .now() + 12)
        }
        if found == nil {
            let out = tool("/usr/bin/git", ["ls-remote", "https://github.com/\(repo).git", "HEAD"])
            if let sha = out.split(whereSeparator: { $0 == "\t" || $0 == " " }).first, sha.count == 40 { found = (String(sha), nil) }
        }
        return found
    }

    /// Runs a small tool and returns what it printed.
    nonisolated static func tool(_ path: String, _ args: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        p.environment = env
        do { try p.run() } catch { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Switches to the newer kit, if it passes every check. Nothing is sent to the camera.
    func startUpdate() {
        guard running == nil, dialog == nil, let k = kits[camera.id], k.newer else { return }
        update = KitUpdate(from: k.installedDate, to: k.latestDate)
        start(.update, password: nil)
    }

    // MARK: Prompts

    /// Follows the cable for an open prompt, and opens one when the camera is stuck in service mode while nothing runs.
    private func updatePrompt() {
        if usb == .service && running == nil && prompt == nil && dialog == nil { serviceSeen += 1 } else { serviceSeen = 0 }
        if prompt == nil, let pending = pendingReplug, Date().timeIntervalSince(pending.since) >= 5 {
            prompt = pending.prompt
            pendingReplug = nil
        }
        if var p = prompt {
            if usb == .none && !p.sawUnplug { p.sawUnplug = true; prompt = p }
            if p.kind == .replug && p.sawUnplug && usb == .drive { prompt = nil }
        } else if serviceSeen >= 4 {
            prompt = USBPrompt(kind: .replug, title: "Unplug the cable, then reconnect it",
                               detail: "Left in service mode by a run that stopped. Keep the camera on.")
        }
    }

    /// Counts one line of a Check report: what each patched place holds now (TARGET = open-gate value, STOCK), and how
    /// many identity files differ from the firmware the kit is for.
    nonisolated static func tally<S: StringProtocol>(_ line: S, into seen: inout (applied: Int, stock: Int, differ: Int)) {
        let t = line.trimmingCharacters(in: .whitespaces)
        let numbers = { t.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) } }
        if t.hasPrefix("coprocessor ") || t.hasPrefix("lm ") {
            if t.contains(" TARGET") { seen.applied += 1 } else if t.contains(" STOCK") { seen.stock += 1 }
        } else if t.hasPrefix("av-cam.bin sites:"), numbers().count >= 2 {
            seen.stock += numbers()[0]; seen.applied += numbers()[1]
        } else if t.hasPrefix("identity:"), numbers().count >= 2 {
            seen.differ = numbers()[1]
        }
    }

    /// A Check said NOT READY. Says why in plain words, from what its report showed, and what to do about it.
    func explainNotReady() {
        failed = true
        // The session's saved report lists every place; the log only shows a few of them.
        if let folder = lastSession,
           let bytes = try? Data(contentsOf: URL(fileURLWithPath: folder + "/\(camera.prefix)_report.txt")) {
            let report = String(decoding: bytes, as: UTF8.self)
            var full = (applied: 0, stock: 0, differ: 0)
            for line in report.split(separator: "\n") { Self.tally(line, into: &full) }
            if full.applied + full.stock > 0 { seen = full }
        }
        let name = camera.name
        if seen.differ > 0 {
            status = "Not ready: firmware doesn't match"
            notReady = "Not ready: the camera's software isn't the firmware \(camera.firmware) this kit is built for."
            prompt = USBPrompt(kind: .advice, title: "Not ready: this \(name) doesn't match the kit",
                               detail: "Its software isn't the firmware \(camera.firmware) this kit is built for, so nothing can be applied.",
                               lines: ["Check the version on the camera (Menu → Setup → Version)",
                                       "Look for a newer kit: More → Check for a Newer Kit"])
        } else if seen.applied > 0 && seen.stock > 0 {
            status = "Not ready: half-applied"
            notReady = "Not ready: half-applied from an earlier Apply. Pull the battery for 10 seconds, then check again."
            prompt = USBPrompt(kind: .advice, title: "Not ready: the camera is half-applied",
                               detail: "Part of an earlier Apply is still in its memory and part is back to stock. That is what the power switch leaves behind; only a battery pull clears all of it. Don't record until then: clips can come out letterboxed, and 60p can crash the camera.",
                               lines: ["Unplug the cable",
                                       "Take the battery out for 10 seconds, reinsert and turn on in Stills mode",
                                       "Reconnect the cable and run Check camera again"])
        } else {
            status = "Not ready"
            notReady = "Not ready: the kit's check didn't pass. Pull the battery for 10 seconds, then check again."
            prompt = USBPrompt(kind: .advice, title: "Not ready",
                               detail: "The kit's check didn't pass, and its report doesn't say more than that. Start from a clean power-on and check again. If it still says this, the log has the details.",
                               lines: ["Unplug the cable",
                                       "Take the battery out for 10 seconds, reinsert and turn on in Stills mode",
                                       "Reconnect the cable and run Check camera again"])
        }
    }

    /// The user skipped the last check after an apply.
    func skipMovieCheck() {
        status = "Open gate is on (check skipped)"
        log += "\nMovie-mode check skipped. If the live view is glitchy: start and stop a short recording.\n"
        prompt = appliedDone(". The movie-mode check was skipped; if the live view is glitchy, start and stop a short recording.")
    }

    /// The done card after an apply. `note` finishes the sentence "All N steps passed".
    func appliedDone(_ note: String, title: String = "Done. Open gate is on") -> USBPrompt {
        let steps = appliedSteps.map { "All \($0) steps passed" } ?? "All the steps passed"
        var lines = ["You can unplug the camera now"]
        if camera.id == "zve1" {
            lines += ["Record at XAVC HS 4K or XAVC S 4K, 24p only. 60p can crash the camera.",
                      "If the camera's screen looks purple or glitchy, record for a few seconds. That clears it.",
                      "Don't play open-gate clips back on the camera: playback may crash or freeze it.",
                      "Keep the camera switched on. Switching it off ends open gate, and getting it back takes a battery pull and a new Apply.",
                      "To return to stock, take the battery out for 10 seconds. Do that before recording anything if the camera has been switched off."]
        } else {
            lines += ["Record at 4K 24p only while it's applied.",
                      "Don't play open-gate clips back on the camera: playback may crash or freeze it.",
                      "Keep the camera switched on while you use open gate.",
                      "To return to stock, take the battery out for 10 seconds."]
        }
        return USBPrompt(kind: .done, title: title, detail: steps + note, lines: lines, caution: true)
    }

    /// The camera's own verdict in the newest session's raw result. The kit's desktop reader can say NOT READY for an
    /// applied camera when the dump has unrelated "!!" lines (two log files cut at 2048 bytes did that on 2026-11-26).
    func cameraSaysApplied() -> Bool {
        // Read as bytes, not text: a dump's result also holds raw pieces of the camera's logs, which are not valid text
        // (reading it as UTF-8 failed on the first real run, 2026-11-27, and the done card wrongly said "not confirmed").
        guard let folder = lastSession,
              let data = try? Data(contentsOf: URL(fileURLWithPath: folder + "/readcheck_result.txt")) else { return false }
        return data.range(of: Data("VERDICT READY (open gate applied)".utf8)) != nil
    }

    func dir(_ c: Camera) -> URL { support.appendingPathComponent("cameras/\(c.id)", isDirectory: true) }
    var resultsFolder: URL { dir(camera).appendingPathComponent("kit/windows/camera_private", isDirectory: true) }
    var isInstalled: Bool { installed.contains(camera.id) }
    var firmware: String { (typedFirmware[camera.id] ?? "").trimmingCharacters(in: .whitespaces) }
    var firmwareEntered: Bool { !firmware.isEmpty }

    /// True when this camera's kit can leave its closing movie-mode session to the app (apply takes --no-movie-session and
    /// the runner has a read-only dump).
    func appRunsMovieCheck(_ c: Camera) -> Bool {
        let tools = dir(c).appendingPathComponent("kit/windows/tools/camera_tests/CT6_memory_read_check")
        let apply = (try? String(contentsOf: tools.appendingPathComponent("\(c.prefix)_apply.py"), encoding: .utf8)) ?? ""
        let run = (try? String(contentsOf: tools.appendingPathComponent("\(c.prefix)_run.py"), encoding: .utf8)) ?? ""
        return apply.contains("--no-movie-session") && run.contains("\"dump\":")
    }

    func refreshInstalled() {
        if demo { return }
        installed = Set(cameras.filter {
            FileManager.default.isExecutableFile(atPath: dir($0).appendingPathComponent("kit/macos/.venv/bin/python").path)
        }.map(\.id))
    }

    func select(_ c: Camera) {
        guard running == nil, c != camera else { return }
        camera = c
        log = ""; callout = []; status = ""; failed = false; ticks = []; notReady = nil
        refreshKit(c)
    }

    /// Runs one action. Anything that talks to the camera goes through sudo: one dialog first when there is something to
    /// confirm or sudo needs the password; none at all for Check when sudo still remembers it.
    func run(_ action: Action) {
        guard running == nil, dialog == nil else { return }
        guard action.needsRoot else { start(action, password: nil); return }
        let confirm = action == .apply || action == .putback || action == .reconnect
        let remembered = Self.sudoRemembers()
        if remembered && !confirm { start(action, password: nil); return }
        passwordBox.text = ""
        dialog = RunDialog(action: action, needsPassword: !remembered)
    }

    func confirmDialog() {
        guard let d = dialog else { return }
        var password: String?
        if d.needsPassword {
            guard !passwordBox.text.isEmpty else { dialog?.error = "Enter your Mac password first."; return }
            password = passwordBox.text
        }
        passwordBox.text = ""
        dialog = nil
        start(d.action, password: password)
    }

    func cancelDialog() {
        passwordBox.text = ""
        dialog = nil
    }

    /// True when sudo still remembers the password from a run a few minutes ago. `sudo -n -v` never asks: it fails when it
    /// would have to.
    static func sudoRemembers() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", "-v"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private func start(_ action: Action, password: String?) {
        guard running == nil, let runner = Bundle.main.path(forResource: "runner", ofType: "sh") else { return }
        let cam = camera
        var extra: [String] = []
        var answersPath = "-"
        var commit = self.commit(for: cam)
        let options = (screenSteps ? [] : ["--no-screen"])
        switch action {
        case .install, .selftest: break
        case .update:
            extra = [cam.firmware]
            commit = kits[cam.id]?.latest ?? commit
        case .dry:
            extra = options + (headerHeight ? [] : ["--no-meta"])
        case .check, .dump:
            extra = ["--firmware-shown", firmware]
        case .reconnect:
            extra = [firmware]
        case .apply, .putback:
            extra = options + (action == .apply && !headerHeight ? ["--no-meta"] : [])
            // The kit's own closing session in movie mode starts as soon as the camera has left USB and come back. After every
            // session the ZV-E1 briefly shows as another USB device (054C:096F) by itself, which counts as leaving, so that
            // session could start before anyone had switched to movie mode. The app runs it instead, after its own prompt.
            appMovie = action == .apply && appRunsMovieCheck(cam)
            if appMovie { extra.append("--no-movie-session") }
            // The kit asks two questions on its input: the firmware version, and a typed YES. The version is what the user
            // typed in this window (the kit still compares it itself); the YES is only written after the confirmation dialog.
            let file = support.appendingPathComponent("answers-\(UUID().uuidString).txt")
            try? "\(firmware)\nYES\n".write(to: file, atomically: true, encoding: .utf8)
            answers = file
            answersPath = file.path
        }
        try? FileManager.default.createDirectory(at: dir(cam), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: logURL)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        offset = 0
        sawExit = false
        failed = false
        log = ""
        callout = []
        status = "\(action.title): running"
        running = action
        pendingReplug = nil
        if action == .apply { appliedSteps = nil }
        if action == .check { seen = (applied: 0, stock: 0, differ: 0); notReady = nil }
        if action == .dump {
            movieBeforeCheck = prompt
            prompt = USBPrompt(kind: .checking, title: "Checking the camera…", detail: "Reads only — keep the cable connected until this finishes.")
        }

        let owner = action.needsRoot ? "\(getuid()):\(getgid())" : "-"
        let args = [runner, action.rawValue, dir(cam).path, logURL.path, answersPath, owner, cam.prefix, cam.repo, commit] + extra
        let p = Process()
        let input = Pipe()
        let errors = Pipe()
        if action.needsRoot {
            // sudo, started from this app, not macOS's password dialog (osascript "with administrator privileges"): on
            // macOS 27 a command started from that dialog runs under the authtrampoline service and is refused the camera's
            // USB interface ("IOCreatePlugInInterfaceForService: out of resources"); the same command through sudo gets it.
            // With a password: -S reads it from the input pipe, -p "" prints no prompt, and sudo then remembers it for a few
            // minutes (its own timestamp), so the next run needs none. Without: -n, which fails instead of asking.
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = (password == nil ? ["-n", "--", "/bin/bash"] : ["-S", "-p", "", "--", "/bin/bash"]) + args
            p.standardInput = input
            p.standardError = errors
        } else {
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = args
            p.standardError = FileHandle.nullDevice
        }
        p.standardOutput = FileHandle.nullDevice
        p.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            // Only sudo's own messages land here: runner.sh sends all of its output to the log file.
            let said = action.needsRoot ? String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self) : ""
            Task { @MainActor in self?.finished(code, sudoSaid: said) }
        }
        do {
            try p.run()
            if let password {
                input.fileHandleForWriting.write(Data((password + "\n").utf8))
                try? input.fileHandleForWriting.close()
            }
        } catch {
            log = "Could not start: \(error.localizedDescription)\n"
            running = nil
            failed = true
            status = "\(action.title): could not start"
            return
        }
        process = p
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readLog() }
        }
    }

    func stop() {
        // Only runs without the camera can be stopped from here: a live run belongs to root, and stopping one half way
        // would leave the steps half applied.
        guard let a = running, !a.needsRoot else { return }
        process?.terminate()
    }

    private func readLog() {
        guard let h = try? FileHandle(forReadingFrom: logURL) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        guard let data = try? h.readToEnd(), !data.isEmpty else { return }
        offset += UInt64(data.count)
        let text = String(decoding: data, as: UTF8.self)
        var shown = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("### EXIT") { sawExit = true; continue }
            if line.hasPrefix("@@ ") {                    // the kit update's progress marks (runner.sh, kit_check.py)
                let mark = line.dropFirst(3)
                if mark.hasPrefix("step "), let n = Int(mark.dropFirst(5)) { update?.step = max(update?.step ?? 0, n) }
                if mark.hasPrefix("FAILED ") {
                    update?.failure = String(mark.dropFirst(7))
                    shown += "Not updated: " + mark.dropFirst(7) + "\n"
                }
                continue
            }
            shown += line + "\n"
            if line.hasPrefix(">>>") {
                let said = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                // The replug and movie-mode lines belong to the prompt, not the banner.
                let forPrompt = said.hasPrefix("Unplug the USB cable") || said.hasPrefix("Do NOT power the camera off")
                    || (appMovie && said.contains("switch to MOVIE mode"))
                if !forPrompt {
                    callout.append(said)
                    if callout.count > 5 { callout.removeFirst(callout.count - 5) }
                }
                if said.hasPrefix("Unplug the USB cable") && prompt == nil && pendingReplug == nil {
                    let waiting = status.hasPrefix("Step ") ? "\(status) is waiting for the camera. " : ""
                    pendingReplug = (Date(), USBPrompt(kind: .replug, title: "Unplug the cable, then reconnect it",
                                                       detail: waiting + "Keep the camera on — don't pull the battery.",
                                                       fromKit: true))
                }
            } else if line.hasPrefix("Step ") || line.hasPrefix("=====") {
                callout = []
                pendingReplug = nil
                if prompt?.fromKit == true { prompt = nil }
            }
            if running == .check { Self.tally(line, into: &seen) }   // the log shows a short version of the report
            if line.hasPrefix("Session folder: ") { lastSession = String(line.dropFirst("Session folder: ".count)) }
            if line.hasPrefix("All "), line.contains(" steps passed"),
               let n = Int(line.dropFirst(4).prefix { $0.isNumber }) { appliedSteps = n }
            if line.hasPrefix("Step "), let colon = line.firstIndex(of: ":") { status = String(line[..<colon]) }
            if line.contains("VERDICT") { status = String(line).trimmingCharacters(in: .whitespaces) }
        }
        if text.hasSuffix("\n") { shown.removeLast() }
        log += shown
    }

    private func finished(_ code: Int32, sudoSaid: String = "") {
        timer?.invalidate(); timer = nil
        readLog()
        if let a = answers { try? FileManager.default.removeItem(at: a); answers = nil }
        let action = running
        running = nil
        process = nil
        callout = []
        refreshInstalled()
        guard let action else { return }
        defer { appMovie = false; pendingReplug = nil; movieBeforeCheck = nil }
        let verdict = status.contains("VERDICT") ? status : nil
        if !sawExit && action.needsRoot {
            // sudo stopped before anything ran.
            if !sudoSaid.isEmpty { log += sudoSaid }
            log += "\nNothing was sent to the camera.\n"
            if action == .dump, let before = movieBeforeCheck { prompt = before }
            let wrong = sudoSaid.contains("incorrect password") || sudoSaid.contains("Sorry, try again")
            if wrong || sudoSaid.contains("password is required") {
                status = ""
                passwordBox.text = ""
                dialog = RunDialog(action: action, needsPassword: true,
                                   error: wrong ? "That password wasn't accepted. Nothing was sent to the camera." : nil)
            } else {
                failed = true
                showDetails = true
                status = "Not started. See the log."
            }
            return
        }
        if action == .install { refreshKit(camera) }
        if action == .update {
            var u = update ?? KitUpdate()
            u.ended = true
            if code == 0 && sawExit && u.step >= 5 {
                status = "Kit updated"
                ready.remove(camera.id)                   // a new kit needs its own READY before Apply
            } else {
                if u.failure == nil { u.failure = "the update did not finish. The log has the details." }
                status = "Kit not updated"
            }
            update = u
            refreshKit(camera)
            return
        }
        if code == 0 {
            status = verdict ?? "\(action.title): finished"
        } else {
            failed = true
            showDetails = true
            status = verdict ?? "\(action.title): stopped. See the log."
        }
        if action != .dump && verdict?.contains("NOT READY") == true { failed = true }
        // Apply needs a fresh READY: from this Check, and again after any apply or put back.
        switch action {
        case .check:
            if code == 0, let v = verdict, v.contains("VERDICT READY") {
                ready.insert(camera.id)
            } else {
                ready.remove(camera.id)
                if verdict?.contains("NOT READY") == true { explainNotReady() }
            }
        case .apply, .putback:
            ready.remove(camera.id)
        default: break
        }
        // A replug the kit asked for at the very end (the reconnect test's NEEDS THE CABLE) still needs its prompt.
        if let pending = pendingReplug, prompt == nil { prompt = pending.prompt }
        switch action {
        case .apply where code == 0 && sawExit:
            prompt = appMovie
                ? USBPrompt(kind: .movie, title: "Switch to movie mode for the last check",
                            detail: "All steps passed. This final check only reads.")
                : appliedDone(".")
        case .putback where code == 0 && sawExit:
            prompt = USBPrompt(kind: .done, title: "Done. The camera is back to stock", detail: "Every step was put back.",
                               lines: ["You can unplug the camera now", "A battery pull also clears everything, to be sure."])
        case .dump:
            let confirmed = code == 0 && cameraSaysApplied()
            failed = !confirmed
            status = confirmed ? "Open gate is on" : (code == 0 ? "Movie-mode check finished. See the log." : "Movie-mode check stopped. See the log.")
            prompt = confirmed
                ? appliedDone(", and the camera's own check confirms it.")
                : appliedDone(code == 0 ? ". The camera's own check didn't confirm it: read the log before recording."
                                        : ". The check didn't finish: read the log before recording.",
                              title: "Applied, but not confirmed")
        default: break
        }
    }

}

// MARK: - Look

enum Theme {
    /// The one accent colour. Change this line to recolour the app.
    static let accent = Color(red: 0.373, green: 0.816, blue: 0.541)   // #5FD08A
    static let bg = Color(red: 0.063, green: 0.067, blue: 0.075)
    static let panel = Color(red: 0.090, green: 0.094, blue: 0.106)
    static let line = Color.white.opacity(0.09)
    static let text = Color(red: 0.95, green: 0.95, blue: 0.96)
    static let dim = Color.white.opacity(0.58)
    static let faint = Color.white.opacity(0.36)
    static let good = Color(red: 0.37, green: 0.82, blue: 0.54)
    static let bad = Color(red: 1.0, green: 0.47, blue: 0.44)
}

/// The window's own blurred, see-through background (the sidebar).
struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct Switch: View {
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            Capsule()
                .fill(isOn ? Theme.accent : Color.white.opacity(0.14))
                .frame(width: 38, height: 22)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 18, height: 18).padding(2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "On" : "Off")
    }
}

struct PillButton: ButtonStyle {
    var primary = false
    var enabled = true
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1).fixedSize()
            .font(.system(size: compact ? 12 : 13, weight: primary ? .semibold : .regular))
            .foregroundStyle(primary ? Color.black.opacity(0.85) : Theme.text)
            .padding(.horizontal, compact ? 11 : 16).padding(.vertical, compact ? 5 : 8)
            .background(primary ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(primary ? Color.clear : Color.white.opacity(0.16), lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}

/// One numbered step: a card with a number badge and a title over its content.
struct StepCard<Content: View>: View {
    let number: Int
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text(String(format: "%02d", number)).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.accent)
                    .frame(width: 24, height: 24)
                    .background(Theme.accent.opacity(0.16), in: Circle())
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
            }
            content.padding(.leading, 29)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// One line of the USB prompt: an optional step number, the text, and a live mark (done, waiting, or later).
struct PromptRow: View {
    enum Mark { case done, waiting, later, bullet, failed }
    var number: Int? = nil
    let mark: Mark?
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if let number {
                Text("\(number)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 18, height: 18).background(Theme.accent.opacity(0.16), in: Circle())
            } else {
                markView.frame(width: 18, height: 18)
            }
            Text(text).font(.system(size: 13))
                .foregroundStyle(mark == .done ? Theme.accent : (mark == .later ? Theme.faint : (mark == .failed ? Theme.text : Theme.dim)))
                .fixedSize(horizontal: false, vertical: true)
            if number != nil, mark != nil {
                Spacer(minLength: 6)
                markView.frame(width: 18, height: 18)
            }
        }
    }
    @ViewBuilder var markView: some View {
        switch mark {
        case .done: Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
        case .waiting: ProgressView().controlSize(.small).scaleEffect(0.6)
        case .later: Image(systemName: "circle").font(.system(size: 11)).foregroundStyle(Theme.faint)
        case .bullet: Circle().fill(Theme.faint).frame(width: 4, height: 4)
        case .failed: Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.bad)
        case nil: EmptyView()
        }
    }
}

/// A password field that takes the keyboard when it appears and runs `onSubmit` on Return. What is typed goes only into
/// `box` (not SwiftUI state), so it can be emptied the moment it is used.
struct PasswordField: NSViewRepresentable {
    let box: PasswordBox
    let onSubmit: () -> Void
    func makeNSView(context: Context) -> NSSecureTextField {
        let f = NSSecureTextField()
        f.placeholderString = "Password"
        f.bezelStyle = .roundedBezel
        f.delegate = context.coordinator
        f.target = context.coordinator
        f.action = #selector(Coordinator.submit)
        DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        return f
    }
    func updateNSView(_ f: NSSecureTextField, context: Context) {
        context.coordinator.parent = self
        if box.text.isEmpty && !f.stringValue.isEmpty { f.stringValue = "" }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PasswordField
        init(_ parent: PasswordField) { self.parent = parent }
        func controlTextDidChange(_ note: Notification) {
            if let f = note.object as? NSTextField { parent.box.text = f.stringValue }
        }
        @objc func submit() { parent.onSubmit() }
    }
}

/// The measured height of everything above the log.
struct ContentHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct ContentView: View {
    @StateObject private var m = Model()

    var statusColor: Color {
        if m.running != nil { return Theme.accent }
        if m.failed { return Theme.bad }
        if m.status.contains("READY") || m.status.contains("finished") || m.status.hasPrefix("Open gate is on") { return Theme.good }
        return Theme.faint
    }

    /// The window is only as tall as what it shows: everything above the log (measured), plus the log when it is open.
    var minHeight: CGFloat {
        max(360, m.contentHeight + 60) + (m.showDetails ? 200 : 0)
    }

    /// Grows or shrinks the window to `height`, keeping its top edge where it is.
    func fitWindow(to height: CGFloat) {
        guard let w = NSApp.windows.first(where: { $0.contentView != nil }) else { return }
        var f = w.frame
        let h = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: f.width, height: height)).height
        f.origin.y += f.height - h
        f.size.height = h
        w.setFrame(f, display: true, animate: w.isVisible && ProcessInfo.processInfo.environment["ZVE1_SNAPSHOT"] == nil)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.line).frame(width: 1)
            detail
        }
        .overlay { if let p = m.prompt { promptOverlay(p) } }
        .overlay { if let d = m.dialog { dialogOverlay(d) } }
        .overlay { if let u = m.update { updateOverlay(u) } }
        .frame(minWidth: 700, minHeight: minHeight)
        .background(Theme.bg)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onAppear {
            // Open fitted, whatever height the window was left at last time.
            DispatchQueue.main.async { fitWindow(to: minHeight) }
            snapshotIfAsked()
        }
        .onChange(of: minHeight) { h in fitWindow(to: h) }
    }

    /// The plug / unplug prompt over a dimmed window. It takes every click, so nothing behind it can be pressed.
    func promptOverlay(_ p: USBPrompt) -> some View {
        let back = p.sawUnplug && m.usb == .drive
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Group {
                        switch p.kind {
                        case .checking: ProgressView().controlSize(.small)
                        case .done: Image(systemName: p.title.hasPrefix("Done") ? "checkmark.circle" : "exclamationmark.circle")
                                .foregroundStyle(p.title.hasPrefix("Done") ? Theme.accent : Theme.bad)
                        case .advice: Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.bad)
                        case .movie: Image(systemName: "film").foregroundStyle(Theme.accent)
                        case .replug: Image(systemName: "cable.connector").foregroundStyle(Theme.accent)
                        }
                    }
                    .font(.system(size: 19)).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(p.detail).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if p.kind == .checking {
                    EmptyView()
                } else if p.kind == .done {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(p.lines.enumerated()), id: \.offset) { i, line in
                            PromptRow(mark: i == 0 ? .done : .bullet, text: line)
                        }
                    }
                    .padding(.leading, 35)
                    if p.caution {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("These are experimental features, still being tested. Use them with care, and not on a shoot you can't repeat.")
                                .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                            Button { NSWorkspace.shared.open(m.camera.page) } label: {
                                HStack(spacing: 4) {
                                    Text("Read what to avoid on the \(m.camera.name) kit's page")
                                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                                }
                                .font(.system(size: 12)).foregroundStyle(Theme.accent).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                    HStack { Spacer(); Button("OK") { m.prompt = nil }.buttonStyle(PillButton(primary: true)) }
                } else if p.kind == .advice {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(p.lines.enumerated()), id: \.offset) { i, line in
                            PromptRow(number: i + 1, mark: nil, text: line)
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Show log") { m.showDetails = true; m.prompt = nil }.buttonStyle(PillButton())
                        Button("OK") { m.prompt = nil }.buttonStyle(PillButton(primary: true))
                    }
                } else if p.kind == .replug {
                    VStack(alignment: .leading, spacing: 7) {
                        PromptRow(mark: p.sawUnplug ? .done : .waiting, text: p.sawUnplug ? "Unplugged" : "Unplug the cable")
                        PromptRow(mark: back ? .done : (p.sawUnplug ? .waiting : .later),
                                  text: back ? "Back as a USB drive" : "Reconnect the cable")
                    }
                    .padding(.leading, 35)
                    if m.running == nil {
                        HStack { Spacer(); Button("Close") { m.prompt = nil }.buttonStyle(PillButton()) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        PromptRow(number: 1, mark: p.sawUnplug ? .done : .waiting, text: "Unplug the cable")
                        PromptRow(number: 2, mark: nil, text: m.camera.id == "zve1"
                                  ? "Press Still/Movie/S&Q until the camera is in movie mode (XAVC HS 4K or XAVC S 4K, 24p)"
                                  : "Switch the camera to movie mode, 4K at 24p")
                        PromptRow(number: 3, mark: nil, text: "Look at the rear screen for 5 seconds — right, or glitchy?")
                        PromptRow(number: 4, mark: back ? .done : (p.sawUnplug ? .waiting : .later),
                                  text: "Reconnect the cable, still in movie mode")
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Skip") { m.skipMovieCheck() }.buttonStyle(PillButton())
                        Button("Run the check") { m.run(.dump) }
                            .buttonStyle(PillButton(primary: true, enabled: back))
                            .disabled(!back)
                    }
                    Text(back ? "The camera is back." : "Unlocks once you've unplugged and reconnected the camera")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.faint)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(18)
            .frame(width: 430)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        return f.string(from: d)
    }

    /// Under the camera's name: which kit is in use, and whether GitHub has a newer one.
    func kitLine(_ k: KitInfo) -> some View {
        let have = k.installedDate.map { "Kit from \(Self.day($0))" } ?? "Kit downloaded"
        return HStack(spacing: 7) {
            if k.newer {
                Image(systemName: "arrow.up.circle").foregroundStyle(Theme.accent)
                Text(have).foregroundStyle(Theme.dim)
                Text("Newer kit available" + (k.latestDate.map { " (\(Self.day($0)))" } ?? "")).foregroundStyle(Theme.accent)
                Spacer(minLength: 8)
                Button("Update kit") { m.startUpdate() }
                    .buttonStyle(PillButton(primary: true, enabled: m.running == nil, compact: true))
                    .disabled(m.running != nil)
                    .help("Downloads the newer kit and tests it before switching. Nothing is sent to the camera.")
            } else if k.latest != nil {
                Image(systemName: "checkmark.circle").foregroundStyle(Theme.accent)
                Text(have).foregroundStyle(Theme.dim)
                Text("Up to date").foregroundStyle(Theme.accent)
            } else if k.checking {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                Text(have).foregroundStyle(Theme.dim)
                Text("Checking for a newer kit…").foregroundStyle(Theme.faint)
            } else {
                Image(systemName: "wifi.slash").foregroundStyle(Theme.faint)
                Text(have).foregroundStyle(Theme.dim)
                Text("Couldn't check for a newer kit").foregroundStyle(Theme.faint)
                Button("Try again") { m.refreshKit(m.camera, force: true) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
            }
        }
        .font(.system(size: 12))
    }

    /// The kit update card: five steps that tick as the runner passes them, then the outcome.
    func updateOverlay(_ u: KitUpdate) -> some View {
        let name = m.camera.name
        let new = u.to.map { "the \(Self.day($0)) version" } ?? "the new version"
        let ok = u.ended && u.failure == nil
        let rows: [(doing: String, done: String)] = [
            ("Downloading \(new)", "Downloaded \(new)"),
            ("Still for firmware \(m.camera.firmware)", "Still for firmware \(m.camera.firmware)"),
            ("Asks the same questions the app answers", "Asks the same questions the app answers"),
            ("Running its no-camera practice run and self-test", "Passed its no-camera practice run and self-test"),
            ("Switching to the new kit", "Switched to the new kit"),
        ]
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: ok ? "checkmark.circle" : (u.failure != nil ? "exclamationmark.circle" : "arrow.down.circle"))
                        .font(.system(size: 19)).foregroundStyle(u.failure != nil ? Theme.bad : Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ok ? "The \(name) kit is updated" : (u.failure != nil ? "The \(name) kit was not updated" : "Updating the \(name) kit"))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(u.ended ? "Nothing was sent to the camera." : "Nothing is sent to the camera. Your current kit stays until every test passes.")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        let passed = u.step > i
                        let current = u.step == i
                        PromptRow(mark: passed ? .done : (current ? (u.failure != nil ? .failed : (u.ended ? .later : .waiting)) : .later),
                                  text: passed ? row.done : row.doing)
                    }
                }
                .padding(.leading, 35)
                if let why = u.failure {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stopped because \(why)")
                            .font(.system(size: 12)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        Text((u.from.map { "The \(Self.day($0)) kit is still in use." } ?? "The current kit is still in use.")
                             + (u.step >= 1 ? " This update needs a newer version of the app." : ""))
                            .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                } else if ok {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Run Check camera before the next Apply. A new kit can behave differently: these are experimental features, still being tested.")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        Button { NSWorkspace.shared.open(m.camera.page) } label: {
                            HStack(spacing: 4) {
                                Text("Read what changed and what to avoid on the \(name) kit's page")
                                Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                            }
                            .font(.system(size: 12)).foregroundStyle(Theme.accent).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
                if u.ended {
                    HStack { Spacer(); Button("OK") { m.update = nil }.buttonStyle(PillButton(primary: true)) }
                }
            }
            .padding(18)
            .frame(width: 440)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder((u.failure != nil ? Theme.bad : Theme.accent).opacity(0.45), lineWidth: 1))
        }
    }

    /// What the dialog says for each action: icon, title, one-line summary, checklist (true = already true), button.
    func dialogContent(_ action: Action) -> (icon: String, title: String, detail: String, lines: [(Bool, String)], button: String) {
        let name = m.camera.name
        switch action {
        case .apply:
            return ("bolt", "Apply open gate to the \(name)?", "Writes to the camera's memory, not its firmware. A battery pull undoes it.",
                    [(true, "Check passed — camera is READY"),
                     (false, "Keep the camera in Stills mode. The app asks for movie mode at the end."),
                     (false, m.camera.id == "zve1" ? "Menu: XAVC HS 4K or XAVC S 4K at 24p, Proxy Recording off."
                                                   : "Menu: 4K at 24p, Proxy Recording off."),
                     (false, "Keep it switched on until the app says it's finished.")],
                    "Write to camera")
        case .putback:
            return ("arrow.uturn.backward", "Put the \(name) back to stock?", "Undoes the apply in this power-on. A battery pull does the same.",
                    (m.screenSteps ? [(false, "First press C2 until the rear screen is back at 3:2.")] : [])
                    + [(false, "Keep it switched on until the app says it's finished.")],
                    "Put back")
        case .reconnect:
            return ("arrow.triangle.2.circlepath", "Test reconnecting without the cable?", "Reads only — nothing is written to the camera.",
                    [(false, "Runs Check, waits for the camera to return on its own or reconnects it, then runs Check again."),
                     (false, "Start from a battery pull: Stills mode, USB mode Mass Storage, cable connected. Leave the cable alone during the test.")],
                    "Run test")
        default:
            return ("lock", "Enter your Mac password", "\(action.title) talks to the camera. macOS only hands its USB connection to an administrator.",
                    [], "Continue")
        }
    }

    /// The one dialog before a run, over a dimmed window.
    func dialogOverlay(_ d: RunDialog) -> some View {
        let c = dialogContent(d.action)
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: c.icon).font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(c.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(c.detail).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(c.lines.enumerated()), id: \.offset) { _, line in
                        PromptRow(mark: line.0 ? .done : .bullet, text: line.1)
                    }
                    if d.needsPassword {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Mac password").font(.system(size: 12)).foregroundStyle(Theme.dim)
                            PasswordField(box: m.passwordBox, onSubmit: { m.confirmDialog() }).frame(width: 240)
                            Text("Entered once — macOS remembers it for a few minutes, so later runs won't ask.")
                                .font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, c.lines.isEmpty ? 0 : 4)
                    }
                    if let e = d.error {
                        Text(e).font(.system(size: 12)).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 35)
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { m.cancelDialog() }.buttonStyle(PillButton())
                    Button(c.button) { m.confirmDialog() }.buttonStyle(PillButton(primary: true))
                }
            }
            .padding(18)
            .frame(width: 440)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Camera").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint)
                .padding(.horizontal, 10).padding(.bottom, 6)
            ForEach(cameras) { c in
                let on = c == m.camera
                Button { m.select(c) } label: {
                    HStack {
                        Text(c.name).font(.system(size: 13, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.text : Theme.dim)
                        Spacer()
                        if m.installed.contains(c.id) {
                            Circle().fill(on ? Theme.accent : Theme.faint).frame(width: 5, height: 5)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(on ? Color.white.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(m.running != nil)
            }
            Spacer()
        }
        .padding(.horizontal, 10).padding(.top, 46).padding(.bottom, 12)
        .frame(width: 160)
        .background(Glass())
    }

    var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                header
                if m.isInstalled { steps } else { download }
                if !m.callout.isEmpty { calloutBox }
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHeight.self, value: g.size.height) })
            if m.showDetails { console } else { Spacer(minLength: 0) }
        }
        .onPreferenceChange(ContentHeight.self) { h in if abs(h - m.contentHeight) > 1 { m.contentHeight = h } }
        .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow
            if m.isInstalled, let k = m.kits[m.camera.id] { kitLine(k) }
        }
    }

    var headerRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(m.camera.name).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            HStack(spacing: 7) {
                if m.running != nil {
                    ProgressView().controlSize(.small).scaleEffect(0.65).frame(width: 10, height: 10)
                    Text(m.status).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                } else if !m.status.isEmpty {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(m.status).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                } else if !m.isInstalled {
                    Circle().fill(Theme.faint).frame(width: 7, height: 7)
                    Text("Kit not downloaded").font(.system(size: 12)).foregroundStyle(Theme.dim)
                } else {
                    Image(systemName: usbLine.icon).font(.system(size: 11)).foregroundStyle(usbLine.color)
                    Text(usbLine.short).font(.system(size: 12)).foregroundStyle(usbLine.color == Theme.accent ? Theme.accent : Theme.dim)
                }
            }
        }
    }

    /// How the USB state reads in the header (short) and in step 1 (long).
    var usbLine: (icon: String, color: Color, short: String, long: String) {
        switch m.usb {
        case .drive: return ("cable.connector", Theme.accent, "Connected as a USB drive", "Connected as a USB drive")
        case .none: return ("cable.connector.slash", Theme.faint, "Not connected", "Connect the camera over USB")
        case .service: return ("exclamationmark.circle", Theme.bad, "In service mode", "In service mode from a previous run — unplug the cable and reconnect it")
        case .other: return ("exclamationmark.circle", Theme.bad, "Not a USB drive yet", "Connected, but not as a USB drive — switch the camera on and set USB mode to Mass Storage")
        }
    }

    var steps: some View {
        let idle = m.running == nil
        let ready = m.ready.contains(m.camera.id)
        return VStack(alignment: .leading, spacing: 10) {
            StepCard(number: 1, title: "Confirm the firmware version") {
                HStack(spacing: 10) {
                    TextField(m.camera.firmware, text: Binding(get: { m.typedFirmware[m.camera.id] ?? "" },
                                                               set: { m.typedFirmware[m.camera.id] = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .frame(width: 70)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(m.firmwareEntered ? Theme.accent.opacity(0.7) : Color.white.opacity(0.22), lineWidth: 1))
                        .disabled(!idle)
                    let other = m.firmwareEntered && m.firmware != m.camera.firmware
                    Text(other ? "This kit is built for \(m.camera.firmware) only. It will stop if the camera reports a different version."
                               : "Look this up on the camera before you connect it (Menu → Setup → Version): its screen is off while it's plugged in. This kit is built for \(m.camera.firmware).")
                        .font(.system(size: 12)).foregroundStyle(other ? Theme.bad : Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            StepCard(number: 2, title: "Get the camera ready") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(["Take the battery out for 10 seconds, reinsert and turn on",
                                   "Put the camera into Stills mode",
                                   "Set USB mode to Mass Storage"].enumerated()), id: \.offset) { i, text in
                        Button {
                            if m.ticks.contains(i) { m.ticks.remove(i) } else { m.ticks.insert(i) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: m.ticks.contains(i) ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13)).foregroundStyle(m.ticks.contains(i) ? Theme.accent : Theme.dim)
                                    .frame(width: 16)
                                Text(text).font(.system(size: 13)).foregroundStyle(m.ticks.contains(i) ? Theme.text : Theme.dim)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: m.usb == .drive ? "checkmark" : usbLine.icon)
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(usbLine.color).frame(width: 16)
                        Text(usbLine.long).font(.system(size: 13))
                            .foregroundStyle(m.usb == .drive ? Theme.accent : (m.usb == .none ? Theme.dim : Theme.bad))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            StepCard(number: 3, title: "Choose features") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open gate").font(.system(size: 13)).foregroundStyle(Theme.text)
                            Text(m.camera.detail).font(.system(size: 12)).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Switch(isOn: $m.openGate)
                    }
                }
                .disabled(!idle)
            }

            StepCard(number: 4, title: "Run") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Check camera") { m.run(.check) }
                            .buttonStyle(PillButton(primary: !ready, enabled: idle && m.firmwareEntered))
                            .disabled(!idle || !m.firmwareEntered)
                            .help("Read-only: confirms the camera matches the firmware and is ready.")
                        Button("Apply") { m.run(.apply) }
                            .buttonStyle(PillButton(primary: ready, enabled: idle && ready && m.firmwareEntered && m.openGate))
                            .disabled(!idle || !ready || !m.firmwareEntered || !m.openGate)
                            .help("Writes the chosen features into the camera's memory. A battery pull undoes it.")
                        Button("Put back") { m.run(.putback) }
                            .buttonStyle(PillButton(enabled: idle && m.firmwareEntered))
                            .disabled(!idle || !m.firmwareEntered)
                            .help("Undoes the apply in the same power-on. A battery pull does the same.")
                        if let a = m.running, !a.needsRoot {
                            Button("Stop") { m.stop() }.buttonStyle(PillButton())
                        }
                        Spacer(minLength: 8)
                        moreMenu.disabled(!idle)
                        detailsToggle
                    }
                    Text(ready ? "Camera is READY. Apply writes the features to its memory; a battery pull undoes it."
                               : (m.notReady ?? "Run Check first — Apply unlocks once the camera reports READY."))
                        .font(.system(size: 12)).foregroundStyle(!ready && m.notReady != nil ? Theme.bad : Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    var moreMenu: some View {
        Menu {
            Toggle("Rear screen and preview steps", isOn: $m.screenSteps)
            Toggle("File says its real height", isOn: $m.headerHeight)
            Divider()
            Button("Dry Run (no camera)") { m.run(.dry) }
            Button("Self-Test (no camera)") { m.run(.selftest) }
            Button("Reconnect Test (reads only)") { m.run(.reconnect) }
                .disabled(!m.firmwareEntered)
            Divider()
            Button("Open Results Folder") {
                try? FileManager.default.createDirectory(at: m.resultsFolder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(m.resultsFolder)
            }
            Button("Check for a Newer Kit") { m.refreshKit(m.camera, force: true) }
            Button("Download Kit Again") { m.run(.install) }
            Button("Open the Kit's Page") { NSWorkspace.shared.open(m.camera.page) }
        } label: {
            Text("More").font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .tint(Theme.dim)
        .fixedSize()
    }

    var download: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This camera's kit isn't on this Mac yet.")
                .font(.system(size: 14)).foregroundStyle(Theme.text)
            Text("Downloads \(m.camera.repo) from GitHub at version \(String(m.commit(for: m.camera).prefix(7))), plus the Python packages it lists. For firmware \(m.camera.firmware) only.")
                .font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Download kit") { m.run(.install) }
                    .buttonStyle(PillButton(primary: true, enabled: m.running == nil))
                    .disabled(m.running != nil)
                Spacer()
                detailsToggle
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1))
    }

    var detailsToggle: some View {
        Button { m.showDetails.toggle() } label: {
            HStack(spacing: 4) {
                Text(m.showDetails ? "Hide log" : "Show log")
                Image(systemName: m.showDetails ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1).fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var calloutBox: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "cable.connector").font(.system(size: 17)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(m.callout.enumerated()), id: \.offset) { i, line in
                    Text(line).font(.system(size: 12.5, weight: i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? Theme.text : Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
    }

    var console: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(m.log.isEmpty ? "Nothing has run yet." : m.log)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(m.log.isEmpty ? Theme.faint : Theme.dim)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: m.log) { _ in proxy.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1))
    }

    /// Only for looking at the layout: ZVE1_SNAPSHOT=<file.png> saves a picture of this window and quits.
    func snapshotIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["ZVE1_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if let v = NSApp.windows.first(where: { $0.contentView != nil })?.contentView,
               let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // A layout snapshot run can never become the active app, so it cannot take keystrokes meant for another window.
        if ProcessInfo.processInfo.environment["ZVE1_SNAPSHOT"] != nil { NSApp.setActivationPolicy(.prohibited) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ArcaneLanternBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup("Arcane Lantern Bridge") { ContentView() }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentMinSize)
            .defaultSize(width: 720, height: 600)
    }
}
