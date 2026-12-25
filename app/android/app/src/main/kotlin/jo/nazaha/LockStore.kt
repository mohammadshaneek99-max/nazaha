package jo.nazaha

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/**
 * Lock state lives in device-protected storage so the boot receiver can read it
 * before the student unlocks the screen.
 */
class LockStore(private val context: Context) {
    private val prefs: SharedPreferences =
        context.createDeviceProtectedStorageContext().getSharedPreferences("nazaha_lock", Context.MODE_PRIVATE)

    var locked: Boolean
        get() = prefs.getBoolean("locked", false)
        set(v) = prefs.edit().putBoolean("locked", v).apply()

    var endsAtMs: Long
        get() = prefs.getLong("endsAtMs", 0L)
        set(v) = prefs.edit().putLong("endsAtMs", v).apply()

    var title: String
        get() = prefs.getString("title", null) ?: Texts.get(context, R.string.nazaha_exam_fallback_title)
        set(v) = prefs.edit().putString("title", v).apply()

    /** The language picked in the app's menu; null follows the phone. */
    var language: String?
        get() = prefs.getString("language", null)
        set(v) = prefs.edit().putString("language", v).apply()

    var sessionId: String?
        get() = prefs.getString("sessionId", null)
        set(v) = prefs.edit().putString("sessionId", v).apply()

    var bleCode: Int
        get() = prefs.getInt("bleCode", 0)
        set(v) = prefs.edit().putInt("bleCode", v).apply()

    var bleId: Int
        get() = prefs.getInt("bleId", 0)
        set(v) = prefs.edit().putInt("bleId", v).apply()

    var powerApproved: Boolean
        get() = prefs.getBoolean("powerApproved", false)
        set(v) = prefs.edit().putBoolean("powerApproved", v).apply()

    var screenOn: Boolean
        get() = prefs.getBoolean("screenOn", true)
        set(v) = prefs.edit().putBoolean("screenOn", v).apply()

    var prevInterruptionFilter: Int
        get() = prefs.getInt("prevFilter", -1)
        set(v) = prefs.edit().putInt("prevFilter", v).apply()

    /** Boot number of the last reboot reported to the proctor. */
    var reportedBoot: Int
        get() = prefs.getInt("reportedBoot", 0)
        set(v) = prefs.edit().putInt("reportedBoot", v).apply()

    // Credentials for background heartbeats.
    var url: String?
        get() = prefs.getString("url", null)
        set(v) = prefs.edit().putString("url", v).apply()

    var key: String?
        get() = prefs.getString("key", null)
        set(v) = prefs.edit().putString("key", v).apply()

    var token: String?
        get() = prefs.getString("token", null)
        set(v) = prefs.edit().putString("token", v).apply()

    /** The lock is active: switched on and its time has not run out. */
    fun isActive(): Boolean = locked && System.currentTimeMillis() < endsAtMs

    fun startLock(endsAt: Long, t: String, session: String?, code: Int, id: Int) {
        prefs.edit()
            .putBoolean("locked", true)
            .putLong("endsAtMs", endsAt)
            .putString("title", t)
            .putString("sessionId", session)
            .putInt("bleCode", code)
            .putInt("bleId", id)
            .putBoolean("powerApproved", false)
            .apply()
    }

    fun clearLock() {
        prefs.edit().putBoolean("locked", false).putBoolean("powerApproved", false).apply()
    }

    fun clearAuth() {
        prefs.edit().remove("token").apply()
    }

    fun addEvent(type: String, battery: Int?, detail: JSONObject = JSONObject()): Unit = synchronized(QUEUE) {
        val arr = JSONArray(prefs.getString("events", "[]"))
        val e = JSONObject()
            .put("type", type)
            .put("at", System.currentTimeMillis())
            // Lets the server recognise an event that is sent twice.
            .put("detail", detail.put("eid", java.util.UUID.randomUUID().toString()))
        if (battery != null) e.put("battery", battery)
        arr.put(e)
        // Bounded so a long offline exam cannot grow storage without limit.
        // The screen going on and off fills it; a record of leaving the exam must outlive that.
        while (arr.length() > 200) {
            val screen = (0 until arr.length()).firstOrNull { arr.getJSONObject(it).optString("type") in SCREEN_EVENTS }
            arr.remove(screen ?: 0)
        }
        prefs.edit().putString("events", arr.toString()).commit()
    }

    fun peekEvent(): JSONObject? = synchronized(QUEUE) {
        JSONArray(prefs.getString("events", "[]")).optJSONObject(0)
    }

    fun removeEvent(e: JSONObject): Unit = synchronized(QUEUE) {
        val eid = eventId(e)
        val arr = JSONArray(prefs.getString("events", "[]"))
        val left = JSONArray()
        for (i in 0 until arr.length()) {
            val x = arr.getJSONObject(i)
            if (eventId(x) != eid) left.put(x)
        }
        prefs.edit().putString("events", left.toString()).commit()
    }

    private fun eventId(e: JSONObject): String? = e.optJSONObject("detail")?.optString("eid")

    fun drainEvents(): JSONArray = synchronized(QUEUE) {
        val arr = JSONArray(prefs.getString("events", "[]"))
        prefs.edit().putString("events", "[]").commit()
        arr
    }

    private companion object {
        /** One queue shared by the activity, the service and the receivers. */
        val QUEUE = Any()
        private val SCREEN_EVENTS = setOf("screen_on", "screen_off")
    }
}
