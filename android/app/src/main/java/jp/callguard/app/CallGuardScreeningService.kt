package jp.callguard.app

import android.telecom.Call
import android.telecom.CallScreeningService

/**
 * Safe first-stage implementation.
 * Unknown or unverified callers are always allowed. No call is blocked until
 * a verified reputation policy and false-positive review process are shipped.
 */
class CallGuardScreeningService : CallScreeningService() {
    override fun onScreenCall(callDetails: Call.Details) {
        val response = CallResponse.Builder()
            .setDisallowCall(false)
            .setRejectCall(false)
            .setSkipCallLog(false)
            .setSkipNotification(false)
            .build()
        respondToCall(callDetails, response)
    }
}
