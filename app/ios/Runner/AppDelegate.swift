import AVFoundation
import AuthenticationServices
import AutomaticAssessmentConfiguration
import DeviceActivity
import FamilyControls
import Flutter
import ManagedSettings
import Security
import UIKit
import UserNotifications

// ملف واحد عمداً: AppDelegate.swift مُضاف مسبقاً لمشروع Xcode الذي يولّده Flutter،
// فلا حاجة لإضافة ملفات Swift يدوياً للـ Runner.

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // الإشعارات بتطلع كبانر حتى والتطبيق مفتوح (المراقب عادة فاتحه قدامه)
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list])
    } else {
      completionHandler([.alert])
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // قناة القفل "nazaha/lock"
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NazahaLock") {
      NazahaLock.shared.register(with: registrar.messenger())
    }
  }
}

/// قفل الآيفون:
///  1) Automatic Assessment Configuration (وضع الامتحان الرسمي من Apple): يحصر الجهاز في التطبيق.
///  2) Screen Time (ManagedSettings): درع على كل التطبيقات يبقى حتى بعد إعادة التشغيل،
///     ويُرفع تلقائياً عند نهاية الامتحان عبر امتداد DeviceActivityMonitor (NazahaMonitor).
/// يتطلب الاستحقاقات: com.apple.developer.family-controls و com.apple.developer.automatic-assessment-configuration
final class NazahaLock: NSObject, AEAssessmentSessionDelegate, ASWebAuthenticationPresentationContextProviding {
    static let shared = NazahaLock()
    static let appGroup = "group.jo.nazaha"
    static let storeName = ManagedSettingsStore.Name("nazaha")
    static let activityName = DeviceActivityName("nazaha.exam")

    private let defaults = UserDefaults(suiteName: NazahaLock.appGroup) ?? .standard
    private var assessment: AEAssessmentSession?
    private var screenOn = true
    private var webAuth: ASWebAuthenticationSession?

    // وضع المراقبة (بدون إذن Apple وبدون «الوصول الموجّه»): الجوال ما بينقفل،
    // بس أي خروج من نزاهة بينكشف وبيتبلّغ للمراقب فوراً.
    private var appActive = true
    private var leftAt: Date?
    private var exitFlagged = false
    private var awayToken = 0
    /// في قفل حقيقي (Apple أو الوصول الموجّه)؟ وقتها الطالب ما بيقدر يطلع أصلاً وما في داعي للمراقبة.
    private var hardLocked: Bool { assessment?.isActive == true || UIAccessibility.isGuidedAccessEnabled }

    // MARK: - دخول Microsoft: نافذة النظام بترجّع رابط العودة للتطبيق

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
                // رمز الدخول بالـ Keychain (مشفّر، ولا ينتقل بالنسخ الاحتياطي لجهاز ثاني)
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
                    Task {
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
                // المراقب: التطبيق بيضل شغّال والامتحان جاري حتى لو قفل جواله، عشان يوصله الجرس
                self.keepAlive(args["on"] as? Bool ?? false)
                result(nil)
            case "setRunning":
                // الدكتور كبس «ابدأ الامتحان»: من هون الجرس بيرن على اللي بيطلع من التطبيق
                self.defaults.set(args["value"] as? Bool ?? false, forKey: "examRunning")
                result(nil)
            case "ring":
                self.ring(args["sound"] as? String ?? "doctor_chime")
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

        // نقل رمز الدخول القديم من UserDefaults إلى الـ Keychain
        if let old = defaults.string(forKey: "token") {
            Keychain.set(old)
            defaults.removeObject(forKey: "token")
        }
        UIDevice.current.isBatteryMonitoringEnabled = true

        // بعد إعادة تشغيل التطبيق أثناء امتحان: نكشف إذا الجهاز انعاد تشغيله، ونعيد وضع الامتحان
        checkRestart()
        if isActive { beginAssessment() } else if defaults.bool(forKey: "locked") { stopLock() }
    }

    // MARK: - الحالة

    private var endsAt: Date { Date(timeIntervalSince1970: defaults.double(forKey: "endsAt")) }
    private var isActive: Bool { defaults.bool(forKey: "locked") && Date() < endsAt }

    /// وقت آخر تشغيل للجهاز من النظام (kern.boottime). ما بيتأثر بنوم الشاشة.
    static var bootTime: Double {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return 0 }
        return Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000
    }

    /// الآيفون ما بيبلّغ التطبيق وقت الإطفاء، بس بنقدر نكتشف بعدين إنه الجهاز انعاد تشغيله
    /// وقت الامتحان (إعادة التشغيل بتلغي الحجز). بنبلّغ المراقب مرة وحدة.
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

    /// القفل مطبّق فعلاً (مش بس مطلوب): وضع الامتحان من Apple شغّال، أو الوصول الموجّه مفعّل،
    /// أو درع Screen Time مطبّق. غير هيك الطالب يقدر يطلع من التطبيق، فما منحكي للمراقب «مقفول».
    private var enforced: Bool {
        guard isActive else { return false }
        if assessment?.isActive == true { return true }
        if UIAccessibility.isGuidedAccessEnabled { return true }
        if defaults.bool(forKey: "shieldOn") && AuthorizationCenter.shared.authorizationStatus == .approved { return true }
        // وضع المراقبة: «تمام» طول ما نزاهة قدام الطالب، أو الشاشة مطفية، أو لسا عم نتأكد شو صار.
        if appActive || !screenOn { return true }
        if leftAt != nil && !exitFlagged { return true }
        return false
    }
    private var battery: Int {
        let l = UIDevice.current.batteryLevel
        return l < 0 ? -1 : Int(l * 100)
    }

    private func addEvent(_ type: String, _ detail: [String: Any] = [:]) {
        var ev = defaults.array(forKey: "events") ?? []
        ev.append(["type": type, "at": Int64(Date().timeIntervalSince1970 * 1000), "battery": battery, "detail": detail])
        if ev.count > 100 { ev.removeFirst(ev.count - 100) }
        defaults.set(ev, forKey: "events")
    }

    // MARK: - القفل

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
            addEvent("lock_started")
            defaults.set(NazahaLock.bootTime, forKey: "bootTime")
        }

        var ok = true
        // 1) درع Screen Time على كل التطبيقات والمواقع
        if AuthorizationCenter.shared.authorizationStatus == .approved {
            let store = ManagedSettingsStore(named: NazahaLock.storeName)
            store.shield.applicationCategories = .all()
            store.shield.webDomainCategories = .all()
            store.application.denyAppRemoval = true
            defaults.set(true, forKey: "shieldOn")
            scheduleUnlock(at: endsAt)
        } else {
            ok = false
        }
        // بدون Screen Time: وضع المراقبة (أي خروج بينكشف)، فما منعتبره فشل
        ok = true
        // التطبيق بيضل شغّال بالخلفية طول الامتحان: هيك بيكشف الخروج وبيرن الجرس حتى والطالب برا التطبيق
        keepAlive(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + endsAt.timeIntervalSinceNow + 2) { [weak self] in
            guard let self = self, !self.isActive else { return }
            self.keepAlive(false)
        }
        // 2) وضع الامتحان الرسمي
        beginAssessment()
        return ok
    }

    /// DeviceActivity يحتاج نافذة 15 دقيقة على الأقل، فنبدأ النافذة قبل الآن عند الحاجة.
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
        ManagedSettingsStore(named: NazahaLock.storeName).clearAllSettings()
        DeviceActivityCenter().stopMonitoring([NazahaLock.activityName])
        if let s = assessment, s.isActive { s.end() }
        assessment = nil
        keepAlive(false)
    }

    // MARK: - الجرس والبقاء شغّال بالخلفية

    private var keepPlayer: AVAudioPlayer?
    private var alarmPlayer: AVAudioPlayer?
    private var audioObserver: NSObjectProtocol?

    /// ملف صوت WAV بالذاكرة (بدون أي ملف مرفق). tone = nil يعني صمت.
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

    /// جرس: ثلاث رنّات قوية بنغمتين.
    private static let bell: Data = wav(seconds: 1.8) { t in
        let slot = t.truncatingRemainder(dividingBy: 0.6)
        if slot > 0.42 { return 0 }
        let f = slot < 0.21 ? 1568.0 : 1175.0
        let fade = min(1, slot / 0.01) * min(1, (0.42 - slot) / 0.03)
        return 0.95 * fade * (sin(2 * .pi * f * t) * 0.7 + sin(2 * .pi * f * 2 * t) * 0.3)
    }

    /// صوت صامت بيتكرر: بيخلّي iOS ما يوقّف التطبيق بالخلفية طول الامتحان.
    private func keepAlive(_ on: Bool) {
        let session = AVAudioSession.sharedInstance()
        if on {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            if keepPlayer?.isPlaying == true { return }
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
            keepPlayer = try? AVAudioPlayer(data: NazahaLock.wav(seconds: 2, tone: nil))
            keepPlayer?.numberOfLoops = -1
            keepPlayer?.volume = 0
            keepPlayer?.play()
            if audioObserver == nil {
                // مكالمة أو منبّه قطع الصوت: بنرجّع نشغّله أول ما يخلص
                audioObserver = NotificationCenter.default.addObserver(
                    forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
                ) { [weak self] note in
                    guard let self = self, self.keepPlayer != nil,
                          let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
                    try? AVAudioSession.sharedInstance().setActive(true)
                    self.keepPlayer?.play()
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

    /// جرس قوي بيشتغل حتى والجوال على الصامت (فئة playback بتتجاوز زر الصامت). الصوت على قد علوّ صوت الجوال.
    private func ring(_ sound: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        // الصوت المختار من ملفات التطبيق (assets/sounds). إذا ما انلقى: جرس مولّد بالكود
        let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(sound).wav")
        if let path = Bundle.main.path(forResource: key, ofType: nil),
           let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) {
            alarmPlayer = p
        } else {
            alarmPlayer = try? AVAudioPlayer(data: NazahaLock.bell)
        }
        alarmPlayer?.volume = 1
        alarmPlayer?.play()
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    private func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.threadIdentifier = "nazaha-alerts"
        // بدون صوت للإشعار نفسه: الجرس بيشتغل من التطبيق، فما بنسمع صوتين فوق بعض
        if #available(iOS 15.0, *) { c.interruptionLevel = .timeSensitive }
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil), withCompletionHandler: nil)
    }

    // MARK: - AEAssessmentSessionDelegate

    func assessmentSessionDidBegin(_ session: AEAssessmentSession) {}

    func assessmentSession(_ session: AEAssessmentSession, failedToBeginWithError error: Error) {
        // بدون إذن Apple وضع الامتحان ما بيبدأ. إذا القفل مطبّق بطريقة ثانية (الوصول الموجّه أو Screen Time)
        // ما منبلّغ «فشل القفل»، وإلا الطالب بيطلع أحمر عند المراقب وهو مقفول فعلاً.
        assessment = nil
        if !enforced { addEvent("lock_failed", ["reason": "aac", "error": error.localizedDescription]) }
    }

    func assessmentSession(_ session: AEAssessmentSession, wasInterruptedWithError error: Error) {
        // مثلاً محاولة إنهاء الوضع بطريقة غير مسموحة
        addEvent("exit_attempt", ["kind": "aac_interrupted"])
        session.end()
        assessment = nil
        if isActive { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.beginAssessment() } }
    }

    func assessmentSessionDidEnd(_ session: AEAssessmentSession) {
        if isActive {
            // انتهى الوضع والامتحان ما زال جارياً → نعيده
            assessment = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.beginAssessment() }
        }
    }

    // MARK: - الشاشة + نبض سريع قبل أن يُعلّق النظام التطبيق

    @objc private func screenOff() {
        screenOn = false
        guard isActive else { return }
        addEvent("screen_off")
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(task) }
        heartbeat(status: "screen_off") { UIApplication.shared.endBackgroundTask(task) }
    }

    @objc private func screenOnNotif() {
        screenOn = true
        guard isActive else { return }
        addEvent("screen_on")
        // القاعدة: الشاشة بتضل مطفأة طول الامتحان. فتح قفل الجوال بينحسب محاولة غش وبيوصل للمراقب فوراً
        sendEventNow("screen_opened", ["kind": "unlocked"]) {}
        // نبلّغ فوراً إنه الجهاز انفتح، حتى ما يضل الطالب ظاهر «نايم» عند المراقب
        runInBackground(seconds: 10) { done in self.heartbeat(status: "screen_on", done: done) }
        // فتح الجوال وما رجع لنزاهة (دخل على تطبيق ثاني من شاشة القفل): بنراقبها كخروج
        if !appActive && !hardLocked { beginAway() }
    }

    /// الطالب طلع من التطبيق (أو طفّى الشاشة). نبلّغ فوراً بحالة «background»:
    /// إذا كانت الشاشة عم تنطفي، بيوصل بعدها «screen_off» وبتصير الحالة «نايم».
    /// غير هيك بيظهر أحمر عند المراقب بعد 30 ثانية.
    @objc private func didEnterBackground() {
        guard isActive else { return }
        runInBackground(seconds: 20) { done in self.heartbeat(status: "background", done: done) }
    }

    // MARK: - وضع المراقبة: كشف الخروج من التطبيق

    @objc private func willResignActive() {
        appActive = false
        guard isActive, !hardLocked else { return }
        beginAway()
    }

    /// بنستنى لحد 11 ثانية عشان نفرّق بين «طفّى الشاشة» (مسموح) و«طلع لتطبيق ثاني».
    private func beginAway() {
        leftAt = Date()
        exitFlagged = false
        awayToken += 1
        let token = awayToken
        runInBackground(seconds: 3) { done in self.pollAway(token, done) }
    }

    private func pollAway(_ token: Int, _ done: @escaping () -> Void) {
        guard token == awayToken, let left = leftAt, isActive else { done(); return }
        if appActive { done(); return }
        if !screenOn || !UIApplication.shared.isProtectedDataAvailable {
            leftAt = nil // الشاشة انقفلت: «نايم»، مش خروج
            done(); return
        }
        if Date().timeIntervalSince(left) >= 11 {
            exitFlagged = true
            // طلع من التطبيق: جواله بيرن دغري (حتى على الصامت) وبيطلع له إشعار يرجع
            if defaults.bool(forKey: "examRunning") {
                ring("student_bell")
                notify(title: "ارجع لنزاهة الآن", body: "طلعت من التطبيق وقت الامتحان، وتسجّل خروجك عند المراقب.")
            }
            sendEventNow("exit_attempt", ["kind": "left_app"]) {
                self.heartbeat(status: "background", done: done)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.pollAway(token, done) }
    }

    @objc private func didBecomeActive() {
        let left = leftAt
        let flagged = exitFlagged
        appActive = true
        leftAt = nil
        exitFlagged = false
        awayToken += 1
        guard isActive else { return }
        if let l = left, !flagged, !hardLocked {
            let away = Date().timeIntervalSince(l)
            // أقل من ثانيتين: لمسة بالغلط (سحب الإشعارات ورجّعها). أكثر: طلع ورجع.
            if away >= 2 {
                sendEventNow("exit_attempt", ["kind": "left_and_returned", "away_s": Int(away)]) {}
            }
        }
        runInBackground(seconds: 3) { done in self.heartbeat(status: "locked", done: done) }
    }

    /// بيبعث الحدث للسيرفر فوراً من الكود الأصلي (التطبيق ممكن يكون بالخلفية). إذا فشل، بينحفظ للإرسال لاحقاً.
    private func sendEventNow(_ type: String, _ detail: [String: Any], _ done: @escaping () -> Void) {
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
                if err != nil || code >= 500 || code == 0 { self.addEvent(type, detail) }
                done()
            }
        }.resume()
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

    /// يشغّل مهمة قصيرة حتى لو التطبيق راح للخلفية، ويبقيها مفتوحة بحد أقصى [seconds].
    private func runInBackground(seconds: Double, _ work: @escaping (@escaping () -> Void) -> Void) {
        var task: UIBackgroundTaskIdentifier = .invalid
        var finished = false
        let finish = {
            DispatchQueue.main.async {
                guard !finished else { return }
                finished = true
                UIApplication.shared.endBackgroundTask(task)
            }
        }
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

/// تخزين رمز الدخول بالـ Keychain: مشفّر، متاح بعد أول فتح للجهاز (للنبض بالخلفية)،
/// ومربوط بهذا الجهاز فقط فلا ينسخ لجهاز ثاني من النسخة الاحتياطية.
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
