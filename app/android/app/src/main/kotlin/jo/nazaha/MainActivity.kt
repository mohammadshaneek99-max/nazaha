package jo.nazaha

import android.app.KeyguardManager
import android.app.NotificationManager
import android.app.admin.DevicePolicyManager
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private lateinit var store: LockStore
    private var lastLeaveEvent = 0L
    private var lastPermAsk = 0L
    private var windowLocked = false
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = LockStore(this)
        if (!store.isActive()) Dnd.restore(this, store)
        applyLockWindow()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        store = LockStore(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nazaha/lock").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "configure" -> {
                        store.url = call.argument<String>("url")
                        store.key = call.argument<String>("key")
                        store.token = call.argument<String>("token")
                        result.success(null)
                    }
                    "clear" -> { store.clearAuth(); result.success(null) }
                    "permissions" -> result.success(permissions())
                    "request" -> { request(call.argument<String>("kind") ?: ""); result.success(true) }
                    "startLock" -> result.success(startLock(
                        (call.argument<Number>("endsAtMs") ?: 0).toLong(),
                        call.argument<String>("title") ?: "امتحان",
                        call.argument<String>("sessionId"),
                        call.argument<Int>("bleCode") ?: 0,
                        call.argument<Int>("bleId") ?: 0,
                    ))
                    "stopLock" -> { stopLock(); result.success(null) }
                    "setPowerApproved" -> {
                        store.powerApproved = call.argument<Boolean>("value") == true
                        result.success(null)
                    }
                    "state" -> {
                        // Time can run out with this screen open; unpin it without waiting for a resume.
                        if (windowLocked && !store.isActive()) applyLockWindow()
                        result.success(mapOf(
                            "locked" to store.isActive(),
                            "enforced" to Util.enforced(this, store),
                            "endsAtMs" to if (store.isActive()) store.endsAtMs else null,
                            "title" to store.title,
                            "sessionId" to store.sessionId,
                            "screenOn" to store.screenOn,
                        ))
                    }
                    "drainEvents" -> {
                        val arr = store.drainEvents()
                        val list = ArrayList<Map<String, Any?>>()
                        for (i in 0 until arr.length()) list.add(jsonToMap(arr.getJSONObject(i)))
                        result.success(list)
                    }
                    "keepAlive" -> result.success(null) // iOS only
                    "setRunning" -> { Alerts.setRunning(this, call.argument<Boolean>("value") == true); result.success(null) }
                    "ring" -> {
                        Alerts.ring(this, call.argument<String>("sound") ?: "doctor_chime",
                            quiet = call.argument<Boolean>("quiet") == true, network = call.argument<Boolean>("network") == true)
                        result.success(null)
                    }
                    "notify" -> { Alerts.notify(this, call.argument<String>("title") ?: "نزاهة", call.argument<String>("body") ?: ""); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("NZ_NATIVE", e.message, null)
            }
        }
    }

    private fun permissions(): Map<String, Boolean> {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val dpm = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return mapOf(
            "accessibility" to Util.accessibilityEnabled(this),
            "overlay" to Settings.canDrawOverlays(this),
            "dnd" to nm.isNotificationPolicyAccessGranted,
            "vpn" to (VpnService.prepare(this) == null),
            "device_admin" to dpm.isAdminActive(ComponentName(this, NazahaAdminReceiver::class.java)),
            "battery" to pm.isIgnoringBatteryOptimizations(packageName),
            "calls" to callScreeningHeld(),
        )
    }

    /** Nazaha as the call-screening app, to reject calls during the exam. Not available before Android 10. */
    private fun callScreeningHeld(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val rm = getSystemService(RoleManager::class.java) ?: return true
        return !rm.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) || rm.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)
    }

    private fun request(kind: String) {
        // Plain runtime prompts: Bluetooth for the student beacon, notifications for alerts.
        if (kind == "bluetooth" || kind == "notifications") {
            // One combined request: Android drops a second request while the first dialog is showing.
            val now = System.currentTimeMillis()
            if (now - lastPermAsk < 3_000) return
            lastPermAsk = now
            val perms = mutableListOf<String>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                perms += android.Manifest.permission.BLUETOOTH_ADVERTISE
                perms += android.Manifest.permission.BLUETOOTH_SCAN
                perms += android.Manifest.permission.BLUETOOTH_CONNECT
            }
            if (Build.VERSION.SDK_INT >= 33) perms += android.Manifest.permission.POST_NOTIFICATIONS
            val missing = perms.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
            if (missing.isNotEmpty()) requestPermissions(missing.toTypedArray(), 4721)
            return
        }
        val pkg = Uri.parse("package:$packageName")
        val intent: Intent? = when (kind) {
            "accessibility" -> Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            "overlay" -> Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkg)
            "dnd" -> Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
            "vpn" -> VpnService.prepare(this)
            "device_admin" -> Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, ComponentName(this@MainActivity, NazahaAdminReceiver::class.java))
                putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "يمنع حذف تطبيق نزاهة أثناء الامتحان فقط.")
            }
            "battery" -> Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg)
            "calls" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                getSystemService(RoleManager::class.java)?.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING)
            else null
            else -> null
        }
        if (intent != null) {
            try {
                if (kind == "vpn" || kind == "device_admin" || kind == "calls") startActivityForResult(intent, 4711) else startActivity(intent)
            } catch (_: Exception) {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
            }
        }
    }

    private fun startLock(endsAt: Long, title: String, sessionId: String?, bleCode: Int, bleId: Int): Boolean {
        if (endsAt <= System.currentTimeMillis()) return false
        val wasActive = store.isActive() && store.sessionId == sessionId
        store.startLock(endsAt, title, sessionId, bleCode, bleId)
        if (!wasActive) {
            Alerts.setRunning(this, false) // may be left over from the previous exam
            store.addEvent("lock_started", Util.battery(this))
        }
        LockService.start(this)
        applyLockWindow()
        // Enforcement relies on the accessibility guard; without it the app runs in monitor mode.
        return Util.accessibilityEnabled(this)
    }

    private fun stopLock() {
        if (store.locked) store.addEvent("lock_ended", Util.battery(this))
        store.clearLock()
        LockService.stop(this)
        applyLockWindow()
    }

    /** During the lock: show the app above the keyguard and pin it (screen pinning) as an extra layer. */
    private fun applyLockWindow() {
        val active = store.isActive()
        windowLocked = active
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(active)
        } else {
            @Suppress("DEPRECATION")
            if (active) window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
            else window.clearFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
        if (active) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            try { startLockTask() } catch (_: Exception) {}
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            try { stopLockTask() } catch (_: Exception) {}
        }
    }

    override fun onResume() {
        super.onResume()
        applyLockWindow()
        // A force stop or a battery saver ends the service, and nothing else brings it back.
        if (store.isActive() && !LockService.running) LockService.start(this)
    }

    /** Another window on top while Nazaha stays visible behind it: a pop-up app or a split screen. */
    private val covered = Runnable {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        val km = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
        if (store.isActive() && Alerts.running(this) && Util.appVisible && pm.isInteractive && !km.isKeyguardLocked) {
            store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("kind", "window_on_top"))
            Alerts.studentLeft(this)
        }
    }

    override fun onTopResumedActivityChanged(isTopResumedActivity: Boolean) {
        super.onTopResumedActivityChanged(isTopResumedActivity)
        main.removeCallbacks(covered)
        if (!isTopResumedActivity) main.postDelayed(covered, 3_000)
    }

    override fun onDestroy() {
        main.removeCallbacks(covered)
        super.onDestroy()
    }

    override fun onStart() {
        super.onStart()
        Util.appVisible = true
    }

    override fun onStop() {
        super.onStop()
        Util.appVisible = false
        // Monitor mode: leaving with the screen still on is an exit, not a screen-off.
        if (store.isActive() && !Util.accessibilityEnabled(this)) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            if (pm.isInteractive) {
                val now = System.currentTimeMillis()
                if (now - lastLeaveEvent > 5_000) {
                    lastLeaveEvent = now
                    store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("kind", "left_app"))
                    Alerts.studentLeft(this)
                }
                Util.bringToFront(this)
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // The guard brings the app back; log at most one attempt per 20 s.
        if (store.isActive()) {
            val now = System.currentTimeMillis()
            if (now - lastLeaveEvent > 20_000) {
                lastLeaveEvent = now
                store.addEvent("exit_attempt", Util.battery(this), JSONObject().put("via", "home"))
                Alerts.studentLeft(this)
            }
            Util.bringToFront(this)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (store.isActive()) return
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    private fun jsonToMap(o: JSONObject): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        val it = o.keys()
        while (it.hasNext()) {
            val k = it.next()
            val v = o.get(k)
            m[k] = when (v) {
                is JSONObject -> jsonToMap(v)
                JSONObject.NULL -> null
                else -> v
            }
        }
        return m
    }
}
