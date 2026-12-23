import AVFoundation
import AudioToolbox
import AuthenticationServices
import AutomaticAssessmentConfiguration
import CallKit
import CoreMotion
import DeviceActivity
import FamilyControls
import Flutter
import LocalAuthentication
import ManagedSettings
import Security
import UIKit
import UserNotifications

// One file on purpose: CI regenerates the Xcode project with `flutter create`, which references
// no other Swift source.

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Show banners in the foreground: proctors usually have the app open.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list])
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NazahaLock") {
      NazahaLock.shared.register(with: registrar.messenger())
    }
  }
}

/// iOS lock, in order of strength:
///  1. Automatic Assessment Configuration: Apple's exam mode, confines the device to the app.
///  2. Screen Time (ManagedSettings): a shield over all apps that survives reboots and
///     is lifted at exam end by the NazahaMonitor extension.
/// Both require entitlements (family-controls, automatic-assessment-configuration). Without them the
/// phone is not confined: monitor mode detects every exit and reports it.
final class NazahaLock: NSObject, AEAssessmentSessionDelegate, ASWebAuthenticationPresentationContextProviding {
    static let shared = NazahaLock()
    static let appGroup = "group.jo.nazaha"
    static let storeName = ManagedSettingsStore.Name("nazaha")
    static let activityName = DeviceActivityName("nazaha.exam")

    private let defaults = UserDefaults(suiteName: NazahaLock.appGroup) ?? .standard
    private var assessment: AEAssessmentSession?
    private var screenOn = true
    private var webAuth: ASWebAuthenticationSession?

    // Monitor mode
    private var appActive = true
    private var leftAt: Date?
    private var exitFlagged = false
    private var awayAfterUnlock = false
    private var awayToken = 0
    /// False while the app is only covered, by a call banner or the notification shade.
    private var enteredBackground = false
    /// The student cannot leave, so exits are not watched.
    private var hardLocked: Bool { assessment?.isActive == true || UIAccessibility.isGuidedAccessEnabled }

    // MARK: - Microsoft sign-in

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        if let w = active?.windows.first(where: { $0.isKeyWindow }) ?? active?.windows.first { return w }
        if let s = active { return ASPresentationAnchor(windowScene: s) }
        return ASPresentationAnchor()
    }

    private func startWebAuth(url: URL, scheme: String, result: @escaping FlutterResult) {
        webAuth?.cancel()
        var answered = false
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { [weak self] callback, error in
            DispatchQueue.main.async {
                guard !answered else { return }
                answered = true
                self?.webAuth = nil
                if let callback = callback {
                    result(callback.absoluteString)
                } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    result(FlutterError(code: "cancelled", message: nil, details: nil))
                } else {
                    let ns = error as NSError?
                    result(FlutterError(code: "\(ns?.domain ?? "unknown")_\(ns?.code ?? 0)", message: ns?.localizedDescription, details: nil))
                }
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        webAuth = session
        if !session.start() {
            answered = true
            webAuth = nil
            result(FlutterError(code: "start_failed", message: "ASWebAuthenticationSession did not start", details: nil))
        }
    }

    func register(with messenger: FlutterBinaryMessenger) {
        let ch = FlutterMethodChannel(name: "nazaha/lock", binaryMessenger: messenger)
        ch.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { return }
            let args = call.arguments as? [String: Any] ?? [:]
            switch call.method {
            case "configure":
                self.defaults.set(args["url"], forKey: "url")
                self.defaults.set(args["key"], forKey: "key")
                if let t = args["token"] as? String { Keychain.set(t) } else { Keychain.delete() }
                self.defaults.removeObject(forKey: "token")
                result(nil)
            case "clear":
                Keychain.delete()
                self.defaults.removeObject(forKey: "token")
                result(nil)
            case "permissions":
                result(["screen_time": AuthorizationCenter.shared.authorizationStatus == .approved])
            case "request":
                if (args["kind"] as? String) == "screen_time" {
                    Task { @MainActor in
                        do {
                            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                            result(true)
                        } catch {
                            result(false)
                        }
                    }
                } else {
                    result(false)
                }
            case "startLock":
                let ms = (args["endsAtMs"] as? NSNumber)?.doubleValue ?? 0
                result(self.startLock(
                    endsAt: Date(timeIntervalSince1970: ms / 1000),
                    title: args["title"] as? String ?? "امتحان",
                    sessionId: args["sessionId"] as? String))
            case "stopLock":
                self.stopLock()
                result(nil)
            case "keepAlive":
                // Proctor: alarms must sound with the phone locked.
                self.keepAlive(args["on"] as? Bool ?? false)
                result(nil)
            case "setRunning":
                self.setExamRunning(args["value"] as? Bool ?? false)
                result(nil)
            case "ring":
                self.ring(args["sound"] as? String ?? "doctor_chime",
                          quiet: args["quiet"] as? Bool ?? false, network: args["network"] as? Bool ?? false)
                result(nil)
            case "notify":
                self.notify(title: args["title"] as? String ?? "نزاهة", body: args["body"] as? String ?? "")
                result(nil)
            case "setPowerApproved":
                self.defaults.set(args["value"] as? Bool ?? false, forKey: "powerApproved")
                result(nil)
            case "state":
                self.checkRestart()
                let active = self.isActive
                result([
                    "locked": active,
                    "enforced": self.enforced,
                    "endsAtMs": active ? NSNumber(value: Int64(self.endsAt.timeIntervalSince1970 * 1000)) : NSNull(),
                    "title": self.defaults.string(forKey: "title") ?? "امتحان",
                    "sessionId": self.defaults.string(forKey: "sessionId") ?? NSNull(),
                    "screenOn": self.screenOn,
                ])
            case "drainEvents":
                let ev = self.defaults.array(forKey: "events") ?? []
                self.defaults.set([], forKey: "events")
                result(ev)
            case "battery":
                result(self.battery)
            case "webAuth":
                guard let s = args["url"] as? String, let u = URL(string: s), let scheme = args["scheme"] as? String else {
                    result(FlutterError(code: "bad_args", message: nil, details: nil)); return
                }
                self.startWebAuth(url: u, scheme: scheme, result: result)
            case "hasPasscode":
                result(NazahaLock.hasPasscode)
            case "guidedAccess":
                result(UIAccessibility.isGuidedAccessEnabled)
            default:
                result(FlutterMethodNotImplemented)
            }
        }

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(screenOff), name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        nc.addObserver(self, selector: #selector(screenOnNotif), name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        nc.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(guidedAccessChanged), name: UIAccessibility.guidedAccessStatusDidChangeNotification, object: nil)

        // Early builds kept the token in UserDefaults.
        if let old = defaults.string(forKey: "token") {
            Keychain.set(old)
            defaults.removeObject(forKey: "token")
        }
        UIDevice.current.isBatteryMonitoringEnabled = true

        // Relaunched mid-exam.
        checkRestart()
        if isActive {
            reportGap()
            keepAlive(true)
            scheduleStop()
            beginAssessment()
            updateWatch()
        } else if defaults.bool(forKey: "locked") {
            stopLock()
        }
    }

    // MARK: - State

    private var endsAt: Date { Date(timeIntervalSince1970: defaults.double(forKey: "endsAt")) }
    private var isActive: Bool { defaults.bool(forKey: "locked") && Date() < endsAt }

    /// kern.boottime; unaffected by screen sleep.
    static var bootTime: Double {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return 0 }
        return Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000
    }

    /// iOS has no shutdown callback; a changed boot time reveals a reboot during the exam. Reported once.
    private func checkRestart() {
        guard isActive else { return }
        let saved = defaults.double(forKey: "bootTime")
        let now = NazahaLock.bootTime
        guard now > 0 else { return }
        if saved > 0 && abs(now - saved) > 120 {
            addEvent("boot_unlocked", ["kind": "ios_restart"])
            defaults.set(now, forKey: "bootTime")
        } else if saved == 0 {
            defaults.set(now, forKey: "bootTime")
        }
    }

    /// What the proctor sees as "locked": a real lock, or in monitor mode a student who has not left.
    private var enforced: Bool {
        guard isActive else { return false }
        if assessment?.isActive == true { return true }
        if UIAccessibility.isGuidedAccessEnabled { return true }
        if defaults.bool(forKey: "shieldOn") && AuthorizationCenter.shared.authorizationStatus == .approved { return true }
        if appActive || !screenOn || !enteredBackground { return true }
        // Not yet known whether the screen went dark or the student left.
        return leftAt != nil && !exitFlagged
    }

    private var battery: Int {
        let l = UIDevice.current.batteryLevel
        return l < 0 ? -1 : Int(l * 100)
    }

    private func addEvent(_ type: String, _ detail: [String: Any] = [:]) {
        var ev = defaults.array(forKey: "events") ?? []
        // The id lets the server recognise an event that is sent twice.
        var d = detail
        if d["eid"] == nil { d["eid"] = UUID().uuidString.lowercased() }
        ev.append(["type": type, "at": Int64(Date().timeIntervalSince1970 * 1000), "battery": battery, "detail": d])
        if ev.count > 100 { ev.removeFirst(ev.count - 100) }
        defaults.set(ev, forKey: "events")
    }

    // MARK: - Lock

    private func startLock(endsAt: Date, title: String, sessionId: String?) -> Bool {
        guard endsAt > Date() else { return false }
        let wasActive = isActive && defaults.string(forKey: "sessionId") == sessionId
        defaults.set(true, forKey: "locked")
        defaults.set(endsAt.timeIntervalSince1970, forKey: "endsAt")
        defaults.set(title, forKey: "title")
        defaults.set(sessionId, forKey: "sessionId")
        defaults.set(false, forKey: "powerApproved")
        if !wasActive {
            defaults.set(false, forKey: "examRunning")
            defaults.set(Date().timeIntervalSince1970, forKey: "lastTick")
            addEvent("lock_started")
            defaults.set(NazahaLock.bootTime, forKey: "bootTime")
            updateWatch()
        }

        if AuthorizationCenter.shared.authorizationStatus == .approved {
            let store = ManagedSettingsStore(named: NazahaLock.storeName)
            store.shield.applicationCategories = .all()
            store.shield.webDomainCategories = .all()
            store.application.denyAppRemoval = true
            defaults.set(true, forKey: "shieldOn")
            scheduleUnlock(at: endsAt)
        }
        keepAlive(true)
        scheduleStop()
        beginAssessment()
        return true
    }

    /// Wall time, because the default clock stands still while the phone sleeps. An extended exam is still
    /// active when the earlier timer fires.
    private func scheduleStop() {
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + endsAt.timeIntervalSinceNow + 2) { [weak self] in
            guard let self = self, !self.isActive else { return }
            self.stopLock()
        }
    }

    /// DeviceActivity requires a window of at least 15 minutes, so start it in the past if needed.
    private func scheduleUnlock(at end: Date) {
        let cal = Calendar.current
        let start = min(Date(), end.addingTimeInterval(-16 * 60))
        let comps: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let schedule = DeviceActivitySchedule(
            intervalStart: cal.dateComponents(comps, from: start),
            intervalEnd: cal.dateComponents(comps, from: end),
            repeats: false)
        let center = DeviceActivityCenter()
        center.stopMonitoring([NazahaLock.activityName])
        do {
            try center.startMonitoring(NazahaLock.activityName, during: schedule)
        } catch {
            addEvent("lock_failed", ["reason": "schedule"])
        }
    }

    private func beginAssessment() {
        guard assessment == nil || assessment?.isActive == false else { return }
        let s = AEAssessmentSession(configuration: AEAssessmentConfiguration())
        s.delegate = self
        assessment = s
        s.begin()
    }

    private func stopLock() {
        if defaults.bool(forKey: "locked") { addEvent("lock_ended") }
        defaults.set(false, forKey: "locked")
        defaults.set(false, forKey: "powerApproved")
        defaults.set(false, forKey: "shieldOn")
        defaults.set(false, forKey: "examRunning")
        updateWatch()
        ManagedSettingsStore(named: NazahaLock.storeName).clearAllSettings()
        DeviceActivityCenter().stopMonitoring([NazahaLock.activityName])
        if let s = assessment, s.isActive { s.end() }
        assessment = nil
        keepAlive(false)
    }

    // MARK: - Bell and background keep-alive

    private var keepPlayer: AVAudioPlayer?
    private var alarmPlayer: AVAudioPlayer?
    private var audioObserver: NSObjectProtocol?

    /// In-memory WAV; `tone == nil` produces silence.
    private static func wav(seconds: Double, tone: ((Double) -> Double)?) -> Data {
        let rate = 22050
        let n = Int(seconds * Double(rate))
        var d = Data()
        func le32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func le16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); le32(UInt32(36 + n * 2))
        d.append("WAVEfmt ".data(using: .ascii)!); le32(16); le16(1); le16(1)
        le32(UInt32(rate)); le32(UInt32(rate * 2)); le16(2); le16(16)
        d.append("data".data(using: .ascii)!); le32(UInt32(n * 2))
        for i in 0..<n {
            let t = Double(i) / Double(rate)
            let v = tone?(t) ?? 0
            var x = Int16(max(-1, min(1, v)) * 32000).littleEndian
            d.append(Data(bytes: &x, count: 2))
        }
        return d
    }

    /// Fallback bell: three two-tone rings.
    private static let bell: Data = wav(seconds: 1.8) { t in
        let slot = t.truncatingRemainder(dividingBy: 0.6)
        if slot > 0.42 { return 0 }
        let f = slot < 0.21 ? 1568.0 : 1175.0
        let fade = min(1, slot / 0.01) * min(1, (0.42 - slot) / 0.03)
        return 0.95 * fade * (sin(2 * .pi * f * t) * 0.7 + sin(2 * .pi * f * 2 * t) * 0.3)
    }

    /// Looping silence: iOS suspends a background app that plays nothing.
    private func keepAlive(_ on: Bool) {
        let session = AVAudioSession.sharedInstance()
        if on {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            if keepPlayer?.isPlaying == true { return }
            // Mixing: otherwise starting music from the lock screen would silence and suspend the app.
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
            keepPlayer = try? AVAudioPlayer(data: NazahaLock.wav(seconds: 2, tone: nil))
            keepPlayer?.numberOfLoops = -1
            keepPlayer?.volume = 0
            keepPlayer?.play()
            if audioObserver == nil {
                // Resume after a call or alarm interrupts the audio session.
                audioObserver = NotificationCenter.default.addObserver(
                    forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
                ) { [weak self] note in
                    guard let self = self, self.keepPlayer != nil,
                          let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
                    if AVAudioSession.InterruptionType(rawValue: raw) == .ended {
                        self.resumeAudio()
                    } else {
                        // A call, Siri or an alarm. Some never report their end.
                        self.runInBackground(seconds: 25) { done in done() }
                        for wait in [3.0, 10.0, 20.0] {
                            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.resumeAudio() }
                        }
                    }
                }
            }
        } else {
            keepPlayer?.stop()
            keepPlayer = nil
            if alarmPlayer?.isPlaying != true {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func resumeAudio() {
        guard let p = keepPlayer, !p.isPlaying else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        p.play()
    }

    /// The playback category ignores the silent switch; loudness follows the device volume.
    /// The system vibration also works with the app in the background; haptic feedback does not.
    /// One buzz for a lost connection, two for a student's alert.
    private func vibrate(network: Bool) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        if network { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
    }

    private func ring(_ sound: String, quiet: Bool = false, network: Bool = false) {
        if sound != "student_bell" { vibrate(network: network) }
        if quiet { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(sound).wav")
        if let path = Bundle.main.path(forResource: key, ofType: nil),
           let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) {
            alarmPlayer = p
        } else {
            alarmPlayer = try? AVAudioPlayer(data: NazahaLock.bell)
        }
        alarmPlayer?.volume = 1
        alarmPlayer?.play()
    }

    private func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.threadIdentifier = "nazaha-alerts"
        // Silent notification: the app plays the bell, so two sounds would overlap.
        c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil), withCompletionHandler: nil)
    }

    // MARK: - AEAssessmentSessionDelegate

    func assessmentSessionDidBegin(_ session: AEAssessmentSession) {}

    func assessmentSession(_ session: AEAssessmentSession, failedToBeginWithError error: Error) {
        // Always the case without the entitlement; a student held some other way must not show red.
        assessment = nil
        if !enforced { addEvent("lock_failed", ["reason": "aac", "error": error.localizedDescription]) }
    }

    func assessmentSession(_ session: AEAssessmentSession, wasInterruptedWithError error: Error) {
        addEvent("exit_attempt", ["kind": "aac_interrupted"])
        session.end()
        assessment = nil
        if isActive { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.beginAssessment() } }
    }

    func assessmentSessionDidEnd(_ session: AEAssessmentSession) {
        if isActive {
            assessment = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.beginAssessment() }
        }
    }

    // MARK: - Screen state

    @objc private func screenOff() {
        screenOn = false
        guard isActive else { return }
        addEvent("screen_off")
        runInBackground(seconds: 0) { done in self.heartbeat(status: "screen_off", done: done) }
    }

    @objc private func screenOnNotif() {
        screenOn = true
        guard isActive else { return }
        addEvent("screen_on")
        sendEventNow("screen_opened", ["kind": "unlocked"]) {}
        runInBackground(seconds: 10) { done in self.heartbeat(status: "screen_on", done: done) }
        // A notification on the lock screen can open another app directly.
        if !appActive && !hardLocked { beginAway(afterUnlock: true) }
    }

    @objc private func didEnterBackground() {
        let wasCovered = exitFlagged && !enteredBackground
        enteredBackground = true
        guard isActive else { return }
        runInBackground(seconds: 20) { done in self.heartbeat(status: "background", done: done) }
        // Left from under a cover that was already judged, such as a tapped notification in the shade.
        if wasCovered && !hardLocked { beginAway() }
    }

    // MARK: - Monitor mode: exit detection

    @objc private func willResignActive() {
        appActive = false
        guard isActive, !hardLocked else { return }
        beginAway()
    }

    /// iOS reports a locked screen about 10 s late, so an exit is judged after 11 s. A glance at the lock
    /// screen unlocks by Face ID without opening anything; it gets time to go dark and lock again.
    private func beginAway(afterUnlock: Bool = false) {
        leftAt = Date()
        exitFlagged = false
        awayAfterUnlock = afterUnlock
        awayToken += 1
        let token = awayToken
        runInBackground(seconds: 3) { done in self.pollAway(token, limit: afterUnlock ? 25 : 11, done) }
    }

    private func pollAway(_ token: Int, limit: Double, _ done: @escaping () -> Void) {
        guard token == awayToken, let left = leftAt, isActive else { done(); return }
        if appActive { done(); return }
        if !screenOn || !UIApplication.shared.isProtectedDataAvailable {
            leftAt = nil
            done(); return
        }
        if Date().timeIntervalSince(left) >= limit {
            exitFlagged = true
            guard enteredBackground else {
                if defaults.bool(forKey: "examRunning") { sendEventNow("app_covered", [:], done) } else { done() }
                return
            }
            if defaults.bool(forKey: "examRunning") {
                ring("student_bell")
                notify(title: "ارجع لنزاهة الآن", body: "طلعت من التطبيق وقت الامتحان، وتسجّل خروجك عند المراقب.")
            }
            sendEventNow("exit_attempt", ["kind": "left_app"]) {
                self.heartbeat(status: "background", done: done)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.pollAway(token, limit: limit, done) }
    }

    @objc private func didBecomeActive() {
        // After unlocking, the time away was spent on the lock screen.
        let left = exitFlagged || awayAfterUnlock || !enteredBackground ? nil : leftAt
        appActive = true
        leftAt = nil
        exitFlagged = false
        awayAfterUnlock = false
        enteredBackground = false
        awayToken += 1
        resumeAudio()
        guard isActive else { return }
        if let left = left, !hardLocked {
            let away = Date().timeIntervalSince(left)
            if away >= 2 {
                sendEventNow("exit_attempt", ["kind": "left_and_returned", "away_s": Int(away)]) {}
            }
        }
        runInBackground(seconds: 3) { done in self.heartbeat(status: "locked", done: done) }
    }

    /// Sent natively because Dart may be suspended; queued for retry on failure.
    private func sendEventNow(_ type: String, _ detail: [String: Any], _ done: @escaping () -> Void) {
        var detail = detail
        detail["eid"] = UUID().uuidString.lowercased()
        guard let url = defaults.string(forKey: "url"), let key = defaults.string(forKey: "key"),
              let token = Keychain.get(),
              let u = URL(string: "\(url)/rest/v1/rpc/nz_student_event") else {
            addEvent(type, detail); done(); return
        }
        var req = URLRequest(url: u, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["p_token": token, "p_type": type, "p_detail": detail]
        if battery >= 0 { body["p_battery"] = battery }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { _, resp, err in
            DispatchQueue.main.async {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if err != nil || code >= 500 || code == 0 || code == 408 || code == 429 { self.addEvent(type, detail) }
                done()
            }
        }.resume()
    }

    // MARK: - Use without unlocking

    /// The lock-screen camera opens without unlocking, and iOS tells no app about it. These are the signs
    /// left: the phone was lifted, a call was answered, or the app was not running. The proctor only checks.
    private let motion = CMMotionManager()
    private let calls = CXCallObserver()
    private var lift = LiftDetector()
    private var callWatch: CallWatch?
    private var tickTimer: Timer?
    private var lastMoved = Date.distantPast

    private func setExamRunning(_ on: Bool) {
        guard on != defaults.bool(forKey: "examRunning") else { return }
        defaults.set(on, forKey: "examRunning")
        updateWatch()
    }

    private func updateWatch() {
        let on = isActive && defaults.bool(forKey: "examRunning")
        if !on {
            motion.stopAccelerometerUpdates()
            tickTimer?.invalidate()
            tickTimer = nil
            calls.setDelegate(nil, queue: nil)
            callWatch = nil
            return
        }
        if tickTimer == nil {
            defaults.set(Date().timeIntervalSince1970, forKey: "lastTick")
            tickTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.reportGap() }
        }
        if callWatch == nil {
            let w = CallWatch { [weak self] in
                guard let self = self, self.isActive else { return }
                self.runInBackground(seconds: 10) { done in self.sendEventNow("call_connected", [:], done) }
            }
            callWatch = w
            calls.setDelegate(w, queue: .main)
        }
        if motion.isAccelerometerAvailable && !motion.isAccelerometerActive {
            lift = LiftDetector()
            motion.accelerometerUpdateInterval = 0.2
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self = self, let a = data?.acceleration, self.isActive else { return }
                guard self.lift.feed(a.x, a.y, a.z, ProcessInfo.processInfo.systemUptime),
                      Date().timeIntervalSince(self.lastMoved) > 60 else { return }
                self.lastMoved = Date()
                self.runInBackground(seconds: 10) { done in self.sendEventNow("phone_moved", [:], done) }
            }
        }
    }

    /// iOS suspended or closed the app, and what happened meanwhile went unseen.
    private func reportGap() {
        let now = Date().timeIntervalSince1970
        let last = defaults.double(forKey: "lastTick")
        defaults.set(now, forKey: "lastTick")
        guard isActive, defaults.bool(forKey: "examRunning"), last > 0, now - last > 60,
              !defaults.bool(forKey: "powerApproved") else { return }
        runInBackground(seconds: 10) { done in self.sendEventNow("monitor_gap", ["seconds": Int(now - last)], done) }
    }

    /// Screen-off is recognised through data protection, which exists only when the phone has a passcode.
    static var hasPasscode: Bool {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return true }
        return error?.code != LAError.passcodeNotSet.rawValue
    }

    @objc private func guidedAccessChanged() {
        guard isActive else { return }
        if !UIAccessibility.isGuidedAccessEnabled && assessment?.isActive != true {
            addEvent("exit_attempt", ["kind": "guided_access_off"])
        }
        runInBackground(seconds: 10) { done in
            self.heartbeat(status: self.screenOn ? "locked" : "screen_off", done: done)
        }
    }

    /// Asks iOS not to suspend the app until `seconds` after `work` is done. Call on the main thread.
    private func runInBackground(seconds: Double, _ work: @escaping (@escaping () -> Void) -> Void) {
        var task: UIBackgroundTaskIdentifier = .invalid
        var finished = false
        let finish = {
            guard !finished else { return }
            finished = true
            UIApplication.shared.endBackgroundTask(task)
        }
        // iOS kills an app that has not ended the task by the time the expiration handler returns.
        task = UIApplication.shared.beginBackgroundTask { finish() }
        work { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { finish() } }
    }

    private func heartbeat(status: String, done: @escaping () -> Void) {
        guard let url = defaults.string(forKey: "url"), let key = defaults.string(forKey: "key"),
              let token = Keychain.get(),
              let u = URL(string: "\(url)/rest/v1/rpc/nz_student_state") else { done(); return }
        var req = URLRequest(url: u, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["p_token": token, "p_battery": battery, "p_status": status,
                                   "p_locked": enforced, "p_screen_on": screenOn]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { _, _, _ in done() }.resume()
    }
}

/// Reports a call that was answered. Ringing alone means nothing, and no number is read.
private final class CallWatch: NSObject, CXCallObserverDelegate {
    private let answered: () -> Void
    private var reported = Set<UUID>()

    init(_ answered: @escaping () -> Void) { self.answered = answered }

    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        if call.hasEnded { reported.remove(call.uuid); return }
        guard call.hasConnected, reported.insert(call.uuid).inserted else { return }
        answered()
    }
}

/// Detects a phone picked up from the desk. It must lie flat first, so a pocket never counts, and the tilt
/// must last, so a bump does not either. Same logic as LiftDetector.kt.
struct LiftDetector {
    private typealias Vector = (x: Double, y: Double, z: Double)

    private static let restFor = 4.0
    private static let liftFor = 3.0
    private static let steadyDegrees = 3.0
    private static let liftDegrees = 7.0
    private static let flatDegrees = 15.0
    private static let smoothing = 0.3

    private var g: Vector?
    private var candidate: Vector?
    private var candidateAt = 0.0
    private var rest: Vector?
    private var awaySince: Double?

    /// One accelerometer sample; true once each time the phone is lifted.
    mutating func feed(_ x: Double, _ y: Double, _ z: Double, _ now: Double) -> Bool {
        var v: Vector = (x, y, z)
        if let p = g {
            let k = LiftDetector.smoothing
            v = (p.x + k * (x - p.x), p.y + k * (y - p.y), p.z + k * (z - p.z))
        }
        g = v
        guard let r = rest else {
            if let c = candidate, LiftDetector.angle(v, c) <= LiftDetector.steadyDegrees, LiftDetector.isFlat(v) {
                if now - candidateAt >= LiftDetector.restFor {
                    rest = v
                    awaySince = nil
                }
            } else {
                candidate = v
                candidateAt = now
            }
            return false
        }
        if LiftDetector.angle(v, r) <= LiftDetector.liftDegrees {
            awaySince = nil
            return false
        }
        let since = awaySince ?? now
        awaySince = since
        if now - since < LiftDetector.liftFor { return false }
        // Wait until it lies down again before judging the next lift.
        rest = nil
        candidate = nil
        return true
    }

    private static func isFlat(_ v: Vector) -> Bool { angle(v, (0, 0, v.z < 0 ? -1 : 1)) <= flatDegrees }

    private static func angle(_ a: Vector, _ b: Vector) -> Double {
        let n = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot() * (b.x * b.x + b.y * b.y + b.z * b.z).squareRoot()
        guard n > 1e-6 else { return 0 }
        return acos(max(-1, min(1, (a.x * b.x + a.y * b.y + a.z * b.z) / n))) * 180 / .pi
    }
}

/// Readable with the screen locked, for background heartbeats, and never restored onto another phone.
enum Keychain {
    private static let service = "jo.nazaha.lock"
    private static let account = "token"

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func set(_ value: String) {
        let data = Data(value.utf8)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
    }

    static func get() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete(base as CFDictionary)
    }
}
