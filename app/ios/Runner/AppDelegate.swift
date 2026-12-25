import AVFoundation
import AudioToolbox
import AuthenticationServices
import AutomaticAssessmentConfiguration
import CallKit
import CoreBluetooth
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
    // A push for the session on screen: its list already shows the alert and rings for it.
    if notification.request.trigger is UNPushNotificationTrigger {
      let session = notification.request.content.userInfo["session"] as? String
      let watched = session != nil && session == NazahaLock.shared.watchedSession
      completionHandler(watched ? [] : [.banner, .list, .sound])
      return
    }
    completionHandler([.banner, .list])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if let session = response.notification.request.content.userInfo["session"] as? String {
      NazahaLock.shared.pushOpened(session)
    }
    completionHandler()
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    NazahaLock.shared.answerPushToken(deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    NazahaLock.shared.answerPushToken(nil)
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
/// phone is not confined: monitor mode detects every exit and reports it. With the screen off, monitor
/// mode runs on the Bluetooth reads of the proctor's phone (`StudentLink`).
final class NazahaLock: NSObject, AEAssessmentSessionDelegate, ASWebAuthenticationPresentationContextProviding {
    static let shared = NazahaLock()
    static let appGroup = "group.jo.nazaha"
    static let storeName = ManagedSettingsStore.Name("nazaha")
    static let activityName = DeviceActivityName("nazaha.exam")

    private let defaults = UserDefaults(suiteName: NazahaLock.appGroup) ?? .standard
    private var assessment: AEAssessmentSession?
    private var screenOn = true
    /// When the screen was last reported dark, and whether the phone has really locked since.
    private var darkAt = Date.distantPast
    private var lockSeen = false
    private var webAuth: ASWebAuthenticationSession?
    /// Counts sign-in pages, so a late answer of an older one does not drop the page that replaced it.
    private var webAuthAttempt = 0

    // Monitor mode
    private var appActive = true
    private var leftAt: Date?
    private var exitFlagged = false
    private var awayAfterUnlock = false
    private var awayToken = 0
    /// False while the app is only covered, by a call banner or the notification shade.
    private var enteredBackground = false
    private let studentLink = StudentLink()
    private let hallLink = HallLink()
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
        webAuthAttempt += 1
        let attempt = webAuthAttempt
        let opened = Date()
        var answered = false
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { [weak self] callback, error in
            DispatchQueue.main.async {
                guard !answered else { return }
                answered = true
                let replaced = self?.webAuthAttempt != attempt
                if !replaced { self?.webAuth = nil }
                if let callback = callback {
                    result(callback.absoluteString)
                } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    result(FlutterError(code: "cancelled", message: nil, details: [
                        "ms": Int(Date().timeIntervalSince(opened) * 1000),
                        "replaced": replaced,
                        "reason": String(((e as NSError).userInfo[NSLocalizedFailureReasonErrorKey] as? String ?? "").prefix(120)),
                        "ios": UIDevice.current.systemVersion,
                    ]))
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
        channel = ch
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
            case "setLanguage":
                self.defaults.set(args["code"] as? String, forKey: "language")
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
                    title: args["title"] as? String ?? self.text("examFallbackTitle"),
                    sessionId: args["sessionId"] as? String,
                    bleCode: (args["bleCode"] as? NSNumber)?.intValue ?? 0,
                    bleId: (args["bleId"] as? NSNumber)?.intValue ?? 0))
            case "stopLock":
                self.stopLock()
                result(nil)
            case "proctorLink":
                if args["on"] as? Bool == true {
                    self.watchedSession = args["session"] as? String
                    self.requestNotifications()
                    self.hallLink.start(code: (args["code"] as? NSNumber)?.intValue ?? 0)
                } else {
                    self.watchedSession = nil
                    self.hallLink.stop()
                }
                result(nil)
            case "linkStates":
                result(self.hallLink.drain())
            case "setRunning":
                self.setExamRunning(args["value"] as? Bool ?? false)
                result(nil)
            case "ring":
                self.ring(args["sound"] as? String ?? "doctor_chime",
                          quiet: args["quiet"] as? Bool ?? false, network: args["network"] as? Bool ?? false)
                result(nil)
            case "notify":
                self.notify(title: args["title"] as? String ?? self.text("appName"), body: args["body"] as? String ?? "",
                            id: args["id"] as? String, session: args["session"] as? String)
                result(nil)
            case "pushToken":
                self.requestPushToken(result)
            case "takePushSession":
                let opened = self.openedSession
                self.openedSession = nil
                // A tap from before a sign-out must not open a session for whoever signs in next.
                result(opened.flatMap { Date().timeIntervalSince($0.at) < 60 ? $0.id : nil })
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
                    "title": self.defaults.string(forKey: "title") ?? self.text("examFallbackTitle"),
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
            case "cancelWebAuth":
                self.webAuth?.cancel()
                result(nil)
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
        NazahaLock.installSounds()
        studentLink.state = { [weak self] in
            guard let self = self else { return (0, 0) }
            let flags: UInt8 = (self.enforced ? 1 : 0) | (self.screenOn ? 2 : 0)
            return (max(0, min(100, self.battery)), flags)
        }
        studentLink.onRead = { [weak self] in self?.syncScreenState() }
        studentLink.onRadioOff = { [weak self] in
            guard let self = self, self.isActive else { return }
            self.addEvent("permission_missing", ["kind": "bluetooth_off"])
        }

        // Relaunched mid-exam.
        checkRestart()
        if isActive {
            reportGap()
            startStudentLink()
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
        // The screen going on and off fills the list; a record of leaving the exam must outlive it.
        while ev.count > 200 {
            let screen = ev.firstIndex { ["screen_on", "screen_off"].contains(($0 as? [String: Any])?["type"] as? String ?? "") }
            ev.remove(at: screen ?? 0)
        }
        defaults.set(ev, forKey: "events")
    }

    // MARK: - Lock

    private func startLock(endsAt: Date, title: String, sessionId: String?, bleCode: Int, bleId: Int) -> Bool {
        guard endsAt > Date() else { return false }
        let wasActive = isActive && defaults.string(forKey: "sessionId") == sessionId
        defaults.set(true, forKey: "locked")
        defaults.set(bleCode, forKey: "bleCode")
        defaults.set(bleId, forKey: "bleId")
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
        requestNotifications()
        startStudentLink()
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
        studentLink.stop()
    }

    // MARK: - Bluetooth link to the proctor's phone

    private func startStudentLink() {
        studentLink.start(code: defaults.integer(forKey: "bleCode"), bleId: defaults.integer(forKey: "bleId"))
    }

    /// A read from the proctor's phone can be the first code to run since iOS suspended the app, and
    /// iOS may have dropped the lock or unlock notice meanwhile.
    private func syncScreenState() {
        guard UIApplication.shared.isProtectedDataAvailable else {
            if screenOn { screenOff() }
            lockSeen = true
            return
        }
        // iOS announces the lock some ten seconds before the data is closed. A read in between finds the
        // phone still open, which is not an unlock: nobody has touched it.
        if !screenOn && (lockSeen || Date().timeIntervalSince(darkAt) > 20) { screenOnNotif() }
    }

    // MARK: - Bell

    private static let studentBell = "student_bell.wav"
    private static let proctorChime = "doctor_chime.wav"
    private var alarmPlayer: AVAudioPlayer?

    /// Text for what iOS shows outside the app, in the language the app itself is using: the one
    /// picked in its menu can differ from the phone's.
    private func text(_ key: String) -> String {
        let chosen = defaults.string(forKey: "language")
            .flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }
            .flatMap { Bundle(path: $0) }
        return (chosen ?? .main).localizedString(forKey: key, value: nil, table: nil)
    }

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// iOS plays a notification sound only from the main bundle or Library/Sounds; Flutter keeps its
    /// assets inside the app framework. Copied on every launch so an updated sound replaces the old one.
    /// The student's bell is for his own notification, the proctor's chime for the server's push.
    private static func installSounds() {
        let files = FileManager.default
        guard let library = files.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        let folder = library.appendingPathComponent("Sounds", isDirectory: true)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in [studentBell, proctorChime] {
            let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(name)")
            guard let source = Bundle.main.path(forResource: key, ofType: nil) else { continue }
            let target = folder.appendingPathComponent(name)
            try? files.removeItem(at: target)
            try? files.copyItem(at: URL(fileURLWithPath: source), to: target)
        }
    }

    /// In-memory WAV.
    private static func wav(seconds: Double, tone: (Double) -> Double) -> Data {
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
            let v = tone(t)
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
        vibrate(network: network)
        // iOS plays nothing for an app in the background; there the notification carries the sound.
        if quiet || UIApplication.shared.applicationState == .background { return }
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

    /// [id] is the identifier the server's push for the same alert carries, so one replaces the other.
    private func notify(title: String, body: String, bell: Bool = false, id: String? = nil, session: String? = nil) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.threadIdentifier = "nazaha-alerts"
        // Heard only with the app in the background: in front the banner is shown without its sound,
        // because there the app plays the bell itself.
        c.sound = bell ? UNNotificationSound(named: UNNotificationSoundName(NazahaLock.studentBell)) : .default
        c.interruptionLevel = .timeSensitive
        if let session = session { c.userInfo = ["session": session] }
        let center = UNUserNotificationCenter.current()
        guard let id = id else {
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil), withCompletionHandler: nil)
            return
        }
        center.getDeliveredNotifications { delivered in
            // The push for this alert already rang this phone while the app was asleep.
            let pushed = delivered.contains { $0.request.identifier == id && $0.request.trigger is UNPushNotificationTrigger }
            if !pushed {
                center.add(UNNotificationRequest(identifier: id, content: c, trigger: nil), withCompletionHandler: nil)
            }
        }
    }

    // MARK: - Push

    private var channel: FlutterMethodChannel?
    private var pushTokenWaiters: [FlutterResult] = []
    private var openedSession: (id: String, at: Date)?
    /// The session whose live list is open on this phone.
    private(set) var watchedSession: String?

    /// Apple answers through the app delegate, or not at all without a network.
    private func requestPushToken(_ result: @escaping FlutterResult) {
        pushTokenWaiters.append(result)
        UIApplication.shared.registerForRemoteNotifications()
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.answerPushToken(nil) }
    }

    func answerPushToken(_ token: Data?) {
        let waiters = pushTokenWaiters
        pushTokenWaiters = []
        var answer: [String: String]?
        if let token = token {
            // Xcode's debug builds are signed for Apple's sandbox servers; TestFlight and the App Store are not.
            #if DEBUG
            let env = "sandbox"
            #else
            let env = "production"
            #endif
            answer = ["token": token.map { String(format: "%02x", $0) }.joined(), "env": env]
        }
        waiters.forEach { $0(answer) }
    }

    /// A tapped notification. Kept until Dart asks: on a cold start it is not listening yet.
    func pushOpened(_ session: String) {
        openedSession = (session, Date())
        channel?.invokeMethod("pushOpened", arguments: nil)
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
        guard screenOn else { return }
        screenOn = false
        darkAt = Date()
        lockSeen = false
        guard isActive else { return }
        addEvent("screen_off")
        runInBackground(seconds: 0) { done in self.heartbeat(status: "screen_off", done: done) }
    }

    @objc private func screenOnNotif() {
        guard !screenOn else { return }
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
                notify(title: text("returnTitle"), body: text("returnBody"), bell: true)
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

/// Addresses of the Bluetooth link. The session code is part of the service, so a proctor's phone finds
/// the students of its own hall only, also while their apps are in the background.
private enum LinkUUID {
    static let state = CBUUID(string: "4E5A0400-0000-0000-0000-000000000000")

    static func service(code: Int) -> CBUUID {
        uuid([0x4E, 0x5A, 0x03, UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)])
    }

    /// Same layout as `NzBeacon.studentUuid` in ble.dart and NazahaBeacon.kt.
    static func beacon(code: Int, bleId: Int, battery: Int, flags: UInt8) -> CBUUID {
        uuid([0x4E, 0x5A, 0x01, UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF),
              UInt8((bleId >> 8) & 0xFF), UInt8(bleId & 0xFF), UInt8(battery), flags])
    }

    private static func uuid(_ bytes: [UInt8]) -> CBUUID {
        CBUUID(data: Data(bytes + [UInt8](repeating: 0, count: 16 - bytes.count)))
    }
}

/// The student's side of the Bluetooth link: the beacon, and one readable value with the exam state.
/// Each read by the proctor's phone is a Core Bluetooth event, for which iOS runs the app in the
/// background. So the app keeps watching and reporting with the screen off for as long as the proctor's
/// phone is near, and the proctor's phone learns the state without internet.
final class StudentLink: NSObject, CBPeripheralManagerDelegate {
    /// Battery (0...100) and beacon flags at this moment.
    var state: () -> (battery: Int, flags: UInt8) = { (0, 0) }
    var onRead: () -> Void = {}
    var onRadioOff: () -> Void = {}

    private var manager: CBPeripheralManager?
    private var code = 0
    private var bleId = 0
    private var published = false
    private var advertised: [CBUUID] = []
    private var refresh: Timer?

    func start(code: Int, bleId: Int) {
        if manager != nil && code == self.code && bleId == self.bleId { return }
        stop()
        self.code = code
        self.bleId = bleId
        manager = CBPeripheralManager(
            delegate: self, queue: nil, options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
        // The beacon carries the battery and the lock state, which change during the exam.
        refresh = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.advertise() }
    }

    func stop() {
        refresh?.invalidate()
        refresh = nil
        if let m = manager, m.state == .poweredOn {
            m.stopAdvertising()
            m.removeAllServices()
        }
        manager?.delegate = nil
        manager = nil
        published = false
        advertised = []
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        // iOS drops the services and the broadcast whenever the radio leaves the powered-on state.
        published = false
        advertised = []
        switch peripheral.state {
        case .poweredOn:
            let value = CBMutableCharacteristic(
                type: LinkUUID.state, properties: [.read], value: nil, permissions: [.readable])
            let service = CBMutableService(type: LinkUUID.service(code: code), primary: true)
            service.characteristics = [value]
            peripheral.removeAllServices()
            peripheral.add(service)
        case .poweredOff, .unauthorized:
            onRadioOff()
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        published = error == nil
        advertise()
    }

    private func advertise() {
        guard let m = manager, m.state == .poweredOn, published else { return }
        let now = state()
        var uuids = [LinkUUID.service(code: code)]
        // First, so it stays in the part of the broadcast that an Android proctor phone can read.
        if bleId > 0 {
            uuids.insert(LinkUUID.beacon(code: code, bleId: bleId, battery: now.battery, flags: now.flags), at: 0)
        }
        guard uuids != advertised else { return }
        if m.isAdvertising { m.stopAdvertising() }
        m.startAdvertising([CBAdvertisementDataServiceUUIDsKey: uuids])
        advertised = uuids
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == LinkUUID.state, request.offset == 0 else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        onRead()
        let now = state()
        request.value = Data([UInt8((bleId >> 8) & 0xFF), UInt8(bleId & 0xFF), UInt8(now.battery), now.flags])
        peripheral.respond(to: request, withResult: .success)
        advertise()
    }
}

/// The proctor's side of the Bluetooth link: finds the students of its session, stays connected to as
/// many as iOS allows and reads each one's state every few seconds. The reads keep the students' apps
/// running with their screens off; the answers keep this app running if the proctor leaves it.
final class HallLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private final class Student {
        let peripheral: CBPeripheral
        var value: CBCharacteristic?
        var linkedAt: Date?
        var rssi: Int

        init(_ peripheral: CBPeripheral, rssi: Int) {
            self.peripheral = peripheral
            self.rssi = rssi
        }
    }

    /// Well inside the roughly 10 s that iOS runs an app for one Bluetooth event.
    private static let readEvery = 4.0
    /// A student keeps a connection at least this long before giving it to one who waits.
    private static let shortestTurn = 12.0
    private static let lookAgainAfter = 30.0

    private var manager: CBCentralManager?
    private var service: CBUUID?
    private var students: [UUID: Student] = [:]
    /// Refused because iOS holds no more connections. Apple does not publish that number, so it is
    /// found by being refused. These take turns with the connected students.
    private var waiting: [UUID] = []
    private var givingUpTurn: UUID?
    private var skipUntil: [UUID: Date] = [:]
    private var states: [Int: [String: Int]] = [:]
    private var timer: Timer?
    private var ticks = 0

    func start(code: Int) {
        let wanted = LinkUUID.service(code: code)
        if manager != nil && service == wanted { return }
        stop()
        service = wanted
        manager = CBCentralManager(
            delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        timer = Timer.scheduledTimer(withTimeInterval: HallLink.readEvery, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let m = manager, m.state == .poweredOn {
            m.stopScan()
            students.values.forEach { m.cancelPeripheralConnection($0.peripheral) }
        }
        manager?.delegate = nil
        manager = nil
        service = nil
        reset()
    }

    /// The latest state of each student read since the last call: `b` number, `bat`, `f` flags, `rssi`.
    func drain() -> [[String: Int]] {
        defer { states = [:] }
        return Array(states.values)
    }

    private func reset() {
        students = [:]
        waiting = []
        givingUpTurn = nil
        skipUntil = [:]
        states = [:]
    }

    private func scan() {
        guard let m = manager, m.state == .poweredOn, let service = service else { return }
        m.stopScan()
        m.scanForPeripherals(withServices: [service], options: nil)
    }

    private func tick() {
        guard let m = manager, m.state == .poweredOn else { return }
        ticks += 1
        // A scan reports each phone once; a new scan finds the student who opened the app again.
        if ticks % 8 == 0 { scan() }
        for (id, student) in students {
            let p = student.peripheral
            if let value = student.value, p.state == .connected {
                p.readValue(for: value)
                p.readRSSI()
            } else if p.state == .disconnected, id != givingUpTurn, !waiting.contains(id) {
                // The request stays open until the phone is back in range.
                m.connect(p, options: nil)
            }
        }
        passTurn()
    }

    /// With more students than connections, the one connected longest gives its place to the next.
    private func passTurn() {
        guard givingUpTurn == nil, !waiting.isEmpty, let m = manager else { return }
        let linked = students.compactMap { id, student in student.linkedAt.map { (id: id, at: $0) } }
        guard let oldest = linked.min(by: { $0.at < $1.at }) else {
            // Nothing of ours to free: other apps hold the connections. Ask again.
            waiting = []
            return
        }
        guard Date().timeIntervalSince(oldest.at) >= HallLink.shortestTurn,
              let p = students[oldest.id]?.peripheral else { return }
        givingUpTurn = oldest.id
        m.cancelPeripheralConnection(p)
    }

    private func forget(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        students[id] = nil
        waiting.removeAll { $0 == id }
        if givingUpTurn == id { givingUpTurn = nil }
        skipUntil[id] = Date().addingTimeInterval(HallLink.lookAgainAfter)
        manager?.cancelPeripheralConnection(peripheral)
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Peripherals from before a radio restart are no longer valid.
        reset()
        scan()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let id = peripheral.identifier
        if let known = students[id] {
            known.rssi = RSSI.intValue
            return
        }
        if let until = skipUntil[id], until > Date() { return }
        peripheral.delegate = self
        students[id] = Student(peripheral, rssi: RSSI.intValue)
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(service.map { [$0] })
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        guard students[id] != nil, (error as? CBError)?.code == .connectionLimitReached,
              !waiting.contains(id) else { return }
        waiting.append(id)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        guard let student = students[id] else { return }
        student.value = nil
        student.linkedAt = nil
        guard id == givingUpTurn else { return }
        givingUpTurn = nil
        waiting.append(id)
        let next = waiting.removeFirst()
        if let p = students[next]?.peripheral { central.connect(p, options: nil) }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let found = peripheral.services?.first(where: { $0.uuid == service }) else {
            // Another device, or a student whose app is closed.
            forget(peripheral)
            return
        }
        peripheral.discoverCharacteristics([LinkUUID.state], for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let student = students[peripheral.identifier],
              let value = service.characteristics?.first(where: { $0.uuid == LinkUUID.state }) else {
            forget(peripheral)
            return
        }
        student.value = value
        student.linkedAt = Date()
        peripheral.readValue(for: value)
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // The student's app was restarted and published its service again.
        students[peripheral.identifier]?.value = nil
        students[peripheral.identifier]?.linkedAt = nil
        peripheral.discoverServices(service.map { [$0] })
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let student = students[peripheral.identifier], let data = characteristic.value, data.count >= 4 else {
            return
        }
        let bytes = [UInt8](data)
        let bleId = Int(bytes[0]) << 8 | Int(bytes[1])
        states[bleId] = ["b": bleId, "bat": Int(bytes[2]), "f": Int(bytes[3]), "rssi": student.rssi]
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        if error == nil { students[peripheral.identifier]?.rssi = RSSI.intValue }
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
