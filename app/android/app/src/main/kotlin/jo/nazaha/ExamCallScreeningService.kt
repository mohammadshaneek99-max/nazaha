package jo.nazaha

import android.annotation.TargetApi
import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService

/**
 * Rejects incoming calls silently during an exam. Inactive otherwise; the caller's
 * number is never read or stored. Requires the student to make Nazaha the call
 * screening app (Android 10+).
 */
@TargetApi(Build.VERSION_CODES.Q)
class ExamCallScreeningService : CallScreeningService() {
    override fun onScreenCall(callDetails: Call.Details) {
        val store = LockStore(this)
        val incoming = callDetails.callDirection == Call.Details.DIRECTION_INCOMING
        val block = incoming && store.isActive() && !store.powerApproved
        val response = CallResponse.Builder()
        if (block) {
            response
                .setDisallowCall(true)
                .setRejectCall(true)
                .setSkipNotification(true)
                .setSkipCallLog(false)
        }
        respondToCall(callDetails, response.build())
    }
}
