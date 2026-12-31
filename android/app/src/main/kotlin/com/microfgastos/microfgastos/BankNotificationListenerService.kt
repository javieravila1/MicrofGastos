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
        private const val QUICK_CHANNEL_ID = "microfgastos_quick_capture"
        private const val QUICK_NOTIF_ID = 4109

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

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return
        }

        val bankId = when {
            pkg.contains("nequi", ignoreCase = true) -> "nequi"
            pkg.contains("bancolombia", ignoreCase = true) || pkg.contains("todo1", ignoreCase = true) -> "bancolombia"
            pkg.contains("daviplata", ignoreCase = true) -> "daviplata"
            pkg.contains("nu.production", ignoreCase = true) -> "nu"
            pkg.contains("lulo", ignoreCase = true) -> "lulo"
            else -> "nequi"
        }
        val bankLabel = when (bankId) {
            "bancolombia" -> "Bancolombia"
            "daviplata" -> "Daviplata"
            "nu" -> "Nu"
            "lulo" -> "Lulo"
            else -> "Nequi"
        }
        val movementType = if (isIncomingWithoutAmount && !isOutgoingWithoutAmount) "income" else "expense"

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                QUICK_CHANNEL_ID,
                "Registro rápido bancario",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Avisa cuando Nequi confirma un envío sin incluir el monto para anotarlo en un toque"
            }
            nm.createNotificationChannel(channel)
        }

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_QUICK_BANK_ID, bankId)
            putExtra(MainActivity.EXTRA_QUICK_BANK_TYPE, movementType)
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pendingIntent = PendingIntent.getActivity(context, QUICK_NOTIF_ID, openIntent, pendingFlags)

        val notifTitle = if (movementType == "income") {
            "Ingreso en $bankLabel detectado"
        } else {
            "Envío en $bankLabel detectado"
        }
        val notifBody = "Nequi no incluyó el valor. Toca para anotar el monto o comparte el comprobante."

        val notif = NotificationCompat.Builder(context, QUICK_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(notifTitle)
            .setContentText(notifBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notifBody))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        nm.notify(QUICK_NOTIF_ID, notif)
        lastQuickPromptAtMs = now
        Log.i(TAG, "Posted quick-capture prompt for $bankId ($movementType)")
    }
}
