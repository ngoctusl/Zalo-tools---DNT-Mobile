package com.dnt.zalowatch.zalo_ai_assistant

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.RemoteInput
import androidx.core.app.NotificationCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.audiofx.LoudnessEnhancer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

class ZaloNotificationListenerService : NotificationListenerService() {
    data class CachedReply(
        val action: Notification.Action,
        val timestamp: Long
    )

    data class BufferedMsg(
        val sender: String,
        val text: String,
        val timestamp: Long
    )

    data class NativeTarget(
        val name: String,
        val isGroup: Boolean,
        val isMonitored: Boolean,
        val autoReplyEnabled: Boolean,
        val autoReplyMode: String,
        val autoReplyPrompt: String,
        val myRoleNote: String,
        val aiPersonaNotes: String,
        val knowledgeFiles: List<Pair<String, String>>,
        val speakNotification: Boolean,
        val voiceVolume: Float,
        val memberPronouns: Map<String, Pair<String, String>> = emptyMap()
    )

    data class NativeApiProfile(
        val name: String,
        val provider: String,
        val apiKey: String,
        val model: String,
        val baseUrl: String
    )

    companion object {
        @Volatile
        private var activeInstance: ZaloNotificationListenerService? = null
        @Volatile
        var isBgSpeaking: Boolean = false
        private val zaloPackages = setOf("com.zing.zalo", "com.zing.zalo.beta")
        private val replyByKey = ConcurrentHashMap<String, CachedReply>()
        private val replyByTitle = ConcurrentHashMap<String, CachedReply>()
        private val recentDedup = ConcurrentHashMap<String, Long>()
        private val selfEchoCache = ConcurrentHashMap<String, Long>()
        private val lastNativeReplyAt = ConcurrentHashMap<String, Long>()
        private val lastSubstantiveAt = ConcurrentHashMap<String, Long>()
        private val lastLocalQuickReplyAt = ConcurrentHashMap<String, Long>()
        private val nativeHistory = ConcurrentHashMap<String, MutableList<String>>()
        private val debounceBuffers = ConcurrentHashMap<String, MutableList<BufferedMsg>>()
        private val debounceTasks = ConcurrentHashMap<String, ScheduledFuture<*>>()
        private val latestKeyByTarget = ConcurrentHashMap<String, String>()
        private val latestTitleByTarget = ConcurrentHashMap<String, String>()
        private val worker = Executors.newScheduledThreadPool(2)
        private const val REPLY_TTL_MS = 30L * 60L * 1000L
        private const val NATIVE_LOG_PREFS = "zalo_dnt_native_logs"
        private const val NATIVE_LOG_KEY = "pending_logs_json"
        private val logLock = Any()

        private fun stripCountSuffix(raw: String): String {
            return raw.trim()
                .replace(Regex("[ \t]*[(][0-9]+[^)]*[)][ \t]*$"), "")
                .replace(Regex("[ \t]*•[ \t]*[0-9]+[ \t]+tin.*$", RegexOption.IGNORE_CASE), "")
                .trim()
        }

        private fun normalizeTitle(raw: String): String =
            stripCountSuffix(raw).lowercase().replace(Regex("[ \t\n\r]+"), " ")

        private val debugSnapshots = java.util.Collections.synchronizedList(mutableListOf<Map<String, Any>>())

        fun getDebugSnapshots(): List<Map<String, Any>> {
            synchronized(debugSnapshots) {
                return debugSnapshots.map { HashMap(it) }
            }
        }

        fun clearDebugSnapshots() {
            synchronized(debugSnapshots) {
                debugSnapshots.clear()
            }
        }

        private const val LEARNED_CH_PREFS = "zalo_learned_msg_channels_v1"
        private const val LEARNED_CH_KEY = "channels"
        private val learnedMsgChannels = java.util.Collections.synchronizedSet(mutableSetOf<String>())
        @Volatile
        private var learnedChannelsLoaded = false

        private fun ensureLearnedChannelsLoaded(context: Context) {
            if (learnedChannelsLoaded) return
            synchronized(learnedMsgChannels) {
                if (learnedChannelsLoaded) return
                try {
                    val sp = context.getSharedPreferences(LEARNED_CH_PREFS, Context.MODE_PRIVATE)
                    val saved = sp.getStringSet(LEARNED_CH_KEY, emptySet()) ?: emptySet()
                    learnedMsgChannels.addAll(saved.filter { it.isNotBlank() })
                } catch (_: Exception) {}
                learnedChannelsLoaded = true
            }
        }

        private fun learnMessageChannel(context: Context, channelId: String) {
            val clean = channelId.trim()
            if (clean.isEmpty()) return
            ensureLearnedChannelsLoaded(context)
            var added = false
            synchronized(learnedMsgChannels) {
                if (learnedMsgChannels.add(clean)) {
                    added = true
                }
            }
            if (added) {
                try {
                    val sp = context.getSharedPreferences(LEARNED_CH_PREFS, Context.MODE_PRIVATE)
                    val copy = synchronized(learnedMsgChannels) { HashSet(learnedMsgChannels) }
                    sp.edit().putStringSet(LEARNED_CH_KEY, copy).apply()
                } catch (_: Exception) {}
            }
        }

        fun getLearnedChannels(context: Context): List<String> {
            ensureLearnedChannelsLoaded(context)
            synchronized(learnedMsgChannels) {
                return learnedMsgChannels.sorted()
            }
        }

        private fun recordDebugSnapshot(
            pkg: String,
            channelId: String,
            category: String,
            flags: Int,
            isGroupSummary: Boolean,
            isGroupConv: Boolean,
            title: String,
            convTitle: String,
            extraKeys: List<String>,
            extractedCount: Int,
            hasReplyAction: Boolean,
            decision: String
        ) {
            val snap = mapOf<String, Any>(
                "ts" to System.currentTimeMillis(),
                "pkg" to pkg,
                "channelId" to channelId,
                "category" to category,
                "flags" to flags,
                "isGroupSummary" to isGroupSummary,
                "isGroupConversation" to isGroupConv,
                "title" to title,
                "conversationTitle" to convTitle,
                "extraKeys" to extraKeys.take(20),
                "extractedCount" to extractedCount,
                "hasReplyAction" to hasReplyAction,
                "decision" to decision
            )
            synchronized(debugSnapshots) {
                debugSnapshots.add(0, snap)
                while (debugSnapshots.size > 25) {
                    debugSnapshots.removeAt(debugSnapshots.size - 1)
                }
            }
        }

        private fun isBlockedNonMessageChannelOrCategory(notification: Notification): String? {
            val cat = (notification.category ?: "").lowercase()
            if (cat in setOf("call", "progress", "service", "status", "promo", "recommendation", "transport", "alarm", "sys")) {
                return "blocked_category:$cat"
            }
            val ch = if (Build.VERSION.SDK_INT >= 26) (notification.channelId ?: "").lowercase() else ""
            if (ch.isNotEmpty()) {
                val badTokens = listOf("call", "voip", "ring", "download", "upload", "sync", "backup", "birthday", "feed", "diary", "promo", "service", "foreground", "media_player")
                for (tok in badTokens) {
                    if (ch.contains(tok)) return "blocked_channel:$ch"
                }
            }
            return null
        }

        private fun isNoiseLine(raw: String): Boolean {
            val low = raw.trim().lowercase()
            if (low.isEmpty()) return true
            if (low.startsWith("bạn:") || low.startsWith("tôi:") || low.startsWith("me:")) return true
            val noiseExactOrSub = listOf(
                "đang gọi",
                "cuộc gọi đến",
                "cuộc gọi nhỡ",
                "cuộc gọi video",
                "cuộc gọi thoại",
                "đã thu hồi tin nhắn",
                "đã thu hồi một tin nhắn",
                "hôm nay là sinh nhật",
                "đã bày tỏ cảm xúc",
                "đã thích tin nhắn",
                "đã thả cảm xúc",
                "đang nhập...",
                "đang tải tệp",
                "đang gửi tệp",
                "đã tham gia nhóm",
                "đã rời nhóm",
                "đã đổi tên nhóm",
                "đã đổi ảnh nhóm"
            )
            for (n in noiseExactOrSub) {
                if (low.contains(n)) return true
            }
            if (Regex("^[0-9]+[ \t]+tin nhắn mới").containsMatchIn(low)) return true
            if (Regex("^bạn có[ \t]+[0-9]+[ \t]+tin nhắn").containsMatchIn(low)) return true
            if (Regex("^có[ \t]+[0-9]+[ \t]+tin nhắn").containsMatchIn(low)) return true
            return false
        }

        fun ensureBound(context: Context) {
            if (activeInstance != null) return
            try {
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    "enabled_notification_listeners"
                )?.contains(context.packageName) == true
                if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    requestRebind(
                        ComponentName(context, ZaloNotificationListenerService::class.java)
                    )
                }
            } catch (_: Exception) {}
        }

        fun acquireShortWakeLock(context: Context, durationMs: Long = 30000L) {
            try {
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
                val wl = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "ZaloToolsDNT:LockScreenReply"
                )
                wl.setReferenceCounted(false)
                wl.acquire(durationMs)
            } catch (_: Exception) {}
        }

        fun sendQuickReply(context: Context, key: String, title: String, replyText: String): Boolean {
            val cleanText = replyText.trim()
            if (cleanText.isEmpty()) return false
            val now = System.currentTimeMillis()
            var cached = if (key.isNotEmpty()) replyByKey[key] else null
            if (cached != null && now - cached.timestamp > REPLY_TTL_MS) {
                cached = null
            }
            if (cached == null && title.isNotEmpty()) {
                val norm = normalizeTitle(title)
                val byTitle = replyByTitle[norm]
                if (byTitle != null && now - byTitle.timestamp <= REPLY_TTL_MS) {
                    cached = byTitle
                } else if (norm.length >= 2) {
                    for ((k, v) in replyByTitle.entries) {
                        if (now - v.timestamp <= REPLY_TTL_MS && (k == norm || k.startsWith("$norm (") || k.endsWith("@ $norm"))) {
                            cached = v
                            break
                        }
                    }
                }
            }
            val targetCached = cached ?: return false
            if (now - targetCached.timestamp > REPLY_TTL_MS) return false
            val remoteInputs = targetCached.action.remoteInputs ?: return false
            if (remoteInputs.isEmpty()) return false

            return try {
                val intent = Intent()
                val bundle = Bundle()
                for (ri in remoteInputs) {
                    bundle.putCharSequence(ri.resultKey, cleanText)
                }
                RemoteInput.addResultsToIntent(remoteInputs, intent, bundle)
                targetCached.action.actionIntent.send(context, 0, intent)
                if (title.isNotEmpty()) {
                    selfEchoCache["${normalizeTitle(title)}|${cleanText.lowercase()}"] = now
                }
                true
            } catch (_: Exception) {
                false
            }
        }

        private const val AUTO_REPLY_CHANNEL_ID = "zalo_dnt_auto_reply_v1"
        private const val SIMULATED_BUBBLE_CHANNEL_ID = "zalo_dnt_bubble_v2"
        private val cachedZaloIntents = ConcurrentHashMap<String, PendingIntent>()

        fun cacheZaloContentIntent(targetName: String, pi: PendingIntent?) {
            val k = targetName.trim().lowercase()
            if (k.isNotEmpty() && pi != null) {
                cachedZaloIntents[k] = pi
            }
        }

        fun openZaloConversation(context: Context, targetName: String): Boolean {
            val k = targetName.trim().lowercase()
            val cached = cachedZaloIntents[k]
            if (cached != null) {
                try {
                    cached.send()
                    return true
                } catch (_: Exception) {}
            }
            return try {
                val launch = context.packageManager.getLaunchIntentForPackage("com.zing.zalo")
                if (launch != null) {
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    context.startActivity(launch)
                    true
                } else {
                    false
                }
            } catch (_: Exception) {
                false
            }
        }

        private fun conversationNotificationId(targetName: String): Int {
            val key = targetName.trim().lowercase()
            var h = 0
            for (ch in key) {
                h = ((h * 31) + ch.code) and 0x7fffffff
            }
            return 700000 + (h % 20000)
        }

        private fun showAutoReplyNotification(
            context: Context,
            targetName: String,
            incomingSummary: String,
            replyText: String,
            usedApiName: String
        ) {
            showSimulatedBubbleNotification(
                context = context,
                targetName = targetName,
                incomingSummary = incomingSummary,
                replyText = replyText,
                usedApiName = usedApiName,
                isGroup = false
            )
        }

        fun showSimulatedBubbleNotification(
            context: Context,
            targetName: String,
            incomingSummary: String,
            replyText: String,
            usedApiName: String,
            isGroup: Boolean = false
        ) {
            if (ZaloKeepAliveService.isNotificationsTempMuted(context)) return
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(SIMULATED_BUBBLE_CHANNEL_ID) == null) {
                    val ch = NotificationChannel(
                        SIMULATED_BUBBLE_CHANNEL_ID,
                        "Bóng chat Zalo giả lập (AI)",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Hiện bóng chat & thông báo sau khi AI đọc và trả lời xong tin nhắn Zalo"
                        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            setAllowBubbles(true)
                        }
                    }
                    nm.createNotificationChannel(ch)
                }

                val convId = conversationNotificationId(targetName)
                val shortcutId = "zalo_bubble_$convId"
                val icon = IconCompat.createWithResource(context, context.applicationInfo.icon)

                val senderPerson = androidx.core.app.Person.Builder()
                    .setName(targetName)
                    .setIcon(icon)
                    .setImportant(true)
                    .build()
                val mePerson = androidx.core.app.Person.Builder()
                    .setName("Tôi (AI)")
                    .setIcon(icon)
                    .build()

                val bubbleIntent = Intent(context, ZaloBubbleActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    putExtra("targetName", targetName)
                    putExtra("incomingSummary", incomingSummary)
                    putExtra("replyText", replyText)
                    putExtra("usedApiName", usedApiName)
                    putExtra("isGroup", isGroup)
                }
                val bubbleFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val bubblePi = PendingIntent.getActivity(context, convId, bubbleIntent, bubbleFlags)

                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }

                val shortcut = ShortcutInfoCompat.Builder(context, shortcutId)
                    .setShortLabel(targetName)
                    .setLongLabel("Zalo • $targetName")
                    .setIcon(icon)
                    .setPerson(senderPerson)
                    .setLongLived(true)
                    .setIntent(bubbleIntent)
                    .build()
                try {
                    ShortcutManagerCompat.pushDynamicShortcut(context, shortcut)
                } catch (_: Exception) {}

                val bubbleData = NotificationCompat.BubbleMetadata.Builder(bubblePi, icon)
                    .setDesiredHeight(420)
                    .setAutoExpandBubble(false)
                    .setSuppressNotification(false)
                    .build()

                val nowMs = System.currentTimeMillis()
                val msgStyle = NotificationCompat.MessagingStyle(mePerson)
                msgStyle.setGroupConversation(isGroup)
                if (isGroup) msgStyle.setConversationTitle(targetName)
                if (incomingSummary.isNotBlank()) {
                    msgStyle.addMessage(incomingSummary, nowMs - 1000L, senderPerson)
                }
                msgStyle.addMessage("🤖 $replyText", nowMs, mePerson)

                val cachedZaloPi = cachedZaloIntents[targetName.trim().lowercase()]
                val openZaloPi = cachedZaloPi ?: run {
                    val zaloLaunch = context.packageManager.getLaunchIntentForPackage("com.zing.zalo")
                        ?: Intent(context, ZaloBubbleActivity::class.java).apply {
                            putExtra("targetName", targetName)
                            putExtra("incomingSummary", incomingSummary)
                            putExtra("replyText", replyText)
                            putExtra("autoOpenZalo", true)
                        }
                    PendingIntent.getActivity(context, convId + 50000, zaloLaunch, piFlags)
                }

                val muteIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {
                    action = ZaloKeepAliveService.ACTION_TOGGLE_MUTE_NOTIF
                }
                val mutePi = PendingIntent.getBroadcast(context, 102, muteIntent, piFlags)

                val notif = NotificationCompat.Builder(context, SIMULATED_BUBBLE_CHANNEL_ID)
                    .setSmallIcon(context.applicationInfo.icon)
                    .setContentTitle("💬 $targetName")
                    .setContentText("🤖 $replyText")
                    .setSubText(usedApiName)
                    .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                    .setStyle(msgStyle)
                    .setShortcutId(shortcutId)
                    .setBubbleMetadata(bubbleData)
                    .addPerson(senderPerson)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .addAction(0, "Mở Zalo", openZaloPi)
                    .addAction(0, "Tạm tắt T.báo", mutePi)
                    .setAutoCancel(true)
                    .setContentIntent(openZaloPi)
                    .build()
                nm.notify(convId, notif)
            } catch (_: Exception) {}
        }

        private fun appendNativeLog(
            context: Context,
            isError: Boolean,
            targetName: String,
            title: String,
            content: String,
            triggerSummary: String,
            usedApiName: String
        ) {
            synchronized(logLock) {
                try {
                    val prefs = context.getSharedPreferences(NATIVE_LOG_PREFS, Context.MODE_PRIVATE)
                    val existing = prefs.getString(NATIVE_LOG_KEY, "[]") ?: "[]"
                    val arr = try { JSONArray(existing) } catch (_: Exception) { JSONArray() }
                    val obj = JSONObject()
                    obj.put("isError", isError)
                    obj.put("targetName", targetName)
                    obj.put("title", title)
                    obj.put("content", content)
                    obj.put("triggerSummary", triggerSummary)
                    obj.put("usedApiName", usedApiName)
                    obj.put("timestamp", System.currentTimeMillis())
                    arr.put(obj)
                    val trimmed = JSONArray()
                    val start = maxOf(0, arr.length() - 50)
                    for (i in start until arr.length()) {
                        trimmed.put(arr.get(i))
                    }
                    prefs.edit().putString(NATIVE_LOG_KEY, trimmed.toString()).apply()
                } catch (_: Exception) {}
            }
        }

        fun drainNativeReplyLogs(context: Context): List<Map<String, Any>> {
            val out = mutableListOf<Map<String, Any>>()
            synchronized(logLock) {
                try {
                    val prefs = context.getSharedPreferences(NATIVE_LOG_PREFS, Context.MODE_PRIVATE)
                    val raw = prefs.getString(NATIVE_LOG_KEY, "[]") ?: "[]"
                    prefs.edit().remove(NATIVE_LOG_KEY).apply()
                    val arr = JSONArray(raw)
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        out.add(
                            mapOf(
                                "isError" to o.optBoolean("isError", false),
                                "targetName" to o.optString("targetName", ""),
                                "title" to o.optString("title", ""),
                                "content" to o.optString("content", ""),
                                "triggerSummary" to o.optString("triggerSummary", ""),
                                "usedApiName" to o.optString("usedApiName", ""),
                                "timestamp" to o.optLong("timestamp", System.currentTimeMillis())
                            )
                        )
                    }
                } catch (_: Exception) {}
            }
            return out
        }

        fun getActiveZaloConversations(): List<Map<String, Any>> {
            val svc = activeInstance ?: return emptyList()
            val out = mutableListOf<Map<String, Any>>()
            val seen = HashSet<String>()
            try {
                val active = svc.activeNotifications ?: return emptyList()
                for (sbn in active) {
                    if (!zaloPackages.contains(sbn.packageName)) continue
                    val notif = sbn.notification ?: continue
                    if ((notif.flags and Notification.FLAG_GROUP_SUMMARY) != 0) continue
                    if ((notif.flags and Notification.FLAG_ONGOING_EVENT) != 0) continue
                    val extras = notif.extras ?: continue
                    val rawTitle = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
                        ?: extras.getCharSequence(Notification.EXTRA_TITLE)
                        ?: "").toString().trim()
                    val title = stripCountSuffix(rawTitle)
                    if (title.isEmpty()) continue
                    val key = normalizeTitle(title)
                    if (!seen.add(key)) continue
                    val preview = (extras.getCharSequence(Notification.EXTRA_TEXT)
                        ?: extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                        ?: "").toString().trim()
                    val isGroup = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE) != null
                    out.add(
                        mapOf(
                            "name" to title,
                            "preview" to preview,
                            "isGroup" to isGroup
                        )
                    )
                }
            } catch (_: Exception) {}
            return out
        }
    }

    private var tts: TextToSpeech? = null
    @Volatile
    private var ttsReady = false

    override fun onListenerConnected() {
        super.onListenerConnected()
        activeInstance = this
        initTtsIfNeeded()
    }

    private data class BgTtsItem(
        val text: String,
        val volume: Float,
        val streamName: String,
        val speechRate: Float,
        val boostDb: Int,
        val maxStreamVolume: Boolean
    )

    private val bgTtsHandler = Handler(Looper.getMainLooper())
    private val bgTtsQueue = java.util.ArrayDeque<BgTtsItem>()
    private var bgCurrentText: String = ""
    private var bgTtsWatchdog: Runnable? = null

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        if (activeInstance === this) activeInstance = null
        bgTtsHandler.post {
            bgTtsQueue.clear()
            bgTtsWatchdog?.let { bgTtsHandler.removeCallbacks(it) }
            bgTtsWatchdog = null
            isBgSpeaking = false
            bgCurrentText = ""
            cleanupBgPlayback()
        }
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {}
        tts = null
        ttsReady = false
    }

    private fun initTtsIfNeeded() {
        if (tts != null) return
        try {
            tts = TextToSpeech(applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    try {
                        tts?.language = Locale("vi", "VN")
                        ttsReady = true
                        bgTtsHandler.post { playNextBgTts() }
                    } catch (_: Exception) {}
                }
            }
        } catch (_: Exception) {}
    }

    private var bgMediaPlayer: MediaPlayer? = null
    private var bgLoudness: LoudnessEnhancer? = null
    private var bgFocusReq: AudioFocusRequest? = null
    private var bgSavedStreamType: Int? = null
    private var bgSavedStreamVol: Int? = null
    private var bgWavFile: File? = null

    private fun cleanupBgPlayback() {
        try { bgLoudness?.enabled = false } catch (_: Exception) {}
        try { bgLoudness?.release() } catch (_: Exception) {}
        bgLoudness = null
        try { bgMediaPlayer?.stop() } catch (_: Exception) {}
        try { bgMediaPlayer?.release() } catch (_: Exception) {}
        bgMediaPlayer = null
        try { bgWavFile?.delete() } catch (_: Exception) {}
        bgWavFile = null
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val sType = bgSavedStreamType
        val sVol = bgSavedStreamVol
        bgSavedStreamType = null
        bgSavedStreamVol = null
        if (am != null && sType != null && sVol != null) {
            try { am.setStreamVolume(sType, sVol, 0) } catch (_: Exception) {}
        }
        if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            bgFocusReq?.let { req ->
                try { am.abandonAudioFocusRequest(req) } catch (_: Exception) {}
            }
            bgFocusReq = null
        }
    }

    private fun finishBgTtsAndAdvance() {
        bgTtsWatchdog?.let { bgTtsHandler.removeCallbacks(it) }
        bgTtsWatchdog = null
        cleanupBgPlayback()
        isBgSpeaking = false
        bgCurrentText = ""
        if (bgTtsQueue.isNotEmpty()) {
            bgTtsHandler.postDelayed({ playNextBgTts() }, 400L)
        }
    }

    private fun speakNative(
        text: String,
        volume: Float,
        streamName: String = "alarm",
        speechRate: Float = 0.48f,
        boostDb: Int = 10,
        maxStreamVolume: Boolean = true
    ) {
        val clean = normalizeVietnameseForTts(text)
        if (clean.isEmpty()) return
        // Prefer MainActivity's unified FIFO TTS queue when alive and bg queue is idle
        // so incoming message TTS and "Đã trả lời..." TTS strictly play sequentially.
        if (!isBgSpeaking && bgTtsQueue.isEmpty() && MainActivity.enqueueTtsFromNative(
                clean, volume, speechRate, streamName, boostDb, maxStreamVolume
            )
        ) {
            return
        }
        bgTtsHandler.post {
            if (clean == bgCurrentText || bgTtsQueue.peekLast()?.text == clean) {
                return@post
            }
            while (bgTtsQueue.size >= 6) {
                bgTtsQueue.pollFirst()
            }
            bgTtsQueue.addLast(
                BgTtsItem(clean, volume, streamName, speechRate, boostDb, maxStreamVolume)
            )
            initTtsIfNeeded()
            if (ttsReady && !isBgSpeaking) {
                playNextBgTts()
            }
        }
    }

    private fun playNextBgTts() {
        if (isBgSpeaking) return
        val item = bgTtsQueue.pollFirst() ?: return
        val ttsEngine = tts
        if (ttsEngine == null || !ttsReady) {
            bgTtsQueue.addFirst(item)
            return
        }
        isBgSpeaking = true
        bgCurrentText = item.text
        val wd = Runnable {
            if (isBgSpeaking) {
                finishBgTtsAndAdvance()
            }
        }
        bgTtsWatchdog?.let { bgTtsHandler.removeCallbacks(it) }
        bgTtsWatchdog = wd
        bgTtsHandler.postDelayed(wd, 45000L)

        try {
            cleanupBgPlayback()
            val (usage, streamType) = when (item.streamName.lowercase()) {
                "media", "music" -> Pair(AudioAttributes.USAGE_MEDIA, AudioManager.STREAM_MUSIC)
                "notification", "ring" -> Pair(AudioAttributes.USAGE_NOTIFICATION, AudioManager.STREAM_NOTIFICATION)
                else -> Pair(AudioAttributes.USAGE_ALARM, AudioManager.STREAM_ALARM)
            }
            val safeVol = item.volume.coerceIn(0.1f, 1.0f)
            val safeBoost = item.boostDb.coerceIn(0, 15)
            val attrs = AudioAttributes.Builder()
                .setUsage(usage)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            ttsEngine.setAudioAttributes(attrs)
            ttsEngine.setSpeechRate((item.speechRate * 2.0f).coerceIn(0.5f, 1.8f))
            val directGain = (safeVol * safeVol).coerceIn(0.02f, 1.0f)
            val params = Bundle()
            params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, directGain)
            params.putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, streamType)

            val fallback = {
                val fbId = "zalo_bg_fb_${System.currentTimeMillis()}"
                try {
                    ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {
                            if (utteranceId == fbId) {
                                bgTtsHandler.post { finishBgTtsAndAdvance() }
                            }
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            if (utteranceId == fbId) {
                                bgTtsHandler.post { finishBgTtsAndAdvance() }
                            }
                        }
                    })
                    val r = ttsEngine.speak(item.text, TextToSpeech.QUEUE_ADD, params, fbId)
                    if (r != TextToSpeech.SUCCESS) {
                        bgTtsHandler.post { finishBgTtsAndAdvance() }
                    }
                } catch (_: Exception) {
                    bgTtsHandler.post { finishBgTtsAndAdvance() }
                }
            }

            if (safeBoost <= 0 && !item.maxStreamVolume) {
                fallback()
                return
            }

            val uttId = "zalo_bg_wav_${System.currentTimeMillis()}"
            val wavFile = File(cacheDir, "$uttId.wav")
            bgWavFile = wavFile
            ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    if (utteranceId != uttId) return
                    if (!wavFile.exists() || wavFile.length() < 64L) {
                        bgTtsHandler.post { fallback() }
                        return
                    }
                    bgTtsHandler.post {
                        try {
                            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                            if (am != null) {
                                if (item.maxStreamVolume) {
                                    try {
                                        bgSavedStreamType = streamType
                                        bgSavedStreamVol = am.getStreamVolume(streamType)
                                        val maxV = am.getStreamMaxVolume(streamType)
                                        val targetStreamVol = Math.round(maxV * safeVol).coerceIn(1, maxV)
                                        am.setStreamVolume(streamType, targetStreamVol, 0)
                                    } catch (_: Exception) {}
                                }
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                                        .setAudioAttributes(attrs)
                                        .build()
                                    bgFocusReq = req
                                    try { am.requestAudioFocus(req) } catch (_: Exception) {}
                                }
                            }
                            val mp = MediaPlayer()
                            bgMediaPlayer = mp
                            mp.setAudioAttributes(attrs)
                            mp.setDataSource(wavFile.absolutePath)
                            val mpGain = if (item.maxStreamVolume) 1.0f else (safeVol * safeVol).coerceIn(0.02f, 1.0f)
                            mp.setVolume(mpGain, mpGain)
                            mp.setOnCompletionListener { bgTtsHandler.post { finishBgTtsAndAdvance() } }
                            mp.setOnErrorListener { _, _, _ ->
                                bgTtsHandler.post { finishBgTtsAndAdvance() }
                                true
                            }
                            mp.prepare()
                            val effectiveBoost = if (safeBoost > 0 && safeVol >= 0.75f) Math.round(safeBoost * ((safeVol - 0.75f) / 0.25f)) else 0
                            if (effectiveBoost > 0) {
                                try {
                                    val le = LoudnessEnhancer(mp.audioSessionId)
                                    le.setTargetGain(effectiveBoost * 100)
                                    le.enabled = true
                                    bgLoudness = le
                                } catch (_: Exception) {}
                            }
                            mp.start()
                        } catch (_: Exception) {
                            cleanupBgPlayback()
                            fallback()
                        }
                    }
                }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    if (utteranceId == uttId) {
                        bgTtsHandler.post {
                            cleanupBgPlayback()
                            fallback()
                        }
                    }
                }
            })
            val res = ttsEngine.synthesizeToFile(item.text, params, wavFile, uttId)
            if (res != TextToSpeech.SUCCESS) {
                cleanupBgPlayback()
                fallback()
            }
        } catch (_: Exception) {
            finishBgTtsAndAdvance()
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!zaloPackages.contains(sbn.packageName)) return
        replyByKey.remove(sbn.key)
    }

    private fun loadFlutterPrefs(): Pair<JSONObject?, List<NativeTarget>> {
        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val settingsRaw = prefs.getString("flutter.zalo_ai_settings_v1", null)
        val targetsRaw = prefs.getString("flutter.zalo_ai_targets_v1", null)
        val settingsJson = try {
            if (!settingsRaw.isNullOrEmpty()) JSONObject(settingsRaw) else null
        } catch (_: Exception) { null }

        val targetsList = mutableListOf<NativeTarget>()
        try {
            if (!targetsRaw.isNullOrEmpty()) {
                val arr = JSONArray(targetsRaw)
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val name = o.optString("name", "").trim()
                    if (name.isEmpty()) continue
                    val lvl = o.optString("alertLevel", "phoneNotification")
                    val speakDefault = lvl == "soundAndVoice"
                    val kbList = mutableListOf<Pair<String, String>>()
                    val kbArr = o.optJSONArray("knowledgeFiles")
                    if (kbArr != null) {
                        for (j in 0 until kbArr.length()) {
                            val kf = kbArr.optJSONObject(j) ?: continue
                            val kName = kf.optString("name", "").trim()
                            val kText = kf.optString("contentText", "").trim()
                            if (kName.isNotEmpty() && kText.isNotEmpty()) {
                                kbList.add(Pair(kName, kText))
                            }
                        }
                    }
                    val mpMap = mutableMapOf<String, Pair<String, String>>()
                    val mpArr = o.optJSONArray("memberPronouns")
                    if (mpArr != null) {
                        for (mi in 0 until mpArr.length()) {
                            val mo = mpArr.optJSONObject(mi) ?: continue
                            val mName = normalizeTitle(mo.optString("memberName", ""))
                            val myP = mo.optString("myPronoun", "").trim()
                            val theirP = mo.optString("theirPronoun", "").trim()
                            if (mName.isNotEmpty() && myP.isNotEmpty() && theirP.isNotEmpty()) {
                                mpMap[mName] = Pair(myP, theirP)
                            }
                        }
                    }
                    targetsList.add(
                        NativeTarget(
                            name = name,
                            isGroup = o.optBoolean("isGroup", false),
                            isMonitored = o.optBoolean("isMonitored", false),
                            autoReplyEnabled = o.optBoolean("autoReplyEnabled", false),
                            autoReplyMode = o.optString("autoReplyMode", "whenNeeded"),
                            autoReplyPrompt = o.optString("autoReplyPrompt", ""),
                            myRoleNote = o.optString("myRoleNote", ""),
                            aiPersonaNotes = o.optString("aiPersonaNotes", "").trim(),
                            knowledgeFiles = kbList,
                            speakNotification = if (o.has("speakNotification")) o.optBoolean("speakNotification", speakDefault) else speakDefault,
                            voiceVolume = o.optDouble("voiceVolume", 0.8).toFloat().coerceIn(0.1f, 1.0f),
                            memberPronouns = mpMap
                        )
                    )
                }
            }
        } catch (_: Exception) {}
        return Pair(settingsJson, targetsList)
    }

    private fun matchTarget(title: String, targets: List<NativeTarget>): NativeTarget? {
        val wanted = normalizeTitle(title)
        if (wanted.isEmpty()) return null
        for (t in targets) {
            if (!t.isMonitored) continue
            if (normalizeTitle(t.name) == wanted) return t
        }
        for (t in targets) {
            if (!t.isMonitored) continue
            val tn = normalizeTitle(t.name)
            if (tn.length >= 2 && (wanted.startsWith("$tn (") || wanted.endsWith("@ $tn"))) {
                return t
            }
        }
        return null
    }

    private fun loadActiveProfiles(settingsJson: JSONObject): List<NativeApiProfile> {
        val out = mutableListOf<NativeApiProfile>()
        val arr = settingsJson.optJSONArray("apiProfiles") ?: return out
        val dedicatedAutoReplyId = settingsJson.optString("apiIdForAutoReply", "").trim()
        val primaryId = if (dedicatedAutoReplyId.isNotEmpty()) dedicatedAutoReplyId else settingsJson.optString("activeApiId", settingsJson.optString("primaryApiProfileId", ""))
        val all = mutableListOf<Pair<Boolean, NativeApiProfile>>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (!o.optBoolean("enabled", true)) continue
            val key = o.optString("apiKey", "").trim()
            if (key.isEmpty()) continue
            val provider = o.optString("provider", "gemini")
            var model = o.optString("model", "").trim()
            if (provider == "gemini" && (model.isEmpty() || model.contains("2.5-flash") || model.contains("2.0-flash") || model.contains("1.5-"))) {
                model = "gemini-3.5-flash-lite"
            }
            val profile = NativeApiProfile(
                name = o.optString("name", provider),
                provider = provider,
                apiKey = key,
                model = if (model.isNotEmpty()) model else "gemini-3.5-flash-lite",
                baseUrl = o.optString("baseUrl", "").trim()
            )
            all.add(Pair(o.optString("id", "") == primaryId, profile))
        }
        all.sortedByDescending { it.first }.forEach { out.add(it.second) }
        return out
    }

    private fun foldVietnamese(raw: String): String {
        val nfd = java.text.Normalizer.normalize(raw.lowercase(), java.text.Normalizer.Form.NFD)
        val out = StringBuilder(nfd.length)
        for (ch in nfd) {
            if (Character.getType(ch) != Character.NON_SPACING_MARK.toInt()) {
                out.append(if (ch == 'đ') 'd' else ch)
            }
        }
        return out.toString()
    }

    private fun selectRelevantKnowledge(content: String, queryText: String, maxChars: Int): String {
        val trimmed = content.trim()
        if (trimmed.length <= maxChars) return trimmed
        val lines = trimmed.lines()
        if (lines.size <= 15) return trimmed.substring(0, maxChars) + "..."
        val tokens = foldVietnamese(queryText)
            .split(Regex("[^a-z0-9]+"))
            .filter { it.length >= 2 }
            .distinct()
        val picked = LinkedHashSet<Int>()
        val headerCount = minOf(10, lines.size)
        for (i in 0 until headerCount) picked.add(i)
        if (tokens.isNotEmpty()) {
            val scored = mutableListOf<Pair<Int, Int>>()
            for (i in headerCount until lines.size) {
                val ln = lines[i].trim()
                if (ln.isEmpty()) continue
                val folded = foldVietnamese(ln)
                var score = 0
                for (tok in tokens) {
                    if (folded.contains(tok)) score += if (tok.length >= 4) 3 else 1
                }
                if (score > 0) scored.add(Pair(i, score))
            }
            scored.sortByDescending { it.second }
            for (entry in scored.take(55)) {
                val idx = entry.first
                if (idx > 0) picked.add(idx - 1)
                picked.add(idx)
                if (idx + 1 < lines.size) picked.add(idx + 1)
            }
        }
        val ordered = picked.sorted()
        val out = StringBuilder()
        var prev = -1
        for (idx in ordered) {
            val ln = lines[idx]
            if (out.length + ln.length + 8 > maxChars) break
            if (prev >= 0 && idx > prev + 1) out.append("...\n")
            out.append(ln).append("\n")
            prev = idx
        }
        return out.toString().trim()
    }

    private fun formatIsoShortDate(iso: String): String {
        val t = iso.trim()
        if (t.length >= 10 && t[4] == '-' && t[7] == '-') {
            val dd = t.substring(8, 10)
            val mm = t.substring(5, 7)
            val hhmm = if (t.length >= 16 && (t[10] == 'T' || t[10] == ' ')) " " + t.substring(11, 16) else ""
            return "$dd/$mm$hhmm"
        }
        return ""
    }

    private fun resolveDirectionalPronouns(
        target: NativeTarget,
        hist: List<String>?,
        batch: List<BufferedMsg>
    ): Pair<String, String>? {
        val primarySender = normalizeTitle(batch.lastOrNull()?.sender ?: target.name)
        val targetNorm = normalizeTitle(target.name)
        target.memberPronouns[primarySender]?.let { return it }
        target.memberPronouns[targetNorm]?.let { return it }
        for ((k, v) in target.memberPronouns) {
            if (k.length >= 2 && (primarySender.contains(k) || k.contains(primarySender))) {
                return v
            }
        }

        val notesCombined = (target.myRoleNote + "\n" + target.aiPersonaNotes).trim()
        if (notesCombined.isNotEmpty()) {
            val explicitDirRe = Regex(
                "xưng\\s+(cháu|con|em|anh|chị|tôi|mình|thầy|cô)\\s*[-–—,/]\\s*(?:gọi|xưng hô với)?\\s*(?:đối phương|người nhắn|họ|mọi người)?\\s*(?:là\\s+)?(cô|chú|bác|ông|bà|anh|chị|em|thầy|bạn|phụ huynh|cháu|con)",
                RegexOption.IGNORE_CASE
            )
            explicitDirRe.find(notesCombined)?.let { m ->
                val me = m.groupValues[1].lowercase()
                val peer = m.groupValues[2].lowercase()
                if (me != peer) return Pair(me, peer)
            }
        }

        val peerTexts = mutableListOf<String>()
        for (m in batch) peerTexts.add(m.text)
        if (hist != null) {
            for (line in hist.takeLast(8)) {
                if (!line.startsWith("Tôi:")) peerTexts.add(line)
            }
        }
        val myTexts = mutableListOf<String>()
        if (hist != null) {
            for (line in hist.takeLast(8)) {
                if (line.startsWith("Tôi:")) myTexts.add(line)
            }
        }
        val peerAll = " " + peerTexts.joinToString(" ").lowercase() + " "
        val myAll = " " + myTexts.joinToString(" ").lowercase() + " "

        val peerSelfPatterns = listOf(
            Regex("(?:cho|gửi|giúp|bảo|nhờ|xem|hỏi)\\s+(cô|chú|bác|ông|bà)\\b"),
            Regex("\\b(cô|chú|bác|ông|bà)\\s+(?:xem|hỏi|nhờ|bảo|cần|muốn|đang|vừa|gửi)\\b")
        )
        for (re in peerSelfPatterns) {
            re.find(peerAll)?.let { m ->
                val peerP = m.groupValues[1].lowercase()
                val meP = if (myAll.contains(" con ") || notesCombined.lowercase().contains("xưng con")) "con" else "cháu"
                return Pair(meP, peerP)
            }
        }
        if (Regex("(?:cho|gửi|giúp|nhờ)\\s+em\\b|\\bem\\s+(?:xem|hỏi|nhờ|cần)\\b").containsMatchIn(peerAll)) {
            val meP = if (myAll.contains(" chị ") || notesCombined.lowercase().contains("xưng chị")) "chị" else "anh"
            return Pair(meP, "em")
        }
        if (Regex("(?:cho|gửi|giúp|nhờ)\\s+(anh|chị)\\b|\\b(anh|chị)\\s+(?:xem|hỏi|nhờ|cần)\\b").containsMatchIn(peerAll)) {
            val m = Regex("(?:cho|gửi|giúp|nhờ)\\s+(anh|chị)\\b|\\b(anh|chị)\\s+(?:xem|hỏi|nhờ|cần)\\b").find(peerAll)
            val peerP = (m?.groupValues?.getOrNull(1) ?: "").ifEmpty { m?.groupValues?.getOrNull(2) ?: "anh" }
            return Pair("em", peerP)
        }

        if (Regex("\\bcháu\\b").containsMatchIn(myAll) && Regex("\\b(cô|chú|bác|ông|bà)\\b").containsMatchIn(myAll)) {
            val pm = Regex("\\b(cô|chú|bác|ông|bà)\\b").find(myAll)
            if (pm != null) return Pair("cháu", pm.groupValues[1])
        }
        if (Regex("\\bem\\b").containsMatchIn(myAll) && Regex("\\b(anh|chị|thầy|cô)\\b").containsMatchIn(myAll)) {
            val pm = Regex("\\b(anh|chị|thầy|cô)\\b").find(myAll)
            if (pm != null) return Pair("em", pm.groupValues[1])
        }
        return null
    }

    private fun buildNativeSharedContext(
        target: NativeTarget,
        batch: List<BufferedMsg>,
        recentHist: List<String>? = null
    ): String {
        val batchQ = batch.joinToString(" ") { it.text }.trim()
        val histTailQ = (recentHist ?: emptyList()).takeLast(4).joinToString(" ").trim()
        val rawQ = if (histTailQ.isNotEmpty()) "$batchQ $histTailQ".trim() else batchQ
        val foldedQ = foldVietnamese(rawQ)
        val foldedBatch = foldVietnamese(batchQ)
        if (foldedQ.length <= 6) return ""

        val isDocQ = Regex("(cong van|van ban|tai lieu|quyet dinh|ke hoach|huong dan|to trinh|bieu mau|file|pdf|word|excel|bao cao|thong bao|nghi dinh|quy che|cuoc thi|khoi nghiep|noi dung|cu the|chi tiet|nhu nao|ra sao)").containsMatchIn(foldedQ)
        val asksLeaderHt = Regex("\\bhieu truong\\b").containsMatchIn(foldedQ) && !Regex("\\bpho hieu truong\\b").containsMatchIn(foldedQ)
        val asksLeaderPht = Regex("\\bpho hieu truong\\b").containsMatchIn(foldedQ)
        val isSchoolWorkQ = isDocQ || asksLeaderHt || asksLeaderPht || Regex(
            "(truong|thcs|thpt|lich|hop|thi dua|nghi|day|lop|hoc sinh|chuyen mon|giao vien|\\bgv\\b|bgh|cong doan|chi bo|nop|han|phu huynh|diem|kiem tra|co quan|hom nay|ngay mai|tuan nay|tuan truoc|tuan roi|ca tuan|thang truoc|thang roi|gan day|dao nay|tong ket|hoat dong|su kien|co tin gi|viec gi|co gi moi|nhan gi|gui gi|vu gi|chuyen gi|tinh hinh|lien hoan|khen thuong|xem nao|the nao|bao gio|o dau|yeu cau|thay |co |chu |anh |chi )"
        ).containsMatchIn(foldedQ) || Regex("(cu the|chi tiet|nhu nao|ra sao|xem nao|noi dung)").containsMatchIn(foldedBatch)
        if (!isSchoolWorkQ) return ""

        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val targetNorm = normalizeTitle(target.name)

        // 1. Xác định các nhóm nguồn được theo dõi/chia sẻ + gom knowledgeFiles của các nhóm nguồn
        val groupPriority = mutableMapOf<String, Int>()
        val sharedGroupKbFiles = mutableListOf<Triple<String, String, String>>()
        val targetsRaw = prefs.getString("flutter.zalo_ai_targets_v1", null)
        try {
            if (!targetsRaw.isNullOrEmpty()) {
                val tArr = JSONArray(targetsRaw)
                for (i in 0 until tArr.length()) {
                    val o = tArr.optJSONObject(i) ?: continue
                    val n = o.optString("name", "").trim()
                    if (n.isEmpty()) continue
                    val nNorm = normalizeTitle(n)
                    if (nNorm == targetNorm) continue
                    val isGrp = o.optBoolean("isGroup", false)
                    val isMon = o.optBoolean("isMonitored", false)
                    val isShr = o.optBoolean("isSharedSource", false)
                    if (!isMon && !isShr) continue
                    val fName = foldVietnamese(n)
                    var prio = (if (isShr) 5 else 0) + (if (isGrp) 3 else 0)
                    if (Regex("(truong|thcs|thpt|muong bam|hoi dong|bgh|giao vien|gv|cong doan|chi bo|to |mb)").containsMatchIn(fName)) {
                        prio += 10
                    }
                    if (isGrp || isShr || prio >= 10) {
                        groupPriority[nNorm] = prio
                        val kbArr = o.optJSONArray("knowledgeFiles")
                        if (kbArr != null) {
                            for (ki in 0 until kbArr.length()) {
                                val ko = kbArr.optJSONObject(ki) ?: continue
                                val kn = ko.optString("name", "").trim()
                                val kt = ko.optString("contentText", "").trim()
                                if (kn.isNotEmpty() && kt.isNotEmpty()) {
                                    sharedGroupKbFiles.add(Triple(kn, n, kt))
                                }
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        val sb = StringBuilder()
        val maxChars = 14500

        // 2. Công việc & Lịch hẹn đang có thực tế
        val taskLines = mutableListOf<String>()
        try {
            val tasksRaw = prefs.getString("flutter.zalo_ai_tasks_v1", null)
            if (!tasksRaw.isNullOrEmpty()) {
                val arr = JSONArray(tasksRaw)
                for (i in arr.length() - 1 downTo 0) {
                    if (taskLines.size >= 8) break
                    val o = arr.optJSONObject(i) ?: continue
                    if (o.optBoolean("isCompleted", false)) continue
                    val title = o.optString("title", "").trim()
                    if (title.isEmpty()) continue
                    val dl = o.optString("deadline", "").trim()
                    val src = o.optString("sourceTarget", "").trim()
                    val line = StringBuilder("- Việc: ").append(title)
                    if (dl.isNotEmpty()) line.append(" (Hạn: ").append(dl).append(")")
                    if (src.isNotEmpty()) line.append(" [Nhóm: ").append(src).append("]")
                    taskLines.add(line.toString())
                }
            }
        } catch (_: Exception) {}

        val remLines = mutableListOf<String>()
        try {
            val remRaw = prefs.getString("flutter.zalo_ai_reminders_v1", null)
            if (!remRaw.isNullOrEmpty()) {
                val arr = JSONArray(remRaw)
                for (i in arr.length() - 1 downTo 0) {
                    if (remLines.size >= 6) break
                    val o = arr.optJSONObject(i) ?: continue
                    if (o.optString("status", "active") != "active") continue
                    val title = o.optString("title", "").trim()
                    if (title.isEmpty()) continue
                    val whenStr = formatIsoShortDate(o.optString("scheduledAt", ""))
                    val desc = o.optString("description", "").trim()
                    val line = StringBuilder("- Lịch: ").append(title)
                    if (whenStr.isNotEmpty()) line.append(" (").append(whenStr).append(")")
                    if (desc.isNotEmpty()) line.append(" - ").append(desc.take(120))
                    remLines.add(line.toString())
                }
            }
        } catch (_: Exception) {}

        if (taskLines.isNotEmpty() || remLines.isNotEmpty()) {
            sb.append("[VIỆC & LỊCH HẸN ĐANG CÓ THỰC TẾ]:\n")
            for (l in taskLines) sb.append(l).append("\n")
            for (l in remLines) sb.append(l).append("\n")
            sb.append("\n")
        }

        // 3. Công văn / Tài liệu đã phân tích + ĐỌC SÂU NỘI DUNG CHI TIẾT (extractedText & knowledgeFiles)
        val qTokens = foldedQ.split(Regex("[^a-z0-9]+"))
            .filter { it.length >= 2 && it !in setOf("cua", "cho", "voi", "nhu", "nao", "xem", "the", "mot", "cac", "nay", "kia", "vay", "thi", "khong", "duoc", "hon", "cu", "la", "co", "gi", "anh", "chi", "em", "chu", "chau", "thay") }
            .toSet()
        fun scoreTextRelevance(title: String, body: String): Int {
            if (qTokens.isEmpty()) return 0
            val fTitle = foldVietnamese(title)
            val fBody = foldVietnamese(body.take(8000))
            var sc = 0
            for (tk in qTokens) {
                if (fTitle.contains(tk)) sc += 5
                else if (fBody.contains(tk)) sc += 2
            }
            return sc
        }

        data class NativeFileDoc(
            val iso: String,
            val fileName: String,
            val sourceTarget: String,
            val summaryLine: String,
            val fullText: String,
            val score: Int
        )
        val allFileDocs = mutableListOf<NativeFileDoc>()
        val seenDocNames = mutableSetOf<String>()
        try {
            val filesRaw = prefs.getString("flutter.zalo_ai_files_v1", null)
            if (!filesRaw.isNullOrEmpty()) {
                val arr = JSONArray(filesRaw)
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val fName = o.optString("fileName", "").trim()
                    val sum = o.optString("summary", "").trim()
                    val extText = o.optString("extractedText", "").trim()
                    if (fName.isEmpty() && sum.isEmpty() && extText.isEmpty()) continue
                    val src = o.optString("sourceTarget", "").trim()
                    val srcNorm = normalizeTitle(src)
                    val isOff = o.optBoolean("isOfficialDocument", false)
                    if (groupPriority.isNotEmpty() && !groupPriority.containsKey(srcNorm) && !isOff) continue
                    val iso = o.optString("analyzedAt", "")
                    val dtTag = formatIsoShortDate(iso)
                    val kpArr = o.optJSONArray("keyPoints")
                    val kps = mutableListOf<String>()
                    if (kpArr != null) {
                        for (k in 0 until minOf(4, kpArr.length())) {
                            val kv = kpArr.optString(k, "").trim()
                            if (kv.isNotEmpty()) kps.add(kv)
                        }
                    }
                    val line = StringBuilder("- ")
                    if (dtTag.isNotEmpty()) line.append("(").append(dtTag).append(") ")
                    if (isOff) line.append("[CÔNG VĂN] ")
                    line.append("\"").append(fName).append("\"")
                    if (src.isNotEmpty()) line.append(" [từ ").append(src).append("]")
                    if (sum.isNotEmpty()) line.append(": ").append(sum.take(260))
                    if (kps.isNotEmpty()) line.append(" | Ý chính: ").append(kps.joinToString(" ; ").take(240))
                    val fullBody = if (extText.isNotEmpty()) extText else (sum + "\n" + kps.joinToString("\n"))
                    val sc = scoreTextRelevance(fName, fullBody)
                    seenDocNames.add(fName.lowercase())
                    allFileDocs.add(NativeFileDoc(iso, fName, src, line.toString(), fullBody, sc))
                }
            }
        } catch (_: Exception) {}

        for (kb in sharedGroupKbFiles) {
            if (seenDocNames.contains(kb.first.lowercase())) continue
            val sc = scoreTextRelevance(kb.first, kb.third)
            if (sc > 0) {
                seenDocNames.add(kb.first.lowercase())
                allFileDocs.add(
                    NativeFileDoc(
                        iso = "",
                        fileName = kb.first,
                        sourceTarget = kb.second,
                        summaryLine = "- [BỘ NÃO NHÓM] \"" + kb.first + "\" [từ " + kb.second + "]",
                        fullText = kb.third,
                        score = sc
                    )
                )
            }
        }

        val deepMatches = allFileDocs.filter { it.score >= 4 && it.fullText.length >= 60 }
            .sortedByDescending { it.score }
            .take(2)
        if (deepMatches.isNotEmpty()) {
            sb.append("[NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI]:\n")
            for (dm in deepMatches) {
                if (sb.length >= maxChars - 3500) break
                val excerpt = selectRelevantKnowledge(dm.fullText, rawQ, 3800)
                sb.append("=== FILE: ").append(dm.fileName).append(" (từ ").append(dm.sourceTarget).append(") ===\n")
                sb.append(excerpt).append("\n\n")
            }
        }

        if (allFileDocs.isNotEmpty()) {
            val recentDocs = allFileDocs.sortedByDescending { it.iso }
            sb.append("[CÔNG VĂN / TÀI LIỆU MỚI NHẤT ĐÃ NHẬN]:\n")
            val capFiles = if (isDocQ) 8 else 5
            for (fi in recentDocs.take(capFiles)) {
                if (sb.length >= maxChars - 2200) break
                sb.append(fi.summaryLine).append("\n")
            }
            sb.append("\n")
        }

        // 4. Tin nhắn / Thông báo mới nhất từ nhóm trường & lãnh đạo (HT/PHT)
        val leaderHits = mutableListOf<String>()
        val recentGroupMsgs = mutableListOf<Pair<Int, String>>()
        try {
            val msgsRaw = prefs.getString("flutter.zalo_ai_messages_v1", null)
            if (!msgsRaw.isNullOrEmpty()) {
                val arr = JSONArray(msgsRaw)
                val trivialRe = Regex("^(ok|oke|vang|da|u|cam on|thanks|haha|hihi|👍|❤️|🙏)+[!.,\\s]*$")
                for (i in arr.length() - 1 downTo 0) {
                    val o = arr.optJSONObject(i) ?: continue
                    if (o.optBoolean("isSelf", false)) continue
                    val src = o.optString("targetName", "").trim()
                    val srcNorm = normalizeTitle(src)
                    if (srcNorm.isEmpty() || srcNorm == targetNorm) continue
                    val prio = groupPriority[srcNorm] ?: continue
                    val txt = o.optString("text", "").trim()
                    val attArr = o.optJSONArray("attachments")
                    val attNames = mutableListOf<String>()
                    if (attArr != null) {
                        for (a in 0 until attArr.length()) {
                            val ao = attArr.optJSONObject(a) ?: continue
                            val an = ao.optString("name", "").trim()
                            if (an.isNotEmpty()) attNames.add(an)
                        }
                    }
                    if (txt.isEmpty() && attNames.isEmpty()) continue
                    val fTxt = foldVietnamese(txt)
                    if (attNames.isEmpty() && (fTxt.length < 8 || trivialRe.matches(fTxt))) continue

                    val sender = o.optString("sender", "Không rõ").trim()
                    val role = o.optString("senderRole", "").trim()
                    val dtStr = formatIsoShortDate(o.optString("capturedAt", ""))
                    val timeLbl = o.optString("timeLabel", "").trim()
                    val whenTag = if (dtStr.isNotEmpty()) dtStr else timeLbl
                    val roleTag = if (role.isNotEmpty()) " ($role)" else ""
                    val attTag = if (attNames.isNotEmpty()) " [File: " + attNames.joinToString(", ") + "]" else ""
                    val formatted = "• [$src | $whenTag] $sender$roleTag: " + txt.take(280) + attTag

                    val fSenderRole = foldVietnamese("$sender $role")
                    val isHt = Regex("(\\bht\\b|hieu truong|truong nhom)").containsMatchIn(fSenderRole) && !Regex("(\\bpht\\b|pho hieu truong)").containsMatchIn(fSenderRole)
                    val isPht = Regex("(\\bpht\\b|pho hieu truong|pho nhom)").containsMatchIn(fSenderRole)
                    if ((asksLeaderHt && isHt) || (asksLeaderPht && isPht)) {
                        if (leaderHits.size < 10) leaderHits.add(formatted)
                    }
                    if (recentGroupMsgs.size < 22) {
                        recentGroupMsgs.add(Pair(prio, formatted))
                    }
                    if (recentGroupMsgs.size >= 22 && (!asksLeaderHt && !asksLeaderPht || leaderHits.size >= 10)) {
                        break
                    }
                }
            }
        } catch (_: Exception) {}

        if (leaderHits.isNotEmpty() && sb.length < maxChars - 300) {
            sb.append("[THÔNG BÁO TỪ LÃNH ĐẠO / HIỆU TRƯỞNG]:\n")
            for (lh in leaderHits.reversed()) {
                if (sb.length + lh.length + 4 > maxChars) break
                sb.append(lh).append("\n")
            }
            sb.append("\n")
        }

        if (recentGroupMsgs.isNotEmpty() && sb.length < maxChars - 300) {
            recentGroupMsgs.sortByDescending { it.first }
            sb.append("[TIN NHẮN / THÔNG BÁO MỚI NHẤT TỪ CÁC NHÓM TRƯỜNG & NGUỒN CHUNG]:\n")
            for (rm in recentGroupMsgs.take(16)) {
                if (sb.length + rm.second.length + 4 > maxChars) break
                sb.append(rm.second).append("\n")
            }
        }

        return sb.toString().trim()
    }

    private fun callAiForReply(
        settingsJson: JSONObject,
        target: NativeTarget,
        batch: List<BufferedMsg>
    ): Pair<String, String>? {
        val profiles = loadActiveProfiles(settingsJson)
        if (profiles.isEmpty()) return null

        val userFullName = settingsJson.optString("userFullName", "").trim()
        val userAliases = settingsJson.optString("userAliases", "").trim()
        val userRoles = settingsJson.optString("userRoles", "").trim()
        val userOtherInfo = settingsJson.optString("userOtherInfo", "").trim()

        val sb = StringBuilder()
        val nowStr = java.text.SimpleDateFormat("HH:mm dd/MM/yyyy", java.util.Locale.getDefault()).format(java.util.Date())
        sb.append("Thời gian hiện tại: ").append(nowStr).append(".\n")
        sb.append("Bạn là trợ lý trả lời tin nhắn Zalo tự động cho người dùng (Tôi).\n")
        if (userFullName.isNotEmpty()) sb.append("- Tên của Tôi: ").append(userFullName).append("\n")
        if (userAliases.isNotEmpty()) sb.append("- Biệt danh: ").append(userAliases).append("\n")
        if (userRoles.isNotEmpty()) sb.append("- Chức vụ/Công việc: ").append(userRoles).append("\n")
        if (userOtherInfo.isNotEmpty()) sb.append("- Thông tin khác: ").append(userOtherInfo).append("\n")
        if (target.myRoleNote.isNotEmpty()) sb.append("- Vai trò của Tôi trong hội thoại '").append(target.name).append("': ").append(target.myRoleNote).append("\n")
        if (target.aiPersonaNotes.isNotEmpty()) {
            sb.append("\nHồ sơ giao tiếp & phong cách nói chuyện đã học của Tôi trong '").append(target.name).append("' (BẮT BUỘC mô phỏng sát vai trò, cách xưng hô và giọng điệu này):\n")
            sb.append(target.aiPersonaNotes).append("\n")
        }

        val globalKb = mutableListOf<Pair<String, String>>()
        val gArr = settingsJson.optJSONArray("globalKnowledgeFiles")
        if (gArr != null) {
            for (gi in 0 until gArr.length()) {
                val gf = gArr.optJSONObject(gi) ?: continue
                val gn = gf.optString("name", "").trim()
                val gt = gf.optString("contentText", "").trim()
                if (gn.isNotEmpty() && gt.isNotEmpty()) {
                    globalKb.add(Pair(gn, gt))
                }
            }
        }
        if (target.knowledgeFiles.isNotEmpty() || globalKb.isNotEmpty()) {
            val queryHint = batch.joinToString(" ") { it.text }
            val totalFiles = target.knowledgeFiles.size + globalKb.size
            var kbBudget = 14000
            val perFileFair = if (totalFiles > 1) (kbBudget / totalFiles).coerceIn(2500, 8000) else kbBudget
            sb.append("\nKHO TRI THỨC / BỘ NÃO DỮ LIỆU CỦA TÔI (ưu tiên tra cứu số liệu, danh sách Excel, bảng biểu, văn bản từ đây nếu câu hỏi liên quan):\n")
            for (pair in target.knowledgeFiles) {
                if (kbBudget < 160) break
                val cap = minOf(kbBudget, perFileFair)
                val slice = selectRelevantKnowledge(pair.second, queryHint, cap)
                sb.append("[Tài liệu nhóm: ").append(pair.first).append("]\n").append(slice).append("\n")
                kbBudget -= slice.length
            }
            for (pair in globalKb) {
                if (kbBudget < 160) break
                val cap = minOf(kbBudget, perFileFair)
                val slice = selectRelevantKnowledge(pair.second, queryHint, cap)
                sb.append("[Tài liệu chung: ").append(pair.first).append("]\n").append(slice).append("\n")
                kbBudget -= slice.length
            }
        }

        val tKey = normalizeTitle(target.name)
        val hist = nativeHistory[tKey]
        val lockedPronouns = resolveDirectionalPronouns(target, hist, batch)
        val sharedCtx = buildNativeSharedContext(target, batch, hist)
        if (sharedCtx.isNotEmpty()) {
            sb.append("\n=== DỮ LIỆU THỰC TẾ TỪ NHÓM TRƯỜNG, CÔNG VĂN & LỊCH VIỆC ===\n")
            sb.append("(QUY TẮC BẮT BUỘC: Khi đối phương hỏi tình hình trường, công văn/văn bản, lịch họp, cuộc thi, quy chế, nghị định hay hỏi 'cụ thể hơn / như nào / chi tiết', BẮT BUỘC đọc kỹ mục [NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI] và trả lời CỤ THỂ các con số, điều khoản, mốc ngày giờ, đối tượng, yêu cầu có thật trong file (được phép viết 3-5 câu gọn rõ khi giải thích chi tiết). Nếu trong dữ liệu chỉ có tên văn bản mà CHƯA có nội dung chi tiết bên trong, hãy nói thẳng là chưa mở xem kỹ chi tiết văn bản đó để xem lại rồi báo sau — TUYỆT ĐỐI KHÔNG chém gió chung chung hay bịa nội dung! Lưu ý: HT/(Trưởng nhóm) là Hiệu trưởng; PHT là Phó Hiệu trưởng. KHÔNG dùng đại từ thiếu tôn trọng như 'ổng', 'bả', 'lão'.)\n")
            sb.append(sharedCtx).append("\n")
        }
        if (hist != null && hist.isNotEmpty()) {
            sb.append("\nNgữ cảnh gần đây trong hội thoại:\n")
            val startIdx = maxOf(0, hist.size - 8)
            for (i in startIdx until hist.size) {
                sb.append(hist[i]).append("\n")
            }
        }

        sb.append("\nTin nhắn MỚI chưa được Tôi trả lời từ '").append(target.name).append("':\n")
        for (m in batch) {
            sb.append("- ").append(m.sender).append(": ").append(m.text).append("\n")
        }

        sb.append("\nYêu cầu bắt buộc:\n")
        sb.append("1. Chỉ trả lời các tin nhắn MỚI chưa được trả lời. Nếu chỉ là câu kết thúc hội thoại không cần đáp lại (như Ừ, Ok, Cảm ơn, 👍) và chế độ không bắt buộc thì trả về đúng từ NO_REPLY.\n")
        sb.append("2. Nếu nhiều tin hỏi cùng một chủ đề, gộp gọn trả lời trong 1 câu ngắn gọn tự nhiên.\n")
        sb.append("3. Nếu có nhiều câu hỏi khác chủ đề, xuống dòng trích dẫn ngắn theo dạng: ↩ 'ý hỏi': câu trả lời.\n")
        if (target.autoReplyMode == "always") {
            sb.append("4. Chế độ: Luôn trả lời tin nhắn mới.\n")
        } else {
            sb.append("4. Chế độ: Chỉ trả lời khi có câu hỏi, lời nhắn hoặc yêu cầu cần phản hồi.\n")
        }
        if (target.autoReplyPrompt.isNotEmpty()) {
            sb.append("5. Kịch bản hướng dẫn: ").append(target.autoReplyPrompt).append("\n")
        }
        sb.append("6. Viết tự nhiên như người Việt gõ Zalo hằng ngày (1-2 câu với câu hỏi ngắn; 3-5 câu rõ số liệu/mốc ngày/điều khoản khi đối phương hỏi chi tiết văn bản). TUYỆT ĐỐI KHÔNG tự xưng là AI/trợ lý, KHÔNG lặp đi lặp lại từ mở đầu 'Thì...' ở các câu trả lời liên tiếp.\n")
        if (lockedPronouns != null) {
            val myP = lockedPronouns.first
            val peerP = lockedPronouns.second
            sb.append("7. KHÓA XƯNG HÔ TUYỆT ĐỐI (CẤM ĐẢO NGƯỢC VAI VẾ): TÔI (người đang nhắn tin trả lời này) BẮT BUỘC tự xưng là '").append(myP).append("', và BẮT BUỘC gọi đối phương ('").append(target.name).append("') là '").append(peerP).append("' (VD: '").append(peerP).append(" ạ', '").append(myP).append(" gửi ").append(peerP).append("'). TUYỆT ĐỐI CẤM gọi đối phương là '").append(myP).append("'!\n")
        }
        sb.append("CHỈ trả về đúng nội dung tin nhắn sẽ gửi bằng tiếng Việt (không giải thích, không bọc dấu ngoặc kép, không markdown). Nếu không cần trả lời thì trả về đúng: NO_REPLY")

        val prompt = sb.toString()

        for (p in profiles) {
            try {
                val ans = if (p.provider == "gemini") {
                    callGeminiNative(p.apiKey, p.model, prompt)
                } else {
                    val base = when {
                        p.baseUrl.isNotEmpty() -> p.baseUrl.trimEnd('/')
                        p.provider == "groq" -> "https://api.groq.com/openai/v1"
                        else -> "https://api.openai.com/v1"
                    }
                    callOpenAiNative(base, p.apiKey, p.model, prompt)
                }
                if (!ans.isNullOrBlank()) {
                    return Pair(ans.trim(), p.name)
                }
            } catch (_: Exception) {}
        }
        return null
    }

    private fun callGeminiNative(apiKey: String, model: String, prompt: String): String? {
        val modelsToTry = linkedSetOf(model, "gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-2.5-flash")
        for (m in modelsToTry) {
            try {
                val url = URL("https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$apiKey")
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 12000
                    readTimeout = 18000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=utf-8")
                }
                val body = JSONObject().apply {
                    put("contents", JSONArray().put(
                        JSONObject().put("parts", JSONArray().put(
                            JSONObject().put("text", prompt)
                        ))
                    ))
                    put("generationConfig", JSONObject().put("temperature", 0.35))
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(body.toString()) }
                val code = conn.responseCode
                if (code in 200..299) {
                    val respText = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { it.readText() }
                    val rootJson = JSONObject(respText)
                    val cands = rootJson.optJSONArray("candidates") ?: continue
                    if (cands.length() == 0) continue
                    val parts = cands.getJSONObject(0).optJSONObject("content")?.optJSONArray("parts") ?: continue
                    if (parts.length() == 0) continue
                    val txt = parts.getJSONObject(0).optString("text", "").trim()
                    if (txt.isNotEmpty()) return txt
                }
                conn.disconnect()
                if (code != 404) break
            } catch (_: Exception) {}
        }
        return null
    }

    private fun callOpenAiNative(baseUrl: String, apiKey: String, model: String, prompt: String): String? {
        val url = URL("$baseUrl/chat/completions")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 12000
            readTimeout = 18000
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("Authorization", "Bearer $apiKey")
        }
        val body = JSONObject().apply {
            put("model", model)
            put("temperature", 0.35)
            put("messages", JSONArray().put(
                JSONObject().put("role", "user").put("content", prompt)
            ))
        }
        OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(body.toString()) }
        val code = conn.responseCode
        if (code in 200..299) {
            val respText = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use { it.readText() }
            val rootJson = JSONObject(respText)
            val choices = rootJson.optJSONArray("choices") ?: return null
            if (choices.length() == 0) return null
            return choices.getJSONObject(0).optJSONObject("message")?.optString("content", "")?.trim()
        }
        conn.disconnect()
        return null
    }

    private fun normalizeViSimple(raw: String): String {
        val nfd = java.text.Normalizer.normalize(raw.lowercase().replace('đ', 'd'), java.text.Normalizer.Form.NFD)
        return nfd.replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .replace(Regex("[^a-z0-9\\s?]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun isPotentialBurstStarterNative(text: String): Boolean {
        val norm = normalizeViSimple(text).replace("?", "").trim()
        if (norm.isEmpty() || norm.length > 16) return false
        return Regex("^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi)$").matches(norm)
    }

    private fun isSubstantiveNative(raw: String): Boolean {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return false
        val noSym = trimmed.replace(Regex("[\\s\\p{P}\\p{S}]"), "")
        if (noSym.isEmpty()) return false
        val norm = normalizeViSimple(trimmed)
        if (norm.isEmpty()) return false
        val workRegex = Regex("(truong|thcs|lich|hop|thi dua|bao cao|cong van|ke hoach|nghi|day|lop|hoc sinh|to |chuyen mon|giao vien|\\bgv\\b|bgh|hieu truong|nop|han|may gio|khi nao|o dau|bao nhieu|chuyen tien|stk|tai khoan|gui file|tai lieu|diem|thi|kiem tra|phu huynh|cong doan|chi bo|so |ngay |thang |nam |tuan |mai |hom nay|chieu nay|sang mai|toi nay|thu [2-7]|chu nhat|\\d{1,2}[:h]\\d{0,2}|\\d{1,2}/\\d{1,2})")
        if (workRegex.containsMatchIn(norm)) return true
        val cleanNoQ = norm.replace("?", "").trim()
        val calloutRe = Regex("^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi|em tu oi|bac oi|chu oi|sep oi|co day khong|co o day khong|ranh khong|ranh ko|co ranh ko|ban khong|ban ko|ngu chua|day chua)$")
        val greetRe = Regex("^(chao|chao buoi sang|chao buoi trua|chao buoi chieu|chao buoi toi|chao ngay moi|hello|hi|hey|chao anh|chao chi|chao em|chao thay|chao co|chao ban|em chao anh|em chao chi|em chao thay|em chao co|con chao|chau chao|good morning|morning)$")
        val thanksRe = Regex("^(cam on|cam on nhieu|cam on nhe|cam on nha|cam on anh|cam on chi|cam on em|cam on thay|cam on co|cam on ban|em cam on|em cam on anh|em cam on chi|em cam on thay|em cam on co|minh cam on|thanks|thank you|thank|tks|da cam on)$")
        val gnRe = Regex("^(ngu ngon|chuc ngu ngon|ngu ngon nhe|ngu ngon nha|ngu som di|g9|good night|chuc anh ngu ngon|chuc chi ngu ngon|chuc em ngu ngon|chuc thay ngu ngon|chuc ban ngu ngon)$")
        val mealRe = Regex("^(an com chua|an gi chua|an sang chua|an trua chua|an toi chua|dang lam gi day|dang lam gi the|dang lam gi vay|lam gi day|lam gi the)$")
        val ackRe = Regex("^(ok|oke|okay|okie|okela|ok nhe|ok nha|ok anh|ok chi|ok em|ok ban|ok thay|u|uh|uhm|um|uk|ukm|vang|da|da vang|da ok|da em cam on|da ro|da biet|da nhan|ro roi|biet roi|duoc roi|dc roi|tot qua|hay qua|tuyet voi|nhat tri|dong y|haha|hihi|hehe|kaka|huhu|kkk|hi|he|lol)+$")
        if (trimmed.contains("?") && !calloutRe.matches(cleanNoQ) && !mealRe.matches(cleanNoQ)) return true
        if (norm.length > 28) return true
        return !(calloutRe.matches(cleanNoQ) || greetRe.matches(cleanNoQ) || thanksRe.matches(cleanNoQ) || gnRe.matches(cleanNoQ) || mealRe.matches(cleanNoQ) || ackRe.matches(cleanNoQ))
    }

    /**
     * Phản hồi nhanh nội bộ 0-token ở nền Kotlin:
     * - Trả về null -> BẮT BUỘC đẩy lên API AI thật (khi có nội dung thật / batch nhiều tin có nghĩa / đang trong mạch 3 phút).
     * - Trả về Pair("NO_REPLY", "Local 0-Token") -> bỏ qua im lặng, 0 API.
     * - Trả về Pair(replyText, "Local 0-Token") -> gửi ngay, 0 API.
     */
    private fun tryLocalQuickReply(
        target: NativeTarget,
        batch: List<BufferedMsg>,
        settingsJson: JSONObject
    ): Pair<String, String>? {
        if (batch.isEmpty()) return Pair("NO_REPLY", "Local 0-Token")
        val tKey = normalizeTitle(target.name)
        val now = System.currentTimeMillis()

        // 1. Chỉ cần 1 tin trong batch có nội dung thật hoặc chứa thẻ file/ảnh -> luôn gọi AI thật
        for (m in batch) {
            if (m.text.contains("[Hình ảnh]") || m.text.contains("[File]") || m.text.contains("[Tệp]") || isSubstantiveNative(m.text)) {
                lastSubstantiveAt[tKey] = now
                return null
            }
        }
        val combined = batch.joinToString(" ") { it.text.trim() }.trim()
        if (batch.size > 1 && isSubstantiveNative(combined)) {
            lastSubstantiveAt[tKey] = now
            return null
        }

        // 2. Đang trong mạch hội thoại có nghĩa (3 phút gần nhất) -> lên AI thật để hiểu ngữ cảnh
        val prevSub = lastSubstantiveAt[tKey] ?: 0L
        if (prevSub > 0L && (now - prevSub) <= 180_000L) {
            return null
        }

        val lastText = batch.last().text.trim()
        val noSym = lastText.replace(Regex("[\\s\\p{P}\\p{S}]"), "")
        val norm = normalizeViSimple(lastText).replace("?", "").trim()
        val ackRe = Regex("^(ok|oke|okay|okie|okela|ok nhe|ok nha|ok anh|ok chi|ok em|ok ban|ok thay|u|uh|uhm|um|uk|ukm|vang|da|da vang|da ok|da em cam on|da ro|da biet|da nhan|ro roi|biet roi|duoc roi|dc roi|tot qua|hay qua|tuyet voi|nhat tri|dong y|haha|hihi|hehe|kaka|huhu|kkk|hi|he|lol)+$")
        if (noSym.isEmpty() || ackRe.matches(norm)) {
            return Pair("NO_REPLY", "Local 0-Token")
        }

        // 3. Trong nhóm đông người: không nhảy vào đáp tiếng gọi chung nếu không nhắc tới chủ máy
        if (target.isGroup && target.autoReplyMode != "always") {
            val userDisplay = normalizeViSimple(settingsJson.optString("userFullName", ""))
            val given = userDisplay.split(" ").lastOrNull { it.length >= 2 } ?: ""
            val mentionsMe = norm.contains("thay tu") || norm.contains("anh tu") || norm.contains("tu oi") ||
                (given.isNotEmpty() && Regex("\\b" + Regex.escape(given) + "\\b").containsMatchIn(norm))
            if (!mentionsMe) return Pair("NO_REPLY", "Local 0-Token")
        }

        // 4. Chống lặp cục bộ trong 45 giây
        val prevLocal = lastLocalQuickReplyAt[tKey] ?: 0L
        if (now - prevLocal < 45_000L) {
            return Pair("NO_REPLY", "Local 0-Token")
        }

        // 5. Xác định phong cách & xưng hô từ tên + vai trò + hồ sơ đã học
        val profile = normalizeViSimple("${target.name} ${target.myRoleNote} ${target.aiPersonaNotes}")
        var selfP = "mình"
        var otherP = "bạn"
        var formal = false
        var intimate = false
        var isParent = false
        var isStudent = false
        when {
            Regex("(vo|ba xa|vk|gia dinh|nguoi yeu|chong)").containsMatchIn(profile) -> { selfP = "anh"; otherP = "em"; intimate = true }
            Regex("(hieu truong|pho hieu truong|pht|bgh|lanh dao|phong gd|so gd|sep|cap tren|chi bo)").containsMatchIn(profile) -> {
                selfP = "em"; otherP = if (profile.contains("co ")) "cô" else if (profile.contains("thay")) "thầy" else "anh/chị"; formal = true
            }
            Regex("(phu huynh|phhs|bo |me |cha me)").containsMatchIn(profile) -> { selfP = "tôi"; otherP = "phụ huynh"; formal = true; isParent = true }
            Regex("(hoc sinh|lop |hs |tro )").containsMatchIn(profile) -> { selfP = "thầy"; otherP = "em"; isStudent = true }
            Regex("(xung em|goi thay|thay )").containsMatchIn(profile) -> { selfP = "em"; otherP = "thầy"; formal = true }
            Regex("(xung em|goi co|co )").containsMatchIn(profile) -> { selfP = "em"; otherP = "cô"; formal = true }
            Regex("(xung em|goi chi|chi )").containsMatchIn(profile) -> { selfP = "em"; otherP = "chị"; formal = true }
            Regex("(xung em|goi anh|anh )").containsMatchIn(profile) -> { selfP = "em"; otherP = "anh"; formal = true }
            Regex("(xung anh|goi em|em )").containsMatchIn(profile) -> { selfP = "anh"; otherP = "em" }
            Regex("(xung chau|goi bac|goi chu|bac |chu )").containsMatchIn(profile) -> { selfP = "cháu"; otherP = if (profile.contains("bac")) "bác" else "chú"; formal = true }
        }

        val cal = java.util.Calendar.getInstance()
        val hour = cal.get(java.util.Calendar.HOUR_OF_DAY)
        val seed = ((now / 1000L).toInt() + target.name.length) and 0x7fffffff

        val calloutRe = Regex("^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi|em tu oi|bac oi|chu oi|sep oi|co day khong|co o day khong|ranh khong|ranh ko|co ranh ko|ban khong|ban ko|ngu chua|day chua)$")
        val greetRe = Regex("^(chao|chao buoi sang|chao buoi trua|chao buoi chieu|chao buoi toi|chao ngay moi|hello|hi|hey|chao anh|chao chi|chao em|chao thay|chao co|chao ban|em chao anh|em chao chi|em chao thay|em chao co|con chao|chau chao|good morning|morning)$")
        val thanksRe = Regex("^(cam on|cam on nhieu|cam on nhe|cam on nha|cam on anh|cam on chi|cam on em|cam on thay|cam on co|cam on ban|em cam on|em cam on anh|em cam on chi|em cam on thay|em cam on co|minh cam on|thanks|thank you|thank|tks|da cam on)$")
        val gnRe = Regex("^(ngu ngon|chuc ngu ngon|ngu ngon nhe|ngu ngon nha|ngu som di|g9|good night|chuc anh ngu ngon|chuc chi ngu ngon|chuc em ngu ngon|chuc thay ngu ngon|chuc ban ngu ngon)$")
        val mealRe = Regex("^(an com chua|an gi chua|an sang chua|an trua chua|an toi chua|dang lam gi day|dang lam gi the|dang lam gi vay|lam gi day|lam gi the)$")

        val reply: String? = when {
            calloutRe.matches(norm) -> when {
                norm.contains("ngu chua") -> if (formal) "Dạ $selfP chưa ngủ ạ, có việc gì thế $otherP?" else if (intimate) "$selfP chưa ngủ, sao thế $otherP?" else "Chưa ngủ đâu, có chuyện gì thế?"
                isParent -> listOf("Vâng, thầy nghe đây ạ. Phụ huynh có việc gì cần trao đổi ạ?", "Vâng ạ, có việc gì thế phụ huynh?")[seed % 2]
                isStudent -> listOf("Ơi em, có chuyện gì thế?", "Thầy nghe đây, có việc gì vậy em?")[seed % 2]
                formal -> listOf("Dạ $selfP nghe đây ạ.", "Dạ vâng, có việc gì thế $otherP?")[seed % 2]
                intimate -> listOf("Ơi $otherP, sao thế?", "Ơi, $selfP nghe đây.")[seed % 2]
                selfP == "anh" && otherP == "em" -> listOf("Ơi em, có việc gì thế?", "Anh nghe đây, sao thế em?")[seed % 2]
                else -> listOf("Ơi, gì thế?", "Nghe đây, có chuyện gì thế?", "Ơi, sao đấy?")[seed % 3]
            }
            greetRe.matches(norm) -> {
                val part = if (hour < 11) "buổi sáng vui vẻ" else if (hour < 14) "buổi trưa vui vẻ" else if (hour < 18) "buổi chiều vui vẻ" else "buổi tối vui vẻ"
                when {
                    isParent -> "Chào phụ huynh ạ, chúc gia đình $part ạ."
                    isStudent -> "Chào em nhé, có việc gì thế em?"
                    formal -> "Dạ $selfP chào $otherP ạ!"
                    intimate -> "Chào $otherP nhé, chúc $otherP $part!"
                    else -> "Chào $otherP nhé!"
                }
            }
            thanksRe.matches(norm) -> when {
                isParent -> "Dạ không có gì đâu phụ huynh ạ."
                isStudent -> "Ừ không có gì đâu em nhé."
                formal -> "Dạ không có gì đâu $otherP ạ."
                intimate -> "Có gì đâu mà cảm ơn $otherP."
                else -> "Không có gì đâu nhé."
            }
            gnRe.matches(norm) -> if (formal) "Dạ chúc $otherP ngủ ngon ạ!" else "Chúc $otherP ngủ ngon nhé!"
            mealRe.matches(norm) -> if (norm.contains("an")) {
                val ate = (hour in 8..10) || (hour in 12..16) || hour >= 20
                if (formal) (if (ate) "Dạ $selfP ăn rồi ạ, $otherP ăn chưa ạ?" else "Dạ $selfP chuẩn bị ăn ạ, $otherP ăn chưa ạ?")
                else (if (ate) "Ăn rồi, bên đấy ăn chưa?" else "Chưa, chuẩn bị ăn đây.")
            } else {
                if (formal) "Dạ $selfP đang làm việc chút ạ, có việc gì thế $otherP?" else "Đang ngồi máy chút, có việc gì thế?"
            }
            else -> null
        }

        if (!reply.isNullOrBlank()) {
            lastLocalQuickReplyAt[tKey] = now
            return Pair(reply, "Local 0-Token")
        }
        return null
    }

    private fun scheduleNativeFlush(target: NativeTarget, settingsJson: JSONObject, delayMs: Long = 2500L) {
        val tKey = normalizeTitle(target.name)
        debounceTasks.remove(tKey)?.cancel(false)
        val future = worker.schedule({
            try {
                acquireShortWakeLock(applicationContext, 25000L)
                val batch = synchronized(debounceBuffers) {
                    val list = debounceBuffers.remove(tKey) ?: mutableListOf()
                    list.toList()
                }
                if (batch.isEmpty()) return@schedule

                val now = System.currentTimeMillis()
                val prevReply = lastNativeReplyAt[tKey] ?: 0L
                // Nếu tin mới đến trong khoảng cooldown 4 giây: đẩy lại vào bộ đệm và hẹn chạy tiếp thay vì bỏ qua
                val cooldownMs = 4000L
                if (now - prevReply < cooldownMs) {
                    val waitMs = (cooldownMs - (now - prevReply) + 400L).coerceIn(500L, 5000L)
                    synchronized(debounceBuffers) {
                        val buf = debounceBuffers.computeIfAbsent(tKey) { mutableListOf() }
                        buf.addAll(0, batch)
                    }
                    scheduleNativeFlush(target, settingsJson, delayMs = waitMs)
                    return@schedule
                }

                val hist = nativeHistory.computeIfAbsent(tKey) { mutableListOf() }
                synchronized(hist) {
                    for (m in batch) {
                        hist.add("${m.sender}: ${m.text}")
                    }
                    while (hist.size > 16) hist.removeAt(0)
                }

                val tempMuted = ZaloKeepAliveService.isNotificationsTempMuted(applicationContext)
                val streamName = settingsJson.optString("ttsAudioStream", "alarm")
                val rate = settingsJson.optDouble("ttsSpeechRate", 0.48).toFloat()
                val boostDb = settingsJson.optInt("ttsBoostDb", 10)
                val maxVol = settingsJson.optBoolean("ttsMaxStreamVolume", true)
                val lockAutoReply = settingsJson.optBoolean("lockScreenAutoReplyEnabled", true)
                val globalPaused = settingsJson.optBoolean("globalAutoReplyPaused", false) || ZaloKeepAliveService.isAutoReplyPaused(applicationContext)
                val willTryReply = lockAutoReply && !globalPaused && target.autoReplyEnabled

                if (!willTryReply) {
                    // Không bật Tự trả lời: KHÔNG đọc thô nội dung tin nhắn/tên tệp ở nền Kotlin;
                    // để Flutter tóm tắt bằng AI và chỉ đọc nội dung thực sự có ý nghĩa.
                    return@schedule
                }

                val localRes = tryLocalQuickReply(target, batch, settingsJson)
                val aiResult = localRes ?: callAiForReply(settingsJson, target, batch)
                if (aiResult == null) {
                    appendNativeLog(
                        applicationContext,
                        isError = true,
                        targetName = target.name,
                        title = "Lỗi AI trả lời ở màn hình khóa",
                        content = "Không nhận được phản hồi từ API AI khi xử lý tin nhắn mới.",
                        triggerSummary = batch.take(3).joinToString(" | ") { "${it.sender}: ${it.text}" },
                        usedApiName = "Zalo ĐT"
                    )
                    return@schedule
                }
                val replyText = aiResult.first.trim()
                val apiName = aiResult.second
                if (replyText.isEmpty() || replyText.equals("NO_REPLY", ignoreCase = true)) {
                    return@schedule
                }

                val key = latestKeyByTarget[tKey] ?: ""
                val rawTitle = latestTitleByTarget[tKey] ?: target.name
                val sent = sendQuickReply(applicationContext, key, rawTitle, replyText)
                val triggerSummary = batch.take(3).joinToString(" | ") { "${it.sender}: ${it.text}" }
                if (sent) {
                    lastNativeReplyAt[tKey] = System.currentTimeMillis()
                    synchronized(hist) {
                        hist.add("Tôi: $replyText")
                        while (hist.size > 16) hist.removeAt(0)
                    }
                    appendNativeLog(
                        applicationContext,
                        false,
                        target.name,
                        "AI đã tự động trả lời",
                        replyText,
                        triggerSummary,
                        "$apiName • Zalo ĐT Nền"
                    )
                    showAutoReplyNotification(
                        applicationContext,
                        target.name,
                        triggerSummary,
                        replyText,
                        "$apiName • Zalo ĐT"
                    )
                    if (target.speakNotification && !tempMuted && !ZaloKeepAliveService.isVoiceTempMuted(applicationContext)) {
                        val spokenAll = "Đã trả lời ${target.name}: $replyText"
                        speakNative(spokenAll, target.voiceVolume, streamName, rate, boostDb, maxVol)
                    }
                } else if (MainActivity.isFlutterAttached()) {
                    MainActivity.dispatchZaloNotification(
                        mapOf(
                            "key" to key,
                            "title" to target.name,
                            "sender" to triggerSummary,
                            "text" to replyText,
                            "isPendingWebReply" to true,
                            "apiName" to apiName,
                            "hasReplyAction" to false,
                            "handledByNative" to false,
                            "timestamp" to System.currentTimeMillis()
                        )
                    )
                } else {
                    appendNativeLog(
                        applicationContext,
                        true,
                        target.name,
                        "Chưa gửi được trả lời nhanh (Nền)",
                        "Thông báo Zalo từ '${target.name}' không có nút Trả lời nhanh hoặc đã hết hạn. Nội dung AI soạn: '$replyText'",
                        triggerSummary,
                        "$apiName • Zalo ĐT Nền"
                    )
                }
            } catch (e: Exception) {
                appendNativeLog(
                    applicationContext,
                    true,
                    target.name,
                    "Lỗi tự trả lời nền",
                    e.message ?: "Lỗi không xác định",
                    "",
                    "Zalo ĐT Nền"
                )
            }
        }, delayMs, TimeUnit.MILLISECONDS)
        debounceTasks[tKey] = future
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (!zaloPackages.contains(pkg)) return

        val notification = sbn.notification ?: return
        val channelId = if (Build.VERSION.SDK_INT >= 26) (notification.channelId ?: "") else ""
        val category = notification.category ?: ""
        val isGroupSummary = (notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        val isOngoing = (notification.flags and Notification.FLAG_ONGOING_EVENT) != 0
        val extras = notification.extras ?: return
        val extraKeys = try { extras.keySet().sorted() } catch (_: Exception) { emptyList() }
        val convTitleRaw = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE) ?: "").toString().trim()
        val plainTitleRaw = (extras.getCharSequence(Notification.EXTRA_TITLE) ?: "").toString().trim()
        val rawTitle = if (convTitleRaw.isNotEmpty()) convTitleRaw else plainTitleRaw
        val title = stripCountSuffix(rawTitle)
        val isGroupConv = extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false) || convTitleRaw.isNotEmpty()
        val earlyHasReply = notification.actions?.any { a -> a.remoteInputs?.isNotEmpty() == true } == true

        if (isGroupSummary) {
            recordDebugSnapshot(pkg, channelId, category, notification.flags, true, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:group_summary")
            return
        }
        if (isOngoing) {
            recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:ongoing")
            return
        }
        ensureLearnedChannelsLoaded(applicationContext)
        val isAlreadyLearnedCh = channelId.isNotEmpty() && learnedMsgChannels.contains(channelId)
        val hasMessagingBundle = extras.containsKey(Notification.EXTRA_MESSAGES)
        val blockedReason = if (isAlreadyLearnedCh) null else isBlockedNonMessageChannelOrCategory(notification)
        if (blockedReason != null) {
            recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:$blockedReason")
            return
        }
        // Tự học channelId tin nhắn thật ngay khi phát hiện thông báo có nút QuickReply (RemoteInput) hoặc MessagingStyle
        if (channelId.isNotEmpty() && (earlyHasReply || hasMessagingBundle)) {
            learnMessageChannel(applicationContext, channelId)
        } else if (channelId.isNotEmpty() && learnedMsgChannels.isNotEmpty() && !isAlreadyLearnedCh) {
            val chLow = channelId.lowercase()
            val looksLikeMsg = chLow.contains("msg") || chLow.contains("chat") || chLow.contains("message") || chLow.contains("group") || chLow.contains("inbox")
            if (!looksLikeMsg) {
                recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:unlearned_non_reply_channel:$channelId")
                return
            }
        }
        if (title.isEmpty()) return

        var selfDisplayName = (extras.getCharSequence(Notification.EXTRA_SELF_DISPLAY_NAME) ?: "").toString().trim()
        if (selfDisplayName.isEmpty() && Build.VERSION.SDK_INT >= 28) {
            try {
                val mePerson = if (Build.VERSION.SDK_INT >= 33) {
                    extras.getParcelable(Notification.EXTRA_MESSAGING_PERSON, Person::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    extras.getParcelable(Notification.EXTRA_MESSAGING_PERSON) as? Person
                }
                selfDisplayName = mePerson?.name?.toString()?.trim() ?: ""
            } catch (_: Exception) {}
        }

        val extracted = mutableListOf<Map<String, Any>>()

        // 1. Đọc đầy đủ mảng EXTRA_MESSAGES (MessagingStyle Android)
        try {
            val rawMsgs = if (Build.VERSION.SDK_INT >= 33) {
                extras.getParcelableArray(Notification.EXTRA_MESSAGES, Bundle::class.java)
            } else {
                @Suppress("DEPRECATION")
                extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            }
            if (rawMsgs != null && rawMsgs.isNotEmpty()) {
                for (item in rawMsgs) {
                    val b = item as? Bundle ?: continue
                    val msgText = b.getCharSequence("text")?.toString()?.trim() ?: ""
                    if (isNoiseLine(msgText)) continue
                    var msgSender = b.getCharSequence("sender")?.toString()?.trim() ?: ""
                    if (msgSender.isEmpty() && Build.VERSION.SDK_INT >= 28) {
                        val person = if (Build.VERSION.SDK_INT >= 33) {
                            b.getParcelable("sender_person", Person::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            b.getParcelable("sender_person") as? Person
                        }
                        msgSender = person?.name?.toString()?.trim() ?: ""
                    }
                    val lowSender = msgSender.lowercase()
                    if (lowSender in setOf("bạn", "tôi", "me", "you") || (selfDisplayName.isNotEmpty() && msgSender.equals(selfDisplayName, ignoreCase = true))) {
                        continue
                    }
                    if (msgSender.isEmpty()) msgSender = title
                    val msgTime = b.getLong("time", sbn.postTime)
                    extracted.add(
                        mapOf(
                            "sender" to msgSender,
                            "text" to msgText,
                            "timestamp" to if (msgTime > 0L) msgTime else sbn.postTime
                        )
                    )
                }
            }
        } catch (_: Exception) {}

        // 2. Fallback: EXTRA_TEXT_LINES
        if (extracted.isEmpty()) {
            try {
                val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
                if (lines != null && lines.isNotEmpty()) {
                    for (cs in lines) {
                        val line = cs?.toString()?.trim() ?: ""
                        if (isNoiseLine(line)) continue
                        var lineSender = title
                        var lineText = line
                        val colonIdx = line.indexOf(':')
                        if (colonIdx in 1..40) {
                            val maybeSender = line.substring(0, colonIdx).trim()
                            val maybeText = line.substring(colonIdx + 1).trim()
                            if (maybeSender.isNotEmpty() && maybeText.isNotEmpty()) {
                                lineSender = maybeSender
                                lineText = maybeText
                            }
                        }
                        if (!isNoiseLine(lineText)) {
                            extracted.add(
                                mapOf(
                                    "sender" to lineSender,
                                    "text" to lineText,
                                    "timestamp" to sbn.postTime
                                )
                            )
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        // 3. Fallback cuối: EXTRA_BIG_TEXT / EXTRA_TEXT
        if (extracted.isEmpty()) {
            val fallbackText = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT)
                ?: "").toString().trim()
            if (!isNoiseLine(fallbackText)) {
                var fallbackSender = title
                var cleanFallback = fallbackText
                val colonIdx = fallbackText.indexOf(':')
                if (colonIdx in 1..40 && fallbackText.indexOf("http") != 0) {
                    val maybeSender = fallbackText.substring(0, colonIdx).trim()
                    val maybeText = fallbackText.substring(colonIdx + 1).trim()
                    if (maybeSender.isNotEmpty() && maybeText.isNotEmpty() && !maybeSender.lowercase().startsWith("bạn")) {
                        fallbackSender = maybeSender
                        cleanFallback = maybeText
                    }
                }
                if (!isNoiseLine(cleanFallback)) {
                    extracted.add(
                        mapOf(
                            "sender" to fallbackSender,
                            "text" to cleanFallback,
                            "timestamp" to sbn.postTime
                        )
                    )
                }
            }
        }

        if (extracted.isEmpty()) return

        var hasReplyAction = false
        val actions = notification.actions
        if (actions != null) {
            for (act in actions) {
                val ris = act.remoteInputs
                if (ris != null && ris.isNotEmpty() && act.actionIntent != null) {
                    val cached = CachedReply(act, System.currentTimeMillis())
                    replyByKey[sbn.key] = cached
                    replyByTitle[normalizeTitle(title)] = cached
                    hasReplyAction = true
                    break
                }
            }
        }

        cacheZaloContentIntent(title, notification.contentIntent)
        val now = System.currentTimeMillis()
        selfEchoCache.entries.removeIf { now - it.value > 120000L }
        val normTitle = normalizeTitle(title)
        val freshItems = mutableListOf<Map<String, Any>>()
        for (item in extracted) {
            val itemText = (item["text"] as? String) ?: continue
            val lowItem = itemText.lowercase()
            if (selfEchoCache.containsKey("$normTitle|$lowItem")) continue
            val itemTs = (item["timestamp"] as? Long) ?: sbn.postTime
            val exactKey = "$normTitle|$lowItem|${itemTs / 1000L}"
            val prevExact = recentDedup[exactKey]
            if (prevExact != null && now - prevExact < 60000L) continue
            val burstKey = "$normTitle|$lowItem"
            val prevBurst = recentDedup[burstKey]
            if (prevBurst != null && now - prevBurst < 3500L) continue
            recentDedup[exactKey] = now
            recentDedup[burstKey] = now
            freshItems.add(item)
        }
        if (recentDedup.size > 250) {
            recentDedup.entries.removeIf { now - it.value > 180000L }
        }
        if (freshItems.isEmpty()) return

        acquireShortWakeLock(applicationContext, 30000L)

        // Xử lý tự trả lời & đọc giọng nói TRỰC TIẾP bằng Native Kotlin (chạy 100% ở màn hình khóa & màn hình chính)
        var handledByNative = false
        val (settingsJson, targetsList) = loadFlutterPrefs()
        if (settingsJson != null && settingsJson.optBoolean("phoneNotifListenerEnabled", true)) {
            val matched = matchTarget(title, targetsList)
            if (matched != null) {
                val tKey = normalizeTitle(matched.name)
                val prevKey = latestKeyByTarget[tKey]
                val prevValid = prevKey != null && (replyByKey[prevKey]?.let { now - it.timestamp <= REPLY_TTL_MS } == true)
                if (hasReplyAction || !prevValid) {
                    latestKeyByTarget[tKey] = sbn.key
                }
                latestTitleByTarget[tKey] = title
                synchronized(debounceBuffers) {
                    val buf = debounceBuffers.computeIfAbsent(tKey) { mutableListOf() }
                    for (it in freshItems) {
                        buf.add(
                            BufferedMsg(
                                sender = (it["sender"] as? String) ?: title,
                                text = (it["text"] as? String) ?: "",
                                timestamp = (it["timestamp"] as? Long) ?: sbn.postTime
                            )
                        )
                    }
                }
                val lockAutoReply = settingsJson.optBoolean("lockScreenAutoReplyEnabled", true)
                val globalPaused = settingsJson.optBoolean("globalAutoReplyPaused", false) || ZaloKeepAliveService.isAutoReplyPaused(applicationContext)
                val cachedByKeyValid = replyByKey[latestKeyByTarget[tKey] ?: sbn.key]?.let { now - it.timestamp <= REPLY_TTL_MS } == true
                val cachedByTitleValid = replyByTitle[normTitle]?.let { now - it.timestamp <= REPLY_TTL_MS } == true
                val canQuickReply = hasReplyAction || cachedByKeyValid || cachedByTitleValid
                if (lockAutoReply && !globalPaused && matched.autoReplyEnabled && canQuickReply) {
                    handledByNative = true
                }
                val dynDelay = if (freshItems.size == 1 && isPotentialBurstStarterNative((freshItems.last()["text"] as? String) ?: "")) 3800L else 2500L
                scheduleNativeFlush(matched, settingsJson, delayMs = dynDelay)
            }
        }

        recordDebugSnapshot(
            pkg, channelId, category, notification.flags, false, isGroupConv,
            title, convTitleRaw, extraKeys, freshItems.size, hasReplyAction,
            if (handledByNative) "accepted:native_reply" else "accepted:flutter"
        )
        val lastItem = freshItems.last()
        MainActivity.dispatchZaloNotification(
            mapOf(
                "key" to sbn.key,
                "title" to title,
                "sender" to ((lastItem["sender"] as? String) ?: title),
                "text" to ((lastItem["text"] as? String) ?: ""),
                "messages" to freshItems,
                "isGroupConversation" to isGroupConv,
                "channelId" to channelId,
                "hasReplyAction" to hasReplyAction,
                "handledByNative" to handledByNative,
                "timestamp" to sbn.postTime
            )
        )
    }
}
