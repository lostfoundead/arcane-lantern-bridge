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
    /// The kit at `commit` says in its own launchers that its author has not tried it on this camera. Used until the
    /// kit is on this Mac and read; from then on the kit in use says it itself (KitModes.untested).
    var untested = false
    /// Not one of the cameras the app was built with: added from the kit author's list on GitHub after a read-only
    /// look at its kit (Model.add). Nobody has looked at such a kit but the app's own no-camera checks.
    var auto = false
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
    // FX2: this is the last kit that asks only the two usual questions. Newer FX2 kits also ask "NTSC or PAL"; the app
    // shows such a question to the user (see Model.question), so they arrive as an ordinary kit update.
    Camera(id: "fx2", name: "FX2", prefix: "fx2", firmware: "1.01", commit: "3ab06831c2b8d8d71e116c098d9bfa4cc697e113"),
    // Added 30 Nov 2026. Each of these kits says "UNTESTED ON" its camera in every launcher, and its launchers are of
    // the longer form (see kit_modes.py). Read and practice-run with no camera; not run on a camera by anyone here.
    Camera(id: "a7rv", name: "A7R V", prefix: "a7r5", firmware: "4.00", commit: "290a478272b15c9f614bae4e59bc364b7a7d0819",
           untested: true),
    Camera(id: "a9iii", name: "A9 III", prefix: "a9m3", firmware: "4.00", commit: "9f2a8194eb93461686cf405c6ee2e300b632b805",
           untested: true),
    Camera(id: "zve10ii", name: "ZV-E10 II", prefix: "zve10m2", firmware: "1.02", commit: "8c0920deaf6604b3327825cd67d28caf9a50b006",
           untested: true),
]

/// How a mode goes on together with an open-gate mode (an add-on), as kit_modes.py read it from the kit's own words.
struct AddOn: Codable, Hashable {
    /// The options that add it to an open-gate mode's own Apply, where the kit's apply script has such options.
    /// Empty for an add-on that can only be a run of its own, right after the Apply.
    var flags: [String]
    /// The open-gate modes whose practice run passed with those options added.
    var with: [String]
}

/// One mode of a kit, as kit_modes.py read it from the kit's own Mac launcher (macos/<id>.command).
struct KitMode: Codable, Identifiable, Hashable {
    struct Back: Codable, Hashable {
        var id: String
        var command: String
        var flags: [String]
    }
    var id: String
    /// The kit's own command and options for this mode, e.g. apply4224 and ["--rate300"].
    var command: String
    var flags: [String]
    /// The kit author's one-line description, from the launcher.
    var says: String
    var main: Bool
    var title: String
    var openGate: Bool
    var width: Int?
    var height: Int?
    /// The author's description says the mode has not run on a camera.
    var notRun: Bool
    var hint: String?
    /// When the launcher was added to the kit (ISO 8601), from the kit's history.
    var added: String?
    /// The kit's matching put back, when it names one.
    var putback: Back?
    /// Which of --no-screen / --no-meta this mode takes.
    var toggles: [String]
    /// The kit ends this apply with a read-only session in movie mode.
    var closing: Bool
    /// The mode's own practice run (no camera) passed. Only these are offered.
    var ok: Bool
    var why: String?
    /// A short name for exactly what the mode writes: its steps and the library the kit pins for each (kit_modes.py).
    /// It stays the same from one kit version to the next until the kit's author changes a step of the mode.
    var fingerprint: String? = nil
    /// "pal" for a mode made for cameras set to PAL (its launcher is named so, takes --pal, or says so).
    var region: String? = nil
    var forPAL: Bool { region == "pal" }
    /// Set for a mode the kit describes as going on together with an open-gate mode.
    var addon: AddOn? = nil

    var addedDate: Date? { added.flatMap { ISO8601DateFormatter().date(from: $0) } }

    /// What the app ran before it read modes from the kit: the kit's main apply and put back.
    static func builtin(_ c: Camera) -> KitMode {
        KitMode(id: "open_gate_apply", command: "apply", flags: [], says: "", main: true, title: "Open gate", openGate: true,
                width: nil, height: nil, notRun: false, hint: nil, added: nil,
                putback: Back(id: "open_gate_putback", command: "putback", flags: []),
                toggles: ["--no-meta", "--no-screen"], closing: true, ok: true, why: nil)
    }
}

/// Something owners have reported about one exact version of a mode. It is looked up by camera and fingerprint, so
/// it stops applying by itself when the kit's author changes the mode, and never spills over to another camera.
struct KnownProblem: Equatable {
    /// In the list of modes, where "Not run yet" would be.
    let label: String
    /// Under the mode box.
    let text: String
    let advice: String
    /// On the Apply card, before anything is written.
    let warning: String
    /// Where the reports are.
    let url: String

    private static let zve1Freeze = KnownProblem(
        label: "Known to freeze",
        text: "Known problem: freezes the ZV-E1 in movie mode",
        advice: "A 10-second battery pull puts the camera back.",
        warning: "Other owners report that this mode freezes the ZV-E1 in movie mode. A battery pull puts it back.",
        url: "https://github.com/ArcaneLantern/zve1-open-gate-test/issues/13")

    /// Reported on 28 Nov 2026 by three ZV-E1 owners (kit issue 13): all steps pass, then the picture goes black in
    /// movie mode and the camera drops off USB. Both the normal and the 300 Mbps form.
    static let all: [String: KnownProblem] = [
        "zve1:ca47d13d51f2a478": zve1Freeze,     // open_gate_apply_4224x2816
        "zve1:efd3cd896ab3fdfd": zve1Freeze,     // open_gate_apply_4224x2816_300mbps
    ]

    /// Cameras whose main mode has been run on a real camera through this app or reported working by its owners.
    static let mainModeWorks: Set<String> = ["zve1"]

    /// Modes that have run on a camera although the kit's own note still says they have not: camera + fingerprint, and
    /// the one setting the mode needs, if any. Like the problems above, an entry stops applying when the kit changes
    /// the mode.
    /// zve1 4224 × 2816 at 300 Mbps: applied through this app on an NTSC ZV-E1 on 29 Nov 2026 (kit 6dd1e98); a 9.5 s
    /// clip came out 4224 × 2816, H.264 4:2:2 10-bit, 299.8 Mbps, with a clean picture. SteadyShot was off.
    static let runOnACamera: [String: String?] = [
        "zve1:7df5b93d39aca75b": "Use SteadyShot Off or Standard",
    ]
}

/// cameras/<id>/modes.json, written by kit_modes.py for one version of a kit.
struct KitModes: Codable {
    var scanner: Int
    var commit: String
    /// Every question the kit's apply script can ask, as written in the script.
    var questions: [String]
    var modes: [KitMode]
    /// The kit's main launcher says its author has not tried the kit on this camera ("UNTESTED ON A ...").
    var untested: Bool? = nil
}

/// The modes added to a kit on one day. The newest group is marked new when there is an older one beside it.
struct ModeGroup: Identifiable {
    var id: String
    var date: Date?
    var new: Bool
    var modes: [KitMode]
}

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
        case .dump: return "Camera check"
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
        case adding   // between an Apply and an add-on that runs after it: waiting for the camera to be back on USB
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

    /// Where the cable is, as far as the Mac can see. After every session the camera drops off USB by itself for a
    /// moment and comes back, so a card first lets it settle; only a camera that was there and then left is an unplug.
    enum Cable: Equatable {
        case settling    // just opened: the camera may still be on its own way back
        case pluggedIn   // seen on USB since the card opened
        case out         // gone: unplugged (or it never came back)
        case back        // plugged in again after being out
    }
    var cable: Cable = .settling
    var cableSince = Date()
    var goneSince: Date?
    /// The Mac watched the camera leave: it was on USB, and then it was not. Only this ticks "Unplug the cable".
    var sawLeave = false
    /// The camera's memory card is mounted on this Mac right now.
    var mounted = false
    /// The camera has only just come back as a drive: its card may still be on its way to being mounted.
    var mountPending = false
    var ejecting = false
    var ejected = false
    var ejectError: String?
    /// The movie-mode card ejects the card once by itself, so the unplug it asks for is a clean one.
    var autoEject = false
    /// The done card after an apply offers the camera's own check as an optional extra.
    var offerCheck = false
    /// That check has been taken for this apply.
    var checked = false
}

/// The report card ("Send a report to the kit's author"), while it is open. The app sends nothing: it saves one file
/// and opens the kit's page, and the user posts it.
struct Report: Equatable {
    var saving = false
    var saved: URL?
    /// The saved file mentions this Mac's user name somewhere (the kit's own records; the app's log is cleaned).
    var mentionsUser = false
    var opened = false
    var failure: String?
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

/// A camera kit on the kit author's GitHub that the app does not list, as a read-only first look found it (runner.sh
/// probe, kit_probe.py). Kept in candidates.json and looked at again only when its repository changes.
struct Candidate: Codable, Identifiable, Hashable {
    var id: String
    /// The kit passed the same checks a kit update has to pass, and its main launcher can be read.
    var ok: Bool
    /// For a kit that is not ready: why, in plain words (shown after "Not ready for the app:").
    var why: String?
    var name: String
    var prefix: String?
    var firmware: String?
    var commit: String?
    var untested: Bool
    /// The repository's last push when it was looked at.
    var pushed: String? = nil

    /// The camera this kit would add: only when it is ready and every value is of the plain kind the app passes on.
    var camera: Camera? {
        guard ok, let prefix, let firmware, let commit else { return nil }
        return Model.plainCamera(id: id, name: name, prefix: prefix, firmware: firmware, commit: commit, untested: untested)
    }
}

/// A camera added from the kit author's list, as kept in added-cameras.json.
struct AddedCamera: Codable {
    var id: String
    var name: String
    var prefix: String
    var firmware: String
    var commit: String
    var untested: Bool
}

/// A version of this app on GitHub that is newer than the one running.
struct AppRelease: Equatable {
    var version: String
    var zip: URL
    var size: Int
}

/// What the last look on GitHub found, besides newer kits for the cameras on this Mac (those are in Model.kits).
struct Updates: Equatable {
    var checking = false
    var checkedAt: Date?
    var unreachable = false
    var app: AppRelease?
    var candidates: [Candidate] = []
    /// What each newer kit adds, by camera id: "Adds 1 mode: burst80".
    var adds: [String: String] = [:]
    /// The app is downloading its own new version.
    var appBusy = false
    /// Why the app's own update stopped, when it did.
    var appFailure: String?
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

/// Holds the answer the user is typing to a kit's question, until it is sent.
final class AnswerBox { var text = "" }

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

    @Published var screenSteps = true
    @Published var headerHeight = true

    /// Each kit's modes, by camera id, as read from the kit (kit_modes.py). Empty until that has been done.
    @Published var modes: [String: [KitMode]] = [:]
    /// The mode picked in step 3, by camera id. Without one, the newest mode is used.
    @Published var chosen: [String: String] = [:]
    /// The camera whose kit is being read for its modes right now. Nothing else runs meanwhile.
    @Published var scanning: String?
    /// Step 3's list is open.
    @Published var modeMenu = false
    @Published var hoverMode: String?
    /// A question from the kit that the app has no answer for: shown to the user as the kit wrote it.
    @Published var question: String?
    /// The add-ons ticked in step 3, by camera id (ids of the add-on modes).
    @Published var ticked: [String: Set<String>] = [:]
    /// Step 3's add-on list is open.
    @Published var addOnMenu = false
    @Published var hoverAddOn: String?
    /// The kit's practice run of the picked mode with the ticked add-ons is running (before the Apply dialog).
    @Published var practicing = false
    /// Why an Apply with add-ons did not start: the kit's own practice run refused the combination.
    @Published var addOnProblem: String?
    private var practiced: [String]?             // the exact words the kit's practice run last passed
    private var followUps: [KitMode] = []        // add-ons still to go on, each as a run of its own, after the Apply
    private var following: KitMode?              // the one of them that is running, or about to
    private var followSince: Date?               // when the run before it ended
    private var driveSince: Date?                // since when the camera has been back as a USB drive
    private var addedOn: [KitMode] = []          // the add-ons that went on with or after the last Apply
    private var notAdded: [String] = []          // those that did not, by name
    private var mainSteps: Int?                  // the Apply's own "All N steps passed", kept while add-ons run
    let answerBox = AnswerBox()
    /// Cameras added from the kit author's list (added-cameras.json), after the built-in ones in the list.
    @Published var added: [Camera] = []
    var allCameras: [Camera] { cameras + added }
    /// What "Check for updates" found, and whether its card is open.
    @Published var updates = Updates()
    @Published var updatesCard = false
    private var pendingKitUpdate: String?        // a kit update asked for from the card, waiting for that kit's modes to be read
    nonisolated static let appRepo = "lostfoundead/arcane-lantern-bridge"
    nonisolated static let appZip = "Arcane-Lantern-Bridge-macOS.zip"
    nonisolated static let kitOwner = "ArcaneLantern"
    nonisolated static let kitSuffix = "-open-gate-test"
    nonisolated static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static let scanner = 7                       // the version of kit_modes.py's output this app reads
    /// What the kit in use says about itself, by camera id: untested on this camera or not. Empty until it is read.
    @Published var kitUntested: [String: Bool] = [:]
    private var kitQuestions: [String: [String]] = [:]
    private var kitCommit: [String: String] = [:]
    private var scanTried: Set<String> = []      // kit versions already read once in this session
    private var answerPipe: FileHandle?          // where the running kit reads its answers from
    private var lineTail = ""                    // what the running kit has printed since its last line break
    private var answered = (firmware: false, yes: false)
    private var stepSeen = false                 // the running apply has started its first step
    private var appliedMode: KitMode?            // the mode of the last apply, for the done card
    /// The report card, when it is open.
    @Published var report: Report?
    /// A reading of the camera (the kit's read-only dump) has been taken since the last apply.
    @Published var hasReading = false
    private var readingForReport = false         // the running camera check is the report card's "Take reading"
    private var history: [String] = []           // what ran since the app was opened, one line each, for a report

    let support: URL
    private let selfTesting: Bool
    private let logURL: URL
    private var offset: UInt64 = 0
    private var timer: Timer?
    private var process: Process?
    private var answers: URL?
    private var sawExit = false
    private var demo = false
    private var showcase = false     // a layout demo (ZVE1_DEMO): nothing it shows is saved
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
        // The self-test (ALB_SELFTEST, at the end of this file) works in a folder of its own, never in the real one.
        let testReport = ProcessInfo.processInfo.environment["ALB_SELFTEST"]
        // ALB_LOOK_TEST=<report file>: the real look on GitHub (checkForUpdates), also in a folder of its own.
        let lookReport = testReport == nil ? ProcessInfo.processInfo.environment["ALB_LOOK_TEST"] : nil
        selfTesting = testReport != nil || lookReport != nil
        support = selfTesting ? FileManager.default.temporaryDirectory.appendingPathComponent("alb-selftest-\(UUID().uuidString)", isDirectory: true)
                              : base.appendingPathComponent("ArcaneLanternBridge", isDirectory: true)
        // Earlier versions kept everything in "CameraControl", and before that "ZVE1Control": carry that folder over once.
        // The kits and their Python environments move with it (the runner starts each one by its path inside the folder).
        for earlier in selfTesting ? [] : ["CameraControl", "ZVE1Control"] {
            let old = base.appendingPathComponent(earlier, isDirectory: true)
            if FileManager.default.fileExists(atPath: old.path), !FileManager.default.fileExists(atPath: support.path) {
                try? FileManager.default.moveItem(at: old, to: support)
            }
        }
        logURL = support.appendingPathComponent("last-run.log")
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        // A pipe left by a run that never finished (the app was quit meanwhile) is of no use to anyone.
        for old in (try? FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent.hasPrefix("answers-") { try? FileManager.default.removeItem(at: old) }
        loadAdded()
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
            showcase = true
            added = []
            updates = Updates()
            installed = mode == "new" ? [] : ["zve1"]
            usb = mode == "new" ? .none : .drive
            if mode != "new" { typedFirmware["zve1"] = "2.02" }
            let day = { (d: Int) in Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12)) }
            let older = ["update", "updating", "updatefail"].contains(mode)     // demos that start from the 26 Nov kit
            if mode != "new" {
                let have = String(repeating: "a", count: 40)
                let on = older ? day(26) : day(28)
                kits["zve1"] = KitInfo(installed: have, installedDate: on, latest: have, latestDate: on, checkedAt: Date())
                // Sample modes, as kit_modes.py lists them for the ZV-E1 kit of 28 Nov.
                let stamp = { (d: Int) in ISO8601DateFormatter().string(from: day(d)!) }
                let sample = { (id: String, command: String, flags: [String], title: String, w: Int, h: Int, added: Int, back: String) in
                    KitMode(id: id, command: command, flags: flags, says: "", main: command == "apply", title: title, openGate: true,
                            width: w, height: h, notRun: command != "apply", hint: flags.contains("--rate300") ? "Use a V60 or V90 card" : nil,
                            added: stamp(added), putback: KitMode.Back(id: back, command: back, flags: flags),
                            toggles: command == "apply" ? ["--no-meta", "--no-screen"] : [], closing: true, ok: true, why: nil)
                }
                let main = sample("open_gate_apply", "apply", [], "3840 × 2560", 3840, 2560, 24, "putback")
                var wide = sample("open_gate_apply_4224x2816", "apply4224", [], "4224 × 2816", 4224, 2816, 28, "putback4224")
                var fast = sample("open_gate_apply_4224x2816_300mbps", "apply4224", ["--rate300"], "4224 × 2816 · 300 Mbps", 4224, 2816, 28, "putback4224")
                wide.fingerprint = "ca47d13d51f2a478"; fast.fingerprint = "efd3cd896ab3fdfd"
                modes["zve1"] = older ? [main] : [
                    main, wide, fast,
                    sample("open_gate_test_real_rows", "realrows", [], "3840 × 2560 · real rows test", 3840, 2560, 28, "realrows-putback"),
                ]
            }
            if mode == "menu" { modeMenu = true }
            if ["pal", "palmenu", "palconfirm", "stopped", "stoppedearly", "ran", "ranmenu", "ranconfirm", "randone"].contains(mode) {
                // The kit of 29 Nov: four modes for cameras set to PAL arrive on top of the list.
                var list = modes["zve1"] ?? []
                for i in list.indices where !list[i].main { list[i].fingerprint = nil }       // that kit changed the 4.2K steps
                let pal = { (id: String, title: String, w: Int, h: Int) -> KitMode in
                    var m = KitMode.builtin(cameras[0])
                    m.id = id; m.command = "applypal"; m.main = false; m.title = title; m.width = w; m.height = h
                    m.added = ISO8601DateFormatter().string(from: day(29)!); m.toggles = []; m.region = "pal"
                    m.putback = KitMode.Back(id: "putbackpal", command: "putbackpal", flags: [])
                    return m
                }
                list += [pal("open_gate_apply_4224x2816_pal25", "4224 × 2816 · PAL 25p", 4224, 2816),
                         pal("open_gate_apply_4224x2816_pal25_300mbps", "4224 × 2816 · PAL 25p · 300 Mbps", 4224, 2816),
                         pal("open_gate_apply_pal25", "3840 × 2560 · PAL 25p", 3840, 2560),
                         pal("open_gate_test_real_rows_pal25", "3840 × 2560 · PAL 25p · real rows test", 3840, 2560)]
                modes["zve1"] = list
                kits["zve1"]?.installedDate = day(29); kits["zve1"]?.latestDate = day(29)
                if ["ran", "ranmenu", "ranconfirm", "randone"].contains(mode) {
                    for i in list.indices where list[i].id == "open_gate_apply_4224x2816_300mbps" { list[i].fingerprint = "7df5b93d39aca75b" }
                    modes["zve1"] = list
                    chosen["zve1"] = "open_gate_apply_4224x2816_300mbps"
                    if mode == "ranmenu" { modeMenu = true }
                    if mode == "ranconfirm" { ready = ["zve1"]; ticks = [0, 1, 2]; status = "VERDICT READY (stock preflight)"; dialog = RunDialog(action: .apply, needsPassword: true) }
                    if mode == "randone" {
                        appliedSteps = 7; appliedMode = self.mode; status = "Applied: \(sentenceName(self.mode))"
                        var card = appliedDone(".")
                        card.cable = .pluggedIn; card.mounted = true
                        prompt = card
                    }
                }
                if mode == "palmenu" { modeMenu = true }
                if mode == "palconfirm" { ready = ["zve1"]; ticks = [0, 1, 2]; status = "VERDICT READY (stock preflight)"; dialog = RunDialog(action: .apply, needsPassword: true) }
                if mode == "stoppedearly" {
                    failed = true
                    prompt = Self.earlyStopCard(log: "Stage zv_one_session_apply4224: stopped (StopTest: the camera did not come back as a service device within 5 seconds)\nSTOPPED before the first step: before the first step: the camera did not come back as a service device within 5 seconds. Nothing was sent.\n",
                                                readOnly: false, then: "Apply")
                    status = prompt?.title ?? ""
                }
                if mode == "stopped" {
                    failed = true
                    prompt = Self.stoppedCard(log: "Step 4 of 8: A5, apply the sensor-side design\n  !! the stored records hold neither timing variant (50 Hz) throughout; nothing is written\nSTOPPED at step 4 (A5): step 4 (A5): NOTHING WRITTEN; the steps after it were not sent.\nThe 2 step(s) before it are applied, the rest are not.\n",
                                              applying: true, forPAL: true)
                    status = prompt?.title ?? ""
                }
            }
            if mode == "mainmode" { chosen["zve1"] = "open_gate_apply" }
            if mode == "newcam" || mode == "newcamkit" {
                // A camera whose kit says it is untested on that camera. newcam: before the download. newcamkit: the
                // kit is on this Mac and read, with sample modes as kit_modes.py lists them for the A7R V kit of 29 Nov.
                let cam = cameras.first { $0.id == "a7rv" } ?? cameras[0]
                camera = cam
                usb = .none
                if mode == "newcamkit" {
                    installed.insert(cam.id)
                    typedFirmware[cam.id] = cam.firmware
                    let have = String(repeating: "c", count: 40)
                    kits[cam.id] = KitInfo(installed: have, installedDate: day(29), latest: have, latestDate: day(29), checkedAt: Date())
                    let one = { (id: String, flags: [String], title: String, main: Bool) -> KitMode in
                        var m = KitMode.builtin(cam)
                        m.id = id; m.flags = flags; m.title = title; m.main = main; m.notRun = true
                        m.added = ISO8601DateFormatter().string(from: day(29)!); m.closing = false
                        if !main { m.toggles = [] }
                        return m
                    }
                    modes[cam.id] = [one("open_gate_apply", [], "Open gate", true), one("open_gate_apply_rate30", ["--rate30"], "Rate30", false),
                                     one("open_gate_apply_real_rows", ["--real-rows"], "Real rows", false)]
                    kitUntested[cam.id] = true
                }
            }
            if ["updates", "updatesadd", "updatesmany", "updatesnone"].contains(mode) {
                // The updates card. updates: a newer kit, a newer app and one new kit that is not ready. updatesadd: the
                // new kit can be added. updatesmany: several kits that are not ready. updatesnone: nothing new.
                updatesCard = true
                updates.checkedAt = Date()
                let kit = { (id: String, name: String, ok: Bool, why: String?) in
                    Candidate(id: id, ok: ok, why: why, name: name, prefix: ok ? id : nil, firmware: ok ? "3.20" : nil,
                              commit: ok ? String(repeating: "d", count: 40) : nil, untested: true)
                }
                if mode != "updatesnone" {
                    kits["zve1"]?.latest = String(repeating: "b", count: 40); kits["zve1"]?.latestDate = day(30)
                    updates.adds["zve1"] = "Adds 1 mode: burst80"
                    updates.app = AppRelease(version: "0.5.0", zip: URL(fileURLWithPath: "/"), size: 0)
                    updates.candidates = [kit("a7s", "A7S", mode == "updatesadd", mode == "updatesadd" ? nil : "this kit has no Mac files yet.")]
                }
                if mode == "updatesmany" {
                    updates.candidates = [("a1", "A1"), ("a1ii", "A1 II"), ("a7iii", "A7 III"), ("a7iv", "A7 IV"), ("a7c", "A7C"), ("a7cii", "A7C II"), ("a7s", "A7S")]
                        .map { kit($0.0, $0.1, false, "this kit is built differently from the kits the app runs.") }
                }
            }
            if ["addons", "addonsmenu", "addonsconfirm", "addonswait", "addonsdone"].contains(mode) {
                // Add-ons, as kit_modes.py reads them from the ZV-E1 kit of 2 Dec. addons: one ticked. addonsmenu: the
                // list. addonsconfirm: the Apply dialog. addonswait: between the Apply and an add-on. addonsdone: the end.
                var list = modes["zve1"] ?? []
                for i in list.indices { list[i].fingerprint = list[i].id == "open_gate_apply_4224x2816_300mbps" ? "7df5b93d39aca75b" : nil }
                let gates = list.map(\.id)
                let add = { (id: String, command: String, title: String, flags: [String], d: Int, pal: Bool) -> KitMode in
                    var a = KitMode.builtin(cameras[0])
                    a.id = id; a.command = command; a.main = false; a.title = title; a.openGate = false; a.toggles = []; a.putback = nil
                    a.closing = false; a.added = ISO8601DateFormatter().string(from: day(d)!)
                    a.addon = AddOn(flags: flags, with: flags.isEmpty ? [] : gates)
                    if pal { a.region = "pal" }
                    return a
                }
                list += [add("nr_off_apply", "nr-off", "Noise reduction off (temporal + spatial)", ["--nr-off"], 30, false),
                         add("nr_off_all_apply", "nr-off", "Noise reduction off (temporal + spatial + LIM28)", ["--nr-off", "--lim28-off"], 30, false),
                         add("dsqmenu_apply", "dsqmenu", "De-Squeeze Display menu item", [], 29, false),
                         add("burst80_apply", "burst80", "RAW burst 80 ms (stills, contributed)", [], 29, false),
                         add("hevc25_apply", "hevc25", "HEVC 10-bit for XAVC S 4K 25p 100M 4:2:0 (PAL, contributed)", ["--hevc"], 29, true)]
                modes["zve1"] = list
                kits["zve1"]?.installedDate = day(30); kits["zve1"]?.latestDate = day(30)
                chosen["zve1"] = "open_gate_apply_4224x2816_300mbps"
                ticked["zve1"] = mode == "addons" || mode == "addonsmenu" ? ["nr_off_apply"] : ["nr_off_apply", "dsqmenu_apply"]
                if mode == "addonsmenu" { addOnMenu = true }
                if mode == "addonsconfirm" { ready = ["zve1"]; ticks = [0, 1, 2]; status = "VERDICT READY (stock preflight)"; dialog = RunDialog(action: .apply, needsPassword: true) }
                if mode == "addonswait" {
                    appliedSteps = 9; appliedMode = self.mode
                    followUps = list.filter { $0.id == "dsqmenu_apply" }
                    waitForNext()
                    followSince = nil
                }
                if mode == "addonsdone" {
                    appliedSteps = 9; appliedMode = self.mode; status = "Applied: \(sentenceName(self.mode))"
                    addedOn = list.filter { ["nr_off_apply", "dsqmenu_apply"].contains($0.id) }
                    var card = appliedDone(".")
                    card.cable = .pluggedIn; card.mounted = true
                    prompt = card
                }
            }
            if mode == "autocam" {
                // A camera added from the kit author's list, before its kit is downloaded.
                if let cam = Self.plainCamera(id: "a7s", name: "A7S", prefix: "a7s", firmware: "3.20", commit: String(repeating: "d", count: 40), untested: true) {
                    added = [cam]
                    camera = cam
                    usb = .none
                }
            }
            if mode == "scanning" { modes["zve1"] = []; scanning = "zve1" }
            if mode == "question" {
                running = .apply; status = "Apply: running"
                question = "Type NTSC or PAL:"
            }
            if mode == "modedone" {
                appliedSteps = 7; appliedMode = self.mode; status = "Applied: \(sentenceName(self.mode))"
                prompt = appliedDone(". The camera's own check can't confirm this mode: it only knows the main one.", checked: true)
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
                                   fromKit: true, sawUnplug: true, cable: .out, sawLeave: true)
            }
            if ["movie", "movieopen", "movieback"].contains(mode) {
                status = "Apply: finished"
                var card = USBPrompt(kind: .movie, title: "Check with the camera",
                                     detail: "Optional. It only reads, and it clears a glitchy screen.")
                // movieopen: the card has just opened, cable in.  movie: the cable is out.  movieback: it is back in.
                card.cable = mode == "movieopen" ? .pluggedIn : (mode == "movie" ? .out : .back)
                card.sawUnplug = mode != "movieopen"; card.sawLeave = card.sawUnplug
                usb = mode == "movie" ? .none : .drive
                prompt = card
            }
            if mode == "ready" || mode == "confirm" { ready = ["zve1"]; ticks = [0, 1, 2]; status = "VERDICT READY (stock preflight)" }
            if mode == "confirm" { dialog = RunDialog(action: .apply, needsPassword: true) }
            if mode == "checking" {
                running = .dump; status = "Camera check: running"
                prompt = USBPrompt(kind: .checking, title: "Checking the camera…", detail: "Reads only — keep the cable connected until this finishes.")
            }
            if mode == "notready" { seen = (applied: 107, stock: 30, differ: 0); explainNotReady() }
            if ["done", "doneeject", "doneejected", "donechecked", "report", "reportsaved"].contains(mode) {
                appliedSteps = 6; status = "Open gate is on"
                var card = mode == "donechecked" ? appliedDone(", and the camera's own check confirms it.", checked: true)
                                                 : appliedDone(". Open gate is on.")
                // done: nothing to eject.  doneeject: the camera's card is mounted.  doneejected: after Eject camera.
                // donechecked: after the optional check.  report, reportsaved: the report card over the done card.
                card.cable = mode == "doneeject" || mode == "doneejected" ? .pluggedIn : .out
                card.mounted = mode == "doneeject"; card.ejected = mode == "doneejected"
                prompt = card
                if mode == "report" { report = Report() }
                if mode == "reportsaved" {
                    hasReading = true
                    report = Report(saved: URL(fileURLWithPath: NSHomeDirectory() + "/Desktop/Arcane Lantern report 28 Nov 13.16.zip"), opened: true)
                }
            }
            if mode == "run" {
                running = .apply
                status = "Step 1 of 6"
                showDetails = true
                callout = ["Unplug the USB cable from the camera and plug it in again.",
                           "Do NOT power the camera off or pull the battery: that would leave the steps half done."]
                log = "ZV-E1 2.02, apply: 6 steps\n  1. L13  apply the raw write buffer size dmmwb_zv_v1\n  2. L5  apply the sensor-side design ogsq_zv_v2\n==============================================================================\nStep 1 of 6: L13, apply the raw write buffer size\nWaiting for the camera (Ctrl+C to stop) ..."
            }
        }
        if let testReport { demo = true; DispatchQueue.main.async { self.selfTest(report: testReport) }; return }
        if let lookReport { demo = true; DispatchQueue.main.async { self.lookTest(report: lookReport) }; return }
        // ALB_UPDATE_TEST=<report file>: the app's own update for real, from looking on GitHub to the swap, without
        // opening the new version afterwards. For trying the update on a copy of the app; see CONTRIBUTING.
        if !demo, let testFile = ProcessInfo.processInfo.environment["ALB_UPDATE_TEST"] {
            DispatchQueue.main.async { self.updateTest(report: testFile) }
            return
        }
        if !demo { refreshKit(camera); loadModes(camera); checkForUpdates() }
    }

    // MARK: Modes

    /// The modes Apply can run for the camera on screen: the kit's own, once read and each past its practice run.
    /// Until then (or if the kit could not be read) only the kit's main mode, as before.
    var offered: [KitMode] {
        let read = (modes[camera.id] ?? []).filter(\.ok)
        return read.isEmpty ? [.builtin(camera)] : read
    }

    /// How many of the kit's modes are held back because their own practice run did not pass.
    var heldBack: Int { (modes[camera.id] ?? []).filter { !$0.ok }.count }

    /// The offered modes by the day each was added to the kit, newest first. Modes without a date come last.
    var groups: [ModeGroup] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: offered) { $0.addedDate.map { cal.startOfDay(for: $0) } }
        let days = byDay.keys.sorted { a, b in
            switch (a, b) {
            case let (x?, y?): return x > y
            case (_?, nil): return true
            default: return false
            }
        }
        return days.enumerated().map { i, day in
            ModeGroup(id: day.map { "\($0.timeIntervalSince1970)" } ?? "undated", date: day,
                      new: i == 0 && day != nil && days.count > 1,
                      // Open-gate modes first, then the kit's other tools; each by its launcher's name.
                      modes: (byDay[day] ?? []).sorted { ($0.openGate ? 0 : 1, $0.id) < ($1.openGate ? 0 : 1, $1.id) })
        }
    }

    /// The mode in use: the one picked, else the first of the newest group, else (a kit whose modes all arrived
    /// together) its main mode.
    var mode: KitMode {
        let list = offered
        if let id = chosen[camera.id], let picked = list.first(where: { $0.id == id }) { return picked }
        // An add-on is never picked by itself: it is something to tick, or to choose on purpose.
        let g = groups
        if g.count > 1, let newest = g.lazy.compactMap({ $0.modes.first(where: { $0.addon == nil }) }).first { return newest }
        return list.first(where: \.main) ?? list[0]
    }

    func choose(_ m: KitMode) {
        chosen[camera.id] = m.id
        modeMenu = false
        if let sha = kitCommit[camera.id] { UserDefaults.standard.set(m.id, forKey: "mode.\(camera.id).\(sha)") }
    }

    /// Every offered mode is an open-gate one: the step's title says so once, and the rows only say what differs.
    var allOpenGate: Bool { offered.allSatisfy(\.openGate) }

    /// A mode's name as a row of step 3's list.
    func rowName(_ m: KitMode) -> String {
        if allOpenGate || !m.openGate || m.title == "Open gate" { return m.title }
        return "Open gate " + Self.midSentence(m.title)
    }

    /// A mode's name inside a sentence: "open gate 4224 × 2816".
    func sentenceName(_ m: KitMode) -> String {
        if m.openGate { return m.title == "Open gate" ? "open gate" : "open gate " + Self.midSentence(m.title) }
        return Self.midSentence(m.title)
    }

    /// "Playback fix" reads "playback fix" after other words; "XAVC S-I" and "4224 × 2816" stay as they are.
    static func midSentence(_ t: String) -> String {
        if t.count > 1, t.first?.isUppercase == true, t.dropFirst().first?.isLowercase == true { return t.prefix(1).lowercased() + t.dropFirst() }
        return t
    }

    /// What owners have reported about this exact version of the mode on this camera, if anything.
    func problem(_ m: KitMode) -> KnownProblem? {
        m.fingerprint.flatMap { KnownProblem.all["\(camera.id):\($0)"] }
    }

    /// This exact version of the mode has run on a camera, whatever the kit's own note still says.
    func hasRun(_ m: KitMode) -> Bool {
        m.fingerprint.map { KnownProblem.runOnACamera["\(camera.id):\($0)"] != nil } ?? false
    }

    /// The one setting such a mode needs, if any.
    func advice(_ m: KitMode) -> String? {
        m.fingerprint.flatMap { KnownProblem.runOnACamera["\(camera.id):\($0)"] ?? nil }
    }

    /// The kit's author says the mode has not run on a camera, and nobody has shown otherwise.
    func notRunYet(_ m: KitMode) -> Bool { m.notRun && !hasRun(m) }

    /// Said once on the camera's page when the kit's author has not tried the kit on this camera. The kit in use says
    /// so itself once it is on this Mac and read; before that, what the app's built-in version of the kit says.
    var notTested: String? {
        guard kitUntested[camera.id] ?? camera.untested else { return nil }
        return "Not tested on \(Self.article(camera.name)) \(camera.name) yet, says the kit's author."
    }

    /// What the amber box at the top of the camera's page says, one line each.
    var pageNotes: [String] {
        var notes: [String] = []
        if camera.auto { notes.append("Added from the kit author's list. Only the app's no-camera checks have looked at this kit.") }
        if let line = notTested { notes.append(line) }
        return notes
    }

    /// "an" before a name whose first letter is said with a vowel sound (A7R V, FX3), "a" otherwise (ZV-E10 II).
    static func article(_ name: String) -> String {
        guard let first = name.uppercased().first else { return "a" }
        return "AEFHILMNORSX".contains(first) ? "an" : "a"
    }

    /// For a mode nobody has run: which modes are known to work on this camera, where the app knows.
    func onlyMainWorks(_ m: KitMode) -> String? {
        guard !m.main, notRunYet(m), problem(m) == nil, KnownProblem.mainModeWorks.contains(camera.id),
              let main = offered.first(where: \.main) else { return nil }
        let known = [main] + offered.filter { !$0.main && hasRun($0) }
        if known.count == 1 { return "Only \(rowName(main)) is known to work on the \(camera.name)." }
        return "Known to work on the \(camera.name): " + known.dropLast().map(rowName).joined(separator: ", ") + " and " + rowName(known[known.count - 1]) + "."
    }

    /// "Added 28 Nov", with "New" in front for the newest group.
    func addedText(_ m: KitMode) -> String? {
        guard let g = groups.first(where: { $0.modes.contains(m) }), let day = g.date else { return nil }
        return (g.new ? "New · added " : "Added ") + Self.day(day)
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        return f.string(from: d)
    }

    /// Loads the kit's modes from cameras/<id>/modes.json. When that file is missing, or is for another version of the
    /// kit, the kit is read again first (scanModes): no camera, about a quarter of a minute.
    func loadModes(_ c: Camera) {
        guard !demo, installed.contains(c.id) else { return }
        let kit = dir(c).appendingPathComponent("kit").path
        let head = Self.tool("/usr/bin/git", ["-C", kit, "rev-parse", "HEAD"])
        guard head.count == 40 else { return }
        if let data = try? Data(contentsOf: dir(c).appendingPathComponent("modes.json")),
           let file = try? JSONDecoder().decode(KitModes.self, from: data),
           file.scanner == Self.scanner, file.commit == head, file.modes.allSatisfy(Self.runnable) {
            modes[c.id] = file.modes
            kitUntested[c.id] = file.untested ?? false
            kitQuestions[c.id] = file.questions
            kitCommit[c.id] = head
            chosen[c.id] = UserDefaults.standard.string(forKey: "mode.\(c.id).\(head)")
            return
        }
        modes[c.id] = []
        kitUntested[c.id] = nil
        kitQuestions[c.id] = nil
        kitCommit[c.id] = nil
        chosen[c.id] = nil
        scanModes(c, commit: head)
    }

    /// A mode's command and options are the plain words the kits use (apply4224, --rate300). Anything else in the
    /// list is not passed on.
    nonisolated static func runnable(_ m: KitMode) -> Bool {
        func word(_ s: String) -> Bool { !s.isEmpty && s.first != "-" && s.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") } }
        func flag(_ s: String) -> Bool { s.hasPrefix("--") && word(String(s.dropFirst(2))) }
        guard word(m.command), m.flags.allSatisfy(flag), m.toggles.allSatisfy(flag), m.addon?.flags.allSatisfy(flag) ?? true else { return false }
        if let b = m.putback { return word(b.command) && b.flags.allSatisfy(flag) }
        return true
    }

    /// Reads the kit's modes in the background (runner.sh modes): the kit's launchers, the date each was added, and
    /// each mode's own practice run. Nothing is sent to the camera. Once per kit version and app session.
    private func scanModes(_ c: Camera, commit: String) {
        let key = c.id + commit
        guard scanning == nil, running == nil, !scanTried.contains(key),
              let runner = Bundle.main.path(forResource: "runner", ofType: "sh") else { return }
        scanTried.insert(key)
        scanning = c.id
        let scanLog = support.appendingPathComponent("modes-\(c.id).log").path
        try? FileManager.default.removeItem(atPath: scanLog)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [runner, "modes", dir(c).path, scanLog, "-", "-", c.prefix, c.repo, commit]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scanning = nil
                self.loadModes(c)                // a second failure is not retried (scanTried)
                if self.pendingKitUpdate == c.id {
                    self.pendingKitUpdate = nil
                    if self.camera.id == c.id { self.startUpdate() }
                }
            }
        }
        do { try p.run() } catch { scanning = nil }
    }

    // MARK: Add-ons

    /// The add-ons the kit offers for the mode picked in step 3: the ones that ride along in its Apply first, then
    /// the ones that run right after. None unless the picked mode is an open-gate mode.
    var addOns: [KitMode] {
        let md = mode
        guard md.openGate, md.addon == nil else { return [] }
        // For this camera's region first; then the ones that ride along; a plainer one before its fuller form.
        func place(_ a: KitMode) -> (Int, Int, Int, String) { (a.forPAL == md.forPAL ? 0 : 1, ridesAlong(a, md) ? 0 : 1, a.addon?.flags.count ?? 0, a.title) }
        return offered.filter { $0.addon != nil }.sorted { place($0) < place($1) }
    }

    /// This add-on's options go into the open-gate mode's own Apply: the kit has options for it, and its practice
    /// run of the mode with them passed when the kit was read.
    func ridesAlong(_ add: KitMode, _ md: KitMode) -> Bool {
        guard let a = add.addon else { return false }
        return !a.flags.isEmpty && a.with.contains(md.id)
    }

    /// The ticked add-ons, among those offered for the picked mode.
    var chosenAddOns: [KitMode] {
        let on = ticked[camera.id] ?? []
        return addOns.filter { on.contains($0.id) }
    }

    func toggleAddOn(_ add: KitMode) {
        guard running == nil, !practicing else { return }
        var on = ticked[camera.id] ?? []
        if on.contains(add.id) { on.remove(add.id) } else { on.insert(add.id) }
        ticked[camera.id] = on
        addOnProblem = nil
    }

    /// The options the ticked ride-along add-ons add to the picked mode's Apply.
    func riderFlags(_ md: KitMode) -> [String] {
        var flags: [String] = []
        for add in chosenAddOns where ridesAlong(add, md) {
            for f in add.addon?.flags ?? [] where !md.flags.contains(f) && !flags.contains(f) { flags.append(f) }
        }
        return flags
    }

    /// Exactly what an Apply of the picked mode passes to the kit: its command and options, the More menu's two
    /// switches, the options of the ticked add-ons that ride along, and --no-movie-session where the app runs the
    /// closing check itself.
    func applyWords(_ md: KitMode) -> [String] {
        let screenOff = !screenSteps && md.toggles.contains("--no-screen") ? ["--no-screen"] : []
        let metaOff = !headerHeight && md.toggles.contains("--no-meta") ? ["--no-meta"] : []
        let movie = appRunsMovieCheck(camera) && (md.main || md.closing)
        return ["cmd=" + md.command] + md.flags + screenOff + metaOff + riderFlags(md) + (movie ? ["--no-movie-session"] : [])
    }

    /// Names in a sentence: "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }

    /// The kit's own practice run (--dry-run, no camera) of exactly the words an Apply with ride-along add-ons would
    /// send. Each add-on passed it with this mode when the kit was read; this is the combination as a whole, with the
    /// More menu's switches as they are now. Only when it passes does the Apply go on to its dialog.
    private func practiceRun(then action: Action) {
        guard !practicing, let runner = Bundle.main.path(forResource: "runner", ofType: "sh") else { return }
        let cam = camera, words = applyWords(mode)
        let logFile = support.appendingPathComponent("practice.log")
        try? FileManager.default.removeItem(at: logFile)
        let args = [runner, "dry", dir(cam).path, logFile.path, "-", "-", cam.prefix, cam.repo, commit(for: cam)] + words
        practicing = true
        addOnProblem = nil
        status = "Practice run with the add-ons…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let code = Self.toolStatus("/bin/bash", args)
            let said = (try? String(contentsOf: logFile, encoding: .utf8)) ?? ""
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self else { return }
                    self.practicing = false
                    self.status = ""
                    guard self.camera == cam, self.applyWords(self.mode) == words else { return }     // changed meanwhile
                    if code == 0 {
                        self.practiced = words
                        self.run(action)
                    } else {
                        let lines = said.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty && !$0.hasPrefix("### EXIT") }
                        self.addOnProblem = "The kit's practice run refused this combination" + (lines.last.map { ": " + $0.prefix(160) } ?? ".")
                            + " Nothing was sent. Untick an add-on and try again."
                    }
                }
            }
        }
    }

    /// After an Apply with add-ons that run on their own: waits for the camera, then runs the next one.
    private func waitForNext() {
        guard let next = followUps.first else { return }
        followSince = Date()
        driveSince = nil
        status = "Adding \(next.title)"
        prompt = USBPrompt(kind: .adding, title: "Adding \(next.title)",
                           detail: "Waiting for the camera to come back on USB. Keep it switched on, in stills mode, with the cable in.")
    }

    /// Called twice a second while an add-on waits its turn. After every session the camera drops off USB by itself
    /// and comes back, so the next run starts only once 8 seconds have passed and the camera has been back as a USB
    /// drive for 3 of them. After 25 seconds without it, the card asks for the cable.
    func followUpTick(now: Date = Date()) {
        guard following == nil, running == nil, dialog == nil, !followUps.isEmpty, let since = followSince else { return }
        if usb == .drive { driveSince = driveSince ?? now } else { driveSince = nil }
        let waited = now.timeIntervalSince(since)
        if waited >= 8, let back = driveSince, now.timeIntervalSince(back) >= 3 {
            followSince = nil
            following = followUps.removeFirst()
            prompt = nil
            if selfTesting || Self.sudoRemembers() {
                start(.apply, password: nil)
                if running == nil && dialog == nil { stopAdding() }
            } else {
                passwordBox.text = ""
                dialog = RunDialog(action: .apply, needsPassword: true)
            }
        } else if waited >= 25, var card = prompt, card.kind == .adding, card.lines.isEmpty {
            card.detail = "The camera has not come back on USB. Keep it switched on, in stills mode."
            card.lines = ["Unplug the cable, wait 5 seconds, and reconnect it"]
            prompt = card
        }
    }

    /// The add-on that is waiting or running, for the dialog and the card.
    var addingName: String? { following?.title ?? (followSince != nil ? followUps.first?.title : nil) }

    /// An add-on that was to go on after the Apply did not (the kit stopped it, it could not start, or the user gave
    /// up waiting): the open-gate mode stays applied, the add-ons still waiting are dropped, and the done card says
    /// which ones are not on.
    func stopAdding() {
        guard following != nil || !followUps.isEmpty else { return }
        notAdded = ([following].compactMap { $0 } + followUps).map(\.title)
        following = nil
        followUps = []
        followSince = nil
        appliedSteps = mainSteps
        status = appliedMode?.main == false ? "Applied: \(sentenceName(appliedMode ?? mode))" : "Open gate is on"
        prompt = appliedDone(appliedNote)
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
        guard running == nil, scanning == nil, dialog == nil, let k = kits[camera.id], k.newer else { return }
        modeMenu = false
        update = KitUpdate(from: k.installedDate, to: k.latestDate)
        start(.update, password: nil)
    }

    // MARK: Updates

    /// Cameras whose kit is on this Mac and has a newer version on GitHub.
    var kitUpdates: [Camera] { allCameras.filter { installed.contains($0.id) && (kits[$0.id]?.newer ?? false) } }
    /// New camera kits the app could add, and those it could not.
    var readyCandidates: [Candidate] { updates.candidates.filter { $0.camera != nil } }
    var waitingCandidates: [Candidate] { updates.candidates.filter { $0.camera == nil } }
    var updateCount: Int { kitUpdates.count + (updates.app == nil ? 0 : 1) + readyCandidates.count }

    /// The line under "Check for updates" in the camera list.
    var updatesNote: (text: String, good: Bool)? {
        if updates.checking { return ("Checking…", false) }
        let n = updateCount
        if n > 0 { return (n == 1 ? "1 update ready" : "\(n) updates ready", true) }
        if updates.unreachable { return ("Couldn't reach GitHub", false) }
        return updates.checkedAt == nil ? nil : ("Up to date", false)
    }

    /// The line under the card's title.
    var updatesChecked: String {
        if updates.checking { return "Looking on GitHub…" }
        if updates.unreachable { return "Couldn't reach GitHub. Check the internet connection, then look again." }
        guard let at = updates.checkedAt else { return "The app also checks each time it opens." }
        let minutes = Int(Date().timeIntervalSince(at) / 60)
        return "Checked \(minutes < 2 ? "just now" : "\(minutes) minutes ago"). The app also checks each time it opens."
    }

    func openUpdates() {
        modeMenu = false
        updatesCard = true
        checkForUpdates(force: true)
    }

    /// Looks on GitHub for anything new: a newer kit for each camera whose kit is on this Mac, a newer version of this
    /// app, and camera kits the app does not list. It only looks. A kit the app has not seen is fetched as text into a
    /// folder of its own and read (runner.sh probe); nothing of it is run, and nothing changes until a button on the
    /// card is clicked. Sends nothing but the names of the repositories it asks about.
    func checkForUpdates(force: Bool = false, then done: (() -> Void)? = nil) {
        guard !showcase, !updates.checking else { return }
        if !force, let at = updates.checkedAt, Date().timeIntervalSince(at) < 600 { return }
        updates.checking = true
        let mine = allCameras.filter { installed.contains($0.id) }.map { (id: $0.id, repo: $0.repo, kit: dir($0).appendingPathComponent("kit").path) }
        let known = Set(allCameras.map(\.id))
        let cached = updates.candidates
        let scratch = support.appendingPathComponent("probe", isDirectory: true)
        let runner = Bundle.main.path(forResource: "runner", ofType: "sh")
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var kitNews: [(id: String, sha: String?, date: Date?, remote: (sha: String, date: Date?)?, adds: String?)] = []
            for c in mine {
                let local = Self.tool("/usr/bin/git", ["-C", c.kit, "log", "-1", "--format=%H %cI"]).split(separator: " ")
                let sha = local.first.map(String.init)
                let date = local.count > 1 ? ISO8601DateFormatter().date(from: String(local[1])) : nil
                let remote = Self.latestOnGitHub(c.repo)
                var adds: String?
                if let sha, let remote, remote.sha != sha {
                    adds = Self.addsText(files: Self.github("repos/\(c.repo)/compare/\(sha)...\(remote.sha)"))
                }
                kitNews.append((c.id, sha, date, remote, adds))
            }
            let releaseJSON = Self.github("repos/\(Self.appRepo)/releases/latest")
            let reposJSON = Self.github("orgs/\(Self.kitOwner)/repos?per_page=100")
            var found: [Candidate] = []
            // A first look needs git and python3 from Apple's developer tools. On a Mac without them, asking for git
            // would bring up macOS's offer to install them out of nowhere, so new kits are left for later there.
            let hasTools = Self.toolStatus("/usr/bin/xcode-select", ["-p"]) == 0
            if let reposJSON, let runner, hasTools {
                for kit in Self.kitIDs(inRepos: reposJSON) where !known.contains(kit.id) {
                    if let seen = cached.first(where: { $0.id == kit.id && $0.pushed == kit.pushed }) { found.append(seen); continue }
                    if var looked = Self.probe(kit.id, runner: runner, scratch: scratch) {
                        looked.pushed = kit.pushed
                        found.append(looked)
                    }
                }
            } else {
                found = cached.filter { !known.contains($0.id) }
            }
            found.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let release = Self.release(in: releaseJSON)
            let unreachable = releaseJSON == nil && reposJSON == nil
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self else { return }
                    for news in kitNews {
                        var k = self.kits[news.id] ?? KitInfo()
                        k.installed = news.sha
                        k.installedDate = news.date
                        k.checking = false
                        k.checkedAt = Date()
                        k.unreachable = news.remote == nil
                        if let remote = news.remote { k.latest = remote.sha; k.latestDate = remote.date }
                        self.kits[news.id] = k
                        self.updates.adds[news.id] = news.adds
                    }
                    self.updates.app = release.flatMap { Self.newer($0.version, than: Self.appVersion) ? $0 : nil }
                    self.updates.candidates = found
                    self.updates.unreachable = unreachable
                    self.updates.checking = false
                    self.updates.checkedAt = Date()
                    self.saveCandidates()
                    done?()
                }
            }
        }
    }

    /// One read-only question to GitHub's API. Returns the answer's JSON, or nil when it did not answer with one.
    nonisolated static func github(_ path: String) -> Any? {
        guard let url = URL(string: "https://api.github.com/" + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ArcaneLanternBridge", forHTTPHeaderField: "User-Agent")
        var found: Any?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            defer { done.signal() }
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data else { return }
            found = try? JSONSerialization.jsonObject(with: data)
        }.resume()
        _ = done.wait(timeout: .now() + 12)
        return found
    }

    /// "0.4.0" is newer than "0.3.9": compared number by number.
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// The newest release of this app, from GitHub's answer: its version ("v0.4.0" is 0.4.0) and its zip. nil unless
    /// the zip is the one this project attaches, on this project's own release page.
    nonisolated static func release(in json: Any?) -> AppRelease? {
        guard let release = json as? [String: Any], let tag = release["tag_name"] as? String,
              release["draft"] as? Bool != true, release["prerelease"] as? Bool != true else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty, version.count <= 12, version.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
        for asset in release["assets"] as? [[String: Any]] ?? [] where asset["name"] as? String == appZip {
            guard let link = asset["browser_download_url"] as? String, let url = URL(string: link),
                  link.hasPrefix("https://github.com/\(appRepo)/releases/download/") else { continue }
            return AppRelease(version: version, zip: url, size: asset["size"] as? Int ?? 0)
        }
        return nil
    }

    /// The kit author's camera kits, from GitHub's list of their repositories: "a7s-open-gate-test" is the kit "a7s".
    nonisolated static func kitIDs(inRepos json: Any?) -> [(id: String, pushed: String)] {
        var kits: [(id: String, pushed: String)] = []
        for repo in json as? [[String: Any]] ?? [] {
            guard let name = repo["name"] as? String, name.hasSuffix(kitSuffix), repo["archived"] as? Bool != true else { continue }
            let id = String(name.dropLast(kitSuffix.count))
            guard id.count >= 2, id.count <= 12, id.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber) }) else { continue }
            kits.append((id, repo["pushed_at"] as? String ?? ""))
        }
        return kits
    }

    /// What a newer kit adds, from GitHub's comparison of the two versions: the Mac launchers that are new in it.
    nonisolated static func addsText(files json: Any?) -> String? {
        var names: [String] = []
        for file in (json as? [String: Any])?["files"] as? [[String: Any]] ?? [] {
            guard file["status"] as? String == "added", let path = file["filename"] as? String,
                  path.hasPrefix("macos/"), path.hasSuffix(".command") else { continue }
            let words = path.dropFirst(6).dropLast(8).split(separator: "_").map(String.init)
            if words.contains("putback") { continue }
            let kept = words.filter { !["open", "gate", "apply"].contains($0) }
            guard !kept.isEmpty, kept.allSatisfy({ $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }) else { continue }
            names.append(kept.joined(separator: " "))
        }
        guard !names.isEmpty else { return nil }
        let shown = names.prefix(3)
        let list = names.count > 3 ? shown.joined(separator: ", ") + " and \(names.count - 3) more"
                 : (shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + shown[shown.count - 1] : shown[0])
        return "Adds \(names.count) mode\(names.count == 1 ? "" : "s"): \(list)"
    }

    /// A read-only first look at a kit the app does not list (runner.sh probe): its launchers and scripts are fetched
    /// as text into a folder of the probe's own and read. nil when the look could not be taken (no connection).
    nonisolated static func probe(_ id: String, runner: String, scratch: URL) -> Candidate? {
        let folder = scratch.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        _ = tool("/bin/bash", [runner, "probe", folder.path, scratch.appendingPathComponent("\(id).log").path, "-", "-", id,
                               "\(kitOwner)/\(id)\(kitSuffix)", "-"])
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("probe.json")),
              let looked = try? JSONDecoder().decode(Candidate.self, from: data), looked.id == id else { return nil }
        return looked
    }

    /// A camera made of values that came from outside the app (a kit's own files, or a saved list): only when each is
    /// of the plain kind the app passes on to the runner. Lower-case letters and digits for the id and the script
    /// prefix, digits and dots for the firmware, a full commit id, and a short plain name.
    nonisolated static func plainCamera(id: String, name: String, prefix: String, firmware: String, commit: String, untested: Bool) -> Camera? {
        func word(_ s: String) -> Bool { !s.isEmpty && s.count <= 12 && s.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) } }
        let numbers = firmware.split(separator: ".", omittingEmptySubsequences: false)
        guard word(id), id.count >= 2, word(prefix),
              firmware.count <= 8, numbers.count >= 2, numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              commit.count == 40, commit.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              !name.isEmpty, name.count <= 24, name.first != " ", name.first != "-", name.first != ".",
              name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == ".") })
        else { return nil }
        return Camera(id: id, name: name, prefix: prefix, firmware: firmware, commit: commit, untested: untested, auto: true)
    }

    private var addedURL: URL { support.appendingPathComponent("added-cameras.json") }
    private var candidatesURL: URL { support.appendingPathComponent("candidates.json") }

    /// Reads the cameras added earlier, and what the last look found. A camera the app now has built in is dropped.
    private func loadAdded() {
        let builtIn = Set(cameras.map(\.id))
        if let data = try? Data(contentsOf: addedURL), let list = try? JSONDecoder().decode([AddedCamera].self, from: data) {
            var seen = builtIn
            added = list.compactMap { a in
                guard !seen.contains(a.id), let c = Self.plainCamera(id: a.id, name: a.name, prefix: a.prefix, firmware: a.firmware,
                                                                     commit: a.commit, untested: a.untested) else { return nil }
                seen.insert(a.id)
                return c
            }
        }
        if let data = try? Data(contentsOf: candidatesURL), let list = try? JSONDecoder().decode([Candidate].self, from: data) {
            let known = Set(allCameras.map(\.id))
            updates.candidates = list.filter { !known.contains($0.id) }
        }
    }

    private func saveAdded() {
        guard !showcase else { return }
        let list = added.map { AddedCamera(id: $0.id, name: $0.name, prefix: $0.prefix, firmware: $0.firmware, commit: $0.commit, untested: $0.untested) }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: addedURL, options: .atomic) }
    }

    private func saveCandidates() {
        guard !showcase else { return }
        if let data = try? JSONEncoder().encode(updates.candidates) { try? data.write(to: candidatesURL, options: .atomic) }
    }

    /// Adds a camera from the kit author's list: it joins the camera list at the kit version that was looked at.
    /// Nothing is downloaded until "Download kit" is clicked on its page.
    func add(_ candidate: Candidate) {
        guard running == nil, scanning == nil, let cam = candidate.camera, !allCameras.contains(where: { $0.id == cam.id }) else { return }
        added.append(cam)
        updates.candidates.removeAll { $0.id == cam.id }
        saveAdded()
        saveCandidates()
        updatesCard = false
        select(cam)
    }

    /// "Update <camera> kit" on the card: the same kit update as the button on that camera's page.
    func updateKit(_ c: Camera) {
        guard !demo, running == nil, scanning == nil, dialog == nil else { return }
        updatesCard = false
        if c != camera { select(c) }
        // Selecting a camera may first read its kit's modes again; the update starts when that is done (scanModes).
        if scanning != nil { pendingKitUpdate = c.id } else { startUpdate() }
    }

    // MARK: The app's own update

    /// Why the app cannot put a new version in its own place, in plain words; nil when it can.
    nonisolated static func cannotReplace(_ app: URL) -> String? {
        if app.path.contains("/AppTranslocation/") {
            return "Move Arcane Lantern Bridge into your Applications folder, open it from there, then update."
        }
        let fm = FileManager.default
        if app.pathExtension != "app" || !fm.isWritableFile(atPath: app.path) || !fm.isWritableFile(atPath: app.deletingLastPathComponent().path) {
            return "The app can't replace itself where it is now. Download the new version from GitHub instead."
        }
        return nil
    }

    /// Runs a small tool and returns its exit status (-1 when it could not be started).
    nonisolated static func toolStatus(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Checks a downloaded copy of the app before it may take this one's place: it is this app (same identifier), the
    /// version the release named, its program is there, and its signature seals every file in it. nil when all hold.
    nonisolated static func verifyApp(_ app: URL, id: String, version: String) -> String? {
        let wrong = "The download is not the app it should be. Nothing was changed."
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == id, info["CFBundleShortVersionString"] as? String == version,
              let program = info["CFBundleExecutable"] as? String, !program.contains("/"),
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/\(program)").path)
        else { return wrong }
        if toolStatus("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) != 0 {
            return "The download's signature does not match its files. Nothing was changed."
        }
        return nil
    }

    /// Downloads a release's zip into `stage`, unpacks it and checks it (verifyApp). Returns the unpacked app, or why not.
    nonisolated static func fetchApp(_ release: AppRelease, into stage: URL, id: String) -> (app: URL?, failure: String?) {
        let fm = FileManager.default
        try? fm.removeItem(at: stage)
        guard (try? fm.createDirectory(at: stage, withIntermediateDirectories: true)) != nil else {
            return (nil, "The app could not make a folder for the download.")
        }
        var request = URLRequest(url: release.zip, timeoutInterval: 60)
        request.setValue("ArcaneLanternBridge", forHTTPHeaderField: "User-Agent")
        var body: Data?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { body = data }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 120)
        guard let body, !body.isEmpty, release.size == 0 || body.count == release.size else {
            return (nil, "The download did not finish. Check the internet connection and try again.")
        }
        let zip = stage.appendingPathComponent("app.zip"), unpacked = stage.appendingPathComponent("new", isDirectory: true)
        guard (try? body.write(to: zip)) != nil, toolStatus("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path]) == 0 else {
            return (nil, "The download could not be unpacked. Nothing was changed.")
        }
        let app = unpacked.appendingPathComponent("Arcane Lantern Bridge.app", isDirectory: true)
        if let why = verifyApp(app, id: id, version: release.version) { return (nil, why) }
        return (app, nil)
    }

    /// What swaps the apps once this one has quit: the old one is kept in the app's own folder (one previous version),
    /// the new one is copied to where the old one was, and it is opened. If the copy fails the old one goes back.
    nonisolated static let swapScript = """
    #!/bin/bash
    # Arcane Lantern Bridge: puts a downloaded version of the app where the running one is, once that one has quit.
    #   swap.sh <pid of the running app> <the new app> <where the app is> <1 to open it afterwards> <log> <folder for the old one>
    PID="$1"; NEW="$2"; APP="$3"; REOPEN="$4"; LOG="$5"; KEEP="$6"
    exec >>"$LOG" 2>&1
    n=0
    while kill -0 "$PID" 2>/dev/null && [ $n -lt 150 ]; do n=$((n+1)); /bin/sleep 0.1; done
    if kill -0 "$PID" 2>/dev/null; then echo "The app did not quit. Nothing was changed."; exit 1; fi
    again() { [ "$REOPEN" = 1 ] && /usr/bin/open "$APP"; }
    rm -rf "${KEEP:?}"; mkdir -p "$KEEP" || { echo "No folder for the old app. Nothing was changed."; again; exit 1; }
    OLD="$KEEP/$(basename "$APP")"
    mv "$APP" "$OLD" || { echo "The old app could not be moved. Nothing was changed."; again; exit 1; }
    if ! /usr/bin/ditto "$NEW" "$APP"; then
      rm -rf "${APP:?}"; mv "$OLD" "$APP"
      echo "The new app could not be copied. The old one is back."; again; exit 1
    fi
    echo "Updated."
    again
    exit 0
    """

    /// Starts the swap, detached from this app so that it outlives it. True when it was started.
    nonisolated static func startSwap(new: URL, app: URL, stage: URL, pid: Int32, reopen: Bool) -> Bool {
        let script = stage.appendingPathComponent("swap.sh")
        guard (try? swapScript.write(to: script, atomically: true, encoding: .utf8)) != nil else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "/usr/bin/nohup /bin/bash \"$0\" \"$@\" >/dev/null 2>&1 &", script.path, "\(pid)", new.path, app.path,
                       reopen ? "1" : "0", stage.appendingPathComponent("swap.log").path, stage.appendingPathComponent("previous").path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// "Update the app": downloads the newer release, checks it, and lets it take this app's place. The app quits, a
    /// small script swaps the two and opens the new one. Never while a run or a kit update is going on.
    func updateApp(reopen: Bool = true, then report: ((String) -> Void)? = nil) {
        guard !demo, running == nil, scanning == nil, !updates.appBusy, let release = updates.app else { return }
        let app = Bundle.main.bundleURL
        if let why = Self.cannotReplace(app) { updates.appFailure = why; report?(why); return }
        guard let id = Bundle.main.bundleIdentifier else { return }
        updates.appBusy = true
        updates.appFailure = nil
        let stage = support.appendingPathComponent("app-update", isDirectory: true)
        let pid = ProcessInfo.processInfo.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fetched = Self.fetchApp(release, into: stage, id: id)
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self else { return }
                    guard let new = fetched.app, self.running == nil else {
                        self.updates.appBusy = false
                        self.updates.appFailure = fetched.failure ?? "A run started meanwhile. Nothing was changed."
                        report?(self.updates.appFailure ?? "")
                        return
                    }
                    guard Self.startSwap(new: new, app: app, stage: stage, pid: pid, reopen: reopen) else {
                        self.updates.appBusy = false
                        self.updates.appFailure = "The app could not start its own update. Nothing was changed."
                        report?(self.updates.appFailure ?? "")
                        return
                    }
                    report?("swap started for \(release.version)")
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// ALB_LOOK_TEST: one real look on GitHub, written down. Nothing is added or updated.
    func lookTest(report: String) {
        checkForUpdates(force: true) {
            var lines = ["reached GitHub: \(!self.updates.unreachable)",
                         "newer app than \(Self.appVersion): \(self.updates.app.map { "\($0.version), \($0.size) bytes" } ?? "none")",
                         "note under the button: \(self.updatesNote?.text ?? "none")"]
            for c in self.updates.candidates {
                lines.append("kit \(c.id) (\(c.name)): " + (c.camera.map { "READY, scripts \($0.prefix)_*, firmware \($0.firmware), kit \($0.commit.prefix(7)), untested \($0.untested)" }
                                                              ?? "not ready: \(c.why ?? "no reason given")"))
            }
            try? lines.joined(separator: "\n").appending("\n").write(toFile: report, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(at: self.support)
            NSApp.terminate(nil)
        }
    }

    /// ALB_UPDATE_TEST: looks for a newer release, and if there is one runs the app's own update without opening the
    /// new version. Writes what happened to `report`, one line each.
    func updateTest(report: String) {
        var lines = ["running: \(Self.appVersion) at \(Bundle.main.bundleURL.path)"]
        func write() { try? lines.joined(separator: "\n").appending("\n").write(toFile: report, atomically: true, encoding: .utf8) }
        DispatchQueue.global(qos: .userInitiated).async {
            let release = Self.release(in: Self.github("repos/\(Self.appRepo)/releases/latest"))
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let release else { lines.append("no release found on GitHub"); write(); NSApp.terminate(nil); return }
                    lines.append("newest release: \(release.version), \(release.size) bytes")
                    guard Self.newer(release.version, than: Self.appVersion) else { lines.append("not newer: nothing to do"); write(); NSApp.terminate(nil); return }
                    self.updates.app = release
                    self.updateApp(reopen: false) { said in
                        lines.append(said)
                        write()
                        if !said.hasPrefix("swap started") { NSApp.terminate(nil) }
                    }
                }
            }
        }
    }

    // MARK: Prompts

    /// Follows the cable for an open prompt, and opens one when the camera is stuck in service mode while nothing runs.
    private func updatePrompt() {
        followUpTick()
        if usb == .service && running == nil && prompt == nil && dialog == nil { serviceSeen += 1 } else { serviceSeen = 0 }
        if prompt == nil, let pending = pendingReplug, Date().timeIntervalSince(pending.since) >= 5 {
            var shown = pending.prompt
            // A camera the Mac can still see is plugged in; one it can't see may or may not be.
            shown.cable = usb == .none ? .settling : .pluggedIn
            shown.cableSince = Date()
            prompt = shown
            pendingReplug = nil
        }
        if var p = prompt {
            let before = p
            if usb == .none && !p.sawUnplug { p.sawUnplug = true }
            if p.kind == .movie || p.kind == .done || p.kind == .replug {
                let mounted = p.kind == .replug ? false : !Self.cameraVolumes().isEmpty
                p = Self.follow(p, usb: usb, mounted: mounted, now: Date())
            }
            if p.kind == .replug && p.sawUnplug && usb == .drive { prompt = nil; return }
            if p != before { prompt = p }
            if p.kind == .movie, p.cable == .pluggedIn, p.mounted, !p.autoEject { ejectCamera(quietly: true) }
        } else if serviceSeen >= 4 {
            var stuck = USBPrompt(kind: .replug, title: "Unplug the cable, then reconnect it",
                                  detail: "Left in service mode by a run that stopped. Keep the camera on.")
            stuck.cable = .pluggedIn
            prompt = stuck
        }
    }

    /// One look at the cable for an open card. The camera's own drop-off after a session is short and ends with it back
    /// as a drive, so: while settling, only a camera that stays away is taken as unplugged; once it has been seen as a
    /// drive, any absence of a second is an unplug the Mac watched. (No state of its own: the self-test walks it.)
    nonisolated static func follow(_ prompt: USBPrompt, usb: USBState, mounted: Bool, now: Date) -> USBPrompt {
        var p = prompt
        if usb == .none { if p.goneSince == nil { p.goneSince = now } } else { p.goneSince = nil }
        let gone = p.goneSince.map { now.timeIntervalSince($0) } ?? 0
        let before = p.cable
        switch p.cable {
        case .settling:
            if usb == .drive { p.cable = .pluggedIn } else if usb == .none && gone >= 6 { p.cable = .out }
        case .pluggedIn, .back:
            if usb == .none && gone >= 1 { p.cable = .out; p.sawLeave = true }
        case .out:
            if usb == .drive { p.cable = .back }
        }
        if p.cable != before {
            p.cableSince = now
            if p.cable == .out { p.ejected = false; p.ejectError = nil }     // the next connection mounts the card again
        }
        p.mounted = mounted
        p.mountPending = (p.cable == .pluggedIn || p.cable == .back) && !mounted && !p.ejected
            && now.timeIntervalSince(p.cableSince) < 3
        return p
    }

    /// Is this mounted volume the camera's? A volume that is not the Mac's own, sits on a Sony USB device, and is either
    /// the memory card (it holds a camera's folders) or PMHOME, the small second disk a Sony camera shows beside its
    /// card (seen on the ZV-E1, 2026-11-29). Looks at the volume list and the I/O Registry only.
    nonisolated static func isCameraVolume(_ url: URL) -> Bool {
        guard (try? url.resourceValues(forKeys: [.volumeIsInternalKey]))?.volumeIsInternal != true else { return false }
        var fs = statfs()
        guard statfs(url.path, &fs) == 0 else { return false }
        let device = withUnsafePointer(to: &fs.f_mntfromname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        guard device.hasPrefix("/dev/"), let match = IOBSDNameMatching(kIOMainPortDefault, 0, String(device.dropFirst(5))) else { return false }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, match)
        guard media != 0 else { return false }
        defer { IOObjectRelease(media) }
        let vendor = IORegistryEntrySearchCFProperty(media, kIOServicePlane, "idVendor" as CFString, kCFAllocatorDefault,
                                                     IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? NSNumber
        guard vendor?.intValue == 0x054C else { return false }
        let fm = FileManager.default
        return fm.fileExists(atPath: url.appendingPathComponent("DCIM").path) || fm.fileExists(atPath: url.appendingPathComponent("PRIVATE").path)
            || url.lastPathComponent == "PMHOME"
    }

    /// The camera's memory card, where macOS has it mounted (usually one volume, or none).
    nonisolated static func cameraVolumes() -> [URL] {
        (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsInternalKey], options: [.skipHiddenVolumes]) ?? [])
            .filter(isCameraVolume)
    }

    /// Ejects volumes the way Finder's eject does (diskutil). Returns nil when all are out, else what diskutil said.
    nonisolated static func eject(_ volumes: [URL]) -> String? {
        for volume in volumes {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
            p.arguments = ["eject", volume.path]
            p.standardOutput = out
            p.standardError = out
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return error.localizedDescription }
            let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                return said.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "diskutil could not eject it"
            }
        }
        return nil
    }

    /// Ejects the camera's memory card from this Mac, so unplugging the camera is a clean unplug. `quietly`: the
    /// movie-mode card's own eject before the first unplug, which says nothing if it can't.
    func ejectCamera(quietly: Bool = false) {
        guard var p = prompt, !p.ejecting else { return }
        let volumes = Self.cameraVolumes()
        if quietly { p.autoEject = true }
        guard !volumes.isEmpty else { prompt = p; return }
        p.ejecting = true
        p.ejectError = nil
        prompt = p
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failure = Self.eject(volumes)
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self, var p = self.prompt else { return }
                    p.ejecting = false
                    if failure == nil { p.ejected = true; p.mounted = false } else if !quietly { p.ejectError = failure }
                    self.prompt = p
                }
            }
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

    /// The last apply was the kit's main mode (or nothing has been applied yet).
    var appliedMain: Bool { appliedMode?.main ?? true }

    /// The card for an apply or put back that the kit stopped partway: why, from the lines the kit itself printed,
    /// what is left in the camera, and the way back. nil when the log has no "STOPPED at step" line (the run ended some
    /// other way). No state of its own: the self-test feeds it real logs.
    nonisolated static func stoppedCard(log: String, applying: Bool, forPAL: Bool) -> USBPrompt? {
        func numbers(after marker: String, in text: String) -> [Int] {
            guard let at = text.range(of: marker, options: .backwards) else { return [] }
            return text[at.upperBound...].prefix(40).split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        guard let step = numbers(after: "STOPPED at step ", in: log).first else { return nil }
        // "Step 4 of 8: ..." gives the count; "The 2 step(s) before it are applied" what the camera still holds.
        let total = log.components(separatedBy: "\n").last { $0.hasPrefix("Step ") && $0.contains(" of ") }
            .flatMap { $0.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.dropFirst().first }
        let before = log.range(of: "The ", options: .backwards).map { _ in numbers(after: "\nThe ", in: log).first ?? 0 } ?? 0
        let kept = log.contains(" step(s) before it are ") ? before : 0
        let where_ = total.map { "step \(step) of \($0)" } ?? "step \(step)"
        let count = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        let said = kept < count.count ? count[kept] : "\(kept)"

        var title: String, why: String, third: String?
        if forPAL && log.contains("neither timing variant (50 Hz)") {
            title = "Stopped: this mode is for PAL cameras"
            why = "Your camera is set to NTSC, so the kit refused \(where_)."
            third = "In step 03, pick a mode without PAL in its name"
        } else if log.contains("One cause: the camera is set to PAL") {
            title = "Stopped: this mode is for NTSC cameras"
            why = "The kit refused \(where_). Its likely cause: your camera is set to PAL."
            third = "In step 03, pick the mode with PAL in its name"
        } else if log.contains("Most likely a movie buffer is open") {
            title = "Stopped: the camera has been in movie mode"
            why = "The first step needs a camera that has not been in movie mode since it was switched on."
            third = "Stay out of movie mode until the Apply has finished"
        } else {
            title = (applying ? "Apply" : "Put back") + " stopped at \(where_)"
            why = "The kit stopped there and wrote nothing in that step. The log has its reason."
            third = nil
        }
        let left: String
        if applying {
            left = kept == 0 ? "Nothing was written to the camera."
                             : "\(said) earlier step\(kept == 1 ? " is" : "s are") still in the camera's memory."
        } else {
            left = "Put back did not finish, so part of the mode may still be in the camera's memory."
        }
        var lines = ["Unplug the cable", "Take the battery out for 10 seconds, reinsert and turn on in Stills mode"]
        if let third { lines.append(third) }
        lines.append("Reconnect the cable and run Check camera again")
        return USBPrompt(kind: .advice, title: title, detail: why + " " + left, lines: lines)
    }

    /// The card for a run the kit stopped before it wrote or read anything: the camera would not switch to service
    /// mode, or macOS would not let go of the memory card. From the kit's own "stopped (StopTest: ...)" line.
    /// `readOnly`: a Check, which writes nothing in any case. `then`: what to run after a fresh Check ("Apply").
    /// nil when the run stopped later than that (stoppedCard's business) or ended some other way.
    nonisolated static func earlyStopCard(log: String, readOnly: Bool, then: String?) -> USBPrompt? {
        guard let at = log.range(of: "stopped (StopTest: ", options: .backwards),
              readOnly || log.contains("STOPPED before the first step") else { return nil }
        let reason = log[at.upperBound...].prefix(400)
        let again = "Run Check camera again" + (then.map { ", then \($0)" } ?? "")
        let nothing = readOnly ? "Nothing was written to the camera." : "Nothing was sent to the camera."
        if reason.contains("did not come back as a service device") {
            return USBPrompt(kind: .advice, title: "Stopped: the camera didn't switch to service mode",
                             detail: "The kit asked the camera to switch and it didn't in time. " + nothing,
                             lines: ["Unplug the cable, wait 5 seconds, and reconnect it",
                                     "Wait until the app says Connected as a USB drive", again])
        }
        if reason.contains("could not unmount") {
            return USBPrompt(kind: .advice, title: "Stopped: your Mac was using the memory card",
                             detail: "The kit couldn't take the card over from macOS. " + nothing,
                             lines: ["Close anything showing the card's files, such as a Finder window",
                                     "Wait a few seconds", again])
        }
        return USBPrompt(kind: .advice, title: readOnly ? "The check stopped early" : "Stopped before the first step",
                         detail: nothing + " The log has the kit's reason.",
                         lines: ["Unplug the cable and reconnect it", again])
    }

    /// What the done card says right after an apply: for the main mode, that open gate is on.
    var appliedNote: String { appliedMode?.main == false ? "." : ". Open gate is on." }

    /// The done card's "Check with the camera": the kit's read-only session in movie mode. Open gate is on without it;
    /// it confirms that from the camera's side, clears a glitchy live view, and leaves a fuller record for a report.
    func openCheck() {
        guard let was = prompt, was.kind == .done, was.offerCheck, running == nil else { return }
        var card = USBPrompt(kind: .movie, title: "Check with the camera",
                             detail: "Optional. It only reads, and it clears a glitchy screen.")
        card.cable = was.cable; card.cableSince = was.cableSince; card.goneSince = was.goneSince; card.sawLeave = was.sawLeave
        card.ejected = was.ejected; card.autoEject = was.ejected
        prompt = card
    }

    /// Back from the optional check to the done card, without taking it.
    func closeCheck() {
        guard let was = prompt, was.kind == .movie else { return }
        var done = appliedDone(appliedNote)
        done.cable = was.cable; done.cableSince = was.cableSince; done.goneSince = was.goneSince; done.sawLeave = was.sawLeave
        done.ejected = was.ejected
        prompt = done
    }

    /// The done card after an apply. `note` finishes the sentence "All N steps passed". `checked`: the camera's own
    /// check has been taken, so the card neither offers it nor sends the user to movie mode (they are in it).
    func appliedDone(_ note: String, title: String? = nil, checked: Bool = false) -> USBPrompt {
        var card = appliedCard(note, title: title, toMovie: !checked)
        card.checked = checked
        card.offerCheck = !checked && (demo || appRunsMovieCheck(camera))
        return card
    }

    private func appliedCard(_ note: String, title: String?, toMovie: Bool) -> USBPrompt {
        let steps = appliedSteps.map { "All \($0) steps passed" } ?? "All the steps passed"
        var lines = ["You can unplug the camera now"]
        if !addedOn.isEmpty {
            lines.append("Added: \(Self.list(addedOn.map(\.title))). Put back leaves add-ons on; a battery pull clears them.")
        }
        if !notAdded.isEmpty {
            lines.append("Not added: \(Self.list(notAdded)). The kit stopped there, or the camera did not come back. Show log has the reason.")
        }
        let first = toMovie ? "Then switch to movie mode. " : ""
        if let m = appliedMode, !m.main {
            // Any other mode of the kit: the same plain rules for every camera, and the kit's page for the rest.
            let name = sentenceName(m)
            if toMovie { lines.append("Then switch to movie mode to record.") }
            if let known = problem(m) {
                lines.append(known.text + ". " + known.advice)
            } else if notRunYet(m) {
                lines.append("The kit's author had not run this mode on a camera. Record a short test clip before anything that matters.")
            } else if let advice = advice(m) {
                lines.append(advice + ".")
            }
            if let hint = m.hint { lines.append(hint + ".") }
            lines += ["Don't play its clips back on the camera: playback may crash or freeze it.",
                      "Keep the camera switched on. Switching it off ends the mode, and getting it back takes a battery pull and a new Apply.",
                      "To return to stock, take the battery out for 10 seconds."]
            return USBPrompt(kind: .done, title: title ?? "Done. \(name.prefix(1).uppercased() + name.dropFirst()) is applied",
                             detail: steps + note, lines: lines, caution: true)
        }
        let title = title ?? "Done"
        if camera.id == "zve1" {
            lines += [first + "Record at XAVC HS 4K or XAVC S 4K, 24p only. 60p can crash the camera.",
                      "If the camera's screen looks purple or glitchy, record for a few seconds. That clears it.",
                      "Don't play open-gate clips back on the camera: playback may crash or freeze it.",
                      "Keep the camera switched on. Switching it off ends open gate, and getting it back takes a battery pull and a new Apply.",
                      "To return to stock, take the battery out for 10 seconds. Do that before recording anything if the camera has been switched off."]
        } else {
            lines += [first + "Record at 4K 24p only while it's applied.",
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
        installed = Set(allCameras.filter {
            FileManager.default.isExecutableFile(atPath: dir($0).appendingPathComponent("kit/macos/.venv/bin/python").path)
        }.map(\.id))
    }

    func select(_ c: Camera) {
        guard running == nil, scanning == nil, c != camera else { return }
        camera = c
        log = ""; callout = []; status = ""; failed = false; ticks = []; notReady = nil; modeMenu = false
        refreshKit(c)
        loadModes(c)
    }

    /// Runs one action. Anything that talks to the camera goes through sudo: one dialog first when there is something to
    /// confirm or sudo needs the password; none at all for Check when sudo still remembers it.
    func run(_ action: Action) {
        guard running == nil, scanning == nil, dialog == nil, !practicing else { return }
        modeMenu = false
        addOnMenu = false
        // Add-ons that ride along: first the kit's own practice run of exactly what would be sent.
        if action == .apply, !riderFlags(mode).isEmpty, practiced != applyWords(mode) { practiceRun(then: action); return }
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
        if following != nil { stopAdding() }                                     // the password for an add-on's own run was not given
        if readingForReport { readingForReport = false; report = Report() }      // back to the report card, no reading
    }

    // MARK: Reports

    var historyURL: URL { support.appendingPathComponent("run-history.log") }

    /// Notes a finished run for a report: one line of what happened, and the run's log (the window only keeps the
    /// newest run's).
    private func remember(_ action: Action) {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        let what = action == .apply ? " (\(sentenceName(appliedMode ?? mode)))" : (action == .putback ? " (\(sentenceName(mode)))" : "")
        history.append("\(clock.string(from: Date())) \(action.title)\(what): \(status)")
        if history.count > 12 { history.removeFirst(history.count - 12) }
        let entry = "\n===== \(ISO8601DateFormatter().string(from: Date())) \(camera.name) \(action.title)\(what) =====\n" + log + "\n"
        var kept = (try? Data(contentsOf: historyURL)) ?? Data()
        kept.append(Data(entry.utf8))
        if kept.count > 1_500_000 { kept = kept.suffix(700_000) }
        try? kept.write(to: historyURL)
    }

    func openReport() {
        guard running == nil, scanning == nil else { return }
        modeMenu = false
        report = Report()
    }

    /// The report card's first step: the kit's read-only dump of the camera as it is right now, in whatever mode it is.
    func takeReading() {
        guard report != nil, running == nil, usb == .drive else { return }
        readingForReport = true
        report = nil
        run(.dump)
    }

    /// The facts of a report, as text: what the user pastes on the kit's page, and what goes into the file. No names,
    /// no paths.
    func reportSummary() -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let used = appliedMode ?? mode
        var lines = ["Camera: \(camera.name), firmware \(firmware.isEmpty ? "not entered (the kit is for \(camera.firmware))" : firmware)",
                     "Mode: \(sentenceName(used)) (\(used.id))",
                     "App: Arcane Lantern Bridge \(info["CFBundleShortVersionString"] as? String ?? "?") (build \(info["CFBundleVersion"] as? String ?? "?")) on macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                     "Kit: \(camera.repo) at \(kitCommit[camera.id].map { String($0.prefix(7)) } ?? "an unread version")",
                     "", "What ran:"]
        lines += history.isEmpty ? ["  nothing since the app was opened"] : history.map { "  " + $0 }
        lines += ["", "What the camera's screen showed:", "", "Clip size and frame rate:", "",
                  "Was the live view glitchy? Did a short recording clear it?", "", "Anything else:", ""]
        return Self.clean(lines.joined(separator: "\n"))
    }

    /// Text without this Mac's home folder or user name in any path.
    nonisolated static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: NSHomeDirectory(), with: "~").replacingOccurrences(of: "/Users/" + NSUserName(), with: "~")
    }

    /// The kit's session folders of the last `hours`, newest first, up to `limit` bytes in all.
    nonisolated static func recentSessions(in folder: URL, hours: Double = 6, limit: Int = 20_000_000, now: Date = Date()) -> [URL] {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        stamp.timeZone = TimeZone(identifier: "UTC")
        stamp.locale = Locale(identifier: "en_US_POSIX")
        let fm = FileManager.default
        var total = 0
        var picked: [URL] = []
        for name in ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted(by: >) {
            let parts = name.split(separator: "_")
            guard parts.count >= 3, let when = stamp.date(from: String(parts[1])), now.timeIntervalSince(when) <= hours * 3600 else { continue }
            let url = folder.appendingPathComponent(name)
            let size = (fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])?.compactMap {
                ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }.reduce(0, +)) ?? 0
            if total + size > limit { break }
            total += size
            picked.append(url)
        }
        return picked
    }

    /// Writes the report: one zip holding the summary, the app's log (cleaned of the user's name), and the kit's own
    /// records. Goes into `destination` (the Desktop), or beside the app's own files if that can't be written.
    /// Returns the file, whether it still mentions the user's name, and what went wrong if anything did.
    nonisolated static func writeReport(summary: String, log: String, sessions: [URL], name: String, scratch: URL,
                                        destination: URL) -> (file: URL?, mentionsUser: Bool, failure: String?) {
        let fm = FileManager.default
        let work = scratch.appendingPathComponent("report-\(UUID().uuidString)", isDirectory: true)
        let folder = work.appendingPathComponent(name, isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        do {
            try fm.createDirectory(at: folder.appendingPathComponent("camera_private"), withIntermediateDirectories: true)
            try summary.write(to: folder.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)
            try clean(log).write(to: folder.appendingPathComponent("app-log.txt"), atomically: true, encoding: .utf8)
            for session in sessions {
                try fm.copyItem(at: session, to: folder.appendingPathComponent("camera_private").appendingPathComponent(session.lastPathComponent))
            }
        } catch { return (nil, false, error.localizedDescription) }
        // The kit's records are sent as they are. Say so if one of them names the user.
        let needle = Data(("/Users/" + NSUserName()).utf8)
        var mentions = false
        for case let file as URL in fm.enumerator(at: folder, includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator() {
            if let data = try? Data(contentsOf: file), data.range(of: needle) != nil { mentions = true; break }
        }
        let zip = work.appendingPathComponent(name + ".zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (nil, mentions, error.localizedDescription) }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return (nil, mentions, "the file could not be packed") }
        for place in [destination, scratch.appendingPathComponent("reports", isDirectory: true)] {
            try? fm.createDirectory(at: place, withIntermediateDirectories: true)
            var target = place.appendingPathComponent(name + ".zip")
            var n = 2
            while fm.fileExists(atPath: target.path) { target = place.appendingPathComponent("\(name) \(n).zip"); n += 1 }
            if (try? fm.copyItem(at: zip, to: target)) != nil { return (target, mentions, nil) }
        }
        return (nil, mentions, "the file could not be saved")
    }

    func saveReport() {
        guard var r = report, !r.saving else { return }
        r.saving = true
        r.failure = nil
        report = r
        let summary = reportSummary()
        let kept = (try? Data(contentsOf: historyURL)).map { String(decoding: $0.suffix(400_000), as: UTF8.self) } ?? log
        let sessions = Self.recentSessions(in: resultsFolder)
        let stamp = DateFormatter()
        stamp.dateFormat = "d MMM HH.mm"
        let name = "Arcane Lantern report \(stamp.string(from: Date()))"
        let scratch = support
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let made = Self.writeReport(summary: summary, log: kept, sessions: sessions, name: name, scratch: scratch, destination: desktop)
            DispatchQueue.main.async {
                Task { @MainActor in
                    guard let self, var r = self.report else { return }
                    r.saving = false
                    r.saved = made.file
                    r.mentionsUser = made.mentionsUser
                    r.failure = made.failure.map { "Couldn't save the report: \($0)." }
                    self.report = r
                }
            }
        }
    }

    /// Copies the summary and opens the kit's issues page. The user attaches the file and posts: the app posts nothing.
    func openKitPage() {
        guard var r = report else { return }
        if !demo {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(reportSummary(), forType: .string)
            if let url = URL(string: "https://github.com/\(camera.repo)/issues") { NSWorkspace.shared.open(url) }
        }
        r.opened = true
        report = r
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
        // The mode picked in step 3: the kit's own command and options for it, and the More menu's two switches where
        // this mode takes them.
        let md = action == .apply ? (following ?? mode) : mode
        guard Self.runnable(md) else { return }
        let screenOff = !screenSteps && md.toggles.contains("--no-screen") ? ["--no-screen"] : []
        let metaOff = !headerHeight && md.toggles.contains("--no-meta") ? ["--no-meta"] : []
        switch action {
        case .install, .selftest: break
        case .update:
            extra = [cam.firmware]
            commit = kits[cam.id]?.latest ?? commit
        case .dry:
            extra = ["cmd=" + md.command] + md.flags + screenOff + metaOff
        case .check, .dump:
            extra = ["--firmware-shown", firmware]
        case .reconnect:
            extra = [firmware]
        case .apply, .putback:
            if action == .apply, let add = following {
                // An add-on as a run of its own: the kit's own command for it, exactly as its launcher has it.
                extra = ["cmd=" + add.command] + add.flags
            } else if action == .apply {
                extra = applyWords(md)
                // The options of ride-along add-ons are only sent once the kit's own practice run of exactly these
                // words has passed (run, practiceRun).
                guard riderFlags(md).isEmpty || practiced == extra else { return }
                appliedMode = md
                addedOn = chosenAddOns.filter { ridesAlong($0, md) }
                followUps = chosenAddOns.filter { !ridesAlong($0, md) }
                followSince = nil
                notAdded = []
                mainSteps = nil
            } else {
                guard let back = md.putback else { return }
                extra = ["cmd=" + back.command] + back.flags + screenOff
            }
            // The kit's own closing session in movie mode starts as soon as the camera has left USB and come back. After every
            // session the ZV-E1 briefly shows as another USB device (054C:096F) by itself, which counts as leaving, so that
            // session could start before anyone had switched to movie mode. The app runs it instead, after its own prompt.
            appMovie = action == .apply && following == nil && extra.last == "--no-movie-session"
            // The kit asks its questions on its input. With the kit's questions known (kit_modes.py read them), that
            // input is a pipe and each answer is written when the kit asks (answerIfAsked): the firmware version the
            // user typed in this window (the kit still compares it itself), the YES only after the confirmation
            // dialog, and anything else only as the user types it. Without that list, as before: a file holding the
            // two usual answers, and a kit that asks anything more stops there.
            let pipe = support.appendingPathComponent("answers-\(UUID().uuidString).pipe")
            if !(kitQuestions[cam.id] ?? []).isEmpty, mkfifo(pipe.path, 0o600) == 0 {
                // Read-write, so opening it never waits for the kit, and the kit never sees the end of its input
                // until this handle is closed.
                let fd = open(pipe.path, O_RDWR)
                if fd >= 0 { answerPipe = FileHandle(fileDescriptor: fd, closeOnDealloc: true) }
            }
            if answerPipe != nil {
                answers = pipe
            } else {
                try? FileManager.default.removeItem(at: pipe)
                let file = support.appendingPathComponent("answers-\(UUID().uuidString).txt")
                try? "\(firmware)\nYES\n".write(to: file, atomically: true, encoding: .utf8)
                answers = file
            }
            answersPath = answers?.path ?? "-"
        }
        lineTail = ""
        answered = (false, false)
        stepSeen = false
        question = nil
        try? FileManager.default.createDirectory(at: dir(cam), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: logURL)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        offset = 0
        sawExit = false
        failed = false
        log = ""
        callout = []
        status = action == .apply && following != nil ? "Adding \(md.title)" : "\(action.title): running"
        running = action
        pendingReplug = nil
        if action == .apply { appliedSteps = nil }
        if action == .check { seen = (applied: 0, stock: 0, differ: 0); notReady = nil }
        if action == .dump {
            movieBeforeCheck = prompt
            prompt = USBPrompt(kind: .checking, title: "Checking the camera…", detail: "Reads only — keep the cable connected until this finishes.")
        }

        let asRoot = action.needsRoot && !selfTesting
        let owner = asRoot ? "\(getuid()):\(getgid())" : "-"
        let args = [runner, action.rawValue, dir(cam).path, logURL.path, answersPath, owner, cam.prefix, cam.repo, commit] + extra
        let p = Process()
        let input = Pipe()
        let errors = Pipe()
        if asRoot {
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
            let said = asRoot ? String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self) : ""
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
            if line.hasPrefix("Step "), let colon = line.firstIndex(of: ":") { status = String(line[..<colon]); stepSeen = true }
            if line.contains("VERDICT") { status = String(line).trimmingCharacters(in: .whitespaces) }
        }
        if text.hasSuffix("\n") { shown.removeLast() }
        log += shown
        // A question is printed without a line break and then waited on: keep what follows the last break.
        if let br = text.lastIndex(of: "\n") { lineTail = String(text[text.index(after: br)...]) } else { lineTail += text }
        answerIfAsked()
    }

    /// When the running kit has just asked one of its questions (the text it printed last, with no line break after it,
    /// ends with a question from its script), answers it: the firmware version from this window, the YES the user
    /// confirmed in the dialog (each once per run), and anything else by showing the question to the user.
    private func answerIfAsked() {
        guard let pipe = answerPipe, question == nil, !lineTail.isEmpty, let known = kitQuestions[camera.id] else { return }
        guard let asked = known.first(where: { q in
            let last = q.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
            return !last.trimmingCharacters(in: .whitespaces).isEmpty && lineTail.hasSuffix(last)
        }) else { return }
        let lower = asked.lowercased()
        if lower.contains("firmware"), !answered.firmware {
            answered.firmware = true
            send(firmware, to: pipe)
        } else if asked.contains("YES"), lower.contains("write") || lower.contains("memory"), !answered.yes {
            answered.yes = true
            send("YES", to: pipe)
        } else {
            answerBox.text = ""
            question = asked.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func send(_ answer: String, to pipe: FileHandle) {
        pipe.write(Data((answer + "\n").utf8))
        log += answer + "\n"                     // the kit doesn't print what it was given: show it in the log
        lineTail = ""
    }

    /// Sends what the user typed to the kit, exactly as typed.
    func answerQuestion() {
        guard question != nil, let pipe = answerPipe else { return }
        send(answerBox.text, to: pipe)
        answerBox.text = ""
        question = nil
    }

    /// Ends the run at the kit's question: its input is closed, so the kit stops there by itself.
    func stopAtQuestion() {
        guard question != nil else { return }
        try? answerPipe?.close()
        answerPipe = nil
        answerBox.text = ""
        question = nil
        log += "\nStopped at the kit's question." + (stepSeen ? " Steps had already run: take the battery out for 10 seconds before using the camera.\n" : "\n")
    }

    private func finished(_ code: Int32, sudoSaid: String = "") {
        timer?.invalidate(); timer = nil
        readLog()
        try? answerPipe?.close()
        answerPipe = nil
        question = nil
        if let a = answers { try? FileManager.default.removeItem(at: a); answers = nil }
        let action = running
        running = nil
        process = nil
        callout = []
        refreshInstalled()
        guard let action else { return }
        defer { appMovie = false; pendingReplug = nil; movieBeforeCheck = nil }
        defer { if action.needsRoot && sawExit { remember(action) } }
        let verdict = status.contains("VERDICT") ? status : nil
        if !sawExit && action.needsRoot {
            // sudo stopped before anything ran.
            if !sudoSaid.isEmpty { log += sudoSaid }
            log += "\nNothing was sent to the camera.\n"
            if action == .dump, let before = movieBeforeCheck { prompt = before }
            let wrong = sudoSaid.contains("incorrect password") || sudoSaid.contains("Sorry, try again")
            if !(wrong || sudoSaid.contains("password is required")), readingForReport { readingForReport = false; report = Report() }
            if wrong || sudoSaid.contains("password is required") {
                status = ""
                passwordBox.text = ""
                dialog = RunDialog(action: action, needsPassword: true,
                                   error: wrong ? "That password wasn't accepted. Nothing was sent to the camera." : nil)
            } else {
                failed = true
                showDetails = true
                status = "Not started. See the log."
                if following != nil { stopAdding() }
            }
            return
        }
        if action == .install { refreshKit(camera); loadModes(camera) }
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
            loadModes(camera)                             // a new kit has its own modes: read them now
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
        case .apply where code != 0 && sawExit && following != nil:
            // The open-gate mode is on; the kit stopped an add-on that was to go on after it. The log has its reason.
            failed = false
            stopAdding()
        case .apply where code != 0 && sawExit, .putback where code != 0 && sawExit:
            // The kit stopped partway. Say why and what to do, in place of "stopped, see the log" alone.
            followUps = []
            addedOn = []
            let used = action == .apply ? (appliedMode ?? mode) : mode
            if let card = Self.stoppedCard(log: log, applying: action == .apply, forPAL: used.forPAL) {
                status = card.title
                notReady = card.title + ". Pull the battery for 10 seconds, then check again."
                prompt = card
            } else if let card = Self.earlyStopCard(log: log, readOnly: false, then: action == .apply ? "Apply" : "Put back") {
                status = card.title
                notReady = card.title + ". Nothing was sent to the camera."
                prompt = card
            }
        case .check where code != 0 && sawExit && verdict == nil:
            if let card = Self.earlyStopCard(log: log, readOnly: true, then: nil) {
                status = card.title
                notReady = card.title + "."
                prompt = card
            }
        case .apply where code == 0 && sawExit:
            // Every step checked its own bytes as it ran, so the apply is done here. The camera's own check in movie
            // mode is an extra the done card offers.
            hasReading = false
            if let add = following {
                addedOn.append(add)
                following = nil
                appliedSteps = mainSteps
            } else {
                mainSteps = appliedSteps
            }
            if !followUps.isEmpty { waitForNext(); break }
            status = appliedMode?.main == false ? "Applied: \(sentenceName(appliedMode ?? mode))" : "Open gate is on"
            prompt = appliedDone(appliedNote)
        case .putback where code == 0 && sawExit:
            prompt = USBPrompt(kind: .done, title: "Done. The camera is back to stock", detail: "Every step was put back.",
                               lines: ["You can unplug the camera now", "A battery pull also clears everything, to be sure."])
        case .dump where readingForReport:
            // The report card's "Take reading": whatever card was open stays as it was, and the report card comes back.
            readingForReport = false
            failed = code != 0
            status = code == 0 ? "Reading saved" : "The reading stopped. See the log."
            prompt = movieBeforeCheck
            if code == 0 { hasReading = true }
            report = Report(failure: code == 0 ? nil : "The reading didn't finish. You can still save and send the report.")
        case .dump where code == 0 && appliedMode?.main == false:
            hasReading = true
            // The kit's read-only check compares with the main mode's values, so for any other mode it says NOT READY
            // by design. Every step checked its own bytes as it ran; that is what "passed" rests on here.
            failed = false
            status = "Applied: \(sentenceName(appliedMode ?? mode))"
            prompt = appliedDone(". The camera's own check can't confirm this mode: it only knows the main one.", checked: true)
        case .dump:
            let confirmed = code == 0 && cameraSaysApplied()
            failed = !confirmed
            if code == 0 { hasReading = true }
            status = confirmed ? "Open gate is on" : (code == 0 ? "The camera check finished. See the log." : "The camera check stopped. See the log.")
            prompt = confirmed
                ? appliedDone(", and the camera's own check confirms it.", checked: true)
                : appliedDone(code == 0 ? ". The camera's own check didn't confirm it: read the log before recording."
                                        : ". The check didn't finish: read the log before recording.",
                              title: "Applied, but not confirmed", checked: true)
        default: break
        }
    }

}

// MARK: - Self-test (no camera, no password)

extension Model {
    /// ALB_SELFTEST=<report file>: runs the parts that pass a mode and its answers to a kit, for real, against a
    /// stand-in kit that only records what it was given. No camera, no sudo, and a folder of its own. Writes one
    /// PASS / FAIL line per check to the report file and quits.
    func selfTest(report: String) {
        Task { @MainActor in
            var lines: [String] = []
            func check(_ name: String, _ ok: Bool, _ detail: String = "") {
                lines.append((ok ? "PASS  " : "FAIL  ") + name + (ok || detail.isEmpty ? "" : "  [" + detail + "]"))
            }
            func wait(_ seconds: Double = 20, until done: () -> Bool) async -> Bool {
                let end = Date().addingTimeInterval(seconds)
                while Date() < end && !done() { try? await Task.sleep(nanoseconds: 100_000_000) }
                return done()
            }
            let cam = cameras[0]
            let tools = dir(cam).appendingPathComponent("kit/windows/tools/camera_tests/CT6_memory_read_check")
            let bin = dir(cam).appendingPathComponent("kit/macos/.venv/bin")
            let fm = FileManager.default
            try? fm.createDirectory(at: tools, withIntermediateDirectories: true)
            try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
            // Not a link: macOS's /usr/bin/python3 goes by the name it is called with, and "python" is not one it knows.
            let python = bin.appendingPathComponent("python").path
            try? "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(toFile: python, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: python)
            let firmwareQ = "Firmware version in the camera's menu: ", yesQ = "Type YES to write to the camera's memory: "
            let standIn = """
            import pathlib, sys
            FIRMWARE = "2.02"            # a stand-in for a kit's apply script: it records what it is given (--no-movie-session too)
            got = pathlib.Path(__file__).with_name("got.txt")
            def keep(text):
                with got.open("a") as f:
                    f.write(text + "\\n")
            print("args: " + " ".join(sys.argv[1:]), flush=True)
            if "--dry-run" in sys.argv:
                if "--never" in sys.argv:
                    sys.exit("--never does not go with this. Nothing was sent.")
                print("  1. check\\n  2. L13  a stand-in step")
                sys.exit(0)
            if sys.argv[1] == "refused":
                print("STOPPED before the first step: a stand-in refusal. Nothing was sent.")
                sys.exit(1)
            keep(input("\(firmwareQ)").strip())
            if sys.argv[1] == "og2560":
                keep(input("Type NTSC or PAL: ").strip())
            keep(input("\(yesQ)").strip())
            print()
            print("Step 1 of 1: L13, stand-in step")
            print("All 1 steps passed")
            """
            try? standIn.write(to: tools.appendingPathComponent("\(cam.prefix)_apply.py"), atomically: true, encoding: .utf8)
            try? "# \"dump\": a stand-in\n".write(to: tools.appendingPathComponent("\(cam.prefix)_run.py"), atomically: true, encoding: .utf8)
            let got = tools.appendingPathComponent("got.txt")
            func given() -> String { ((try? String(contentsOf: got, encoding: .utf8)) ?? "").replacingOccurrences(of: "\n", with: "|") }
            func leftovers() -> [String] { ((try? fm.contentsOfDirectory(atPath: support.path)) ?? []).filter { $0.hasPrefix("answers-") } }

            installed = [cam.id]
            typedFirmware[cam.id] = "2.02"
            let main = KitMode.builtin(cam)
            var asks = main
            asks.id = "open_gate_3840x2560_pal"; asks.command = "og2560"; asks.flags = ["--pal"]; asks.main = false
            asks.title = "3840 × 2560 · PAL"; asks.toggles = []; asks.putback = nil; asks.closing = false; asks.notRun = true
            var fast = main
            fast.id = "open_gate_apply_4224x2816_300mbps"; fast.command = "apply4224"; fast.flags = ["--rate300"]
            fast.main = false; fast.title = "4224 × 2816 · 300 Mbps"; fast.toggles = []
            fast.putback = KitMode.Back(id: "open_gate_putback_4224x2816_300mbps", command: "putback4224", flags: ["--rate300"])
            modes[cam.id] = [main, asks, fast]
            kitQuestions[cam.id] = [firmwareQ, "Type NTSC or PAL: ", yesQ]
            screenSteps = false; headerHeight = false          // the More menu's two switches, both flipped

            // 1. A mode that asks something extra: the question reaches the user as written, the answer reaches the kit.
            chosen[cam.id] = asks.id
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            var asked = await wait { question != nil }
            check("extra question is shown to the user", asked && question == "Type NTSC or PAL:", question ?? "no question")
            check("nothing is answered ahead of the question", given() == "2.02|", given())
            answerBox.text = "PAL"
            answerQuestion()
            var ended = await wait { running == nil }
            check("the kit got: firmware, the typed answer, YES", ended && given() == "2.02|PAL|YES|", given())
            check("the mode's own command and options were passed", log.contains("args: og2560 --pal\n"), log.components(separatedBy: "\n").first ?? "")
            check("a switch the mode doesn't take is not passed", !log.contains("--no-screen") && !log.contains("--no-meta"))
            check("done card for the mode", prompt?.kind == .done && prompt?.title == "Done. Open gate 3840 × 2560 · PAL is applied", prompt?.title ?? "no card")
            check("done card says the author had not run it", prompt?.lines.contains { $0.hasPrefix("The kit's author had not run") } == true)
            check("the pipe is removed", leftovers().isEmpty, leftovers().joined(separator: " "))

            // 2. Stop at the question: the kit's input closes, the kit stops, YES is never sent.
            prompt = nil
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            asked = await wait { question != nil }
            stopAtQuestion()
            ended = await wait { running == nil }
            check("Stop ends the run without a YES", asked && ended && given() == "2.02|" && failed, given())
            check("the log says where it stopped", log.contains("Stopped at the kit's question."))

            // 3. The main mode: the two usual questions, no card, both switches passed, the closing session left to the app.
            prompt = nil
            chosen[cam.id] = main.id
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            ended = await wait { running == nil }
            check("main mode: firmware then YES, no question card", ended && given() == "2.02|YES|" && question == nil, given())
            check("main mode: kit's main command with both switches", log.contains("args: apply --no-screen --no-meta --no-movie-session\n"),
                  log.components(separatedBy: "\n").first ?? "")
            check("main mode: goes straight to the done card and offers the check", prompt?.kind == .done && prompt?.offerCheck == true
                  && prompt?.detail == "All 1 steps passed. Open gate is on.", prompt?.detail ?? "no card")
            check("main mode: the first rule sends you to movie mode", prompt?.lines.dropFirst().first?.hasPrefix("Then switch to movie mode.") == true)
            openCheck()
            check("the optional check opens the movie-mode card", prompt?.kind == .movie && prompt?.title == "Check with the camera")
            closeCheck()
            check("Back returns to the done card", prompt?.kind == .done && prompt?.offerCheck == true)

            // 4. Put back runs the put back the kit names for the picked mode.
            prompt = nil
            chosen[cam.id] = fast.id
            try? fm.removeItem(at: got)
            start(.putback, password: nil)
            ended = await wait { running == nil }
            check("put back: the mode's own put back", ended && log.contains("args: putback4224 --rate300\n"), log.components(separatedBy: "\n").first ?? "")

            // 5. A mode with no put back in the kit: nothing is started.
            prompt = nil
            chosen[cam.id] = asks.id
            start(.putback, password: nil)
            check("no put back in the kit: nothing runs", running == nil)

            // 6. Without the kit's list of questions (the kit could not be read): the two usual answers from a file, as before.
            kitQuestions[cam.id] = nil
            chosen[cam.id] = main.id
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            ended = await wait { running == nil }
            check("no question list: the two usual answers", ended && given() == "2.02|YES|", given())
            check("the answers file is removed", leftovers().isEmpty, leftovers().joined(separator: " "))

            // 7. A command that is not a plain kit word is never passed on.
            var odd = main
            odd.id = "odd"; odd.command = "apply; rm -rf x"; odd.main = false
            modes[cam.id] = [odd]
            chosen[cam.id] = odd.id
            start(.apply, password: nil)
            check("an odd command is refused", running == nil)

            // 8. The cable. After a session the camera drops off USB by itself and comes back: that is not an unplug.
            let t0 = Date()
            func walk(_ start: USBPrompt, _ looks: [(Double, USBState)]) -> USBPrompt {
                var p = start
                for (at, usb) in looks { p = Self.follow(p, usb: usb, mounted: false, now: t0.addingTimeInterval(at)) }
                return p
            }
            var card = USBPrompt(kind: .movie, title: "", detail: "")
            card.cableSince = t0
            var seen = walk(card, [(0, .other), (0.5, .none), (1.0, .none), (1.5, .none), (2.0, .drive), (2.5, .drive)])
            check("the camera's own drop-off is not an unplug", seen.cable == .pluggedIn && !seen.sawLeave)
            seen = walk(card, [(0, .none), (2.5, .none), (5.0, .none), (5.5, .drive)])
            check("a slow return (5 s) is not an unplug either", seen.cable == .pluggedIn && !seen.sawLeave)
            seen = walk(card, [(0, .none), (1, .drive), (4, .drive), (4.5, .none), (5.0, .none), (5.6, .none)])
            check("a real unplug is ticked within about a second", seen.cable == .out && seen.sawLeave)
            seen = Self.follow(seen, usb: .other, mounted: false, now: t0.addingTimeInterval(8))
            check("back on USB but not as a drive: the check stays locked", seen.cable == .out)
            seen = Self.follow(seen, usb: .drive, mounted: false, now: t0.addingTimeInterval(9))
            check("back as a USB drive: the check unlocks", seen.cable == .back)
            seen = walk(seen, [(10, .none), (11.2, .none)])
            check("unplugged again: the check locks again", seen.cable == .out)
            seen = walk(card, [(0, .none), (3, .none), (5.9, .none)])
            check("unplugged before the camera settled: not ticked at 5.9 s", seen.cable == .settling)
            seen = Self.follow(seen, usb: .none, mounted: false, now: t0.addingTimeInterval(6.1))
            check("unplugged before the camera settled: ticked at 6.1 s", seen.cable == .out)
            seen = walk(card, [(0, .drive), (1, .other), (2, .other), (3, .drive)])
            check("the camera's switch to another USB device is not an unplug", seen.cable == .pluggedIn && !seen.sawLeave)
            var done = USBPrompt(kind: .done, title: "", detail: "", lines: ["You can unplug the camera now"])
            done.cableSince = t0
            done = Self.follow(done, usb: .drive, mounted: false, now: t0.addingTimeInterval(1))
            check("done card: waits for the card to mount before it says unplug", done.cable == .pluggedIn && done.mountPending)
            done = Self.follow(done, usb: .drive, mounted: true, now: t0.addingTimeInterval(2))
            check("done card: a mounted card asks for the eject", done.mounted && !done.mountPending)
            done.ejected = true
            done = Self.follow(done, usb: .drive, mounted: false, now: t0.addingTimeInterval(3))
            check("done card: ejected stays ejected while plugged in", done.ejected && !done.mountPending)
            done = walk(done, [(4, .none), (5.2, .none)])
            check("done card: unplugged after the eject", done.cable == .out && !done.ejected)
            done = USBPrompt(kind: .done, title: "", detail: "")
            done.cableSince = t0
            done = walk(done, [(0, .drive), (1, .drive), (3.5, .drive)])
            check("done card: no card to eject, says unplug after 3 s", done.cable == .pluggedIn && !done.mountPending && !done.mounted)

            // 9. Ejecting. A scratch disk image stands in for the camera's card.
            let image = support.appendingPathComponent("card.dmg").path
            _ = Self.tool("/usr/bin/hdiutil", ["create", "-size", "8m", "-fs", "MS-DOS FAT16", "-volname", "ALBTEST", "-o", image])
            let attached = Self.tool("/usr/bin/hdiutil", ["attach", image, "-nobrowse"])
            let mount = attached.split(separator: "\t").last.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            if mount.hasPrefix("/Volumes/"), fm.fileExists(atPath: mount) {
                try? fm.createDirectory(atPath: mount + "/DCIM", withIntermediateDirectories: true)
                check("a disk that is not on a Sony USB device is never taken for the camera's card", !Self.isCameraVolume(URL(fileURLWithPath: mount)))
                check("the Mac's own disk is never taken for the camera's card", !Self.isCameraVolume(URL(fileURLWithPath: "/")))
                // With a camera plugged in during the test, its own volumes are found (and left alone: nothing here ejects them).
                let found = Self.cameraVolumes()
                check("the scratch disk and the Mac's own disk are never offered for eject", !found.contains { $0.path == mount || $0.path == "/" })
                lines.append("      camera volumes found right now: " + (found.map(\.lastPathComponent).joined(separator: ", ").nilIfEmpty ?? "none (no camera plugged in)"))
                let failure = Self.eject([URL(fileURLWithPath: mount)])
                check("eject takes a mounted disk off the Mac", failure == nil && !fm.fileExists(atPath: mount), failure ?? "still mounted")
            } else {
                check("a scratch disk image for the eject test", false, String(attached.suffix(120)))
            }

            // 10. The report: one file with the summary, the cleaned log and the kit's recent records. Nothing is sent.
            let records = resultsFolder
            let stamp = DateFormatter()
            stamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            stamp.timeZone = TimeZone(identifier: "UTC")
            stamp.locale = Locale(identifier: "en_US_POSIX")
            func session(_ ago: Double, _ step: String, _ text: String) {
                let folder = records.appendingPathComponent("CT6_\(stamp.string(from: Date().addingTimeInterval(-ago)))_zv_\(step)")
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try? text.write(to: folder.appendingPathComponent("zv_report.txt"), atomically: true, encoding: .utf8)
            }
            session(8 * 3600, "L13", "from eight hours ago")
            session(600, "check", "a recent check")
            session(300, "L13", "a recent step")
            let recent = Self.recentSessions(in: records)
            check("report: only the last 6 hours of the kit's records", recent.count == 2, "\(recent.count)")
            let summary = reportSummary()
            check("report: the summary names the camera, the mode and what ran",
                  summary.contains("Camera: ZV-E1, firmware 2.02") && summary.contains("Mode: ") && summary.contains("What ran:")
                  && summary.contains("Apply") && !summary.contains(NSHomeDirectory()), String(summary.prefix(200)))
            let out = support.appendingPathComponent("out", isDirectory: true)
            let made = Self.writeReport(summary: summary, log: "Session folder: \(NSHomeDirectory())/x\n", sessions: recent,
                                        name: "Arcane Lantern report test", scratch: support, destination: out)
            check("report: the file is saved", made.file != nil && made.failure == nil, made.failure ?? "no file")
            if let file = made.file {
                let opened = support.appendingPathComponent("opened", isDirectory: true)
                _ = Self.tool("/usr/bin/ditto", ["-x", "-k", file.path, opened.path])
                let root = opened.appendingPathComponent("Arcane Lantern report test")
                let logText = (try? String(contentsOf: root.appendingPathComponent("app-log.txt"), encoding: .utf8)) ?? "missing"
                check("report: holds the summary, the log and the records",
                      fm.fileExists(atPath: root.appendingPathComponent("summary.txt").path)
                      && (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("camera_private").path))?.count == 2)
                check("report: the log has no home folder in it", logText.contains("Session folder: ~/x") && !logText.contains(NSHomeDirectory()), logText)
                check("report: no user name found in the file", !made.mentionsUser)
            }
            session(120, "dump", "/Users/\(NSUserName())/somewhere")
            let named = Self.writeReport(summary: "s", log: "l", sessions: Self.recentSessions(in: records),
                                         name: "Arcane Lantern report test b", scratch: support, destination: out)
            check("report: says so when the kit's records name the user", named.mentionsUser)
            check("report: every run's log is kept for it", ((try? String(contentsOf: historyURL, encoding: .utf8)) ?? "").contains("args: apply"))

            // 11. A known problem belongs to one exact version of a mode on one camera.
            var wide = main
            wide.id = "open_gate_apply_4224x2816"; wide.command = "apply4224"; wide.main = false; wide.notRun = true
            wide.title = "4224 × 2816"; wide.fingerprint = "ca47d13d51f2a478"
            var changed = wide
            changed.fingerprint = "0000000000000000"
            var untried = wide
            untried.id = "open_gate_test_real_rows"; untried.title = "3840 × 2560 · real rows test"; untried.fingerprint = "0156db78af627d5d"
            var plain = main
            plain.title = "3840 × 2560"
            modes[cam.id] = [plain, wide, untried]
            check("known problem: the reported 4.2K mode is marked", problem(wide)?.label == "Known to freeze")
            check("known problem: gone once the kit changes the mode", problem(changed) == nil)
            check("known problem: not put on a mode nobody has run", problem(untried) == nil
                  && onlyMainWorks(untried) == "Only 3840 × 2560 is known to work on the ZV-E1.", onlyMainWorks(untried) ?? "no line")
            check("known problem: the main mode carries no note", problem(plain) == nil && onlyMainWorks(plain) == nil)
            appliedMode = wide
            check("known problem: said on the mode's done card", appliedDone(".").lines.contains { $0.hasPrefix("Known problem: freezes the ZV-E1") })
            appliedMode = main
            var ran = wide
            ran.id = "open_gate_apply_4224x2816_300mbps"; ran.title = "4224 × 2816 · 300 Mbps"; ran.fingerprint = "7df5b93d39aca75b"
            var ranChanged = ran
            ranChanged.fingerprint = "1111111111111111"
            modes[cam.id] = [plain, ran, untried]
            check("has run: the mode that ran on a camera no longer says not run", ran.notRun && hasRun(ran) && !notRunYet(ran) && advice(ran) == "Use SteadyShot Off or Standard")
            check("has run: back to not run once the kit changes the mode", notRunYet(ranChanged) && advice(ranChanged) == nil)
            check("has run: the modes nobody has run name what is known to work",
                  onlyMainWorks(untried) == "Known to work on the ZV-E1: 3840 × 2560 and 4224 × 2816 · 300 Mbps.", onlyMainWorks(untried) ?? "no line")
            appliedMode = ran
            let ranCard = appliedDone(".")
            check("has run: its done card drops the never-run line", !ranCard.lines.contains { $0.hasPrefix("The kit's author had not run") }
                  && ranCard.lines.contains("Use SteadyShot Off or Standard."))
            appliedMode = main

            // 12. A stopped apply says why, from the lines the kit printed.
            let tail = "STOPPED at step 4 (A5): step 4 (A5): NOTHING WRITTEN; the steps after it were not sent.\nThe 2 step(s) before it are applied, the rest are not. To be sure of the camera's state: cold boot it (battery out for 10 seconds).\n"
            let palOnNTSC = "Step 4 of 8: A5, apply the sensor-side design\nOUTCOME: NOTHING WRITTEN\n  !! the stored records hold neither timing variant (50 Hz) throughout; nothing is written\nStep 4 of 8: NOTHING WRITTEN\n" + tail
            var stopped = Self.stoppedCard(log: palOnNTSC, applying: true, forPAL: true)
            check("stopped: a PAL mode on an NTSC camera says so", stopped?.title == "Stopped: this mode is for PAL cameras"
                  && stopped?.detail == "Your camera is set to NTSC, so the kit refused step 4 of 8. Two earlier steps are still in the camera's memory.",
                  (stopped?.title ?? "no card") + " / " + (stopped?.detail ?? ""))
            check("stopped: the way back ends with a fresh Check", stopped?.lines.count == 4 && stopped?.lines[2] == "In step 03, pick a mode without PAL in its name"
                  && stopped?.lines.last == "Reconnect the cable and run Check camera again")
            stopped = Self.stoppedCard(log: "Step 3 of 7: H5, apply\nThe sensor step wrote nothing. One cause: the camera is set to PAL (Setup, NTSC/PAL Selector).\n" + tail.replacingOccurrences(of: "step 4 (A5)", with: "step 3 (H5)"), applying: true, forPAL: false)
            check("stopped: an NTSC mode on a PAL camera says so", stopped?.title == "Stopped: this mode is for NTSC cameras" && stopped?.lines[2] == "In step 03, pick the mode with PAL in its name", stopped?.title ?? "no card")
            stopped = Self.stoppedCard(log: "Step 1 of 6: L13\nSTOPPED at step 1 (L13): nothing was written. Most likely a movie buffer is open (the camera was in movie mode since it was\n", applying: true, forPAL: false)
            check("stopped: a camera that has been in movie mode says so", stopped?.title == "Stopped: the camera has been in movie mode"
                  && stopped?.detail.hasSuffix("Nothing was written to the camera.") == true, stopped?.detail ?? "no card")
            stopped = Self.stoppedCard(log: "Step 5 of 7: K16\n" + tail.replacingOccurrences(of: "step 4 (A5)", with: "step 5 (K16)").replacingOccurrences(of: "The 2 step(s)", with: "The 4 step(s)"), applying: true, forPAL: false)
            check("stopped: any other stop names the step and what is left", stopped?.title == "Apply stopped at step 5 of 7"
                  && stopped?.detail.contains("Four earlier steps are still in the camera's memory.") == true && stopped?.lines.count == 3, stopped?.detail ?? "no card")
            check("stopped: a run that ended another way gets no card", Self.stoppedCard(log: "Traceback (most recent call last):\n", applying: true, forPAL: false) == nil)
            let early = "Stage zv_one_session_apply4224: stopped (StopTest: the camera did not come back as a service device within 5 seconds)\n\nSTOPPED before the first step: before the first step: the camera did not come back as a service device within 5 seconds. Nothing was sent.\n"
            stopped = Self.earlyStopCard(log: early, readOnly: false, then: "Apply")
            check("stopped early: a camera that would not switch says so, and that nothing was sent",
                  stopped?.title == "Stopped: the camera didn't switch to service mode" && stopped?.detail.hasSuffix("Nothing was sent to the camera.") == true
                  && stopped?.lines.last == "Run Check camera again, then Apply", (stopped?.title ?? "no card") + " / " + (stopped?.detail ?? ""))
            stopped = Self.earlyStopCard(log: "Stage zv_one_session_apply4224: stopped (StopTest: macOS could not unmount the camera's memory card (disk5: Unmount of disk5 failed). Close any app showing it\nSTOPPED before the first step: before the first step: macOS could not unmount the camera's memory card. Nothing was sent.\n", readOnly: false, then: "Apply")
            check("stopped early: a Mac still using the card says so", stopped?.title == "Stopped: your Mac was using the memory card", stopped?.title ?? "no card")
            stopped = Self.earlyStopCard(log: "Stage zv_check: stopped (StopTest: the camera did not come back as a service device within 5 seconds)\n", readOnly: true, then: nil)
            check("stopped early: the same for a Check, which writes nothing", stopped?.title == "Stopped: the camera didn't switch to service mode"
                  && stopped?.detail.hasSuffix("Nothing was written to the camera.") == true && stopped?.lines.last == "Run Check camera again")
            check("stopped early: a stop at a step is left to the other card", Self.earlyStopCard(log: palOnNTSC + "Stage zv_one_session_apply4224pal25: stopped (StopTest: step 4 (A5): NOTHING WRITTEN; the steps after it were not sent)\n", readOnly: false, then: "Apply") == nil
                  && Self.stoppedCard(log: early, applying: true, forPAL: false) == nil)
            // With ALB_EARLY_LOG=<a real log of a run that stopped before its first step>: what the card says for it.
            if let path = ProcessInfo.processInfo.environment["ALB_EARLY_LOG"], let real = try? String(contentsOfFile: path, encoding: .utf8) {
                let card = Self.earlyStopCard(log: real, readOnly: false, then: "Apply")
                lines.append("      real early-stop log: " + (card.map { $0.title + " | " + $0.detail + " | " + $0.lines.joined(separator: " / ") } ?? "no card"))
            }
            // With ALB_STOPPED_LOG=<a real log>: what the card says for it (as an apply of a PAL mode, then as its put back).
            if let path = ProcessInfo.processInfo.environment["ALB_STOPPED_LOG"], let real = try? String(contentsOfFile: path, encoding: .utf8) {
                for applying in [true, false] {
                    let card = Self.stoppedCard(log: real, applying: applying, forPAL: true)
                    lines.append("      real log, as \(applying ? "an apply" : "a put back"): " + (card.map { $0.title + " | " + $0.detail } ?? "no card"))
                }
            }

            // 12b. The cameras added on 30 Nov, and what the app says about a kit its author has not tried on the camera.
            let since030 = ["a7rv": ("A7R V", "a7r5", "4.00"), "a9iii": ("A9 III", "a9m3", "4.00"), "zve10ii": ("ZV-E10 II", "zve10m2", "1.02")]
            check("new cameras: A7R V, A9 III and ZV-E10 II are listed after the earlier seven, each with its kit's own names",
                  cameras.count == 10 && cameras.suffix(3).map(\.id) == ["a7rv", "a9iii", "zve10ii"]
                  && cameras.suffix(3).allSatisfy { c in since030[c.id].map { $0.0 == c.name && $0.1 == c.prefix && $0.2 == c.firmware } ?? false },
                  cameras.map(\.id).joined(separator: " "))
            check("new cameras: every camera's kit version is a full commit id, and no two cameras share an id or a kit",
                  cameras.allSatisfy { $0.commit.count == 40 && $0.commit.allSatisfy(\.isHexDigit) }
                  && Set(cameras.map(\.id)).count == cameras.count && Set(cameras.map(\.repo)).count == cameras.count)
            let before = camera
            check("not tested: the ZV-E1 carries no such line", notTested == nil, notTested ?? "")
            var said: [String] = []
            for c in cameras.suffix(3) { camera = c; said.append(notTested ?? "no line") }
            check("not tested: said for each new camera before its kit is read",
                  said == ["Not tested on an A7R V yet, says the kit's author.", "Not tested on an A9 III yet, says the kit's author.",
                           "Not tested on a ZV-E10 II yet, says the kit's author."], said.joined(separator: " / "))
            camera = cameras[cameras.count - 3]
            kitUntested[camera.id] = false
            check("not tested: gone once the kit in use no longer says so", notTested == nil)
            kitUntested[camera.id] = nil
            camera = before
            kitUntested[before.id] = true
            check("not tested: said for any camera whose kit in use says so", notTested == "Not tested on a ZV-E1 yet, says the kit's author.", notTested ?? "no line")
            kitUntested[before.id] = nil
            check("not tested: an older modes file without the word reads as not said",
                  ((try? JSONDecoder().decode(KitModes.self, from: Data(#"{"scanner":4,"commit":"x","questions":[],"modes":[]}"#.utf8)))?.untested ?? false) == false
                  && (try? JSONDecoder().decode(KitModes.self, from: Data(#"{"scanner":4,"commit":"x","questions":[],"untested":true,"modes":[]}"#.utf8)))?.untested == true)

            // 12d. Add-ons: one that rides along in the open-gate mode's own Apply, one that runs right after it.
            prompt = nil; failed = false; dialog = nil
            screenSteps = true; headerHeight = true
            var rider = main
            rider.id = "nr_off_apply"; rider.command = "nr-off"; rider.main = false; rider.openGate = false
            rider.title = "Noise reduction off (temporal + spatial)"; rider.toggles = []; rider.putback = nil; rider.closing = false
            rider.addon = AddOn(flags: ["--nr-off"], with: [fast.id])
            var never = rider
            never.id = "never_apply"; never.command = "never"; never.title = "An add-on the kit refuses here"; never.addon = AddOn(flags: ["--never"], with: [fast.id])
            var later = rider
            later.id = "dsqmenu_apply"; later.command = "dsqmenu"; later.title = "De-Squeeze Display menu item"; later.addon = AddOn(flags: [], with: [])
            var stops = later
            stops.id = "refused_apply"; stops.command = "refused"; stops.title = "An add-on the kit stops"
            modes[cam.id] = [main, fast, rider, never, later, stops]
            chosen[cam.id] = fast.id
            check("add-ons: offered for an open-gate mode, the ones that ride along first", addOns.map(\.id) == [never.id, rider.id, stops.id, later.id],
                  addOns.map(\.id).joined(separator: " "))
            chosen[cam.id] = rider.id
            check("add-ons: none are offered when the picked mode is an add-on itself", addOns.isEmpty && chosenAddOns.isEmpty)
            var olderGate = fast, newerAdd = rider
            olderGate.added = "2026-11-28T12:00:00Z"; newerAdd.added = "2026-12-02T12:00:00Z"
            var oldest = main
            oldest.added = "2026-11-24T12:00:00Z"
            modes[cam.id] = [oldest, olderGate, newerAdd]
            chosen[cam.id] = nil
            check("add-ons: the newest mode picked by itself is never an add-on", mode.id == fast.id && groups.first?.modes.first?.id == rider.id, mode.id)
            modes[cam.id] = [main, fast, rider, never, later, stops]
            chosen[cam.id] = main.id
            ticked[cam.id] = [rider.id]
            check("add-ons: one that did not pass with this mode does not ride along", !ridesAlong(rider, main) && riderFlags(main).isEmpty)
            chosen[cam.id] = fast.id
            ticked[cam.id] = [rider.id, later.id]
            check("add-ons: a ticked ride-along adds its option to exactly what the Apply sends",
                  applyWords(fast) == ["cmd=apply4224", "--rate300", "--nr-off", "--no-movie-session"], applyWords(fast).joined(separator: " "))
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            check("add-ons: nothing is sent before the kit's practice run of that combination", running == nil && given().isEmpty)
            ticked[cam.id] = [never.id]
            run(.apply)
            var practisedEnd = await wait { !practicing && addOnProblem != nil }
            check("add-ons: a combination the kit's practice run refuses is not sent, and the app says so",
                  practisedEnd && dialog == nil && running == nil && addOnProblem?.contains("--never does not go with this") == true, addOnProblem ?? "no line")
            ticked[cam.id] = [rider.id, later.id]
            addOnProblem = nil
            run(.apply)
            practisedEnd = await wait { !practicing && (dialog != nil || running != nil) }
            check("add-ons: after a passed practice run the Apply goes on to its dialog", practisedEnd && addOnProblem == nil)
            dialog = nil
            try? fm.removeItem(at: got)
            start(.apply, password: nil)
            ended = await wait { running == nil }
            check("add-ons: the ride-along's option is in the kit's command", ended && log.contains("args: apply4224 --rate300 --nr-off --no-movie-session\n"),
                  log.components(separatedBy: "\n").first ?? "")
            check("add-ons: then the app waits for the camera before the add-on that runs after", prompt?.kind == .adding
                  && prompt?.title == "Adding De-Squeeze Display menu item" && status == "Adding De-Squeeze Display menu item", prompt?.title ?? "no card")
            usb = USBState.none
            followUpTick(now: Date().addingTimeInterval(30))
            check("add-ons: no run while the camera is away, and after a while the card asks for the cable", running == nil
                  && prompt?.lines == ["Unplug the cable, wait 5 seconds, and reconnect it"])
            usb = .drive
            followUpTick(now: Date().addingTimeInterval(40))
            check("add-ons: not at the first sight of the camera either", running == nil && prompt?.kind == .adding)
            try? fm.removeItem(at: got)
            followUpTick(now: Date().addingTimeInterval(44))
            ended = await wait { running == nil && prompt?.kind == .done }
            check("add-ons: the add-on then runs as the kit's own command, with the two usual answers", ended && log.contains("args: dsqmenu\n")
                  && given() == "2.02|YES|", log.components(separatedBy: "\n").first ?? "")
            check("add-ons: the done card names what was added and keeps the Apply's own step count",
                  prompt?.lines.contains("Added: Noise reduction off (temporal + spatial) and De-Squeeze Display menu item. Put back leaves add-ons on; a battery pull clears them.") == true
                  && prompt?.detail == "All 1 steps passed.", (prompt?.detail ?? "") + " / " + (prompt?.lines.joined(separator: " / ") ?? "no card"))
            prompt = nil
            ticked[cam.id] = [stops.id, later.id]
            start(.apply, password: nil)
            ended = await wait { running == nil && prompt?.kind == .adding }
            followUpTick(now: Date().addingTimeInterval(40))
            followUpTick(now: Date().addingTimeInterval(44))
            ended = await wait { running == nil && prompt?.kind == .done }
            check("add-ons: when the kit stops an add-on, the open-gate mode stays reported as applied and the card says what is not on",
                  ended && prompt?.title == "Done. Open gate 4224 × 2816 · 300 Mbps is applied"
                  && prompt?.lines.contains { $0.hasPrefix("Not added: An add-on the kit stops and De-Squeeze Display menu item.") } == true
                  && log.contains("args: refused\n") && !log.contains("args: dsqmenu"), prompt?.lines.joined(separator: " / ") ?? "no card")
            prompt = nil
            ticked[cam.id] = [later.id]
            start(.apply, password: nil)
            ended = await wait { running == nil && prompt?.kind == .adding }
            stopAdding()
            check("add-ons: Stop adding ends the wait with the same card", prompt?.kind == .done
                  && prompt?.lines.contains { $0.hasPrefix("Not added: De-Squeeze Display menu item.") } == true)
            followUpTick(now: Date().addingTimeInterval(60))
            check("add-ons: and nothing more runs afterwards", running == nil && prompt?.kind == .done)
            prompt = nil; ticked[cam.id] = []; failed = false; showDetails = false
            modes[cam.id] = [main, asks, fast]
            screenSteps = false; headerHeight = false

            // 12c. Updates: GitHub's answers, a first look at a kit, adding a camera, and the app's own update. No network.
            check("updates: versions compare number by number",
                  Self.newer("0.4.0", than: "0.3.9") && Self.newer("0.10.0", than: "0.9.9") && Self.newer("1.0", than: "0.9.9")
                  && !Self.newer("0.4.0", than: "0.4.0") && !Self.newer("0.3.0", than: "0.4"))
            let zipLink = "https://github.com/\(Self.appRepo)/releases/download/v9.9.9/\(Self.appZip)"
            let releaseJSON: [String: Any] = ["tag_name": "v9.9.9", "assets": [["name": Self.appZip, "size": 5, "browser_download_url": zipLink]]]
            check("updates: a release is read from GitHub's answer", Self.release(in: releaseJSON) == AppRelease(version: "9.9.9", zip: URL(string: zipLink)!, size: 5))
            var elsewhere = releaseJSON
            elsewhere["assets"] = [["name": Self.appZip, "size": 5, "browser_download_url": "https://example.com/\(Self.appZip)"]]
            var draft = releaseJSON
            draft["draft"] = true
            check("updates: a zip from anywhere else, a draft or an odd version is not taken",
                  Self.release(in: elsewhere) == nil && Self.release(in: draft) == nil && Self.release(in: ["tag_name": "v1;x", "assets": releaseJSON["assets"]!]) == nil
                  && Self.release(in: nil) == nil)
            let repos: [[String: Any]] = [["name": "a7s-open-gate-test", "pushed_at": "p1"], ["name": ".github", "pushed_at": "p"],
                                          ["name": "zve1-open-gate-test", "pushed_at": "p2"], ["name": "Bad Name-open-gate-test"],
                                          ["name": "old-open-gate-test", "archived": true]]
            check("updates: the kit author's list gives each kit's name", Self.kitIDs(inRepos: repos).map(\.id) == ["a7s", "zve1"]
                  && Self.kitIDs(inRepos: repos).first?.pushed == "p1")
            let compared: [String: Any] = ["files": [["status": "added", "filename": "macos/burst80_apply.command"],
                                                     ["status": "added", "filename": "macos/burst80_putback.command"],
                                                     ["status": "modified", "filename": "macos/open_gate_apply.command"],
                                                     ["status": "added", "filename": "README.md"]]]
            check("updates: what a newer kit adds is its new launchers", Self.addsText(files: compared) == "Adds 1 mode: burst80"
                  && Self.addsText(files: ["files": [[String: Any]]()]) == nil && Self.addsText(files: nil) == nil, Self.addsText(files: compared) ?? "nil")
            let sha = String(repeating: "d", count: 40)
            check("updates: only plain values make a camera",
                  Self.plainCamera(id: "a7s", name: "A7S", prefix: "a7s", firmware: "3.20", commit: sha, untested: true)?.auto == true
                  && Self.plainCamera(id: "a7s;x", name: "A7S", prefix: "a7s", firmware: "3.20", commit: sha, untested: true) == nil
                  && Self.plainCamera(id: "a7s", name: "A7S", prefix: "../x", firmware: "3.20", commit: sha, untested: true) == nil
                  && Self.plainCamera(id: "a7s", name: "A7S", prefix: "a7s", firmware: "3.20 x", commit: sha, untested: true) == nil
                  && Self.plainCamera(id: "a7s", name: "A7S", prefix: "a7s", firmware: "3.20", commit: "main", untested: true) == nil
                  && Self.plainCamera(id: "a7s", name: "A7S\nx", prefix: "a7s", firmware: "3.20", commit: sha, untested: true) == nil)

            // A small kit written here, looked at by the real kit_probe.py.
            let newKit = support.appendingPathComponent("probe-test/kit", isDirectory: true)
            let newTools = newKit.appendingPathComponent("windows/tools/camera_tests/CT6_memory_read_check")
            try? fm.createDirectory(at: newKit.appendingPathComponent("macos"), withIntermediateDirectories: true)
            try? fm.createDirectory(at: newTools, withIntermediateDirectories: true)
            try? "pyusb\n".write(to: newKit.appendingPathComponent("macos/requirements.txt"), atomically: true, encoding: .utf8)
            try? "#!/bin/bash\n# A7S (firmware 3.20): THE OPEN GATE, a stand-in.\n# UNTESTED ON AN A7S. Writes nothing.\nVERSION=\"0.1\"\ncd \"$(dirname \"$0\")\" || exit 1\n\"$PWD/run.sh\" apply apply \"$@\"\nrc=$?\nexit $rc\n"
                .write(to: newKit.appendingPathComponent("macos/open_gate_apply.command"), atomically: true, encoding: .utf8)
            try? "FIRMWARE = \"3.20\"\nWORDS = (\"--firmware-shown\", \"--go\", \"--selftest\", \"check\")\n"
                .write(to: newTools.appendingPathComponent("a7s_run.py"), atomically: true, encoding: .utf8)
            try? "WORDS = (\"--dry-run\", \"apply\", \"putback\")\ninput(\"\(firmwareQ)\")\ninput(\"\(yesQ)\")\n"
                .write(to: newTools.appendingPathComponent("a7s_apply.py"), atomically: true, encoding: .utf8)
            _ = Self.tool("/usr/bin/git", ["-C", newKit.path, "init", "-q"])
            _ = Self.tool("/usr/bin/git", ["-C", newKit.path, "add", "-A"])
            _ = Self.tool("/usr/bin/git", ["-C", newKit.path, "-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", "a stand-in kit"])
            func look() -> Candidate? {
                guard let script = Bundle.main.path(forResource: "kit_probe", ofType: "py") else { return nil }
                let text = Self.tool("/usr/bin/python3", ["-I", "-B", script, "--kit", newKit.path, "--id", "a7s"])
                return try? JSONDecoder().decode(Candidate.self, from: Data(text.utf8))
            }
            let looked = look()
            check("new kit: a first look reads its name, scripts, firmware and the author's untested mark from the kit itself",
                  looked?.ok == true && looked?.name == "A7S" && looked?.prefix == "a7s" && looked?.firmware == "3.20" && looked?.untested == true
                  && looked?.commit?.count == 40 && looked?.camera?.auto == true, looked.map { "\($0)" } ?? "no answer")
            try? "WORDS = (\"--dry-run\", \"apply\", \"putback\")\ninput(\"\(firmwareQ)\")\ninput(\"\(yesQ)\")\ninput(\"\(firmwareQ)\")\ninput(\"\(yesQ)\")\n"
                .write(to: newTools.appendingPathComponent("a7s_apply.py"), atomically: true, encoding: .utf8)
            let twice = look()
            check("new kit: one that asks its two questions twice is not ready", twice?.ok == false && twice?.camera == nil
                  && twice?.why == "this kit asks its questions in a way the app's safety check does not accept.", twice?.why ?? "no answer")

            // The launcher form of 6 December 2026: a licence line first, and a line that names the launcher for the kit's
            // own run.sh. And the YES question worded two ways (a read-only check, or the write). Both are read.
            func newForm(export: String, yes: String, run: String = "") -> Candidate? {
                try? "#!/bin/bash\n# SPDX-License-Identifier: GPL-3.0-only. Copyright (C) 2026 A Stand-In\n# A7S (firmware 3.20): THE OPEN GATE, a stand-in.\n# UNTESTED ON AN A7S. Writes nothing.\nVERSION=\"1.0\"\n\(export)\nprintf '\\033]0;%s\\007' \"A7S open gate - kit $VERSION\"\necho \"==== A7S open gate, kit $VERSION ====\"\ncd \"$(dirname \"$0\")\" || exit 1\nexec \"$PWD/run.sh\" apply apply \"$@\"\n"
                    .write(to: newKit.appendingPathComponent("macos/open_gate_apply.command"), atomically: true, encoding: .utf8)
                try? "FIRMWARE = \"3.20\"\nWORDS = (\"--firmware-shown\", \"--go\", \"--selftest\", \"check\")\n\(run)"
                    .write(to: newTools.appendingPathComponent("a7s_run.py"), atomically: true, encoding: .utf8)
                try? "WORDS = (\"--dry-run\", \"apply\", \"putback\")\nwhat = \"apply\"\ninput(\"\(firmwareQ)\")\ninput(\(yes))\n"
                    .write(to: newTools.appendingPathComponent("a7s_apply.py"), atomically: true, encoding: .utf8)
                return look()
            }
            let kitNamed = "export KIT_LAUNCHER=\"A7S open gate\" KIT_VERSION=\"$VERSION\""
            let kitTwoWays = "\"Type YES to %s: \" % (\"run the read-only check\" if what == \"big6-check\" else \"write to the camera's memory\")"
            let kitFormed = newForm(export: kitNamed, yes: kitTwoWays)
            check("new kit: a launcher with a licence line and its name for run.sh is read, and so is a YES question worded two ways",
                  kitFormed?.ok == true && kitFormed?.name == "A7S" && kitFormed?.untested == true && kitFormed?.firmware == "3.20", kitFormed?.why ?? "no answer")
            let kitOther = newForm(export: "export PATH=\"/tmp\"", yes: kitTwoWays)
            check("new kit: a launcher that sets anything else is not read", kitOther?.ok == false
                  && kitOther?.why == "this kit has no main launcher the app can read yet.", kitOther?.why ?? "no answer")
            let kitReadBack = newForm(export: kitNamed, yes: kitTwoWays, run: "import os\nNAME = os.environ.get(\"KIT_LAUNCHER\")\n")
            check("new kit: a launcher's name for run.sh is not read when the kit's scripts read it", kitReadBack?.ok == false
                  && kitReadBack?.why == "this kit has no main launcher the app can read yet.", kitReadBack?.why ?? "no answer")
            let kitFilled = newForm(export: kitNamed, yes: "\"Type YES to %s: \" % what")
            check("new kit: a YES question filled in from something the app cannot read is not ready", kitFilled?.ok == false
                  && kitFilled?.why == "this kit asks its questions in a way the app's safety check does not accept.", kitFilled?.why ?? "no answer")
            try? fm.removeItem(at: newKit.appendingPathComponent("macos"))
            let noMac = look()
            check("new kit: one without Mac files is not ready, and says why", noMac?.ok == false && noMac?.why == "this kit has no Mac files yet.", noMac?.why ?? "no answer")

            if let ready = looked {
                let shown = camera
                updates.candidates = [ready, noMac].compactMap { $0 }
                check("updates: a ready kit counts as an update, one that is not ready does not",
                      readyCandidates.count == 1 && updateCount >= 1 && updatesNote?.good == true, "\(updateCount)")
                add(ready)
                check("add: the camera joins the list, is shown, and is kept for next time",
                      allCameras.last?.id == "a7s" && camera.id == "a7s" && readyCandidates.isEmpty && fm.fileExists(atPath: addedURL.path))
                check("add: its page says where it came from, and what the kit's author says",
                      pageNotes == ["Added from the kit author's list. Only the app's no-camera checks have looked at this kit.",
                                    "Not tested on an A7S yet, says the kit's author."], pageNotes.joined(separator: " / "))
                added = []
                loadAdded()
                check("add: the camera is there again after the app is reopened", added.map(\.id) == ["a7s"] && added.first?.auto == true
                      && added.first?.commit == ready.commit)
                try? "[{\"id\":\"zve1\",\"name\":\"X\",\"prefix\":\"zv\",\"firmware\":\"2.02\",\"commit\":\"\(sha)\",\"untested\":false},{\"id\":\"b2\",\"name\":\"B2\",\"prefix\":\"../b\",\"firmware\":\"1.0\",\"commit\":\"\(sha)\",\"untested\":false}]"
                    .write(to: addedURL, atomically: true, encoding: .utf8)
                added = []
                loadAdded()
                check("add: a saved camera that is built in, or not made of plain values, is left out", added.isEmpty, added.map(\.id).joined(separator: " "))
                try? fm.removeItem(at: addedURL)
                updates.candidates = []
                camera = shown
            }

            // The app's own update, without a download: where it may replace itself, what it accepts, and the swap.
            check("app update: not from a place it cannot replace",
                  Self.cannotReplace(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/Arcane Lantern Bridge.app"))?.hasPrefix("Move Arcane Lantern Bridge") == true
                  && Self.cannotReplace(URL(fileURLWithPath: "/System/Applications/Arcane Lantern Bridge.app")) != nil)
            let copy = support.appendingPathComponent("verify-test/Arcane Lantern Bridge.app", isDirectory: true)
            try? fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            if Self.toolStatus("/usr/bin/ditto", [Bundle.main.bundleURL.path, copy.path]) == 0, let own = Bundle.main.bundleIdentifier {
                check("app update: a true copy of the app is accepted", Self.verifyApp(copy, id: own, version: Self.appVersion) == nil
                      && Self.cannotReplace(copy) == nil, Self.verifyApp(copy, id: own, version: Self.appVersion) ?? "")
                check("app update: another version or another app is refused", Self.verifyApp(copy, id: own, version: "9.9.9") != nil
                      && Self.verifyApp(copy, id: "some.other.app", version: Self.appVersion) != nil)
                if let handle = try? FileHandle(forWritingTo: copy.appendingPathComponent("Contents/Resources/runner.sh")) {
                    handle.seekToEndOfFile(); handle.write(Data("# changed\n".utf8)); try? handle.close()
                }
                check("app update: a copy with one changed file is refused", Self.verifyApp(copy, id: own, version: Self.appVersion)?.contains("signature") == true)
            } else {
                check("app update: the app could be copied for the test", false)
            }
            let stage = support.appendingPathComponent("swap-test", isDirectory: true)
            let oldApp = stage.appendingPathComponent("place/Test.app", isDirectory: true), newApp = stage.appendingPathComponent("new/Test.app", isDirectory: true)
            try? fm.createDirectory(at: oldApp, withIntermediateDirectories: true)
            try? fm.createDirectory(at: newApp, withIntermediateDirectories: true)
            try? "old".write(to: oldApp.appendingPathComponent("v"), atomically: true, encoding: .utf8)
            try? "new".write(to: newApp.appendingPathComponent("v"), atomically: true, encoding: .utf8)
            let gone = Process()
            gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
            try? gone.run()
            gone.waitUntilExit()
            let started = Self.startSwap(new: newApp, app: oldApp, stage: stage, pid: gone.processIdentifier, reopen: false)
            let swapped = await wait(8) { (try? String(contentsOf: oldApp.appendingPathComponent("v"), encoding: .utf8)) == "new" }
            check("app update: the swap puts the new app in place and keeps the old one", started && swapped
                  && (try? String(contentsOf: stage.appendingPathComponent("previous/Test.app/v"), encoding: .utf8)) == "old",
                  (try? String(contentsOf: stage.appendingPathComponent("swap.log"), encoding: .utf8)) ?? "no log")
            let alive = Self.startSwap(new: newApp, app: oldApp, stage: stage, pid: ProcessInfo.processInfo.processIdentifier, reopen: false)
            check("app update: the swap script starts and waits while the app is still running", alive
                  && (try? String(contentsOf: oldApp.appendingPathComponent("v"), encoding: .utf8)) == "new")

            // 13. With ALB_MODES_FILE=<a modes.json written by kit_modes.py>: the app reads it, groups it and picks a mode.
            if let path = ProcessInfo.processInfo.environment["ALB_MODES_FILE"] {
                let file = (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { try? JSONDecoder().decode(KitModes.self, from: $0) }
                check("a modes file from kit_modes.py is read", file.map { !$0.modes.isEmpty && $0.modes.allSatisfy(Self.runnable) } ?? false)
                if let file {
                    modes[cam.id] = file.modes
                    chosen[cam.id] = nil
                    for g in groups {
                        lines.append("      " + (g.date.map { (g.new ? "New · added " : "Added ") + Self.day($0) } ?? "In this kit")
                                     + ": " + g.modes.map { rowName($0) + ($0.notRun ? " (not run yet)" : "") }.joined(separator: " | "))
                    }
                    lines.append("      title: " + (allOpenGate ? "Choose an open gate mode" : "Choose a mode") + "   picked first: " + rowName(mode)
                                 + "   kit says untested: " + (file.untested == true ? "yes" : "no"))
                    lines.append("      not run yet: " + (offered.filter { notRunYet($0) }.map { rowName($0) }.joined(separator: " | ").nilIfEmpty ?? "none")
                                 + "   has run: " + (offered.filter { hasRun($0) }.map { rowName($0) }.joined(separator: " | ").nilIfEmpty ?? "none"))
                    lines.append("      PAL modes: " + (offered.filter(\.forPAL).map { rowName($0) }.joined(separator: " | ").nilIfEmpty ?? "none"))
                    for id in ["open_gate_apply", "open_gate_apply_4224x2816_300mbps", "burst80_apply"] where offered.contains(where: { $0.id == id }) {
                        chosen[cam.id] = id
                        lines.append("      add-ons for \(rowName(mode)): " + (addOns.map { add in
                            add.title + (ridesAlong(add, mode) ? " [with: \((add.addon?.flags ?? []).joined(separator: " "))]" : " [after]") + (add.forPAL ? " PAL" : "")
                        }.joined(separator: " | ").nilIfEmpty ?? "none"))
                    }
                    chosen[cam.id] = nil
                    lines.append("      known problems: " + (offered.filter { problem($0) != nil }.map { rowName($0) }.joined(separator: " | ").nilIfEmpty ?? "none")
                                 + "   only-main note on: " + (offered.filter { onlyMainWorks($0) != nil }.map { rowName($0) }.joined(separator: " | ").nilIfEmpty ?? "none"))
                }
            }

            let passed = lines.filter { $0.hasPrefix("PASS") }.count
            lines.append(lines.contains { $0.hasPrefix("FAIL") } ? "SOME CHECKS FAILED" : "ALL \(passed) CHECKS PASSED")
            try? lines.joined(separator: "\n").appending("\n").write(toFile: report, atomically: true, encoding: .utf8)
            try? fm.removeItem(at: support)
            NSApp.terminate(nil)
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
    /// "Not run on a camera yet": a caution, not an error.
    static let warn = Color(red: 0.88, green: 0.66, blue: 0.29)
    /// A raised surface: the mode box and its list.
    static let raised = Color(red: 0.137, green: 0.137, blue: 0.145)
}

/// Where step 3's mode box sits in the window, so its list can open right under it, above everything else.
/// Where step 3's add-ons box is, for the list that opens from it.
struct AddOnBoxKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

struct ModeBoxKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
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
    /// A quiet link at the right end of the title row, e.g. the kit author's notes.
    var link: (label: String, open: () -> Void)? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text(String(format: "%02d", number)).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.accent)
                    .frame(width: 24, height: 24)
                    .background(Theme.accent.opacity(0.16), in: Circle())
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                if let link {
                    Spacer(minLength: 8)
                    Button(action: link.open) {
                        HStack(spacing: 4) {
                            Text(link.label)
                            Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12)).foregroundStyle(Theme.faint).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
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
    /// The text's colour when the mark alone doesn't say it: bright for the step to do now, faint for a later one.
    var tone: Color? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if let number {
                Text("\(number)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 18, height: 18).background(Theme.accent.opacity(0.16), in: Circle())
            } else {
                markView.frame(width: 18, height: 18)
            }
            Text(text).font(.system(size: 13))
                .foregroundStyle(mark == .done ? Theme.accent : (tone ?? (mark == .later ? Theme.faint : (mark == .failed ? Theme.text : Theme.dim))))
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

/// The field for an answer to a kit's question. Takes the keyboard when it appears and sends on Return; what is typed
/// goes into `box` until then.
struct AnswerField: NSViewRepresentable {
    let box: AnswerBox
    let onSubmit: () -> Void
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.placeholderString = "Type your answer"
        f.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        f.bezelStyle = .roundedBezel
        f.delegate = context.coordinator
        f.target = context.coordinator
        f.action = #selector(Coordinator.submit)
        DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        if box.text.isEmpty && !f.stringValue.isEmpty { f.stringValue = "" }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AnswerField
        init(_ parent: AnswerField) { self.parent = parent }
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
        if m.status.contains("READY") || m.status.contains("finished") || m.status.hasPrefix("Open gate is on")
            || m.status.hasPrefix("Applied") { return Theme.good }
        return Theme.faint
    }

    /// The window is only as tall as what it shows: everything above the log (measured), plus the log when it is open.
    var minHeight: CGFloat {
        max(360, m.contentHeight + 60, CGFloat(m.allCameras.count) * 32 + 150) + (m.showDetails ? 200 : 0)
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
        .overlayPreferenceValue(ModeBoxKey.self) { box in
            GeometryReader { g in
                if m.modeMenu, let box {
                    let r = g[box]
                    // Under the box when the whole list fits there; otherwise moved up just far enough to show all of
                    // it (as a pop-up menu does), so the last group is never hidden below the window's edge.
                    let height = min(modeListHeight, g.size.height - 24)
                    let top = max(12, min(r.maxY + 4, g.size.height - height - 12))
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { m.modeMenu = false }
                        modeList.frame(width: r.width, height: height).offset(x: r.minX, y: top)
                    }
                }
            }
        }
        .overlayPreferenceValue(AddOnBoxKey.self) { box in
            GeometryReader { g in
                if m.addOnMenu, let box {
                    let r = g[box]
                    let height = min(addOnListHeight, g.size.height - 24)
                    let top = max(12, min(r.maxY + 4, g.size.height - height - 12))
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { m.addOnMenu = false }
                        addOnList.frame(width: r.width, height: height).offset(x: r.minX, y: top)
                    }
                }
            }
        }
        .overlay { if let p = m.prompt { promptOverlay(p) } }
        .overlay { if let r = m.report { reportOverlay(r) } }
        .overlay { if m.updatesCard { updatesOverlay } }
        .overlay { if let d = m.dialog { dialogOverlay(d) } }
        .overlay { if let u = m.update { updateOverlay(u) } }
        .overlay { if let q = m.question { questionOverlay(q) } }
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
        // Back on USB after being away. The movie-mode card goes by what it watched the cable do.
        let back = p.kind == .movie ? p.cable == .back : (p.sawUnplug && m.usb == .drive)
        let canEject = p.kind == .done && p.mounted && !p.ejected && !p.ejecting && p.cable != .out
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Group {
                        switch p.kind {
                        case .checking, .adding: ProgressView().controlSize(.small)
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
                if p.kind == .adding {
                    if !p.lines.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(p.lines.enumerated()), id: \.offset) { _, line in
                                PromptRow(mark: .waiting, text: line, tone: Theme.text)
                            }
                        }
                        .padding(.leading, 35)
                    }
                    HStack { Spacer(); Button("Stop adding") { m.stopAdding() }.buttonStyle(PillButton()) }
                } else if p.kind == .checking {
                    EmptyView()
                } else if p.kind == .done {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(p.lines.enumerated()), id: \.offset) { i, line in
                            if i > 0 {
                                PromptRow(mark: .bullet, text: line)
                            } else if p.ejecting {
                                PromptRow(mark: .waiting, text: "Ejecting the camera…", tone: Theme.text)
                            } else if p.cable == .out {
                                PromptRow(mark: .done, text: line)
                            } else if p.mounted {
                                // The first line is only ticked once it is true: the card is out of the Mac's hands.
                                PromptRow(mark: .later, text: "Eject the camera before you unplug it", tone: Theme.text)
                            } else if p.ejected {
                                PromptRow(mark: .done, text: "Ejected. You can unplug the camera now")
                            } else if p.cable == .settling || p.mountPending {
                                PromptRow(mark: .waiting, text: "Waiting for the camera to come back on USB", tone: Theme.dim)
                            } else {
                                PromptRow(mark: .done, text: line)
                            }
                        }
                        if let why = p.ejectError {
                            Text("Couldn't eject it: \(why) Close anything that is using the card, then try again.")
                                .font(.system(size: 12)).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 27)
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
                    // What nobody has to do: the camera's own check (after an apply), and a report for the kit's author.
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Optional").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.bottom, 5)
                        if p.offerCheck {
                            optionRow("camera", "Check with the camera",
                                      m.appliedMain ? "Clears a glitchy screen and confirms open gate" : "Clears a glitchy screen and saves a reading") { m.openCheck() }
                        } else if p.checked {
                            optionRow("camera", "Checked with the camera", "The reading is saved with this run's records", done: true) {}
                        }
                        optionRow("paperplane", "Send a report", "Tell the kit's author how it went, working or not") { m.openReport() }
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }
                    HStack {
                        Spacer()
                        if canEject {
                            Button("Eject camera") { m.ejectCamera() }.buttonStyle(PillButton(primary: true))
                        } else {
                            Button("OK") { m.prompt = nil }.buttonStyle(PillButton(primary: true, enabled: !p.ejecting)).disabled(p.ejecting)
                        }
                    }
                } else if p.kind == .advice {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(p.lines.enumerated()), id: \.offset) { i, line in
                            PromptRow(number: i + 1, mark: nil, text: line)
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Send a report") { m.prompt = nil; m.openReport() }.buttonStyle(PillButton())
                        Button("Show log") { m.showDetails = true; m.prompt = nil }.buttonStyle(PillButton())
                        Button("OK") { m.prompt = nil }.buttonStyle(PillButton(primary: true))
                    }
                } else if p.kind == .replug {
                    VStack(alignment: .leading, spacing: 7) {
                        // Ticked only when the Mac watched the camera leave. A camera that was already off USB when the
                        // card opened gives the Mac nothing to watch, so that line stays an instruction.
                        PromptRow(mark: p.sawLeave ? .done : (p.sawUnplug ? .bullet : .waiting),
                                  text: p.sawLeave ? "Unplugged" : "Unplug the cable", tone: p.sawLeave ? nil : Theme.text)
                        PromptRow(mark: back ? .done : (p.sawUnplug ? .waiting : .later),
                                  text: back ? "Back as a USB drive" : "Reconnect the cable",
                                  tone: back || !p.sawUnplug ? nil : Theme.text)
                    }
                    .padding(.leading, 35)
                    if m.running == nil {
                        HStack { Spacer(); Button("Close") { m.prompt = nil }.buttonStyle(PillButton()) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        // Lines 1 and 4 are ticked when the Mac sees the cable go and come back. The app can't see the
                        // camera's mode or its screen, so lines 2 and 3 are never ticked: they light up when it is their turn.
                        let out = p.cable == .out || p.cable == .back
                        PromptRow(number: 1, mark: out ? .done : .waiting, text: out ? "Unplugged" : "Unplug the cable",
                                  tone: out ? nil : Theme.text)
                        PromptRow(number: 2, mark: nil, text: m.camera.id == "zve1"
                                  ? "Press Still/Movie/S&Q until the camera is in movie mode (XAVC HS 4K or XAVC S 4K, 24p)"
                                  : "Switch the camera to movie mode, 4K at 24p", tone: out ? Theme.text : Theme.faint)
                        PromptRow(number: 3, mark: nil, text: "Look at the rear screen for 5 seconds — right, or glitchy?",
                                  tone: out ? Theme.text : Theme.faint)
                        PromptRow(number: 4, mark: back ? .done : (out ? .waiting : .later),
                                  text: back ? "Back as a USB drive" : "Reconnect the cable, still in movie mode",
                                  tone: back || !out ? nil : Theme.text)
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Back") { m.closeCheck() }.buttonStyle(PillButton())
                        Button("Run the check") { m.run(.dump) }
                            .buttonStyle(PillButton(primary: true, enabled: back))
                            .disabled(!back)
                    }
                    Text(back ? "The camera is back" : (p.cable == .out ? "Unlocks when the camera is plugged back in"
                                                                             : "Waiting for you to unplug the cable"))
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
            ("Asks only questions the app can answer or show you", "Asks only questions the app can answer or show you"),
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

    /// The caution the Apply dialog adds: what owners have reported about this mode, or that its author has not run it.
    func dialogWarning(_ action: Action) -> (text: String, color: Color)? {
        guard action == .apply else { return nil }
        if let known = m.problem(m.mode) { return (known.warning, Theme.bad) }
        if m.mode.forPAL { return ("This mode is for cameras set to PAL. On an NTSC camera it stops partway and needs a battery pull.", Theme.warn) }
        return m.notRunYet(m.mode) ? ("The kit's author says this mode has not run on a camera yet.", Theme.warn) : nil
    }

    /// What the dialog says for each action: icon, title, one-line summary, checklist (true = already true), button.
    func dialogContent(_ action: Action) -> (icon: String, title: String, detail: String, lines: [(Bool, String)], button: String) {
        let name = m.camera.name
        let what = m.sentenceName(m.mode)
        switch action {
        case .apply:
            if let adding = m.addingName {
                return ("lock", "Add \(adding)?", "It goes on as a run of its own, and macOS asks for your password again.", [], "Continue")
            }
            let on = m.chosenAddOns
            let riders = on.filter { m.ridesAlong($0, m.mode) }.map(\.title), after = on.filter { !m.ridesAlong($0, m.mode) }.map(\.title)
            return ("bolt", "Apply \(what) to the \(name)?", "Writes to the camera's memory, not its firmware. A battery pull undoes it.",
                    [(true, "Check passed — camera is READY")]
                    + (riders.isEmpty ? [] : [(false, "With it: \(Model.list(riders)).")])
                    + (after.isEmpty ? [] : [(false, "Right after it: \(Model.list(after)).")])
                    + [(false, "Keep the camera in Stills mode until the app says it's done."),
                     (false, (m.camera.id == "zve1" ? "Menu: XAVC HS 4K or XAVC S 4K at 24p, Proxy Recording off."
                                                    : "Menu: 4K at 24p, Proxy Recording off.")
                             + (m.advice(m.mode).map { " " + $0 + "." } ?? "")),
                     (false, "Keep it switched on until the app says it's finished.")],
                    "Write to camera")
        case .putback:
            return ("arrow.uturn.backward", "Put the \(name) back to stock?",
                    m.mode.main ? "Undoes the apply in this power-on. A battery pull does the same."
                                : "Undoes \(what) in this power-on: the mode picked in step 3 has to be the one you applied. A battery pull does the same.",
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
                    if let warning = dialogWarning(d.action) {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(warning.color)
                                .frame(width: 18, height: 18)
                            Text(warning.text).font(.system(size: 13)).foregroundStyle(warning.color).fixedSize(horizontal: false, vertical: true)
                        }
                    }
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
            ForEach(m.allCameras) { c in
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
                .disabled(m.running != nil || m.scanning != nil)
            }
            Spacer(minLength: 8)
            updatesLine
        }
        .padding(.horizontal, 10).padding(.top, 46).padding(.bottom, 14)
        .frame(width: 160)
        .background(Glass())
    }

    /// At the foot of the camera list: opens the updates card and looks on GitHub again. Under it, what the last look found.
    var updatesLine: some View {
        Button { m.openUpdates() } label: {
            VStack(alignment: .leading, spacing: 4) {
                Rectangle().fill(Theme.line).frame(height: 1).padding(.bottom, 7)
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10.5))
                    Text("Check for updates").font(.system(size: 12)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(Theme.dim)
                if let note = m.updatesNote {
                    Text(note.text).font(.system(size: 11.5)).foregroundStyle(note.good ? Theme.accent : Theme.faint).lineLimit(1)
                }
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Looks on GitHub for a newer app, newer kits and new cameras. Nothing changes until you click a button on the card.")
    }

    /// One row of the updates card: what it is, a line about it, and its button.
    func updateRow<Trailing: View>(_ title: String, _ about: String, dim: Bool = false, bad: Bool = false,
                                   @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13)).foregroundStyle(dim ? Theme.faint : Theme.text)
                    Text(about).font(.system(size: 12)).foregroundStyle(bad ? Theme.bad : (dim ? Theme.faint : Theme.dim))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.vertical, 10)
        }
    }

    /// The updates card: a newer kit for each camera on this Mac, a newer version of the app, and new camera kits on the
    /// kit author's GitHub. Each row's button does that one thing; nothing happens without a click.
    var updatesOverlay: some View {
        let u = m.updates
        let busy = m.running != nil || m.scanning != nil
        let kits = m.kitUpdates, ready = m.readyCandidates, waiting = m.waitingCandidates
        let nothing = kits.isEmpty && u.app == nil && ready.isEmpty
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 17)).foregroundStyle(Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Updates").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(m.updatesChecked).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if u.checking { ProgressView().controlSize(.small).scaleEffect(0.7) }
                }
                .padding(.bottom, 12)
                ForEach(kits) { c in
                    let k = m.kits[c.id]
                    updateRow("\(c.name) kit" + (k?.latestDate.map { " from \(Self.day($0))" } ?? ""),
                              u.adds[c.id] ?? (k?.installedDate.map { "Newer than your kit from \(Self.day($0))." } ?? "Newer than the kit on this Mac.")) {
                        Button("Update \(c.name) kit") { m.updateKit(c) }
                            .buttonStyle(PillButton(enabled: !busy, compact: true)).disabled(busy)
                    }
                }
                if let app = u.app {
                    updateRow("Arcane Lantern Bridge \(app.version)",
                              u.appFailure ?? "You have \(Model.appVersion). The app closes, replaces itself and reopens.", bad: u.appFailure != nil) {
                        if u.appBusy {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                        } else {
                            Button("Update the app") { m.updateApp() }
                                .buttonStyle(PillButton(enabled: !busy, compact: true)).disabled(busy)
                        }
                    }
                }
                ForEach(ready) { c in
                    updateRow("New camera kit: \(c.name)",
                              "For firmware \(c.firmware ?? "?"). It passed the app's read-only checks." + (c.untested ? " Its author marks it untested." : "")) {
                        Button("Add \(c.name)") { m.add(c) }
                            .buttonStyle(PillButton(enabled: !busy, compact: true)).disabled(busy)
                    }
                }
                if nothing && !u.checking && u.checkedAt != nil && !u.unreachable {
                    updateRow("Everything is up to date", "Nothing newer for the app or for the kits on this Mac.") { EmptyView() }
                }
                if waiting.count == 1, let one = waiting.first {
                    updateRow("New camera kit: \(one.name)", "Not ready for the app: " + (one.why ?? "it could not be read."), dim: true) { EmptyView() }
                } else if waiting.count > 1 {
                    let names = waiting.map(\.name)
                    updateRow("\(waiting.count) camera kits are not ready for the app",
                              names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1] + ".", dim: true) { EmptyView() }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                HStack { Spacer(); Button("Close") { m.updatesCard = false }.buttonStyle(PillButton()) }
                    .padding(.top, 12)
            }
            .padding(18)
            .frame(width: 470)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }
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
            if !m.pageNotes.isEmpty { notTestedLine(m.pageNotes.joined(separator: "\n")).padding(.top, 6) }
        }
    }

    /// The kit's author has not tried this kit on the camera: said once, above everything else on the camera's page.
    func notTestedLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 12))
            Text(text).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.warn)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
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
        let idle = m.running == nil && m.scanning == nil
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

            StepCard(number: 3, title: m.allOpenGate ? "Choose an open gate mode" : "Choose a mode",
                     link: ("Author's notes", { NSWorkspace.shared.open(m.camera.page) })) {
                VStack(alignment: .leading, spacing: 12) {
                    modeBox.disabled(!idle)
                    modeSummary
                    if !m.addOns.isEmpty {
                        addOnBox.disabled(!idle || m.practicing)
                        if let why = m.addOnProblem {
                            Text(why).font(.system(size: 12)).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if m.scanning == m.camera.id {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).scaleEffect(0.65).frame(width: 12, height: 12)
                            Text("Reading this kit's other modes. No camera needed, about a minute.")
                                .font(.system(size: 12)).foregroundStyle(Theme.faint)
                        }
                    } else if m.heldBack > 0 {
                        Text("\(m.heldBack) more in this kit \(m.heldBack == 1 ? "isn't" : "aren't") offered: the practice run didn't pass.")
                            .font(.system(size: 12)).foregroundStyle(Theme.faint)
                    }
                }
            }

            StepCard(number: 4, title: "Run") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Check camera") { m.run(.check) }
                            .buttonStyle(PillButton(primary: !ready, enabled: idle && m.firmwareEntered))
                            .disabled(!idle || !m.firmwareEntered)
                            .help("Read-only: confirms the camera matches the firmware and is ready.")
                        Button("Apply") { m.run(.apply) }
                            .buttonStyle(PillButton(primary: ready, enabled: idle && ready && m.firmwareEntered))
                            .disabled(!idle || !ready || !m.firmwareEntered)
                            .help("Writes the mode picked in step 3 into the camera's memory. A battery pull undoes it.")
                        Button("Put back") { m.run(.putback) }
                            .buttonStyle(PillButton(enabled: idle && m.firmwareEntered && m.mode.putback != nil))
                            .disabled(!idle || !m.firmwareEntered || m.mode.putback == nil)
                            .help(m.mode.putback != nil ? "Undoes the apply in the same power-on. A battery pull does the same."
                                                        : "The kit has no put back for this mode. A 10-second battery pull puts the camera back.")
                        if let a = m.running, !a.needsRoot {
                            Button("Stop") { m.stop() }.buttonStyle(PillButton())
                        }
                        Spacer(minLength: 8)
                        moreMenu.disabled(!idle)
                        detailsToggle
                    }
                    Text(ready ? "Camera is READY. Apply writes the mode to its memory; a battery pull undoes it."
                               : (m.notReady ?? "Run Check first — Apply unlocks once the camera reports READY."))
                        .font(.system(size: 12)).foregroundStyle(!ready && m.notReady != nil ? Theme.bad : Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                    if m.mode.putback == nil {
                        Text("The kit has no put back for this mode. A 10-second battery pull puts the camera back.")
                            .font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    }
                    if m.failed && idle {
                        Button { m.openReport() } label: {
                            Text("Something went wrong? Send a report to the kit's author")
                                .font(.system(size: 12)).foregroundStyle(Theme.accent).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Step 3's box: the mode in use, and when it was added. Opens the list of the kit's modes.
    var modeBox: some View {
        let md = m.mode
        let many = m.offered.count > 1
        return Button { if many { m.addOnMenu = false; m.modeMenu.toggle() } } label: {
            HStack(spacing: 8) {
                Text(m.rowName(md)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 8)
                if let added = m.addedText(md) {
                    Text(added).font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                }
                if many {
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.faint)
                }
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(m.modeMenu ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: ModeBoxKey.self, value: .bounds) { $0 }
        .help(md.says.isEmpty ? "The mode Apply will write" : "From the kit: " + md.says)
        .accessibilityLabel("Mode: \(m.rowName(md))")
    }

    /// Under the mode: the add-ons ticked for it. Opens the list of the add-ons the kit offers.
    var addOnBox: some View {
        let on = m.chosenAddOns
        let all = m.addOns
        return Button { m.modeMenu = false; m.addOnMenu.toggle() } label: {
            HStack(spacing: 8) {
                Text("Add-ons").font(.system(size: 13)).foregroundStyle(Theme.dim)
                Text(on.isEmpty ? "None" : (on.count == 1 ? on[0].title : "\(on[0].title) + \(on.count - 1) more"))
                    .font(.system(size: 13)).foregroundStyle(on.isEmpty ? Theme.faint : Theme.text).lineLimit(1)
                Spacer(minLength: 8)
                if m.practicing {
                    ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                } else {
                    Text(all.count == 1 ? "1 in this kit" : "\(all.count) in this kit").font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(m.addOnMenu ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: AddOnBoxKey.self, value: .bounds) { $0 }
        .help("Optional extras from the kit that go on together with the open-gate mode")
        .accessibilityLabel("Add-ons: " + (on.isEmpty ? "none" : Model.list(on.map(\.title))))
    }

    var addOnListHeight: CGFloat { CGFloat(m.addOns.count) * 46 + 70 }

    /// The add-ons the kit offers for the picked mode, each with a tick box: how it goes on, and what the kit says of it.
    var addOnList: some View {
        let md = m.mode
        let on = Set(m.chosenAddOns.map(\.id))
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("Add-ons").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
                    Text("Optional. Read from the kit.").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).frame(height: 28)
                ForEach(m.addOns) { add in
                    Button { m.toggleAddOn(add) } label: {
                        HStack(alignment: .center, spacing: 0) {
                            Image(systemName: on.contains(add.id) ? "checkmark.square.fill" : "square")
                                .font(.system(size: 14)).foregroundStyle(on.contains(add.id) ? Theme.accent : Theme.dim).frame(width: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(add.title).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                                Text(m.ridesAlong(add, md) ? "Goes on with this Apply" : "Goes on right after this Apply")
                                    .font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text(add.forPAL ? "PAL cameras" : (m.notRunYet(add) ? "Not run yet" : (add.addedDate.map { "Added " + Self.day($0) } ?? "")))
                                .font(.system(size: 12)).foregroundStyle(add.forPAL || m.notRunYet(add) ? Theme.warn : Theme.faint).lineLimit(1)
                        }
                        .padding(.horizontal, 8).frame(height: 44)
                        .background(m.hoverAddOn == add.id ? Color.white.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(height: 46)
                    .help(add.says.isEmpty ? add.title : "From the kit: " + add.says)
                    .onHover { inside in
                        if inside { m.hoverAddOn = add.id } else if m.hoverAddOn == add.id { m.hoverAddOn = nil }
                    }
                }
                Text("The kit decides what goes together. If it refuses an add-on, nothing is written for it.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8).padding(.top, 6)
            }
            .padding(4)
        }
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }

    /// Under the box: the file's size drawn next to stock 4K, and what to know about the mode in a few quiet lines.
    var modeSummary: some View {
        let md = m.mode
        let sized = md.width != nil && md.height != nil
        return HStack(alignment: .top, spacing: 16) {
            if let w = md.width, let h = md.height {
                // Stock 4K is 120 points wide, unless the mode's file is so much wider that both have to shrink.
                let scale = min(120.0 / 3840.0, 150.0 / Double(w))
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(0.16))
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.accent, lineWidth: 1.5))
                            .frame(width: Double(w) * scale, height: Double(h) * scale)
                        RoundedRectangle(cornerRadius: 2).fill(Theme.raised)
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.faint, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                            .frame(width: 3840 * scale, height: 2160 * scale)
                    }
                    .accessibilityLabel("The file's size next to stock 4K")
                    Text("Dashed: stock 4K").font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(md.main && m.camera.detail.contains("×") ? m.camera.detail
                     : (sized ? "\(md.width!) × \(md.height!)" : m.rowName(md)))
                    .font(.system(size: 13)).foregroundStyle(Theme.text)
                // The drawing in a number. (When the box above already says when the mode was added, that isn't repeated.)
                if let w = md.width, let h = md.height, w * h > 3840 * 2160 {
                    Text("\(Int((Double(w * h) / Double(3840 * 2160) * 100 - 100).rounded()))% more pixels than stock 4K")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                if md.main {
                    Text("The kit's main mode").font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                if let known = m.problem(md) {
                    Text(known.text).font(.system(size: 12)).foregroundStyle(Theme.bad)
                    Text(known.advice).font(.system(size: 12)).foregroundStyle(Theme.dim)
                    Button { if let url = URL(string: known.url) { NSWorkspace.shared.open(url) } } label: {
                        HStack(spacing: 3) {
                            Text("Read the reports")
                            Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12)).foregroundStyle(Theme.accent).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else if m.notRunYet(md) {
                    Text("Not run on a camera yet").font(.system(size: 12)).foregroundStyle(Theme.warn)
                    if let only = m.onlyMainWorks(md) {
                        Text(only).font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                } else if let advice = m.advice(md) {
                    Text(advice).font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                if md.forPAL {
                    Text("For cameras set to PAL. On an NTSC camera the Apply stops partway.")
                        .font(.system(size: 12)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                }
                if let hint = md.hint {
                    Text(hint).font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                // A mode with nothing else to go by gets the kit author's own sentence.
                if !sized, !md.main, !md.says.isEmpty {
                    Text("From the kit: " + md.says).font(.system(size: 12)).foregroundStyle(Theme.faint)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, sized ? 2 : 0)
        }
    }

    /// The list under step 3's box: the kit's modes under the day each was added, newest first.
    /// The height the list needs to show every group and mode without scrolling.
    var modeListHeight: CGFloat {
        let groups = m.groups
        return CGFloat(groups.count) * 30 + CGFloat(groups.reduce(0) { $0 + $1.modes.count }) * 32 + 16
    }

    var modeList: some View {
        let groups = m.groups
        let current = m.mode
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { g in
                    HStack(spacing: 0) {
                        Circle().fill(g.new ? Theme.accent : Color.clear).frame(width: 6, height: 6).frame(width: 24)
                        Text(g.date.map { (g.new ? "New · added " : "Added ") + Self.day($0) } ?? "In this kit")
                            .font(.system(size: 12, weight: g.new ? .medium : .regular)).foregroundStyle(g.new ? Theme.text : Theme.dim)
                        Spacer(minLength: 8)
                        if g.new {
                            Text(g.modes.count == 1 ? "1 new mode" : "\(g.modes.count) new modes").font(.system(size: 11)).foregroundStyle(Theme.faint)
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 28, alignment: .bottom).padding(.bottom, 2)
                    ForEach(g.modes) { md in
                        Button { m.choose(md) } label: {
                            HStack(spacing: 0) {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                                    .opacity(md == current ? 1 : 0).frame(width: 24)
                                Text(m.rowName(md)).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                                Spacer(minLength: 8)
                                if let known = m.problem(md) {
                                    Text(known.label).font(.system(size: 12)).foregroundStyle(Theme.bad).lineLimit(1)
                                } else {
                                    Text([md.main ? "Main mode" : nil, md.forPAL ? "PAL cameras" : nil,
                                          m.notRunYet(md) ? (md.main || md.forPAL ? "not run yet" : "Not run yet") : nil]
                                            .compactMap { $0 }.joined(separator: " · "))
                                        .font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 8).frame(height: 30)
                            .background(m.hoverMode == md.id ? Color.white.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(height: 32)
                        .onHover { inside in
                            if inside { m.hoverMode = md.id } else if m.hoverMode == md.id { m.hoverMode = nil }
                        }
                    }
                }
            }
            .padding(4)
        }
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }

    /// One row of a card's "Optional" list: what it is, what it is for, and the way in.
    func optionRow(_ symbol: String, _ label: String, _ about: String, done: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.line).frame(height: 1)
                HStack(spacing: 10) {
                    Image(systemName: done ? "checkmark" : symbol).font(.system(size: 13)).foregroundStyle(done ? Theme.accent : Theme.dim)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(label).font(.system(size: 13)).foregroundStyle(done ? Theme.accent : Theme.text)
                        Text(about).font(.system(size: 12)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if !done { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint) }
                }
                .padding(.vertical, 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(done)
    }

    /// One numbered step of the report card: what to do, a line about it, and its button (or its tick).
    func reportRow<Trailing: View>(_ number: Int, _ title: String, _ about: String, done: Bool,
                                   @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text("\(number)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 18, height: 18).background(Theme.accent.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13)).foregroundStyle(done ? Theme.accent : Theme.text)
                Text(about).font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
    }

    /// The report card: three steps, each ticked when it has really happened. The app saves a file and opens the kit's
    /// page; posting is the user's own act.
    func reportOverlay(_ r: Report) -> some View {
        let canRead = m.running == nil && m.usb == .drive
        let tick = Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
        return ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "paperplane").font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Send a report to the kit's author").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("Working or not, a report helps the author. The app sends nothing itself: it saves one file, and you post it.")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    reportRow(1, m.hasReading ? "Reading saved" : "Take a reading from the camera",
                              m.hasReading ? "The camera's own record goes into the report"
                                           : (canRead ? "Optional. Skip it if the camera is frozen."
                                                      : "Optional. Plug the camera in to take one, or skip it."),
                              done: m.hasReading) {
                        if m.hasReading { tick } else {
                            Button("Take reading") { m.takeReading() }.buttonStyle(PillButton(enabled: canRead, compact: true)).disabled(!canRead)
                        }
                    }
                    reportRow(2, r.saved != nil ? "Saved" : "Save the report to your Desktop",
                              r.saved?.lastPathComponent ?? "The app's log and the kit's records from the last 6 hours",
                              done: r.saved != nil) {
                        if r.saving {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                        } else if let file = r.saved {
                            Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.buttonStyle(PillButton(compact: true))
                        } else {
                            Button("Save report") { m.saveReport() }.buttonStyle(PillButton(compact: true))
                        }
                    }
                    reportRow(3, r.opened ? "GitHub opened, summary copied" : "Post it on the kit's GitHub page",
                              "Attach the file. A summary is copied for you to paste.", done: r.opened) {
                        Button(r.opened ? "Open again" : "Open GitHub") { m.openKitPage() }.buttonStyle(PillButton(compact: true))
                    }
                }
                .padding(.leading, 3)
                if let failure = r.failure {
                    Text(failure).font(.system(size: 12)).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true)
                }
                Text(r.saved == nil ? "Your Mac user name is kept out of the app's log. Posting needs a free GitHub account."
                     : (r.mentionsUser ? "The kit's records in this file mention your Mac user name. Look inside before you post."
                                       : "Your Mac user name is not in the file. Posting needs a free GitHub account."))
                    .font(.system(size: 12)).foregroundStyle(r.saved != nil && r.mentionsUser ? Theme.warn : Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Close") { m.report = nil }.buttonStyle(PillButton()) }
            }
            .padding(18)
            .frame(width: 460)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }
    }

    /// A question from the kit that the app has no answer for, as the kit wrote it, over a dimmed window.
    func questionOverlay(_ q: String) -> some View {
        ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "questionmark.bubble").font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("The kit has a question").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("This mode asks something the app can't answer for you.")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("The kit asks").font(.system(size: 11)).foregroundStyle(Theme.faint)
                    Text(q).font(.system(size: 13, design: .monospaced)).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line, lineWidth: 1))
                    Text("Your answer").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.top, 6)
                    AnswerField(box: m.answerBox, onSubmit: { m.answerQuestion() }).frame(maxWidth: .infinity)
                    Text("Your answer goes to the kit exactly as typed. Stop ends the run.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .padding(.leading, 35)
                HStack(spacing: 8) {
                    Spacer()
                    Button("Stop") { m.stopAtQuestion() }.buttonStyle(PillButton())
                    Button("Send answer") { m.answerQuestion() }.buttonStyle(PillButton(primary: true))
                }
            }
            .padding(18)
            .frame(width: 440)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }
    }

    var moreMenu: some View {
        Menu {
            Toggle("Rear screen and preview steps", isOn: $m.screenSteps).disabled(!m.mode.toggles.contains("--no-screen"))
            Toggle("File says its real height", isOn: $m.headerHeight).disabled(!m.mode.toggles.contains("--no-meta"))
            Divider()
            Button("Dry Run (no camera)") { m.run(.dry) }
            Button("Self-Test (no camera)") { m.run(.selftest) }
            Button("Reconnect Test (reads only)") { m.run(.reconnect) }
                .disabled(!m.firmwareEntered)
            Divider()
            Button("Send a Report to the Kit's Author…") { m.openReport() }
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
        let env = ProcessInfo.processInfo.environment
        if env["ZVE1_SNAPSHOT"] != nil || env["ALB_SELFTEST"] != nil || env["ALB_UPDATE_TEST"] != nil || env["ALB_LOOK_TEST"] != nil { NSApp.setActivationPolicy(.prohibited) }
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

extension String {
    /// nil for an empty string, so "?? fallback" reads naturally.
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
