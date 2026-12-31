package com.microfgastos.microfgastos

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_CHANNEL = "com.microfgastos/audio"
        private const val BANK_CHANNEL = "com.microfgastos/bank_notifications"
        private const val BANK_EVENT_CHANNEL = "com.microfgastos/bank_notifications_events"
        private const val SAFETY_RESTORE_MS = 50_000L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val mutedStreams = mutableSetOf<Int>()
    private var pendingRestoreRunnable: Runnable? = null
    private var safetyRestoreRunnable: Runnable? = null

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
                    "openNotificationAccessSettings" -> {
                        openNotificationListenerSettings()
                        result.success(null)
                    }
                    "openAppDetailsSettings" -> {
                        openAppDetailsSettings()
                        result.success(null)
                    }
                    "syncConfig" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        PendingBankEventStore.updateConfig(applicationContext, enabled, packages)
                        result.success(null)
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
