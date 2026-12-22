package jo.nazaha

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Runs for the whole exam, screen on or off, even if the app is swiped away: heartbeat, queued
 * events, Bluetooth beacon, Do Not Disturb, network block, and releasing the lock at the end.
 */
class LockService : Service() {
    companion object {
        private const val CHANNEL = "nazaha_exam"
        private const val NOTIF_ID = 4242
        private const val QUICK_POWEROFF = "android.intent.action.QUICKBOOT_POWEROFF"
        private const val TICK_MS = 10_000L
        private const val OPEN_CHECK_MS = 8_000L

        @Volatile var running = false
            private set

        fun start(ctx: Context) {
            // Refused while the app is in the background; MainActivity starts it again on resume.
            try { ctx.startForegroundService(Intent(ctx, LockService::class.java)) } catch (_: IllegalStateException) {}
        }

        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, LockService::class.java))
        }
    }

    private lateinit var store: LockStore
    private val main = Handler(Looper.getMainLooper())
    private lateinit var net: Handler
    private var netThread: HandlerThread? = null
    private var beacon: NazahaBeacon? = null
    private var watch: PhoneWatch? = null
    @Volatile private var wake: PowerManager.WakeLock? = null
    private var awakeUntilMs = 0L
    @Volatile private var destroyed = false
    private var serverOffsetMs = 0L
    private var clockKnown = false

    private val beat = Runnable { heartbeat() }

    /** At most one heartbeat waits: offline, each can take longer than the gap between two. */
    private fun sendSoon() {
        net.removeCallbacks(beat)
        net.post(beat)
    }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    store.screenOn = false
                    store.addEvent("screen_off", Util.battery(c))
                    main.removeCallbacks(openCheck)
                    watch?.screenOff()
                    sendSoon()
                }
                Intent.ACTION_USER_PRESENT -> {
                    if (store.isActive()) {
                        store.addEvent("screen_opened", Util.battery(c), JSONObject().put("kind", "unlocked"))
                        sendSoon()
                    }
                }
                Intent.ACTION_SCREEN_ON -> {
                    store.screenOn = true
                    store.addEvent("screen_on", Util.battery(c))
                    watch?.screenOn()
                    main.removeCallbacks(openCheck)
                    main.postDelayed(openCheck, OPEN_CHECK_MS)
                    // Show the exam screen above the keyguard.
                    if (store.isActive()) Util.bringToFront(c)
                }
                // Android 9+ sends the shutdown only to receivers registered at run time.
                Intent.ACTION_SHUTDOWN, QUICK_POWEROFF -> {
                    if (store.isActive()) {
                        store.addEvent("shutdown", Util.battery(c), JSONObject().put("action", i.action))
                        sendSoon()
                    }
                }
            }
        }
    }

    /**
     * A phone without a PIN, or set to lock only after a while, opens without USER_PRESENT. A charger
     * or a notification lights the screen for a moment, so it has to stay open outside Nazaha.
     */
    private val openCheck = Runnable {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (store.isActive() && pm.isInteractive && !km.isKeyguardLocked && !Util.appVisible) {
            store.addEvent("screen_opened", Util.battery(this), JSONObject().put("kind", "no_screen_lock"))
            sendSoon()
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!store.isActive()) {
                finishLock()
                return
            }
            if (awakeUntilMs != store.endsAtMs) keepAwake()
            updateBeacon()
            watch?.tick()
            sendSoon()
            main.postDelayed(this, TICK_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = true
        store = LockStore(this)
        netThread = HandlerThread("nazaha-net").also { it.start() }
        net = Handler(netThread!!.looper)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startAsForeground()
        if (!store.isActive()) {
            finishLock()
            return START_NOT_STICKY
        }
        store.screenOn = (getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive
        Dnd.apply(this, store)
        if (watch == null) watch = PhoneWatch(this, main) { type, detail ->
            store.addEvent(type, Util.battery(this), detail)
            sendSoon()
        }
        watch?.start()
        startVpn()
        val f = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_SHUTDOWN)
            addAction(QUICK_POWEROFF)
        }
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(screenReceiver, f, RECEIVER_NOT_EXPORTED)
        else registerReceiver(screenReceiver, f)
        main.removeCallbacks(tick)
        main.post(tick)
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        destroyed = true
        main.removeCallbacks(tick)
        main.removeCallbacks(openCheck)
        watch?.stop()
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        beacon?.stop()
        if (!store.isActive()) {
            Dnd.restore(this, store)
            stopVpn()
        }
        // Released after the last events have been sent, or the phone would fall asleep first.
        net.post { releaseWake() }
        netThread?.quitSafely()
        super.onDestroy()
    }

    private fun finishLock() {
        if (store.locked) {
            store.clearLock()
            store.addEvent("lock_ended", Util.battery(this))
        }
        net.post { flushEvents() }
        Dnd.restore(this, store)
        stopVpn()
        beacon?.stop()
        watch?.stop()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startAsForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "وضع الامتحان", NotificationManager.IMPORTANCE_LOW))
        val pi = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val n: Notification = Notification.Builder(this, CHANNEL)
            .setContentTitle("وضع الامتحان مفعّل")
            .setContentText(store.title)
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            .setOngoing(true)
            .setContentIntent(pi)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            else startForeground(NOTIF_ID, n)
        } catch (_: IllegalStateException) {
            // Android 12+ can refuse this when the system itself restarts the service in the background.
        }
    }

    /** With the screen off the processor sleeps, and reports would stop. Never held past the exam. */
    private fun keepAwake() {
        releaseWake()
        awakeUntilMs = store.endsAtMs
        val left = store.endsAtMs - System.currentTimeMillis() + 60_000
        wake = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "nazaha:exam")
            .also { it.setReferenceCounted(false); it.acquire(left.coerceIn(60_000, 10 * 3_600_000L)) }
    }

    private fun releaseWake() {
        try { wake?.takeIf { it.isHeld }?.release() } catch (_: Exception) {}
        wake = null
    }

    private fun startVpn() {
        if (VpnService.prepare(this) != null) return
        try { startService(Intent(this, BlackholeVpnService::class.java).setAction(BlackholeVpnService.ACTION_START)) } catch (_: Exception) {}
    }

    private fun stopVpn() {
        try { startService(Intent(this, BlackholeVpnService::class.java).setAction(BlackholeVpnService.ACTION_STOP)) } catch (_: Exception) {}
    }

    private fun updateBeacon() {
        if (store.bleCode <= 0 || store.bleId <= 0) return
        if (beacon == null) beacon = NazahaBeacon(this)
        val flags = (if (Util.enforced(this, store)) 1 else 0) or (if (store.screenOn) 2 else 0)
        beacon?.advertise(store.bleCode, store.bleId, Util.battery(this).coerceIn(0, 100), flags)
    }

    private fun parseIso(v: String): Long = try {
        if (v.isEmpty() || v == "null") 0L else java.time.OffsetDateTime.parse(v).toInstant().toEpochMilli()
    } catch (_: Exception) { 0L }

    private fun post(fn: String, body: JSONObject): Pair<Int, String>? {
        val url = store.url ?: return null
        val key = store.key ?: return null
        return try {
            val c = URL("$url/rest/v1/rpc/$fn").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.connectTimeout = 6000
            c.readTimeout = 6000
            c.doOutput = true
            c.setRequestProperty("apikey", key)
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = c.responseCode
            val text = (if (code in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            c.disconnect()
            code to text
        } catch (_: Exception) {
            null
        }
    }

    /** Oldest first. The app may send the same event at the same moment; the server keeps one copy by its id. */
    private fun flushEvents() {
        val token = store.token ?: return
        while (true) {
            val e = store.peekEvent() ?: return
            val at = java.time.Instant.ofEpochMilli(e.optLong("at") + serverOffsetMs).toString()
            val body = JSONObject().put("p_token", token).put("p_type", e.optString("type"))
                .put("p_detail", e.optJSONObject("detail") ?: JSONObject()).put("p_at", at)
            if (e.has("battery")) body.put("p_battery", e.optInt("battery"))
            val r = post("nz_student_event", body) ?: return
            if (r.first !in 200..299 && !r.second.contains("NZ_")) return // server trouble: try again later
            store.removeEvent(e)
        }
    }

    private fun heartbeat() {
        val token = store.token ?: return
        // A phone set to the wrong time would file its events under another exam.
        if (clockKnown) flushEvents()
        try {
            val body = JSONObject()
                .put("p_token", token)
                .put("p_battery", Util.battery(this))
                .put("p_status", if (store.screenOn) "locked" else "screen_off")
                .put("p_locked", Util.enforced(this, store))
                .put("p_screen_on", store.screenOn)
            val (code, txt) = post("nz_student_state", body) ?: return // offline: the Bluetooth beacon carries liveness instead
            if (code in 200..299) {
                val res = JSONObject(txt)
                val server = parseIso(res.optString("server_now", ""))
                if (server > 0) {
                    serverOffsetMs = server - System.currentTimeMillis()
                    if (!clockKnown) {
                        clockKnown = true
                        flushEvents()
                    }
                }
                val s = res.optJSONObject("session")
                val sid = store.sessionId
                val bleOnly = sid == null || sid.startsWith("ble-")
                val myState = res.optJSONObject("me")?.optString("state") ?: ""
                // Exam over or deleted, or the proctor finished this student individually.
                if (!bleOnly && (s == null || s.optString("status") == "ended" || myState == "finished" || myState == "no_device")) {
                    main.post { if (!destroyed) finishLock() }
                } else if (s != null) {
                    val me = res.optJSONObject("me")
                    if (me != null) {
                        store.powerApproved = me.optBoolean("power_approved", false)
                        val bid = me.optInt("ble_id", 0)
                        if (bid > 0) store.bleId = bid
                    }
                    val code2 = s.optInt("ble_code", 0)
                    if (code2 > 0) store.bleCode = code2
                    val running = s.optString("status") == "running"
                    if (running != Alerts.running(this)) Alerts.setRunning(this, running)
                    if (running) {
                        // Kept in this phone's clock, which may be set wrong.
                        val end = parseIso(s.optString("ends_at", "")) - serverOffsetMs
                        if (end > System.currentTimeMillis() && kotlin.math.abs(end - store.endsAtMs) > 30_000) {
                            store.endsAtMs = end
                        }
                    }
                }
            }
        } catch (_: Exception) {} // malformed reply: the next tick asks again
    }
}
