package com.microfgastos.microfgastos

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput

/**
 * Recibe la respuesta directa desde la notificación (igual que responder un WhatsApp)
 * cuando Nequi confirma un envío sin incluir el valor en pesos.
 * No abre MicrofGastos ni pide huella: guarda el evento al instante en la cola local.
 */
class QuickReplyBankReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "MicrofGastosReply"
        const val KEY_TEXT_REPLY = "key_bank_quick_reply"
        const val EXTRA_BANK_ID = "extra_reply_bank_id"
        const val EXTRA_MOVEMENT_TYPE = "extra_reply_movement_type"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val remoteInput = RemoteInput.getResultsFromIntent(intent) ?: return
        val replyText = remoteInput.getCharSequence(KEY_TEXT_REPLY)?.toString()?.trim().orEmpty()
        if (replyText.isEmpty()) return

        val bankId = intent.getStringExtra(EXTRA_BANK_ID) ?: "nequi"
        val movementType = intent.getStringExtra(EXTRA_MOVEMENT_TYPE) ?: "expense"

        val pkg = when (bankId) {
            "bancolombia" -> "com.bancolombia.personas.superapp"
            "daviplata" -> "com.davivienda.daviplataapp"
            "nu" -> "com.nu.production"
            "lulo" -> "com.lulobank.app"
            else -> "com.nequi.MobileApp"
        }
        val bankLabel = when (bankId) {
            "bancolombia" -> "Bancolombia"
            "daviplata" -> "Daviplata"
            "nu" -> "Nu"
            "lulo" -> "Lulo"
            else -> "Nequi"
        }

        val event = PendingBankEventStore.enqueue(
            context = context.applicationContext,
            packageName = pkg,
            title = "__QUICK_REPLY__:$bankId:$movementType",
            body = replyText,
            timestampMs = System.currentTimeMillis(),
        )
        LiveBankEventBus.notifyNewEvent(event)
        Log.i(TAG, "Queued quick reply for $bankId ($movementType): len=${replyText.length}")

        // Reemplazar la notificación con confirmación breve que se auto-cierra en 2.5s.
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val confirm = NotificationCompat.Builder(
            context,
            BankNotificationListenerService.QUICK_CHANNEL_ID
        )
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("✓ Registrado en $bankLabel")
            .setContentText(replyText)
            .setSilent(true)
            .setAutoCancel(true)
            .setTimeoutAfter(2500L)
            .build()

        nm.notify(BankNotificationListenerService.QUICK_NOTIF_ID, confirm)
    }
}
