package jo.nazaha

import android.annotation.TargetApi
import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService

/**
 * أثناء الامتحان: أي مكالمة جاية بتنرفض لحالها (اللي بيرن بيلاقي الخط سكّر)،
 * وما بيطلع إشعار عند الطالب. خارج الامتحان ما بتعمل إشي.
 * ما بتقرأ رقم المتصل ولا بتحفظه.
 * بتشتغل بس إذا الطالب وافق إنه نزاهة يكون «تطبيق فحص المكالمات» (Android 10 وأحدث).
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
