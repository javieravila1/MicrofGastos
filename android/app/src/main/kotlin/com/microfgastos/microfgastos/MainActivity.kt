package com.microfgastos.microfgastos

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Log
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val TAG = "MicrofGastosMain"
        private const val AUDIO_CHANNEL = "com.microfgastos/audio"
        private const val BANK_CHANNEL = "com.microfgastos/bank_notifications"
        private const val BANK_EVENT_CHANNEL = "com.microfgastos/bank_notifications_events"
        private const val BIOMETRICS_CHANNEL = "com.microfgastos/biometrics"
        private const val RECEIPT_CHANNEL = "com.microfgastos/receipt_share"
        private const val RECEIPT_EVENT_CHANNEL = "com.microfgastos/receipt_share_events"
        private const val SAFETY_RESTORE_MS = 50_000L

        const val EXTRA_QUICK_BANK_ID = "extra_quick_bank_id"
        const val EXTRA_QUICK_BANK_TYPE = "extra_quick_bank_type"
        const val EXTRA_EDIT_EXPENSE_ID = "extra_edit_expense_id"
        const val EXTRA_OPEN_LATEST_CAPTURED = "extra_open_latest_captured"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val mutedStreams = mutableSetOf<Int>()
    private var pendingRestoreRunnable: Runnable? = null
    private var safetyRestoreRunnable: Runnable? = null
    private var authInProgress = false
    private var receiptEventSink: EventChannel.EventSink? = null
    private val pendingReceiptPayloads = ArrayDeque<Map<String, Any>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Canal de silenciador de pitidos de SpeechRecognizer.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "muteBeep" -> {
                        muteRecognizerStreams()
                        result.success(null)
                    }
                    "unmuteBeep" -> {
                        val delayMs = (call.argument<Int>("delayMs") ?: 500).toLong()
                        scheduleRestoreStreams(delayMs)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // 2. Canal de control para captura automática de notificaciones bancarias.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BANK_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isNotificationAccessGranted" -> {
                        result.success(isNotificationListenerEnabled())
                    }
                    "isListenerConnected" -> {
                        result.success(BankNotificationListenerService.isConnected)
                    }
                    "requestRebind" -> {
                        val forceToggle = call.argument<Boolean>("forceToggle") ?: false
                        val triggered = requestNotificationListenerRebind(forceToggle)
                        result.success(triggered)
                    }
                    "openNotificationAccessSettings" -> {
                        openNotificationListenerSettings()
                        result.success(null)
                    }
                    "openAppDetailsSettings" -> {
                        openAppDetailsSettings()
                        result.success(null)
                    }
                    "openAutostartSettings" -> {
                        openAutostartSettings()
                        result.success(null)
                    }
                    "testQuickReplyPrompt" -> {
                        val shown = BankNotificationListenerService.showNoAmountQuickPrompt(
                            context = applicationContext,
                            bankId = "nequi",
                            movementType = "expense",
                            bypassCooldown = true,
                        )
                        result.success(shown)
                    }
                    "syncConfig" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val smsEmailEnabled = call.argument<Boolean>("smsEmailEnabled") ?: true
                        PendingBankEventStore.updateConfig(
                            applicationContext,
                            enabled,
                            packages,
                            smsEmailEnabled,
                        )
                        result.success(null)
                    }
                    "showCapturedNotification" -> {
                        val title = call.argument<String>("title") ?: "Movimiento guardado"
                        val body = call.argument<String>("body") ?: "Toca para editar nombre o categoría"
                        val expenseId = call.argument<Int>("expenseId") ?: -1
                        val shown = BankNotificationListenerService.showCapturedBankNotification(
                            context = applicationContext,
                            title = title,
                            body = body,
                            expenseId = expenseId,
                        )
                        result.success(shown)
                    }
                    "drainPendingEvents" -> {
                        val events = PendingBankEventStore.drainAll(applicationContext)
                        result.success(events)
                    }
                    else -> result.notImplemented()
                }
            }

        // 3. Stream en vivo cuando llega una notificación bancaria con la app abierta.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, BANK_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    LiveBankEventBus.setListener { payload ->
                        events?.success(payload)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    LiveBankEventBus.setListener(null)
                }
            })

        // 4. Canal nativo de huella dactilar / bloqueo biométrico (AndroidX BiometricPrompt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BIOMETRICS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canAuthenticate" -> {
                        result.success(canAuthenticateBiometrics())
                    }
                    "authenticate" -> {
                        val title = call.argument<String>("title") ?: "Desbloquear MicrofGastos"
                        val subtitle = call.argument<String>("subtitle") ?: "Usa tu huella dactilar para entrar"
                        authenticateBiometrics(title, subtitle, result)
                    }
                    else -> result.notImplemented()
                }
            }

        // 5. Canal para comprobantes compartidos (imagen OCR o texto) y toque rápido de Nequi.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RECEIPT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingPayloads" -> {
                        val items = mutableListOf<Map<String, Any>>()
                        while (pendingReceiptPayloads.isNotEmpty()) {
                            items.add(pendingReceiptPayloads.removeFirst())
                        }
                        result.success(items)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, RECEIPT_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    receiptEventSink = events
                    flushPendingReceiptPayloads()
                }

                override fun onCancel(arguments: Any?) {
                    receiptEventSink = null
                }
            })
    }

    private fun handleIncomingIntent(incoming: Intent?) {
        if (incoming == null) return

        // A. Toque en notificación de movimiento bancario ya detectado ("Toca para nombrar/revisar").
        val editExpenseId = incoming.getIntExtra(EXTRA_EDIT_EXPENSE_ID, -1)
        val openLatestCaptured = incoming.getBooleanExtra(EXTRA_OPEN_LATEST_CAPTURED, false)
        if (editExpenseId > 0 || openLatestCaptured) {
            incoming.removeExtra(EXTRA_EDIT_EXPENSE_ID)
            incoming.removeExtra(EXTRA_OPEN_LATEST_CAPTURED)
            BankNotificationListenerService.cancelCapturedNotification(applicationContext)
            emitReceiptPayload(
                mapOf(
                    "kind" to "edit_captured",
                    "expenseId" to editExpenseId,
                )
            )
            return
        }

        // B. Toque en notificación rápida "Envío en Nequi detectado" (sin monto en push).
        val quickBankId = incoming.getStringExtra(EXTRA_QUICK_BANK_ID)
        if (!quickBankId.isNullOrBlank()) {
            val quickType = incoming.getStringExtra(EXTRA_QUICK_BANK_TYPE) ?: "expense"
            incoming.removeExtra(EXTRA_QUICK_BANK_ID)
            incoming.removeExtra(EXTRA_QUICK_BANK_TYPE)
            BankNotificationListenerService.cancelQuickPromptNotification(applicationContext)
            emitReceiptPayload(
                mapOf(
                    "kind" to "quick_prompt",
                    "bankId" to quickBankId,
                    "type" to quickType,
                )
            )
            return
        }

        // B. Comprobante compartido desde Nequi / banco / Galería (ACTION_SEND).
        if (incoming.action != Intent.ACTION_SEND) return
        val mime = incoming.type ?: return

        if (mime.startsWith("image/")) {
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                incoming.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            incoming.action = Intent.ACTION_MAIN
            if (uri != null) {
                BankNotificationListenerService.cancelQuickPromptNotification(applicationContext)
                extractTextFromSharedImage(uri)
            }
        } else if (mime == "text/plain") {
            val sharedText = incoming.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
            incoming.action = Intent.ACTION_MAIN
            if (sharedText.isNotEmpty()) {
                BankNotificationListenerService.cancelQuickPromptNotification(applicationContext)
                emitReceiptPayload(
                    mapOf(
                        "kind" to "receipt_text",
                        "text" to sharedText,
                    )
                )
            }
        }
    }

    private fun extractTextFromSharedImage(uri: Uri) {
        try {
            val image = InputImage.fromFilePath(applicationContext, uri)
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            recognizer.process(image)
                .addOnSuccessListener { visionText ->
                    val raw = visionText.text.trim()
                    Log.i(TAG, "OCR extracted ${raw.length} chars from shared receipt")
                    emitReceiptPayload(
                        mapOf(
                            "kind" to "receipt_text",
                            "text" to raw,
                        )
                    )
                    recognizer.close()
                }
                .addOnFailureListener { err ->
                    Log.w(TAG, "OCR failed on shared image: ${err.message}")
                    emitReceiptPayload(
                        mapOf(
                            "kind" to "receipt_error",
                            "message" to "No se pudo leer el texto de la imagen del comprobante.",
                        )
                    )
                    recognizer.close()
                }
        } catch (e: Throwable) {
            Log.w(TAG, "Could not load shared image URI: ${e.message}")
            emitReceiptPayload(
                mapOf(
                    "kind" to "receipt_error",
                    "message" to "No se pudo abrir la imagen compartida.",
                )
            )
        }
    }

    private fun emitReceiptPayload(payload: Map<String, Any>) {
        mainHandler.post {
            val sink = receiptEventSink
            if (sink != null) {
                try {
                    sink.success(payload)
                } catch (_: Throwable) {
                    pendingReceiptPayloads.addLast(payload)
                }
            } else {
                pendingReceiptPayloads.addLast(payload)
            }
        }
    }

    private fun flushPendingReceiptPayloads() {
        val sink = receiptEventSink ?: return
        while (pendingReceiptPayloads.isNotEmpty()) {
            val next = pendingReceiptPayloads.removeFirst()
            try {
                sink.success(next)
            } catch (_: Throwable) {
                pendingReceiptPayloads.addFirst(next)
                break
            }
        }
    }

    private fun allowedAuthenticators(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.BIOMETRIC_WEAK or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
        } else {
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.BIOMETRIC_WEAK
        }
    }

    private fun canAuthenticateBiometrics(): Boolean {
        return try {
            val status = BiometricManager.from(this).canAuthenticate(allowedAuthenticators())
            status == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Throwable) {
            false
        }
    }

    private fun authenticateBiometrics(
        title: String,
        subtitle: String,
        result: MethodChannel.Result
    ) {
        if (authInProgress) {
            result.success(false)
            return
        }
        if (!canAuthenticateBiometrics()) {
            result.success(false)
            return
        }

        authInProgress = true
        var replied = false
        fun finishWith(success: Boolean) {
            if (replied) return
            replied = true
            authInProgress = false
            mainHandler.post { result.success(success) }
        }

        try {
            val executor = ContextCompat.getMainExecutor(this)
            val callback = object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    super.onAuthenticationSucceeded(authResult)
                    finishWith(true)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    super.onAuthenticationError(errorCode, errString)
                    finishWith(false)
                }

                override fun onAuthenticationFailed() {
                    super.onAuthenticationFailed()
                    // El diálogo del sistema permite reintentar la huella automáticamente.
                }
            }

            val promptInfoBuilder = BiometricPrompt.PromptInfo.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                promptInfoBuilder.setAllowedAuthenticators(allowedAuthenticators())
            } else {
                promptInfoBuilder.setNegativeButtonText("Cancelar")
            }

            val biometricPrompt = BiometricPrompt(this, executor, callback)
            biometricPrompt.authenticate(promptInfoBuilder.build())
        } catch (_: Throwable) {
            finishWith(false)
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        return try {
            val enabledListeners = Settings.Secure.getString(
                contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            val expectedComponent = ComponentName(
                applicationContext,
                BankNotificationListenerService::class.java
            )
            val flat = expectedComponent.flattenToString()
            val shortFlat = expectedComponent.flattenToShortString()
            enabledListeners.split(":").any { entry ->
                entry.equals(flat, ignoreCase = true) ||
                    entry.equals(shortFlat, ignoreCase = true) ||
                    entry.contains(packageName, ignoreCase = true)
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun openNotificationListenerSettings() {
        try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Throwable) {
            openAppDetailsSettings()
        }
    }

    private fun openAppDetailsSettings() {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Throwable) {
            // Ignorar si no hay handler de ajustes.
        }
    }

    /**
     * Abre la pantalla de "Inicio automático en segundo plano" en Xiaomi / POCO / HyperOS
     * (y otros OEMs), con fallback automático a Detalles de la app.
     */
    private fun openAutostartSettings() {
        val candidates = listOf(
            Intent().setComponent(
                ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity"
                )
            ),
            Intent("miui.intent.action.OP_AUTO_START").addCategory(Intent.CATEGORY_DEFAULT),
            Intent().setComponent(
                ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.permissions.PermissionsEditorActivity"
                )
            ).putExtra("extra_pkgname", packageName),
        )

        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (packageManager.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY) != null) {
                    startActivity(intent)
                    return
                }
            } catch (_: Throwable) {
            }
        }
        openAppDetailsSettings()
    }

    /**
     * Solicita a Android reconectar el NotificationListenerService después de una
     * actualización del APK o una pausa del sistema (muy común en Xiaomi HyperOS).
     */
    private fun requestNotificationListenerRebind(forceToggle: Boolean): Boolean {
        if (!isNotificationListenerEnabled()) return false
        val component = ComponentName(
            applicationContext,
            BankNotificationListenerService::class.java
        )
        return try {
            if (forceToggle) {
                val pm = applicationContext.packageManager
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
                mainHandler.postDelayed({
                    try {
                        pm.setComponentEnabledSetting(
                            component,
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                            PackageManager.DONT_KILL_APP
                        )
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            NotificationListenerService.requestRebind(component)
                        }
                    } catch (_: Throwable) {
                    }
                }, 400L)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                NotificationListenerService.requestRebind(component)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    override fun onResume() {
        super.onResume()
        if (isNotificationListenerEnabled() && !BankNotificationListenerService.isConnected) {
            requestNotificationListenerRebind(forceToggle = false)
        }
    }

    /**
     * Silencia temporalmente los canales donde Android/Google SpeechRecognizer
     * reproduce los pitidos fuertes al iniciar y terminar de escuchar.
     */
    private fun muteRecognizerStreams() {
        cancelScheduledRestores()
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return

        val candidateStreams = intArrayOf(
            AudioManager.STREAM_MUSIC,
            AudioManager.STREAM_NOTIFICATION,
            AudioManager.STREAM_SYSTEM
        )

        for (stream in candidateStreams) {
            if (mutedStreams.contains(stream)) continue
            try {
                if (!audioManager.isStreamMute(stream)) {
                    audioManager.adjustStreamVolume(stream, AudioManager.ADJUST_MUTE, 0)
                    mutedStreams.add(stream)
                }
            } catch (_: SecurityException) {
            } catch (_: Throwable) {
            }
        }

        val safety = Runnable { restoreStreamsNow() }
        safetyRestoreRunnable = safety
        mainHandler.postDelayed(safety, SAFETY_RESTORE_MS)
    }

    private fun scheduleRestoreStreams(delayMs: Long) {
        pendingRestoreRunnable?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable { restoreStreamsNow() }
        pendingRestoreRunnable = runnable
        if (delayMs <= 0L) {
            restoreStreamsNow()
        } else {
            mainHandler.postDelayed(runnable, delayMs)
        }
    }

    private fun restoreStreamsNow() {
        cancelScheduledRestores()
        if (mutedStreams.isEmpty()) return

        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (audioManager != null) {
            for (stream in mutedStreams) {
                try {
                    audioManager.adjustStreamVolume(stream, AudioManager.ADJUST_UNMUTE, 0)
                } catch (_: Throwable) {
                }
            }
        }
        mutedStreams.clear()
    }

    private fun cancelScheduledRestores() {
        pendingRestoreRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingRestoreRunnable = null
        safetyRestoreRunnable?.let { mainHandler.removeCallbacks(it) }
        safetyRestoreRunnable = null
    }

    override fun onPause() {
        super.onPause()
        restoreStreamsNow()
    }

    override fun onDestroy() {
        LiveBankEventBus.setListener(null)
        restoreStreamsNow()
        super.onDestroy()
    }
}
