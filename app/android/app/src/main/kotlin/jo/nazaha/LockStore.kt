package jo.nazaha

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/**
 * Lock state lives in device-protected storage so the boot receiver can read it
 * before the student unlocks the screen.
 */
class LockStore(context: Context) {
    private val prefs: SharedPreferences =
        context.createDeviceProtectedStorageContext().getSharedPreferences("nazaha_lock", Context.MODE_PRIVATE)

    var locked: Boolean
        get() = prefs.getBoolean("locked", false)
        set(v) = prefs.edit().putBoolean("locked", v).apply()

    var endsAtMs: Long
        get() = prefs.getLong("endsAtMs", 0L)
        set(v) = prefs.edit().putLong("endsAtMs", v).apply()

    var title: String
        get() = prefs.getString("title", "امتحان") ?: "امتحان"
        set(v) = prefs.edit().putString("title", v).apply()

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

    @Synchronized
    fun addEvent(type: String, battery: Int?, detail: JSONObject = JSONObject()) {
        val arr = JSONArray(prefs.getString("events", "[]"))
        val e = JSONObject()
            .put("type", type)
            .put("at", System.currentTimeMillis())
            .put("detail", detail)
        if (battery != null) e.put("battery", battery)
        arr.put(e)
        // Bounded so a long offline exam cannot grow storage without limit.
        val trimmed = JSONArray()
        val start = if (arr.length() > 100) arr.length() - 100 else 0
        for (i in start until arr.length()) trimmed.put(arr.get(i))
        prefs.edit().putString("events", trimmed.toString()).commit()
    }

    @Synchronized
    fun drainEvents(): JSONArray {
        val arr = JSONArray(prefs.getString("events", "[]"))
        prefs.edit().putString("events", "[]").commit()
        return arr
    }
}
