package com.microfgastos.microfgastos

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Servicio nativo del sistema Android que escucha ÚNICAMENTE notificaciones
 * de las billeteras/bancos habilitados por el usuario (por defecto Nequi).
 *
 * No consume red ni accede a claves bancarias. Funciona en segundo plano
 * incluso cuando MicrofGastos no está abierto.
 */
class BankNotificationListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        val ctx = applicationContext

        // Salida instantánea (<0.1ms) para cualquier app no financiera.
        if (!PendingBankEventStore.isCaptureEnabled(ctx)) return
        if (!PendingBankEventStore.isPackageAllowed(ctx, pkg)) return

        val notification = sbn.notification ?: return
        val flags = notification.flags

        // Ignorar notificaciones agrupadas o persistentes para evitar duplicados.
        if ((flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        if ((flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        // EXTRA_BIG_TEXT contiene el mensaje completo sin truncar en Nequi/Bancolombia.
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val shortText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val body = if (bigText.length >= shortText.length) bigText else shortText

        if (title.isEmpty() && body.isEmpty()) return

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
