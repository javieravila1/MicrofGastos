package com.microfgastos.microfgastos

import android.app.Notification
import android.content.ComponentName
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log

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

        @Volatile
        var isConnected: Boolean = false
            private set

        @Volatile
        var lastConnectedAtMs: Long = 0L
            private set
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
    }
}
