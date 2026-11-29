package com.example.biconcept

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.CallLog
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat

class CallerIdReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        if (!CallerIdStore.isEnabled(context)) {
            CallerIdOverlay.hide(context)
            return
        }
        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE)
        if (state != TelephonyManager.EXTRA_STATE_RINGING) {
            CallerIdOverlay.hide(context)
            CallerIdNotifier.cancel(context)
            return
        }
        @Suppress("DEPRECATION")
        val incoming = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
        announceIfClient(context, incoming)
        if (incoming.isNullOrBlank()) {
            Handler(Looper.getMainLooper()).postDelayed({
                announceIfClient(context, latestIncomingNumber(context))
            }, 700)
        }
    }

    private fun announceIfClient(context: Context, number: String?) {
        val hit = CallerIdStore.lookup(context, number) ?: return
        CallerIdOverlay.show(context, hit)
        CallerIdNotifier.show(context, hit)
    }

    private fun latestIncomingNumber(context: Context): String? {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALL_LOG) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return null
        }
        return try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.TYPE, CallLog.Calls.DATE),
                null,
                null,
                "${CallLog.Calls.DATE} DESC",
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return null
                val type = cursor.getInt(cursor.getColumnIndexOrThrow(CallLog.Calls.TYPE))
                if (type != CallLog.Calls.INCOMING_TYPE && type != CallLog.Calls.MISSED_TYPE) {
                    return null
                }
                cursor.getString(cursor.getColumnIndexOrThrow(CallLog.Calls.NUMBER))
            }
        } catch (_: Exception) {
            null
        }
    }
}
