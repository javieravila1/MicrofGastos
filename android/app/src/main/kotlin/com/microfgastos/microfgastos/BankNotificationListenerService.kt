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
 * Servicio nativo del sistema Android que escucha notificaciones de:
 * 1. Billeteras/bancos habilitados (Nequi, Bancolombia, Daviplata, Nu, Lulo).
 * 2. SMS y correos electrónicos (Google Messages, Mensajes, Gmail) ÚNICAMENTE
 *    cuando mencionan explícitamente un banco colombiano soportado o Bre-B.
 *
 * Todo mensaje personal se descarta en <0.1 ms en memoria sin guardarse jamás.
 */
class BankNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val TAG = "MicrofGastosBank"
        private const val ACTIVE_SCAN_WINDOW_MS = 30 * 60 * 1000L
        const val QUICK_CHANNEL_ID = "microfgastos_quick_capture"
        const val CAPTURED_CHANNEL_ID = "microfgastos_bank_captured"
        const val QUICK_NOTIF_ID = 4109
        const val CAPTURED_NOTIF_ID = 4110

        @Volatile
        var isConnected: Boolean = false
            private set

        @Volatile
        var lastConnectedAtMs: Long = 0L
            private set

        @Volatile
        private var lastQuickPromptAtMs: Long = 0L

        @Volatile
        private var lastCapturedAlertAtMs: Long = 0L

        private val bankSmsKeywords = listOf(
            "nequi",
            "bancolombia",
            "a la mano",
            "daviplata",
            "davivienda",
            "lulo bank",
            "lulobank",
            "nubank",
            "cuenta nu",
            "tarjeta nu",
            "nu colombia",
            "bre-b",
            "breb",
            "te contamos que el envio de plata por",
            "puedes revisar en tus movimientos el detalle del envio",
            "85954",
            "87400",
            "890199",
            "85540",
            "898999",
            "87777",
        )

        fun cancelQuickPromptNotification(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(QUICK_NOTIF_ID)
            } catch (_: Throwable) {
            }
        }

        fun cancelCapturedNotification(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(CAPTURED_NOTIF_ID)
            } catch (_: Throwable) {
            }
        }

        /**
         * Muestra una notificación limpia cuando un movimiento bancario / Bre-B / SMS
         * fue detectado con monto, permitiendo tocarla para ponerle nombre o cambiar categoría
         * (estilo "Antes de guardarlo, se revisa" o edición en 1 toque).
         */
        fun showCapturedBankNotification(
            context: Context,
            title: String,
            body: String,
            expenseId: Int = -1,
        ): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) return false
            }

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CAPTURED_CHANNEL_ID,
                    "Movimientos bancarios detectados",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Confirma movimientos capturados de Nequi, Bre-B y bancos para renombrarlos en un toque"
                }
                nm.createNotificationChannel(channel)
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                if (expenseId > 0) {
                    putExtra(MainActivity.EXTRA_EDIT_EXPENSE_ID, expenseId)
                } else {
                    putExtra(MainActivity.EXTRA_OPEN_LATEST_CAPTURED, true)
                }
            }
            val openFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            val openPendingIntent = PendingIntent.getActivity(
                context,
                CAPTURED_NOTIF_ID,
                openIntent,
                openFlags
            )

            val notif = NotificationCompat.Builder(context, CAPTURED_CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(openPendingIntent)
                .build()

            nm.notify(CAPTURED_NOTIF_ID, notif)
            lastCapturedAlertAtMs = System.currentTimeMillis()
            return true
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

        // Ignorar nuestras propias notificaciones para evitar bucles.
        if (pkg.equals(packageName, ignoreCase = true)) return

        if (!PendingBankEventStore.isCaptureEnabled(ctx)) return

        val isDirectBank = PendingBankEventStore.isPackageAllowed(ctx, pkg)
        val isSmsOrEmail = !isDirectBank &&
            PendingBankEventStore.isSmsEmailCaptureEnabled(ctx) &&
            PendingBankEventStore.isSmsOrEmailPackage(pkg)

        // Salida instantánea (<0.1ms) para cualquier app no financiera ni SMS/correo.
        if (!isDirectBank && !isSmsOrEmail) return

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

        val combined = "$title $body"
        val normalized = normalizeText(combined)

        // Filtro estricto de privacidad para SMS y correo:
        // descartar inmediatamente en RAM cualquier mensaje que no sea de un banco soportado / Bre-B.
        if (isSmsOrEmail && !looksLikeColombianBankMessage(normalized)) {
            return
        }

        Log.i(
            TAG,
            "Captured ${if (isSmsOrEmail) "SMS/Email" else "Bank"} notification from $pkg (titleLen=${title.length}, bodyLen=${body.length})"
        )

        val timestamp = if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
        val event = PendingBankEventStore.enqueue(
            context = ctx,
            packageName = pkg,
            title = title,
            body = body,
            timestampMs = timestamp,
        )

        LiveBankEventBus.notifyNewEvent(event)

        // Si Flutter está cerrado y llegó un movimiento con monto, avisar con toque rápido para nombrarlo.
        if (!LiveBankEventBus.hasListener) {
            maybeShowBackgroundCapturedPrompt(ctx, normalized, combined)
        }

        // Si Nequi envía confirmación de envío sin monto ("Tu plata llegó con éxito · Envío exitoso"),
        // ofrecer respuesta directa tipo WhatsApp para anotar el valor en 2 segundos.
        if (isDirectBank) {
            maybeShowNoAmountQuickPrompt(ctx, pkg, normalized)
        }
    }

    private fun normalizeText(input: String): String {
        return Normalizer.normalize(input, Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
    }

    private fun looksLikeColombianBankMessage(normalized: String): Boolean {
        return bankSmsKeywords.any { normalized.contains(it) }
    }

    private fun maybeShowBackgroundCapturedPrompt(
        context: Context,
        normalized: String,
        rawText: String,
    ) {
        val now = System.currentTimeMillis()
        if (now - lastCapturedAlertAtMs < 10_000L) return

        // Descartar OTP, rechazos o promos antes de avisar.
        val blocked = listOf(
            "codigo de verificacion",
            "codigo de seguridad",
            "clave dinamica",
            "otp",
            "rechazad",
            "fallid",
            "saldo insuficiente",
            "preaprobado",
            "sorteo",
            "promocion",
        )
        if (blocked.any { normalized.contains(it) }) return

        val amountMatch = Regex("(?:cop\\s*\\$?|\\$)\\s*(\\d{1,3}(?:[.,]\\d{3})+|\\d+)", RegexOption.IGNORE_CASE)
            .find(rawText) ?: return

        val hasTxVerb = listOf(
            "envio",
            "enviaste",
            "pagaste",
            "pago",
            "compra",
            "recibiste",
            "recibio",
            "transferencia",
            "retiro",
            "abono",
            "te envio",
            "te transfirio",
            "paso plata",
        ).any { normalized.contains(it) }
        if (!hasTxVerb) return

        val displayAmount = amountMatch.value.trim()
        showCapturedBankNotification(
            context = context,
            title = "Movimiento detectado · $displayAmount",
            body = "Toca para revisar, ponerle nombre o cambiar categoría.",
            expenseId = -1,
        )
    }

    private fun maybeShowNoAmountQuickPrompt(
        context: Context,
        pkg: String,
        normalized: String,
    ) {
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
