package com.microfgastos.microfgastos

import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_CHANNEL = "com.microfgastos/audio"
        private const val SAFETY_RESTORE_MS = 50_000L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val mutedStreams = mutableSetOf<Int>()
    private var pendingRestoreRunnable: Runnable? = null
    private var safetyRestoreRunnable: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
    }

    /**
     * Silencia temporalmente los canales donde Android/Google SpeechRecognizer
     * reproduce los pitidos fuertes al iniciar y terminar de escuchar.
     * Nunca muestra la barra de volumen del sistema (flag = 0) y restaura el
     * estado exacto apenas finaliza el reconocimiento o al salir de la app.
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
                // En algunos Android con modo No Molestar activo, STREAM_NOTIFICATION/SYSTEM
                // puede estar protegido; STREAM_MUSIC sigue funcionando sin problema.
            } catch (_: Throwable) {
                // Ignorar en dispositivos con políticas OEM restrictivas.
            }
        }

        // Salvaguarda para nunca dejar el teléfono silenciado si algo se interrumpe.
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
                    // Ignorar si el sistema ya restauró el canal.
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
        restoreStreamsNow()
        super.onDestroy()
    }
}
