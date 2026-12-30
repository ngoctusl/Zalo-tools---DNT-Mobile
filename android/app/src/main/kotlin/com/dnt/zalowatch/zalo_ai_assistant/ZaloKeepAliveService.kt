package com.dnt.zalowatch.zalo_ai_assistant

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.widget.RemoteViews
import android.widget.Toast
import androidx.core.app.NotificationCompat
import java.util.Locale
import org.json.JSONObject

class ZaloKeepAliveService : Service() {
    companion object {
        private const val OLD_CHANNEL_ID = "zalo_tools_keep_alive"
        private const val OLD_CHANNEL_MIN_ID = "zalo_tools_keep_alive_min"
        private const val CHANNEL_ID = "zalo_tools_keep_alive_ctrl_v2"
        private const val NOTIF_ID = 9901
        private const val PREFS_NAME = "zalo_dnt_runtime_prefs"
        private const val KEY_TEMP_MUTE = "temp_mute_notifications"
        private const val KEY_VOICE_MUTED = "temp_mute_voice"
        private const val KEY_AUTO_REPLY_PAUSED = "global_auto_reply_paused"
        const val ACTION_TOGGLE_MUTE_NOTIF = "com.dnt.zalowatch.ACTION_TOGGLE_MUTE_NOTIF"
        const val ACTION_TOGGLE_VOICE_MUTE = "com.dnt.zalowatch.ACTION_TOGGLE_VOICE_MUTE"
        const val ACTION_TOGGLE_AUTO_REPLY = "com.dnt.zalowatch.ACTION_TOGGLE_AUTO_REPLY"
        const val ACTION_ALERT_MUTE_ITEM = "com.dnt.zalowatch.ACTION_ALERT_MUTE_ITEM"
        const val ACTION_ALERT_MARK_DONE = "com.dnt.zalowatch.ACTION_ALERT_MARK_DONE"
        const val ACTION_ALERT_CANCEL_ITEM = "com.dnt.zalowatch.ACTION_ALERT_CANCEL_ITEM"
        const val ACTION_FIRE_SCHEDULED_ALERT = "com.dnt.zalowatch.ACTION_FIRE_SCHEDULED_ALERT"
        private const val KEY_MUTED_MSG_SIGS = "muted_msg_sigs_json"
        private const val KEY_PENDING_ALERT_ACTIONS = "pending_alert_actions_json"

        fun isNotificationsTempMuted(context: Context): Boolean {
            return try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_TEMP_MUTE, false)
            } catch (_: Exception) {
                false
            }
        }

        fun setNotificationsTempMuted(context: Context, muted: Boolean) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_TEMP_MUTE, muted)
                    .apply()
            } catch (_: Exception) {}
        }

        fun isVoiceTempMuted(context: Context): Boolean {
            return try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_VOICE_MUTED, false)
            } catch (_: Exception) {
                false
            }
        }

        fun setVoiceTempMuted(context: Context, muted: Boolean) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_VOICE_MUTED, muted)
                    .apply()
            } catch (_: Exception) {}
        }

        fun isAutoReplyPaused(context: Context): Boolean {
            return try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_AUTO_REPLY_PAUSED, false)
            } catch (_: Exception) {
                false
            }
        }

        fun setAutoReplyPaused(context: Context, paused: Boolean) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_AUTO_REPLY_PAUSED, paused)
                    .apply()
            } catch (_: Exception) {}
        }

        fun syncAutoReplyPausedToFlutterPrefs(context: Context, paused: Boolean) {
            try {
                val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val raw = fp.getString("flutter.zalo_ai_settings_v1", null) ?: return
                val obj = JSONObject(raw)
                obj.put("globalAutoReplyPaused", paused)
                fp.edit().putString("flutter.zalo_ai_settings_v1", obj.toString()).apply()
            } catch (_: Exception) {}
        }

        fun createChannelIfNeeded(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                try { nm.deleteNotificationChannel(OLD_CHANNEL_ID) } catch (_: Exception) {}
                try { nm.deleteNotificationChannel(OLD_CHANNEL_MIN_ID) } catch (_: Exception) {}
                if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                    val ch = NotificationChannel(
                        CHANNEL_ID,
                        "Thanh điều khiển nhanh (Zalo Tools)",
                        NotificationManager.IMPORTANCE_LOW
                    ).apply {
                        description = "Thanh 4 nút bật/tắt nhanh Thông báo, Giọng đọc, Tự trả lời AI và Hỏi AI"
                        setShowBadge(false)
                        setSound(null, null)
                        enableVibration(false)
                        lockscreenVisibility = Notification.VISIBILITY_SECRET
                    }
                    nm.createNotificationChannel(ch)
                }
            }
        }

        fun buildNotification(context: Context): Notification {
            createChannelIfNeeded(context)
            val isNotifMuted = isNotificationsTempMuted(context)
            val isVoiceMuted = isVoiceTempMuted(context)
            val isAutoPaused = isAutoReplyPaused(context)

            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

            val openIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val openPi = if (openIntent != null) {
                PendingIntent.getActivity(context, 0, openIntent, pendingFlags)
            } else {
                null
            }

            val toggleNotifPi = PendingIntent.getBroadcast(
                context,
                201,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_TOGGLE_MUTE_NOTIF
                },
                pendingFlags
            )
            val toggleVoicePi = PendingIntent.getBroadcast(
                context,
                202,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_TOGGLE_VOICE_MUTE
                },
                pendingFlags
            )
            val toggleAutoPi = PendingIntent.getBroadcast(
                context,
                203,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_TOGGLE_AUTO_REPLY
                },
                pendingFlags
            )
            val openAiIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("extra_open_target", "ai_chat")
            }
            val openAiPi = PendingIntent.getActivity(context, 204, openAiIntent, pendingFlags)

            val rv = RemoteViews(context.packageName, R.layout.notif_keep_alive_bar).apply {
                if (openPi != null) {
                    setOnClickPendingIntent(R.id.btn_brand_open, openPi)
                }

                setImageViewResource(
                    R.id.ic_notif,
                    if (isNotifMuted) R.drawable.ic_notif_bell_off else R.drawable.ic_notif_bell_on
                )
                setTextViewText(R.id.tv_notif, if (isNotifMuted) "Tắt TB" else "T.báo")
                setTextColor(R.id.tv_notif, if (isNotifMuted) 0xFFFFE4E6.toInt() else 0xFFF0F9FF.toInt())
                setInt(
                    R.id.btn_toggle_notif,
                    "setBackgroundResource",
                    if (isNotifMuted) R.drawable.bg_notif_tile_muted else R.drawable.bg_notif_tile_active
                )
                setOnClickPendingIntent(R.id.btn_toggle_notif, toggleNotifPi)

                setImageViewResource(
                    R.id.ic_voice,
                    if (isVoiceMuted) R.drawable.ic_notif_voice_off else R.drawable.ic_notif_voice_on
                )
                setTextViewText(R.id.tv_voice, if (isVoiceMuted) "Đang im" else "Giọng")
                setTextColor(R.id.tv_voice, if (isVoiceMuted) 0xFFFFE4E6.toInt() else 0xFFF0F9FF.toInt())
                setInt(
                    R.id.btn_toggle_voice,
                    "setBackgroundResource",
                    if (isVoiceMuted) R.drawable.bg_notif_tile_muted else R.drawable.bg_notif_tile_active
                )
                setOnClickPendingIntent(R.id.btn_toggle_voice, toggleVoicePi)

                setImageViewResource(
                    R.id.ic_auto,
                    if (isAutoPaused) R.drawable.ic_notif_auto_off else R.drawable.ic_notif_auto_on
                )
                setTextViewText(R.id.tv_auto, if (isAutoPaused) "Tạm dừng" else "Auto Rep")
                setTextColor(R.id.tv_auto, if (isAutoPaused) 0xFFFFE4E6.toInt() else 0xFFF0F9FF.toInt())
                setInt(
                    R.id.btn_toggle_auto,
                    "setBackgroundResource",
                    if (isAutoPaused) R.drawable.bg_notif_tile_muted else R.drawable.bg_notif_tile_active
                )
                setOnClickPendingIntent(R.id.btn_toggle_auto, toggleAutoPi)

                setImageViewResource(R.id.ic_ai, R.drawable.ic_notif_sparkle_ai)
                setTextViewText(R.id.tv_ai, "Hỏi AI")
                setTextColor(R.id.tv_ai, 0xFFFFFFFF.toInt())
                setInt(R.id.btn_open_ai, "setBackgroundResource", R.drawable.bg_notif_tile_ai)
                setOnClickPendingIntent(R.id.btn_open_ai, openAiPi)
            }

            val statusSummary = buildString {
                append(if (isNotifMuted) "T.báo: TẮT" else "T.báo: BẬT")
                append(" • ")
                append(if (isVoiceMuted) "Giọng: IM" else "Giọng: BẬT")
                append(" • ")
                append(if (isAutoPaused) "Auto: DỪNG" else "Auto: BẬT")
            }

            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setContentTitle("Zalo Tools - DNT")
                .setContentText(statusSummary)
                .setSmallIcon(context.applicationInfo.icon)
                .setOngoing(true)
                .setSilent(true)
                .setShowWhen(false)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setCustomContentView(rv)
                .setCustomBigContentView(rv)
                .apply { if (openPi != null) setContentIntent(openPi) }
                .build()
        }

        fun refreshNotification(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                nm.notify(NOTIF_ID, buildNotification(context))
            } catch (_: Exception) {}
        }

        fun start(context: Context) {
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun getMutedMessageSigs(context: Context): List<String> {
            return try {
                val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getString(KEY_MUTED_MSG_SIGS, "[]") ?: "[]"
                val arr = org.json.JSONArray(raw)
                val out = mutableListOf<String>()
                for (i in 0 until arr.length()) {
                    val s = arr.optString(i, "").trim()
                    if (s.isNotEmpty()) out.add(s)
                }
                out
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun addMutedMessageSig(context: Context, sig: String) {
            val clean = sig.trim()
            if (clean.isEmpty()) return
            try {
                val current = getMutedMessageSigs(context).toMutableList()
                if (!current.contains(clean)) {
                    current.add(clean)
                    while (current.size > 200) current.removeAt(0)
                    val arr = org.json.JSONArray()
                    current.forEach { arr.put(it) }
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putString(KEY_MUTED_MSG_SIGS, arr.toString()).apply()
                }
            } catch (_: Exception) {}
        }

        fun removeMutedMessageSig(context: Context, sig: String) {
            val clean = sig.trim()
            if (clean.isEmpty()) return
            try {
                val current = getMutedMessageSigs(context).toMutableList()
                if (current.removeAll { it == clean }) {
                    val arr = org.json.JSONArray()
                    current.forEach { arr.put(it) }
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putString(KEY_MUTED_MSG_SIGS, arr.toString()).apply()
                }
            } catch (_: Exception) {}
        }

        fun enqueuePendingAlertAction(
            context: Context,
            actionType: String,
            target: String,
            title: String,
            snippet: String
        ) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_ALERT_ACTIONS, "[]") ?: "[]"
                val arr = org.json.JSONArray(raw)
                val obj = org.json.JSONObject().apply {
                    put("action", actionType)
                    put("target", target)
                    put("title", title)
                    put("snippet", snippet)
                }
                arr.put(obj)
                while (arr.length() > 60) {
                    arr.remove(0)
                }
                prefs.edit().putString(KEY_PENDING_ALERT_ACTIONS, arr.toString()).apply()
            } catch (_: Exception) {}
        }

        fun consumePendingAlertActions(context: Context): List<Map<String, String>> {
            return try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_ALERT_ACTIONS, "[]") ?: "[]"
                prefs.edit().remove(KEY_PENDING_ALERT_ACTIONS).apply()
                val arr = org.json.JSONArray(raw)
                val out = mutableListOf<Map<String, String>>()
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    out.add(
                        mapOf(
                            "action" to o.optString("action", ""),
                            "target" to o.optString("target", ""),
                            "title" to o.optString("title", ""),
                            "snippet" to o.optString("snippet", "")
                        )
                    )
                }
                out
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun showAlertWithInlineButtons(
            context: Context,
            notifId: Int,
            channelId: String,
            channelName: String,
            title: String,
            body: String,
            summary: String,
            target: String,
            rawTitle: String,
            snippet: String,
            sig: String,
            includeDone: Boolean,
            urgent: Boolean,
            onlyAlertOnce: Boolean
        ): Boolean {
            return try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    if (nm.getNotificationChannel(channelId) == null) {
                        val ch = NotificationChannel(
                            channelId,
                            channelName,
                            NotificationManager.IMPORTANCE_HIGH
                        ).apply {
                            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                            enableVibration(true)
                        }
                        nm.createNotificationChannel(ch)
                    }
                }
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                } ?: Intent(context, MainActivity::class.java)
                val openPi = PendingIntent.getActivity(context, (notifId and 0x7FFF) + 40000, launchIntent, piFlags)

                val muteIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_ALERT_MUTE_ITEM
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }
                val mutePi = PendingIntent.getBroadcast(context, (notifId and 0x7FFF) * 2 + 1, muteIntent, piFlags)

                val doneIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_ALERT_MARK_DONE
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }
                val donePi = PendingIntent.getBroadcast(context, (notifId and 0x3FFF) * 3 + 2, doneIntent, piFlags)

                val cancelIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_ALERT_CANCEL_ITEM
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }
                val cancelPi = PendingIntent.getBroadcast(context, (notifId and 0x3FFF) * 3 + 3, cancelIntent, piFlags)

                val cleanTitle = title
                    .replace("🚨 ", "")
                    .replace("🔔 ", "")
                    .replace("📌 ", "")
                    .replace("📅 ", "")
                    .trim()
                val accentColor = if (urgent) 0xFFDC2626.toInt() else 0xFF0068FF.toInt()
                val subTxt = summary.ifBlank { if (target.isNotBlank()) target else "Việc & Hẹn" }
                val builder = NotificationCompat.Builder(context, channelId)
                    .setSmallIcon(android.R.drawable.ic_popup_reminder)
                    .setColor(accentColor)
                    .setSubText(subTxt)
                    .setContentTitle(cleanTitle.ifBlank { title })
                    .setContentText(body)
                    .setStyle(
                        NotificationCompat.BigTextStyle()
                            .setBigContentTitle(cleanTitle.ifBlank { title })
                            .setSummaryText(subTxt)
                            .bigText(body)
                    )
                    .setContentIntent(openPi)
                    .setShowWhen(true)
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(onlyAlertOnce)
                    .setDefaults(NotificationCompat.DEFAULT_ALL)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setPriority(if (urgent) NotificationCompat.PRIORITY_MAX else NotificationCompat.PRIORITY_HIGH)
                    .setCategory(if (urgent) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_REMINDER)
                if (includeDone) {
                    builder.addAction(0, "Hoàn thành", donePi)
                    builder.addAction(0, "Hủy", cancelPi)
                    builder.addAction(0, "Tắt TB", mutePi)
                } else {
                    builder.addAction(0, "Đã xem", mutePi)
                }

                nm.notify(notifId, builder.build())
                true
            } catch (_: Exception) {
                false
            }
        }

        fun isMessageSigMuted(context: Context, sig: String): Boolean {
            val clean = sig.trim()
            if (clean.isEmpty()) return false
            return getMutedMessageSigs(context).contains(clean)
        }

        fun scheduleNativeAlertWithInlineButtons(
            context: Context,
            alarmRequestCode: Int,
            notifId: Int,
            triggerAtMs: Long,
            channelId: String,
            channelName: String,
            title: String,
            body: String,
            summary: String,
            target: String,
            rawTitle: String,
            snippet: String,
            sig: String,
            includeDone: Boolean,
            urgent: Boolean
        ): Boolean {
            if (triggerAtMs <= System.currentTimeMillis() + 500L) return false
            return try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? android.app.AlarmManager ?: return false
                val intent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ACTION_FIRE_SCHEDULED_ALERT
                    putExtra("notifId", notifId)
                    putExtra("channelId", channelId)
                    putExtra("channelName", channelName)
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("summary", summary)
                    putExtra("target", target)
                    putExtra("rawTitle", rawTitle)
                    putExtra("snippet", snippet)
                    putExtra("sig", sig)
                    putExtra("includeDone", includeDone)
                    putExtra("urgent", urgent)
                }
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pi = PendingIntent.getBroadcast(context, alarmRequestCode, intent, piFlags)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                        } else {
                            am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                        }
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setExactAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    } else {
                        am.setExact(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }
                } catch (_: SecurityException) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    } else {
                        am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }
                }
                true
            } catch (_: Exception) {
                false
            }
        }

        fun cancelNativeScheduledAlerts(context: Context, baseId: Int, maxSlots: Int = 10) {
            if (baseId <= 0) return
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? android.app.AlarmManager
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_NO_CREATE
                }
                val slots = maxSlots.coerceIn(1, 12)
                for (k in 0 until slots) {
                    val reqCode = (baseId and 0x1FFFF) * 10 + k
                    val intent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                        action = ACTION_FIRE_SCHEDULED_ALERT
                    }
                    val pi = PendingIntent.getBroadcast(context, reqCode, intent, piFlags)
                    if (pi != null) {
                        am?.cancel(pi)
                        pi.cancel()
                    }
                }
                if (baseId != 9901) {
                    nm?.cancel(baseId)
                }
            } catch (_: Exception) {}
        }

        fun stop(context: Context) {
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            context.stopService(intent)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_TOGGLE_MUTE_NOTIF -> {
                setNotificationsTempMuted(this, !isNotificationsTempMuted(this))
                MainActivity.dispatchQuickControlsChanged(this)
            }
            ACTION_TOGGLE_VOICE_MUTE -> {
                setVoiceTempMuted(this, !isVoiceTempMuted(this))
                MainActivity.dispatchQuickControlsChanged(this)
            }
            ACTION_TOGGLE_AUTO_REPLY -> {
                val next = !isAutoReplyPaused(this)
                setAutoReplyPaused(this, next)
                syncAutoReplyPausedToFlutterPrefs(this, next)
                MainActivity.dispatchQuickControlsChanged(this)
            }
        }
        val notif = buildNotification(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIF_ID, notif)
        }
        ensureBgUpdateSchedulerStarted()
        return START_STICKY
    }

    override fun onDestroy() {
        try { bgUpdateScheduler?.shutdownNow() } catch (_: Exception) {}
        bgUpdateScheduler = null
        super.onDestroy()
    }

    private var bgUpdateScheduler: java.util.concurrent.ScheduledExecutorService? = null

    private fun ensureBgUpdateSchedulerStarted() {
        if (bgUpdateScheduler != null) return
        try {
            val exec = java.util.concurrent.Executors.newSingleThreadScheduledExecutor()
            bgUpdateScheduler = exec
            exec.scheduleWithFixedDelay({
                try { runBackgroundUpdateCheck() } catch (_: Exception) {}
            }, 90L, 4L * 60L * 60L, java.util.concurrent.TimeUnit.SECONDS)
        } catch (_: Exception) {}
    }

    private fun compareSemVer(latest: String, current: String): Int {
        val re = Regex("(\\d+)\\.(\\d+)(?:\\.(\\d+))?")
        val m1 = re.find(latest) ?: return 0
        val m2 = re.find(current) ?: return 0
        for (i in 1..3) {
            val a = m1.groupValues.getOrNull(i)?.toIntOrNull() ?: 0
            val b = m2.groupValues.getOrNull(i)?.toIntOrNull() ?: 0
            if (a != b) return a.compareTo(b)
        }
        return 0
    }

    private fun runBackgroundUpdateCheck() {
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!flutterPrefs.getBoolean("flutter.zalo_ai_auto_update_enabled_v1", true)) return

        val updateDir = java.io.File(filesDir, "updates")
        if (!updateDir.exists()) updateDir.mkdirs()

        // Tránh xung đột nếu foreground Flutter đang ghi tệp .apk.part (sửa trong 120s gần nhất)
        val now = System.currentTimeMillis()
        val activePart = updateDir.listFiles()?.any { f ->
            f.isFile && f.name.endsWith(".apk.part") && (now - f.lastModified()) < 120_000L
        } == true
        if (activePart) return

        val currentVer = try {
            packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
        } catch (_: Exception) { "0.0.0" }

        val owner = "ngoctusl"
        val repo = "Zalo-tools---DNT-Mobile"
        val savedEtag = flutterPrefs.getString("flutter.zalo_ai_update_etag_v1", null)
        val savedJsonStr = flutterPrefs.getString("flutter.zalo_ai_update_json_v1", null)

        var latestVer = ""
        var apkUrl = ""
        var expectedSize = 0L
        var expectedSha256 = ""
        var releaseNotes = ""

        try {
            val apiUrl = java.net.URL("https://api.github.com/repos/$owner/$repo/releases/latest")
            val conn = (apiUrl.openConnection() as java.net.HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 15000
                readTimeout = 15000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                if (!savedEtag.isNullOrBlank() && !savedJsonStr.isNullOrBlank()) {
                    setRequestProperty("If-None-Match", savedEtag)
                }
            }
            val code = conn.responseCode
            var jsonBody: String? = null
            if (code == 304 && !savedJsonStr.isNullOrBlank()) {
                jsonBody = savedJsonStr
            } else if (code == 200) {
                jsonBody = conn.inputStream.bufferedReader().use { it.readText() }
                val newEtag = conn.getHeaderField("ETag")
                flutterPrefs.edit()
                    .apply {
                        if (!newEtag.isNullOrBlank()) putString("flutter.zalo_ai_update_etag_v1", newEtag)
                        putString("flutter.zalo_ai_update_json_v1", jsonBody)
                    }
                    .apply()
            } else if (code == 403 || code == 429) {
                // Dự phòng khi gặp 403/Rate Limit: gọi /releases/latest với followRedirects=false
                val webConn = (java.net.URL("https://github.com/$owner/$repo/releases/latest").openConnection() as java.net.HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = false
                    connectTimeout = 15000
                    readTimeout = 15000
                    setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                }
                val loc = webConn.getHeaderField("Location") ?: ""
                webConn.disconnect()
                val tagM = Regex("/releases/tag/[vV]?(\\d+\\.\\d+\\.\\d+)").find(loc)
                if (tagM != null) {
                    latestVer = tagM.groupValues[1]
                    apkUrl = "https://github.com/$owner/$repo/releases/download/v$latestVer/Zalo-Tools-DNT-v$latestVer-Android.apk"
                    try {
                        val headConn = (java.net.URL(apkUrl).openConnection() as java.net.HttpURLConnection).apply {
                            requestMethod = "HEAD"
                            instanceFollowRedirects = true
                            connectTimeout = 15000
                            readTimeout = 15000
                            setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                        }
                        if (headConn.responseCode in 200..299) {
                            expectedSize = headConn.contentLengthLong.coerceAtLeast(0L)
                        }
                        headConn.disconnect()
                    } catch (_: Exception) {}
                }
            }
            conn.disconnect()

            if (!jsonBody.isNullOrBlank()) {
                val obj = org.json.JSONObject(jsonBody)
                val tag = obj.optString("tag_name", "").trim()
                val m = Regex("(\\d+\\.\\d+\\.\\d+)").find(tag)
                latestVer = m?.groupValues?.get(1) ?: tag.removePrefix("v").removePrefix("V")
                releaseNotes = obj.optString("body", "")
                val assets = obj.optJSONArray("assets")
                if (assets != null) {
                    for (i in 0 until assets.length()) {
                        val a = assets.optJSONObject(i) ?: continue
                        val name = a.optString("name", "")
                        if (name.lowercase().endsWith(".apk")) {
                            apkUrl = a.optString("browser_download_url", "")
                            expectedSize = a.optLong("size", 0L)
                            val dig = a.optString("digest", "").trim()
                            if (dig.lowercase().startsWith("sha256:")) {
                                val h = dig.substring(7).trim()
                                if (h.length == 64) expectedSha256 = h
                            }
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {
            return
        }

        if (latestVer.isBlank() || apkUrl.isBlank() || compareSemVer(latestVer, currentVer) <= 0) return

        val safeVer = latestVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
        val outFile = java.io.File(updateDir, "zalo_tools_dnt_v$safeVer.apk")
        val tmpFile = java.io.File(updateDir, "zalo_tools_dnt_v$safeVer.apk.part")

        // Kiểm tra lại file .apk đã lưu sẵn trước khi báo sẵn sàng cài
        if (outFile.exists()) {
            val check = MainActivity.verifyApkIntegrityStatic(this, outFile.absolutePath, expectedSize, expectedSha256)
            if (check["ok"] == true) {
                val sizeLbl = String.format(java.util.Locale.US, "%.1f MB", outFile.length() / (1024.0 * 1024.0))
                MainActivity.showUpdateReadyNotifStatic(this, latestVer, outFile.absolutePath, releaseNotes, sizeLbl)
                return
            } else {
                try { outFile.delete() } catch (_: Exception) {}
            }
        }

        // Dọn các file .apk bản cũ
        updateDir.listFiles()?.forEach { f ->
            if (f.isFile && f.name.endsWith(".apk") && f.name != outFile.name) {
                try { f.delete() } catch (_: Exception) {}
            }
        }

        // Tải an toàn: Atomic .part + Range Resume + Fail-Fast Header/Magic/Overflow + Streaming SHA-256 + 3x clean retry
        for (attempt in 0 until 3) {
            var conn: java.net.HttpURLConnection? = null
            try {
                var existing = if (tmpFile.exists()) tmpFile.length() else 0L
                if (existing > 0L) {
                    var validPartHead = false
                    if (existing >= 4L && (expectedSize <= 0L || existing < expectedSize)) {
                        try {
                            val h = ByteArray(4)
                            java.io.FileInputStream(tmpFile).use { fis ->
                                if (fis.read(h) == 4 && h[0] == 0x50.toByte() && h[1] == 0x4B.toByte() && h[2] == 0x03.toByte() && h[3] == 0x04.toByte()) {
                                    validPartHead = true
                                }
                            }
                        } catch (_: Exception) {}
                    }
                    if (!validPartHead) {
                        try { tmpFile.delete() } catch (_: Exception) {}
                        existing = 0L
                    }
                }

                conn = (java.net.URL(apkUrl).openConnection() as java.net.HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = true
                    connectTimeout = 25000
                    readTimeout = 45000
                    setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                    if (existing > 0L) {
                        setRequestProperty("Range", "bytes=$existing-")
                    }
                }
                val code = conn.responseCode
                if (code == 416) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    conn.disconnect()
                    Thread.sleep(1500L)
                    continue
                }
                if (code !in 200..299) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                val ctype = (conn.contentType ?: "").lowercase()
                if (ctype.startsWith("text/") || ctype.contains("application/json")) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                val isResume = (code == 206 && existing > 0L)
                if (!isResume && existing > 0L) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    existing = 0L
                }
                val respLen = conn.contentLengthLong
                if (expectedSize > 0L && respLen > 0L && (existing + respLen) != expectedSize) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                val totalTarget = if (expectedSize > 0L) expectedSize else if (respLen > 0L) (existing + respLen) else 0L
                val md = java.security.MessageDigest.getInstance("SHA-256")
                if (isResume && existing > 0L) {
                    val preBuf = ByteArray(65536)
                    java.io.FileInputStream(tmpFile).use { fis ->
                        while (true) {
                            val r = fis.read(preBuf)
                            if (r <= 0) break
                            md.update(preBuf, 0, r)
                        }
                    }
                }

                var received = existing
                var checkedHead = isResume
                var lastNotifMs = 0L
                val buf = ByteArray(65536)
                var aborted = false

                conn.inputStream.use { inp ->
                    java.io.FileOutputStream(tmpFile, isResume).use { fos ->
                        while (true) {
                            val n = inp.read(buf)
                            if (n <= 0) break
                            if (!checkedHead) {
                                checkedHead = true
                                val isPk = n >= 4 && buf[0] == 0x50.toByte() && buf[1] == 0x4B.toByte() && buf[2] == 0x03.toByte() && buf[3] == 0x04.toByte()
                                if (!isPk) {
                                    aborted = true
                                    break
                                }
                            }
                            received += n
                            if (expectedSize > 0L && received > expectedSize) {
                                aborted = true
                                break
                            }
                            md.update(buf, 0, n)
                            fos.write(buf, 0, n)
                            val tNow = System.currentTimeMillis()
                            if (tNow - lastNotifMs >= 700L) {
                                lastNotifMs = tNow
                                val pct = if (totalTarget > 0L) ((received * 100L) / totalTarget).toInt().coerceIn(0, 100) else -1
                                MainActivity.showUpdateProgressNotifStatic(this, latestVer, pct, received, totalTarget)
                            }
                        }
                        fos.flush()
                    }
                }
                conn.disconnect()

                if (aborted) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                val streamSha = md.digest().joinToString("") { "%02x".format(it) }
                if (expectedSha256.length == 64 && !streamSha.equals(expectedSha256, ignoreCase = true)) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                val check = MainActivity.verifyApkIntegrityStatic(this, tmpFile.absolutePath, expectedSize, expectedSha256)
                if (check["ok"] != true) {
                    try { tmpFile.delete() } catch (_: Exception) {}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }

                if (outFile.exists()) try { outFile.delete() } catch (_: Exception) {}
                if (tmpFile.renameTo(outFile)) {
                    val sizeLbl = String.format(java.util.Locale.US, "%.1f MB", outFile.length() / (1024.0 * 1024.0))
                    MainActivity.showUpdateReadyNotifStatic(this, latestVer, outFile.absolutePath, releaseNotes, sizeLbl)
                    return
                }
            } catch (_: Exception) {
                try { conn?.disconnect() } catch (_: Exception) {}
                try { tmpFile.delete() } catch (_: Exception) {}
                MainActivity.cancelUpdateProgressNotifStatic(this)
                if (attempt < 2) {
                    try { Thread.sleep(if (attempt == 0) 1500L else 3000L) } catch (_: Exception) {}
                }
            }
        }
        MainActivity.cancelUpdateProgressNotifStatic(this)
    }
}

class ZaloKeepAliveActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val appCtx = context.applicationContext
        when (intent?.action) {
            ZaloKeepAliveService.ACTION_TOGGLE_MUTE_NOTIF -> {
                val next = !ZaloKeepAliveService.isNotificationsTempMuted(appCtx)
                ZaloKeepAliveService.setNotificationsTempMuted(appCtx, next)
                if (next && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        nm?.activeNotifications?.forEach { sbn ->
                            if (sbn.id != 9901) {
                                try { nm.cancel(sbn.tag, sbn.id) } catch (_: Exception) {}
                            }
                        }
                    } catch (_: Exception) {}
                }
                ZaloKeepAliveService.refreshNotification(appCtx)
                MainActivity.dispatchQuickControlsChanged(appCtx)
                Toast.makeText(
                    appCtx,
                    if (next) "🔕 Đã tạm tắt thông báo Zalo Tools" else "🔔 Đã bật lại thông báo Zalo Tools",
                    Toast.LENGTH_SHORT
                ).show()
            }
            ZaloKeepAliveService.ACTION_TOGGLE_VOICE_MUTE -> {
                val next = !ZaloKeepAliveService.isVoiceTempMuted(appCtx)
                ZaloKeepAliveService.setVoiceTempMuted(appCtx, next)
                ZaloKeepAliveService.refreshNotification(appCtx)
                MainActivity.dispatchQuickControlsChanged(appCtx)
                Toast.makeText(
                    appCtx,
                    if (next) "🔇 Đã tạm tắt giọng đọc Zalo Tools" else "🔊 Đã bật lại giọng đọc Zalo Tools",
                    Toast.LENGTH_SHORT
                ).show()
            }
            ZaloKeepAliveService.ACTION_TOGGLE_AUTO_REPLY -> {
                val next = !ZaloKeepAliveService.isAutoReplyPaused(appCtx)
                ZaloKeepAliveService.setAutoReplyPaused(appCtx, next)
                ZaloKeepAliveService.syncAutoReplyPausedToFlutterPrefs(appCtx, next)
                ZaloKeepAliveService.refreshNotification(appCtx)
                MainActivity.dispatchQuickControlsChanged(appCtx)
                Toast.makeText(
                    appCtx,
                    if (next) "⏸ Đã tạm dừng AI tự trả lời" else "🤖 Đã bật lại AI tự trả lời",
                    Toast.LENGTH_SHORT
                ).show()
            }
            ZaloKeepAliveService.ACTION_ALERT_MUTE_ITEM -> {
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {
                        nm?.cancel(notifId)
                        for (i in -3..3) {
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {
                                try { nm?.cancel(cand) } catch (_: Exception) {}
                            }
                        }
                    }
                } catch (_: Exception) {}
                if (notifId > 0) {
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }
                if (sig.isNotBlank()) {
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "mute_item", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "mute_item", target, title, snippet)
                Toast.makeText(appCtx, "🔕 Đã tắt thông báo tin này", Toast.LENGTH_SHORT).show()
            }
            ZaloKeepAliveService.ACTION_ALERT_MARK_DONE -> {
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {
                        nm?.cancel(notifId)
                        for (i in -3..3) {
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {
                                try { nm?.cancel(cand) } catch (_: Exception) {}
                            }
                        }
                    }
                } catch (_: Exception) {}
                if (notifId > 0) {
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }
                if (sig.isNotBlank()) {
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "mark_done", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "mark_done", target, title, snippet)
                Toast.makeText(appCtx, "✅ Đã đánh dấu hoàn thành", Toast.LENGTH_SHORT).show()
            }
            ZaloKeepAliveService.ACTION_ALERT_CANCEL_ITEM -> {
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {
                        nm?.cancel(notifId)
                        for (i in -3..3) {
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {
                                try { nm?.cancel(cand) } catch (_: Exception) {}
                            }
                        }
                    }
                } catch (_: Exception) {}
                if (notifId > 0) {
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }
                if (sig.isNotBlank()) {
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "cancel_item", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "cancel_item", target, title, snippet)
                Toast.makeText(appCtx, "❌ Đã hủy lịch hẹn", Toast.LENGTH_SHORT).show()
            }
            ZaloKeepAliveService.ACTION_FIRE_SCHEDULED_ALERT -> {
                val notifId = intent.getIntExtra("notifId", 0)
                val sig = intent.getStringExtra("sig") ?: ""
                if (ZaloKeepAliveService.isNotificationsTempMuted(appCtx)) return
                if (sig.isNotBlank() && ZaloKeepAliveService.isMessageSigMuted(appCtx, sig)) return
                val channelId = intent.getStringExtra("channelId") ?: "zalo_dnt_alerts_inline_v1"
                val channelName = intent.getStringExtra("channelName") ?: "Thông báo Zalo Tools"
                val title = intent.getStringExtra("title") ?: "Thông báo Zalo Tools"
                val body = intent.getStringExtra("body") ?: ""
                val summary = intent.getStringExtra("summary") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val rawTitle = intent.getStringExtra("rawTitle") ?: title
                val snippet = intent.getStringExtra("snippet") ?: body
                val includeDone = intent.getBooleanExtra("includeDone", true)
                val urgent = intent.getBooleanExtra("urgent", false)
                try {
                    // Xóa thẻ cũ cùng notifId trước khi hiện thẻ lần mới (lần 2 tự thay thế lần 1, không chồng nhiều thẻ)
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0 && notifId != 9901) {
                        nm?.cancel(notifId)
                    }
                } catch (_: Exception) {}
                ZaloKeepAliveService.showAlertWithInlineButtons(
                    context = appCtx,
                    notifId = if (notifId > 0) notifId else (System.currentTimeMillis() % 100000).toInt(),
                    channelId = channelId,
                    channelName = channelName,
                    title = title,
                    body = body,
                    summary = summary,
                    target = target,
                    rawTitle = rawTitle,
                    snippet = snippet,
                    sig = sig,
                    includeDone = includeDone,
                    urgent = urgent,
                    onlyAlertOnce = false
                )
            }
        }
    }
}
