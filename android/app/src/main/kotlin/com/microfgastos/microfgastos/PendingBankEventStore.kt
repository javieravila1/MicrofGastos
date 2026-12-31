package com.microfgastos.microfgastos

import android.content.Context
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject

/**
 * Cola persistente local (hilo-segura) para notificaciones bancarias (y SMS/correos
 * estrictamente filtrados de bancos colombianos) capturadas por
 * [BankNotificationListenerService] incluso cuando Flutter está cerrado.
 */
object PendingBankEventStore {
    private const val PREFS_NAME = "microfgastos_bank_capture"
    private const val KEY_ENABLED = "capture_enabled"
    private const val KEY_SMS_EMAIL_ENABLED = "sms_email_capture_enabled"
    private const val KEY_ALLOWED_PACKAGES = "allowed_packages"
    private const val KEY_PENDING_EVENTS = "pending_events_json"
    private const val MAX_QUEUE_SIZE = 100

    private val lock = Any()
    private val defaultPackages = setOf("com.nequi.MobileApp")

    val smsAndEmailPackages = setOf(
        "com.google.android.apps.messaging",
        "com.android.mms",
        "com.miui.mms",
        "com.xiaomi.mms",
        "com.samsung.android.messaging",
        "com.android.messaging",
        "com.google.android.gm",
        "com.microsoft.office.outlook",
        "com.samsung.android.email.provider",
        "com.xiaomi.mail",
    )

    fun isCaptureEnabled(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_ENABLED, true)
    }

    fun isSmsEmailCaptureEnabled(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_SMS_EMAIL_ENABLED, true)
    }

    fun getAllowedPackages(context: Context): Set<String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val saved = prefs.getStringSet(KEY_ALLOWED_PACKAGES, null)
        return saved ?: defaultPackages
    }

    fun updateConfig(
        context: Context,
        enabled: Boolean,
        packages: List<String>,
        smsEmailEnabled: Boolean = true,
    ) {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putBoolean(KEY_ENABLED, enabled)
                .putBoolean(KEY_SMS_EMAIL_ENABLED, smsEmailEnabled)
                .putStringSet(KEY_ALLOWED_PACKAGES, packages.map { it.lowercase() }.toSet())
                .apply()
        }
    }

    fun isPackageAllowed(context: Context, packageName: String): Boolean {
        val allowed = getAllowedPackages(context)
        val lower = packageName.lowercase()
        return allowed.any { it.equals(lower, ignoreCase = true) }
    }

    fun isSmsOrEmailPackage(packageName: String): Boolean {
        return smsAndEmailPackages.contains(packageName.lowercase())
    }

    fun enqueue(
        context: Context,
        packageName: String,
        title: String,
        body: String,
        timestampMs: Long,
    ): Map<String, Any> {
        val eventMap = mapOf<String, Any>(
            "packageName" to packageName,
            "title" to title,
            "body" to body,
            "timestampMs" to timestampMs,
        )

        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val existingRaw = prefs.getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
            val array = try {
                JSONArray(existingRaw)
            } catch (_: Throwable) {
                JSONArray()
            }

            // Evitar insertar eventos exactamente iguales consecutivos.
            val newJson = JSONObject().apply {
                put("packageName", packageName)
                put("title", title)
                put("body", body)
                put("timestampMs", timestampMs)
            }

            var isImmediateDuplicate = false
            val checkFrom = (array.length() - 5).coerceAtLeast(0)
            for (i in checkFrom until array.length()) {
                val prev = array.optJSONObject(i) ?: continue
                val samePkg = prev.optString("packageName") == packageName
                val sameTitle = prev.optString("title") == title
                val sameBody = prev.optString("body") == body
                val closeInTime = kotlin.math.abs(timestampMs - prev.optLong("timestampMs")) < 60_000L
                if (samePkg && sameTitle && sameBody && closeInTime) {
                    isImmediateDuplicate = true
                    break
                }
            }

            if (!isImmediateDuplicate) {
                array.put(newJson)
                // Recortar si excede MAX_QUEUE_SIZE.
                val trimmed = if (array.length() > MAX_QUEUE_SIZE) {
                    val sliced = JSONArray()
                    for (i in (array.length() - MAX_QUEUE_SIZE) until array.length()) {
                        sliced.put(array.get(i))
                    }
                    sliced
                } else {
                    array
                }
                prefs.edit().putString(KEY_PENDING_EVENTS, trimmed.toString()).apply()
            }
        }

        return eventMap
    }

    fun drainAll(context: Context): List<Map<String, Any>> {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
            if (raw == "[]") return emptyList()

            val result = mutableListOf<Map<String, Any>>()
            try {
                val array = JSONArray(raw)
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i) ?: continue
                    result.add(
                        mapOf(
                            "packageName" to obj.optString("packageName", ""),
                            "title" to obj.optString("title", ""),
                            "body" to obj.optString("body", ""),
                            "timestampMs" to obj.optLong("timestampMs", System.currentTimeMillis()),
                        )
                    )
                }
            } catch (_: Throwable) {
                // Limpiar cola corrupta para evitar bucles.
            }

            prefs.edit().putString(KEY_PENDING_EVENTS, "[]").apply()
            return result
        }
    }
}

/**
 * Bus liviano en memoria para notificar al instante a Flutter si la app está abierta.
 */
object LiveBankEventBus {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var listener: ((Map<String, Any>) -> Unit)? = null

    val hasListener: Boolean
        get() = listener != null

    fun setListener(callback: ((Map<String, Any>) -> Unit)?) {
        listener = callback
    }

    fun notifyNewEvent(event: Map<String, Any>) {
        val cb = listener ?: return
        mainHandler.post {
            try {
                cb(event)
            } catch (_: Throwable) {
                // Ignorar si Flutter ya se cerró.
            }
        }
    }
}
