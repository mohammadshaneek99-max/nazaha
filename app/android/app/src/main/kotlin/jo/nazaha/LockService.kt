package jo.nazaha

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
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * خدمة مقدّمة تعمل طوال الامتحان حتى والشاشة مطفأة:
 *  - تفعيل «عدم الإزعاج» وقطع الإنترنت عن باقي التطبيقات (VPN محلي)
 *  - نبض كل 10 ثوانٍ للخادم + إعلان بلوتوث لهاتف المراقب
 *  - إنهاء القفل تلقائياً عند انتهاء الوقت أو انتهاء الجلسة من الخادم
 */
class LockService : Service() {
    companion object {
        private const val CHANNEL = "nazaha_exam"
        private const val NOTIF_ID = 4242
        private const val TICK_MS = 10_000L

        fun start(ctx: Context) {
            val i = Intent(ctx, LockService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i) else ctx.startService(i)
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
    private var dndApplied = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    store.screenOn = false
                    store.addEvent("screen_off", Util.battery(c))
                    net.post { heartbeat() }
                }
                Intent.ACTION_USER_PRESENT -> {
                    // فتح قفل الجوال وقت الامتحان: ممنوع، وبيوصل للمراقب «فتح جواله»
                    if (store.isActive()) {
                        store.addEvent("screen_opened", Util.battery(c), JSONObject().put("kind", "unlocked"))
                        net.post { heartbeat() }
                    }
                }
                Intent.ACTION_SCREEN_ON -> {
                    store.screenOn = true
                    store.addEvent("screen_on", Util.battery(c))
                    // جوال بدون قفل شاشة: تشغيل الشاشة هو نفسه فتح الجوال
                    val km = c.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
                    if (store.isActive() && !km.isKeyguardSecure) {
                        store.addEvent("screen_opened", Util.battery(c), JSONObject().put("kind", "screen_on_no_lock"))
                    }
                    // عند تشغيل الشاشة تظهر شاشة الامتحان فوق شاشة القفل
                    if (store.isActive()) Util.bringToFront(c)
                }
            }
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!store.isActive()) {
                finishLock()
                return
            }
            updateBeacon()
            net.post { heartbeat() }
            main.postDelayed(this, TICK_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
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
        store.screenOn = true
        applyDnd()
        startVpn()
        val f = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(screenReceiver, f, RECEIVER_NOT_EXPORTED)
        else registerReceiver(screenReceiver, f)
        main.removeCallbacks(tick)
        main.post(tick)
        return START_STICKY
    }

    override fun onDestroy() {
        main.removeCallbacks(tick)
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        beacon?.stop()
        if (!store.isActive()) {
            restoreDnd()
            stopVpn()
        }
        netThread?.quitSafely()
        super.onDestroy()
    }

    private fun finishLock() {
        if (store.locked) {
            store.clearLock()
            store.addEvent("lock_ended", Util.battery(this))
        }
        restoreDnd()
        stopVpn()
        beacon?.stop()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    // ---------------- الإشعار الدائم ----------------
    private fun startAsForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "وضع الامتحان", NotificationManager.IMPORTANCE_LOW))
        }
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
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    // ---------------- عدم الإزعاج ----------------
    private fun applyDnd() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.isNotificationPolicyAccessGranted || dndApplied) return
        try {
            if (store.prevInterruptionFilter == -1) store.prevInterruptionFilter = nm.currentInterruptionFilter
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_NONE)
            dndApplied = true
        } catch (_: Exception) {}
    }

    private fun restoreDnd() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val prev = store.prevInterruptionFilter
        if (prev == -1 || !nm.isNotificationPolicyAccessGranted) return
        try { nm.setInterruptionFilter(prev) } catch (_: Exception) {}
        store.prevInterruptionFilter = -1
        dndApplied = false
    }

    // ---------------- قطع الإنترنت ----------------
    private fun startVpn() {
        if (VpnService.prepare(this) != null) return // لم يمنح الطالب الإذن
        try { startService(Intent(this, BlackholeVpnService::class.java).setAction(BlackholeVpnService.ACTION_START)) } catch (_: Exception) {}
    }

    private fun stopVpn() {
        try { startService(Intent(this, BlackholeVpnService::class.java).setAction(BlackholeVpnService.ACTION_STOP)) } catch (_: Exception) {}
    }

    // ---------------- البلوتوث ----------------
    private fun updateBeacon() {
        if (store.bleCode <= 0 || store.bleId <= 0) return
        if (beacon == null) beacon = NazahaBeacon(this)
        val flags = (if (Util.enforced(this, store)) 1 else 0) or (if (store.screenOn) 2 else 0)
        beacon?.advertise(store.bleCode, store.bleId, Util.battery(this).coerceIn(0, 100), flags)
    }

    private fun parseIso(v: String): Long = try {
        if (v.isEmpty() || v == "null") 0L else java.time.OffsetDateTime.parse(v).toInstant().toEpochMilli()
    } catch (_: Exception) { 0L }

    // ---------------- النبض ----------------
    private fun heartbeat() {
        val url = store.url ?: return
        val key = store.key ?: return
        val token = store.token ?: return
        try {
            val body = JSONObject()
                .put("p_token", token)
                .put("p_battery", Util.battery(this))
                .put("p_status", if (store.screenOn) "locked" else "screen_off")
                .put("p_locked", Util.enforced(this, store))
                .put("p_screen_on", store.screenOn)
            val c = URL("$url/rest/v1/rpc/nz_student_state").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.connectTimeout = 6000
            c.readTimeout = 6000
            c.doOutput = true
            c.setRequestProperty("apikey", key)
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = c.responseCode
            if (code in 200..299) {
                val txt = c.inputStream.bufferedReader().use { it.readText() }
                val res = JSONObject(txt)
                val s = res.optJSONObject("session")
                // الخادم أنهى الجلسة (أو حُذفت) → افتح الجهاز
                val sid = store.sessionId
                val bleOnly = sid == null || sid.startsWith("ble-")
                val myState = res.optJSONObject("me")?.optString("state") ?: ""
                // المراقب طلّع هذا الطالب من الامتحان (سلّم ورقته): بنوقف عنده حتى لو الشاشة مطفأة
                if (!bleOnly && (s == null || s.optString("status") == "ended" || myState == "finished" || myState == "no_device")) {
                    main.post { finishLock() }
                } else if (s != null) {
                    val me = res.optJSONObject("me")
                    if (me != null) {
                        store.powerApproved = me.optBoolean("power_approved", false)
                        val bid = me.optInt("ble_id", 0)
                        if (bid > 0) store.bleId = bid
                    }
                    val code2 = s.optInt("ble_code", 0)
                    if (code2 > 0) store.bleCode = code2
                    // الامتحان بدأ أو تمدّد والتطبيق بالخلفية: نحدّث وقت نهاية القفل من السيرفر
                    if (s.optString("status") == "running") {
                        val end = parseIso(s.optString("ends_at", ""))
                        if (end > System.currentTimeMillis() && kotlin.math.abs(end - store.endsAtMs) > 30_000) store.endsAtMs = end
                    }
                }
            }
            c.disconnect()
        } catch (_: Exception) {
            // بلا إنترنت: البلوتوث يتولى النبض
        }
    }
}
