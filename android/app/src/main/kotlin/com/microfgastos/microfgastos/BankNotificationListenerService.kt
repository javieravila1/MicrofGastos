package com.microfgastos.microfgastos

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat
import java.text.Normalizer

/**
 * Servicio nativo del sistema Android que escucha ÚNICAMENTE notificaciones
 * de las billeteras/bancos habilitados por el usuario (por defecto Nequi).
 *
 * No consume red ni accede a claves bancarias. Funciona en segundo plano
 * incluso cuando MicrofGastos no está abierto.
 */
class BankNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val TAG = "MicrofGastosBank"
        private const val ACTIVE_SCAN_WINDOW_MS = 30 * 60 * 1000L
        const val QUICK_CHANNEL_ID = "microfgastos_quick_capture"
        const val QUICK_NOTIF_ID = 4109

        @Volatile
        var isConnected: Boolean = false
            private set

        @Volatile
        var lastConnectedAtMs: Long = 0L
            private set

        @Volatile
        private var lastQuickPromptAtMs: Long = 0L

        fun cancelQuickPromptNotification(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(QUICK_NOTIF_ID)
            } catch (_: Throwable) {
            }
        }

        /**
         * Lanza una notificación con respuesta directa tipo WhatsApp (RemoteInput)
         * para anotar el monto en 2 segundos sin abrir MicrofGastos.
         */
        fun showNoAmountQuickPrompt(
            context: Context,
            bankId: String,
            movementType: String,
            bypassCooldown: Boolean = false,
        ): Boolean {
            val now = System.currentTimeMillis()
            if (!bypassCooldown && now - lastQuickPromptAtMs < 15_000L) return false

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) return false
            }

            val bankLabel = when (bankId) {
                "bancolombia" -> "Bancolombia"
                "daviplata" -> "Daviplata"
                "nu" -> "Nu"
                "lulo" -> "Lulo"
                else -> "Nequi"
            }

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    QUICK_CHANNEL_ID,
                    "Registro rápido bancario",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Permite responder el monto directo en la notificación cuando Nequi no lo incluye"
                }
                nm.createNotificationChannel(channel)
            }

            // Toque en el cuerpo: abre el editor rápido como alternativa.
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(MainActivity.EXTRA_QUICK_BANK_ID, bankId)
                putExtra(MainActivity.EXTRA_QUICK_BANK_TYPE, movementType)
            }
            val openFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            val openPendingIntent = PendingIntent.getActivity(context, QUICK_NOTIF_ID, openIntent, openFlags)

            // Acción de respuesta directa (RemoteInput) sin abrir la app.
            val remoteInput = RemoteInput.Builder(QuickReplyBankReceiver.KEY_TEXT_REPLY)
                .setLabel("Ej: 25 mil a Juan  o  15000")
                .build()

            val replyIntent = Intent(context, QuickReplyBankReceiver::class.java).apply {
                putExtra(QuickReplyBankReceiver.EXTRA_BANK_ID, bankId)
                putExtra(QuickReplyBankReceiver.EXTRA_MOVEMENT_TYPE, movementType)
            }
            val replyFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val replyPendingIntent = PendingIntent.getBroadcast(
                context,
                QUICK_NOTIF_ID + 1,
                replyIntent,
                replyFlags
            )

            val replyAction = NotificationCompat.Action.Builder(
                R.mipmap.ic_launcher,
                "Anotar monto",
                replyPendingIntent
            )
                .addRemoteInput(remoteInput)
                .setAllowGeneratedReplies(false)
                .build()

            val notifTitle = if (movementType == "income") {
                "Ingreso en $bankLabel · ¿Cuánto recibiste?"
            } else {
                "Envío en $bankLabel · ¿Cuánto enviaste?"
            }
            val notifBody = "Responde aquí mismo (ej: 25 mil a Juan) sin abrir la app."

            val notif = NotificationCompat.Builder(context, QUICK_CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(notifTitle)
                .setContentText(notifBody)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setAutoCancel(true)
                .setContentIntent(openPendingIntent)
                .addAction(replyAction)
                .build()

            nm.notify(QUICK_NOTIF_ID, notif)
            lastQuickPromptAtMs = now
            Log.i(TAG, "Posted direct-reply quick prompt for $bankId ($movementType)")
            return true
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        lastConnectedAtMs = System.currentTimeMillis()
        Log.i(TAG, "NotificationListener connected")
        scanRecentActiveNotifications()
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        isConnected = false
        Log.w(TAG, "NotificationListener disconnected; requesting rebind")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                requestRebind(
                    ComponentName(applicationContext, BankNotificationListenerService::class.java)
                )
            } catch (_: Throwable) {
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        processStatusBarNotification(sbn)
    }

    private fun scanRecentActiveNotifications() {
        try {
            val active = activeNotifications ?: return
            val cutoff = System.currentTimeMillis() - ACTIVE_SCAN_WINDOW_MS
            for (sbn in active) {
                if (sbn != null && sbn.postTime >= cutoff) {
                    processStatusBarNotification(sbn)
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun processStatusBarNotification(sbn: StatusBarNotification) {
        val pkg = sbn.packageName ?: return
        val ctx = applicationContext

        // Salida instantánea (<0.1ms) para cualquier app no financiera.
        if (!PendingBankEventStore.isCaptureEnabled(ctx)) return
        if (!PendingBankEventStore.isPackageAllowed(ctx, pkg)) return

        val notification = sbn.notification ?: return
        val flags = notification.flags

        if ((flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras
        val title = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras?.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val shortText = extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val subText = extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim().orEmpty()
        val textLines = extras?.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim() }
            ?.filter { it.isNotEmpty() }
            .orEmpty()
        val ticker = notification.tickerText?.toString()?.trim().orEmpty()

        // Ignorar resúmenes agrupados vacíos para no duplicar notificaciones hijas.
        if ((flags and Notification.FLAG_GROUP_SUMMARY) != 0 &&
            bigText.isEmpty() &&
            textLines.isEmpty()
        ) {
            return
        }

        val bodyParts = linkedSetOf<String>()
        if (bigText.isNotEmpty()) bodyParts.add(bigText)
        if (shortText.isNotEmpty() && bodyParts.none { it.contains(shortText, ignoreCase = true) }) {
            bodyParts.add(shortText)
        }
        for (line in textLines) {
            if (bodyParts.none { it.contains(line, ignoreCase = true) }) {
                bodyParts.add(line)
            }
        }
        if (subText.isNotEmpty() && bodyParts.none { it.contains(subText, ignoreCase = true) }) {
            bodyParts.add(subText)
        }
        if (bodyParts.isEmpty() && ticker.isNotEmpty() && !ticker.equals(title, ignoreCase = true)) {
            bodyParts.add(ticker)
        }

        val body = bodyParts.joinToString(" · ").trim()
        if (title.isEmpty() && body.isEmpty()) return

        Log.i(TAG, "Captured notification from $pkg (titleLen=${title.length}, bodyLen=${body.length})")

        val timestamp = if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
        val event = PendingBankEventStore.enqueue(
            context = ctx,
            packageName = pkg,
            title = title,
            body = body,
            timestampMs = timestamp,
        )

        LiveBankEventBus.notifyNewEvent(event)

        // Si Nequi envía confirmación de envío sin monto ("Tu plata llegó con éxito · Envío exitoso"),
        // ofrecer toque rápido para anotar o compartir el comprobante.
        maybeShowNoAmountQuickPrompt(ctx, pkg, "$title $body")
    }

    private fun maybeShowNoAmountQuickPrompt(context: Context, pkg: String, rawText: String) {
        val now = System.currentTimeMillis()
        if (now - lastQuickPromptAtMs < 15_000L) return

        val normalized = Normalizer.normalize(rawText, Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()

        // Si ya trae un monto numérico en pesos, el parser lo registra automático sin pedir nada.
        val hasAmount = Regex("(?:\\$|cop)\\s*\\d|\\b\\d{1,3}(?:\\.\\d{3})+\\b|\\b\\d+\\s*pesos\\b")
            .containsMatchIn(normalized)
        if (hasAmount) return

        val isOutgoingWithoutAmount =
            normalized.contains("envio exitoso") ||
                normalized.contains("tu plata llego con exito") ||
                normalized.contains("ya esta en el nequi destino") ||
                normalized.contains("transferencia exitosa") ||
                normalized.contains("pago exitoso")
        val isIncomingWithoutAmount =
            normalized.contains("te llego plata") ||
                normalized.contains("recibiste plata") ||
                normalized.contains("llego plata")

        if (!isOutgoingWithoutAmount && !isIncomingWithoutAmount) return

        val bankId = when {
            pkg.contains("nequi", ignoreCase = true) -> "nequi"
            pkg.contains("bancolombia", ignoreCase = true) || pkg.contains("todo1", ignoreCase = true) -> "bancolombia"
            pkg.contains("daviplata", ignoreCase = true) -> "daviplata"
            pkg.contains("nu.production", ignoreCase = true) -> "nu"
            pkg.contains("lulo", ignoreCase = true) -> "lulo"
            else -> "nequi"
        }
        val movementType = if (isIncomingWithoutAmount && !isOutgoingWithoutAmount) "income" else "expense"
        showNoAmountQuickPrompt(context, bankId, movementType, bypassCooldown = false)
    }
}
