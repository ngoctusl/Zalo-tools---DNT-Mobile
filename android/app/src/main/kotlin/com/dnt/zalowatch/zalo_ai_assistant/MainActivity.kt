package com.dnt.zalowatch.zalo_ai_assistant

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.app.KeyguardManager
import android.os.PowerManager
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import android.webkit.MimeTypeMap
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.graphics.Bitmap
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import java.io.ByteArrayOutputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import android.media.audiofx.LoudnessEnhancer
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.lang.ref.WeakReference
import java.util.Locale
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var zaloNotifChannel: MethodChannel? = null
        private val pendingNotifs = ArrayDeque<Map<String, Any?>>()
        @Volatile
        private var pendingOpenTarget: String? = null
        @Volatile
        private var activeMainActivityRef: WeakReference<MainActivity>? = null

        fun isFlutterAttached(): Boolean = zaloNotifChannel != null

        fun verifyApkIntegrityStatic(
            context: Context,
            path: String,
            expectedSize: Long = 0L,
            expectedSha256: String = ""
        ): Map<String, Any> {
            val file = File(path)
            if (!file.exists() || !file.isFile) {
                return mapOf("ok" to false, "reason" to "Tệp APK không tồn tại", "size" to 0L, "sha256" to "")
            }
            val len = file.length()
            val minApkBytes = 5L * 1024L * 1024L
            if (len < minApkBytes) {
                return mapOf("ok" to false, "reason" to "Dung lượng APK quá nhỏ ($len bytes < 5MB)", "size" to len, "sha256" to "")
            }
            if (expectedSize > 0L && len != expectedSize) {
                return mapOf("ok" to false, "reason" to "Sai dung lượng APK ($len != $expectedSize)", "size" to len, "sha256" to "")
            }
            // Kiểm tra 4 byte đầu chữ ký ZIP/APK (PK 03 04)
            try {
                val head = ByteArray(4)
                java.io.FileInputStream(file).use { fis ->
                    val n = fis.read(head)
                    if (n < 4 || head[0] != 0x50.toByte() || head[1] != 0x4B.toByte() || head[2] != 0x03.toByte() || head[3] != 0x04.toByte()) {
                        return mapOf("ok" to false, "reason" to "Sai chữ ký đầu tệp ZIP/APK (PK 03 04)", "size" to len, "sha256" to "")
                    }
                }
            } catch (e: Exception) {
                return mapOf("ok" to false, "reason" to "Không đọc được header APK: ${e.message}", "size" to len, "sha256" to "")
            }

            var actualSha = ""
            val wantSha = expectedSha256.trim().removePrefix("sha256:").lowercase()
            if (wantSha.length == 64) {
                try {
                    val md = java.security.MessageDigest.getInstance("SHA-256")
                    val buf = ByteArray(65536)
                    java.io.FileInputStream(file).use { fis ->
                        while (true) {
                            val r = fis.read(buf)
                            if (r <= 0) break
                            md.update(buf, 0, r)
                        }
                    }
                    actualSha = md.digest().joinToString("") { "%02x".format(it) }
                    if (!actualSha.equals(wantSha, ignoreCase = true)) {
                        return mapOf("ok" to false, "reason" to "Sai mã kiểm tra SHA-256", "size" to len, "sha256" to actualSha)
                    }
                } catch (e: Exception) {
                    return mapOf("ok" to false, "reason" to "Lỗi tính SHA-256: ${e.message}", "size" to len, "sha256" to "")
                }
            }

            // Kiểm tra cấu trúc ZIP có AndroidManifest.xml
            try {
                java.util.zip.ZipFile(file).use { zf ->
                    if (zf.getEntry("AndroidManifest.xml") == null) {
                        return mapOf("ok" to false, "reason" to "Gói APK thiếu AndroidManifest.xml", "size" to len, "sha256" to actualSha)
                    }
                }
            } catch (e: Exception) {
                return mapOf("ok" to false, "reason" to "Cấu trúc ZIP/APK bị hỏng: ${e.message}", "size" to len, "sha256" to actualSha)
            }

            // Kiểm tra Android PackageManager đọc được gói APK
            try {
                val pkgInfo = context.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
                if (pkgInfo == null) {
                    return mapOf("ok" to false, "reason" to "Android PackageManager không đọc được gói APK", "size" to len, "sha256" to actualSha)
                }
            } catch (e: Exception) {
                return mapOf("ok" to false, "reason" to "Lỗi xác thực gói APK: ${e.message}", "size" to len, "sha256" to actualSha)
            }

            return mapOf("ok" to true, "reason" to "OK", "size" to len, "sha256" to actualSha)
        }

        fun showUpdateProgressNotifStatic(
            context: Context,
            version: String,
            percent: Int,
            receivedBytes: Long,
            totalBytes: Long
        ) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager ?: return
                val chId = "zalo_dnt_app_update_progress_v1"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {
                    val ch = android.app.NotificationChannel(
                        chId,
                        "Tiến trình tải bản cập nhật",
                        android.app.NotificationManager.IMPORTANCE_LOW
                    ).apply {
                        description = "Hiển thị tiến trình tải ngầm bản cập nhật Zalo Tools"
                        setSound(null, null)
                        enableVibration(false)
                    }
                    nm.createNotificationChannel(ch)
                }
                val title = if (version.isNotEmpty()) "Đang tải Zalo Tools v$version..." else "Đang tải bản cập nhật..."
                val body = if (totalBytes > 0L) {
                    val rMb = String.format(Locale.US, "%.1f", receivedBytes / (1024.0 * 1024.0))
                    val tMb = String.format(Locale.US, "%.1f", totalBytes / (1024.0 * 1024.0))
                    "${percent.coerceIn(0, 100)}% ($rMb / $tMb MB)"
                } else {
                    "Đang tải xuống..."
                }
                val builder = androidx.core.app.NotificationCompat.Builder(context, chId)
                    .setSmallIcon(android.R.drawable.stat_sys_download)
                    .setColor(0xFF0068FF.toInt())
                    .setContentTitle(title)
                    .setContentText(body)
                    .setOngoing(true)
                    .setOnlyAlertOnce(true)
                    .setSilent(true)
                    .setPriority(androidx.core.app.NotificationCompat.PRIORITY_LOW)
                    .setProgress(100, percent.coerceIn(0, 100), percent < 0)
                nm.notify(99402, builder.build())
            } catch (_: Exception) {}
        }

        fun cancelUpdateProgressNotifStatic(context: Context) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                nm?.cancel(99402)
            } catch (_: Exception) {}
        }

        fun showUpdateReadyNotifStatic(
            context: Context,
            version: String,
            path: String,
            rawNotes: String = "",
            sizeLabel: String = ""
        ): Boolean {
            return try {
                cancelUpdateProgressNotifStatic(context)
                val file = File(path)
                if (!file.exists()) return false
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager ?: return false
                val chId = "zalo_dnt_app_update_v2"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {
                    val ch = android.app.NotificationChannel(
                        chId,
                        "Cập nhật ứng dụng Zalo Tools",
                        android.app.NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Thông báo nổi khi đã tải xong phiên bản mới để chạm cài đặt ngay"
                        enableVibration(true)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    }
                    nm.createNotificationChannel(ch)
                }
                val tapIntent = Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putExtra("extra_install_apk_path", file.absolutePath)
                    putExtra("extra_install_apk_version", version)
                }
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                } else {
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pi = android.app.PendingIntent.getActivity(context, 99401, tapIntent, piFlags)
                val titleTxt = if (version.isNotEmpty()) "Đã tải xong bản cập nhật v$version" else "Bản cập nhật mới đã sẵn sàng"
                val previewLines = rawNotes
                    .split("\n")
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
                    .take(3)
                val firstLine = "Chạm để cài đặt ngay."
                val expandedBody = if (previewLines.isNotEmpty()) {
                    "Chạm để cài đặt ngay.\n" + previewLines.joinToString("\n")
                } else {
                    "Chạm để cài đặt ngay."
                }
                val subTxt = if (sizeLabel.isNotEmpty()) "Cập nhật mới • $sizeLabel" else "Cập nhật mới"
                val notif = androidx.core.app.NotificationCompat.Builder(context, chId)
                    .setSmallIcon(android.R.drawable.stat_sys_download_done)
                    .setColor(0xFF0068FF.toInt())
                    .setSubText(subTxt)
                    .setContentTitle(titleTxt)
                    .setContentText(firstLine)
                    .setStyle(
                        androidx.core.app.NotificationCompat.BigTextStyle()
                            .setBigContentTitle(titleTxt)
                            .setSummaryText(subTxt)
                            .bigText(expandedBody)
                    )
                    .setContentIntent(pi)
                    .addAction(0, "Cài đặt ngay", pi)
                    .setCategory(androidx.core.app.NotificationCompat.CATEGORY_STATUS)
                    .setShowWhen(true)
                    .setAutoCancel(true)
                    .setDefaults(androidx.core.app.NotificationCompat.DEFAULT_ALL)
                    .setVisibility(androidx.core.app.NotificationCompat.VISIBILITY_PUBLIC)
                    .setPriority(androidx.core.app.NotificationCompat.PRIORITY_HIGH)
                    .build()
                nm.notify(99401, notif)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun enqueueTtsFromNative(
            text: String,
            volume: Float,
            speechRate: Float,
            streamName: String,
            boostDb: Int,
            maxStreamVolume: Boolean
        ): Boolean {
            val act = activeMainActivityRef?.get() ?: return false
            if (act.isFinishing || act.isDestroyed) return false
            act.speakViaNativeTts(text, volume, speechRate, streamName, boostDb, maxStreamVolume)
            return true
        }

        fun dispatchQuickControlsChanged(context: Context) {
            val payload = mapOf(
                "notifMuted" to ZaloKeepAliveService.isNotificationsTempMuted(context),
                "voiceMuted" to ZaloKeepAliveService.isVoiceTempMuted(context),
                "autoReplyPaused" to ZaloKeepAliveService.isAutoReplyPaused(context)
            )
            mainHandler.post {
                try {
                    zaloNotifChannel?.invokeMethod("onQuickControlsChanged", payload)
                } catch (_: Exception) {}
            }
        }

        fun dispatchAlertAction(
            context: Context,
            actionType: String,
            target: String,
            title: String,
            snippet: String
        ) {
            val payload = mapOf(
                "action" to actionType,
                "target" to target,
                "title" to title,
                "snippet" to snippet
            )
            mainHandler.post {
                try {
                    zaloNotifChannel?.invokeMethod("onNativeAlertAction", payload)
                } catch (_: Exception) {}
            }
        }

        fun dispatchOpenQuickTarget(target: String) {
            val clean = target.trim()
            if (clean.isEmpty()) return
            pendingOpenTarget = clean
            mainHandler.post {
                val ch = zaloNotifChannel
                if (ch != null) {
                    try {
                        ch.invokeMethod("openQuickTarget", clean)
                        pendingOpenTarget = null
                    } catch (_: Exception) {}
                }
            }
        }

        fun dispatchAccessibilityMessages(items: List<Map<String, Any?>>) {
            if (items.isEmpty()) return
            mainHandler.post {
                try {
                    zaloNotifChannel?.invokeMethod("onAccessibilityMessages", items)
                } catch (_: Exception) {}
            }
        }

        fun dispatchZaloNotification(payload: Map<String, Any?>) {
            mainHandler.post {
                val ch = zaloNotifChannel
                if (ch != null) {
                    try {
                        ch.invokeMethod("onZaloNotification", payload)
                    } catch (_: Exception) {
                        synchronized(pendingNotifs) {
                            if (pendingNotifs.size >= 25) pendingNotifs.removeFirst()
                            pendingNotifs.addLast(payload)
                        }
                    }
                } else {
                    synchronized(pendingNotifs) {
                        if (pendingNotifs.size >= 25) pendingNotifs.removeFirst()
                        pendingNotifs.addLast(payload)
                    }
                }
            }
        }
    }

    private val fileChannelName = "zalo_tools_dnt/file_picker"
    private val permChannelName = "zalo_tools_dnt/permissions"
    private val zaloNotifChannelName = "zalo_tools_dnt/zalo_notif"
    private val vaultChannelName = "zalo_tools_dnt/vault"
    private val vaultKeyAlias = "zalo_dnt_vault_aes256_v1"
    private val reqPickFile = 5101
    private val reqSaveBackup = 5103
    private val reqConfirmLock = 5105
    private val reqPickMedia = 5106
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingBackupResult: MethodChannel.Result? = null
    private var pendingLockResult: MethodChannel.Result? = null
    private var pendingPickMediaResult: MethodChannel.Result? = null
    private var pendingBackupBytes: ByteArray? = null
    private var nativeTts: TextToSpeech? = null
    private var nativeTtsReady = false
    private var pendingTtsSpeak: (() -> Unit)? = null
    private var ttsMediaPlayer: MediaPlayer? = null
    private var ttsLoudnessEnhancer: LoudnessEnhancer? = null
    private var ttsFocusRequest: AudioFocusRequest? = null
    private var savedStreamType: Int? = null
    private var savedStreamVol: Int? = null
    private var activeTtsWavFile: File? = null

    private fun resolveAudioStreamConfig(streamName: String): Pair<Int, Int> {
        return when (streamName.lowercase()) {
            "media", "music" -> Pair(AudioAttributes.USAGE_MEDIA, AudioManager.STREAM_MUSIC)
            "notification", "ring" -> Pair(AudioAttributes.USAGE_NOTIFICATION, AudioManager.STREAM_NOTIFICATION)
            else -> Pair(AudioAttributes.USAGE_ALARM, AudioManager.STREAM_ALARM)
        }
    }

    private fun cleanupTtsPlayback() {
        try { ttsLoudnessEnhancer?.enabled = false } catch (_: Exception) {}
        try { ttsLoudnessEnhancer?.release() } catch (_: Exception) {}
        ttsLoudnessEnhancer = null
        try { ttsMediaPlayer?.stop() } catch (_: Exception) {}
        try { ttsMediaPlayer?.release() } catch (_: Exception) {}
        ttsMediaPlayer = null
        try { activeTtsWavFile?.delete() } catch (_: Exception) {}
        activeTtsWavFile = null
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val sType = savedStreamType
        val sVol = savedStreamVol
        savedStreamType = null
        savedStreamVol = null
        if (am != null && sType != null && sVol != null) {
            try { am.setStreamVolume(sType, sVol, 0) } catch (_: Exception) {}
        }
        if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ttsFocusRequest?.let { req ->
                try { am.abandonAudioFocusRequest(req) } catch (_: Exception) {}
            }
            ttsFocusRequest = null
        }
    }

    private data class TtsQueueItem(
        val text: String,
        val volume: Float,
        val speechRate: Float,
        val streamName: String,
        val boostDb: Int,
        val maxStreamVolume: Boolean
    )

    private val ttsQueue = java.util.ArrayDeque<TtsQueueItem>()
    private var isTtsSpeaking: Boolean = false
    private var currentTtsText: String = ""
    private var ttsWatchdog: Runnable? = null

    private fun clearTtsQueueAndStop() {
        ttsQueue.clear()
        isTtsSpeaking = false
        currentTtsText = ""
        ttsWatchdog?.let { mainHandler.removeCallbacks(it) }
        ttsWatchdog = null
        cleanupTtsPlayback()
        try { nativeTts?.stop() } catch (_: Exception) {}
    }

    private fun finishCurrentTtsAndAdvance() {
        ttsWatchdog?.let { mainHandler.removeCallbacks(it) }
        ttsWatchdog = null
        cleanupTtsPlayback()
        isTtsSpeaking = false
        currentTtsText = ""
        if (ttsQueue.isNotEmpty()) {
            mainHandler.postDelayed({ playNextTtsInQueue() }, 350L)
        }
    }

    private fun playNextTtsInQueue() {
        if (isTtsSpeaking) return
        if (ZaloNotificationListenerService.isBgSpeaking) {
            mainHandler.postDelayed({ playNextTtsInQueue() }, 350L)
            return
        }
        val item = ttsQueue.pollFirst() ?: return
        val ttsEngine = nativeTts
        if (ttsEngine == null || !nativeTtsReady) {
            ttsQueue.addFirst(item)
            return
        }
        isTtsSpeaking = true
        currentTtsText = item.text
        val wd = Runnable {
            if (isTtsSpeaking) {
                finishCurrentTtsAndAdvance()
            }
        }
        ttsWatchdog?.let { mainHandler.removeCallbacks(it) }
        ttsWatchdog = wd
        mainHandler.postDelayed(wd, 45000L)

        try {
            cleanupTtsPlayback()
            val (usage, streamType) = resolveAudioStreamConfig(item.streamName)
            val safeVol = item.volume.coerceIn(0.05f, 1.0f)
            val safeBoost = item.boostDb.coerceIn(0, 15)
            val attrs = AudioAttributes.Builder()
                .setUsage(usage)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            ttsEngine.setAudioAttributes(attrs)
            ttsEngine.language = Locale("vi", "VN")
            ttsEngine.setSpeechRate((item.speechRate * 2.0f).coerceIn(0.5f, 1.8f))
            ttsEngine.setPitch(1.0f)
            val directGain = (safeVol * safeVol).coerceIn(0.02f, 1.0f)
            val params = Bundle()
            params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, directGain)
            params.putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, streamType)

            val directFallback = {
                try {
                    val fgUttId = "zalo_fg_${System.currentTimeMillis()}"
                    ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {
                            if (utteranceId == fgUttId) {
                                mainHandler.post { finishCurrentTtsAndAdvance() }
                            }
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            if (utteranceId == fgUttId) {
                                mainHandler.post { finishCurrentTtsAndAdvance() }
                            }
                        }
                    })
                    val spRes = ttsEngine.speak(item.text, TextToSpeech.QUEUE_FLUSH, params, fgUttId)
                    if (spRes != TextToSpeech.SUCCESS) {
                        finishCurrentTtsAndAdvance()
                    }
                } catch (_: Exception) {
                    finishCurrentTtsAndAdvance()
                }
            }

            if (safeBoost <= 0 && !item.maxStreamVolume) {
                directFallback()
            } else {
                val uttId = "zalo_wav_${System.currentTimeMillis()}"
                val wavFile = File(cacheDir, "$uttId.wav")
                activeTtsWavFile = wavFile
                ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {}
                    override fun onDone(utteranceId: String?) {
                        if (utteranceId != uttId) return
                        mainHandler.post {
                            if (!wavFile.exists() || wavFile.length() < 64L) {
                                directFallback()
                                return@post
                            }
                            try {
                                val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                                if (am != null) {
                                    if (item.maxStreamVolume) {
                                        try {
                                            savedStreamType = streamType
                                            savedStreamVol = am.getStreamVolume(streamType)
                                            val maxV = am.getStreamMaxVolume(streamType)
                                            val targetStreamVol = Math.round(maxV * safeVol).coerceIn(1, maxV)
                                            am.setStreamVolume(streamType, targetStreamVol, 0)
                                        } catch (_: Exception) {}
                                    }
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                                            .setAudioAttributes(attrs)
                                            .build()
                                        ttsFocusRequest = req
                                        try { am.requestAudioFocus(req) } catch (_: Exception) {}
                                    }
                                }
                                val mp = MediaPlayer()
                                ttsMediaPlayer = mp
                                mp.setAudioAttributes(attrs)
                                mp.setDataSource(wavFile.absolutePath)
                                val mpGain = if (item.maxStreamVolume) 1.0f else (safeVol * safeVol).coerceIn(0.02f, 1.0f)
                                mp.setVolume(mpGain, mpGain)
                                mp.setOnCompletionListener {
                                    finishCurrentTtsAndAdvance()
                                }
                                mp.setOnErrorListener { _, _, _ ->
                                    finishCurrentTtsAndAdvance()
                                    true
                                }
                                mp.prepare()
                                val effectiveBoost = if (safeBoost > 0 && safeVol >= 0.75f) Math.round(safeBoost * ((safeVol - 0.75f) / 0.25f)) else 0
                                if (effectiveBoost > 0) {
                                    try {
                                        val le = LoudnessEnhancer(mp.audioSessionId)
                                        le.setTargetGain(effectiveBoost * 100)
                                        le.enabled = true
                                        ttsLoudnessEnhancer = le
                                    } catch (_: Exception) {}
                                }
                                mp.start()
                            } catch (_: Exception) {
                                cleanupTtsPlayback()
                                directFallback()
                            }
                        }
                    }
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {
                        if (utteranceId == uttId) {
                            mainHandler.post {
                                cleanupTtsPlayback()
                                directFallback()
                            }
                        }
                    }
                })
                val res = ttsEngine.synthesizeToFile(item.text, params, wavFile, uttId)
                if (res != TextToSpeech.SUCCESS) {
                    cleanupTtsPlayback()
                    directFallback()
                }
            }
        } catch (_: Exception) {
            finishCurrentTtsAndAdvance()
        }
    }

    private fun speakViaNativeTts(
        text: String,
        volume: Float,
        speechRate: Float,
        streamName: String,
        boostDb: Int,
        maxStreamVolume: Boolean
    ) {
        val clean = normalizeVietnameseForTts(text)
        if (clean.isEmpty()) return
        mainHandler.post {
            if (clean == currentTtsText || ttsQueue.peekLast()?.text == clean) {
                return@post
            }
            while (ttsQueue.size >= 6) {
                ttsQueue.pollFirst()
            }
            ttsQueue.addLast(
                TtsQueueItem(clean, volume, speechRate, streamName, boostDb, maxStreamVolume)
            )
            if (nativeTts == null) {
                try {
                    nativeTts = TextToSpeech(applicationContext) { status ->
                        if (status == TextToSpeech.SUCCESS) {
                            nativeTtsReady = true
                            try { nativeTts?.language = Locale("vi", "VN") } catch (_: Exception) {}
                            mainHandler.post { playNextTtsInQueue() }
                        }
                    }
                } catch (_: Exception) {}
            } else if (nativeTtsReady && !isTtsSpeaking) {
                playNextTtsInQueue()
            }
        }
    }

    private var pendingInstallApkPath: String? = null

    private fun launchApkInstaller(path: String): String {
        return try {
            val file = File(path)
            if (!file.exists()) return "ERROR"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                pendingInstallApkPath = path
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    android.net.Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(settingsIntent)
                return "NEED_PERMISSION"
            }
            pendingInstallApkPath = null
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                nm?.cancel(99401)
            } catch (_: Exception) {}
            "OK"
        } catch (_: Exception) {
            "ERROR"
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeMainActivityRef = WeakReference(this)
        handleQuickLaunchIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        val pendingApk = pendingInstallApkPath
        if (pendingApk != null && (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())) {
            pendingInstallApkPath = null
            mainHandler.postDelayed({ launchApkInstaller(pendingApk) }, 250L)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleQuickLaunchIntent(intent)
    }

    private fun handleQuickLaunchIntent(intent: Intent?) {
        val apkPath = intent?.getStringExtra("extra_install_apk_path")
        if (!apkPath.isNullOrBlank()) {
            intent.removeExtra("extra_install_apk_path")
            mainHandler.postDelayed({ launchApkInstaller(apkPath) }, 200L)
            return
        }
        val target = intent?.getStringExtra("extra_open_target") ?: return
        if (target.isNotBlank()) {
            dispatchOpenQuickTarget(target)
        }
    }

    override fun onDestroy() {
        if (activeMainActivityRef?.get() === this) {
            activeMainActivityRef = null
        }
        cleanupTtsPlayback()
        try {
            nativeTts?.stop()
            nativeTts?.shutdown()
        } catch (_: Exception) {}
        nativeTts = null
        nativeTtsReady = false
        pendingTtsSpeak = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, fileChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickFile") {
                    pendingPickResult?.success(null)
                    pendingPickResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqPickFile)
                } else if (call.method == "pickMediaToTempPath") {
                    pendingPickMediaResult?.success(null)
                    pendingPickMediaResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*"))
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqPickMedia)
                } else if (call.method == "saveFileToCache") {
                    try {
                        val rawName = (call.argument<String>("fileName") ?: "file.bin").replace(Regex("[^a-zA-Z0-9._ À-ỹ-]"), "_")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success("")
                            return@setMethodCallHandler
                        }
                        val dir = File(filesDir, "zalo_files")
                        if (!dir.exists()) dir.mkdirs()
                        val outFile = File(dir, rawName)
                        outFile.writeBytes(bytes)
                        result.success(outFile.absolutePath)
                    } catch (e: Exception) {
                        result.success("")
                    }
                } else if (call.method == "openLocalFile") {
                    try {
                        val path = call.argument<String>("path") ?: ""
                        val mimeHint = call.argument<String>("mimeType") ?: ""
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, mime)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(Intent.createChooser(intent, "Mở tệp bằng"))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                } else if (call.method == "shareFileToZalo") {
                    try {
                        val path = (call.argument<String>("path") ?: "").trim()
                        val mimeHint = (call.argument<String>("mimeType") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val zaloIntent = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            setPackage("com.zing.zalo")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(zaloIntent)
                        } catch (_: Exception) {
                            val fallback = Intent(Intent.ACTION_SEND).apply {
                                type = mime
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(fallback, "Gửi tệp qua Zalo"))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                } else if (call.method == "notifyShareFileToZalo") {
                    try {
                        val path = (call.argument<String>("path") ?: "").trim()
                        val fileName = (call.argument<String>("fileName") ?: "").trim()
                        val mimeHint = (call.argument<String>("mimeType") ?: "").trim()
                        val targetName = (call.argument<String>("targetName") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                        if (nm == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val chId = "zalo_dnt_share_file_v1"
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {
                            val ch = android.app.NotificationChannel(
                                chId,
                                "Gửi nhanh tệp qua app Zalo",
                                android.app.NotificationManager.IMPORTANCE_HIGH
                            )
                            nm.createNotificationChannel(ch)
                        }
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            setPackage("com.zing.zalo")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                        } else {
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT
                        }
                        val reqCode = (fileName.hashCode() and 0x7FFF) + 9100
                        val pi = android.app.PendingIntent.getActivity(this, reqCode, shareIntent, piFlags)
                        val title = "Gửi nhanh qua app Zalo: " + (if (fileName.isNotEmpty()) fileName else file.name)
                        val body = if (targetName.isNotEmpty()) {
                            "Chạm để gửi thẳng tệp này cho $targetName qua app Zalo (không cần Zalo Web)."
                        } else {
                            "Chạm để gửi thẳng tệp này qua app Zalo (không cần Zalo Web)."
                        }
                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            android.app.Notification.Builder(this, chId)
                        } else {
                            @Suppress("DEPRECATION")
                            android.app.Notification.Builder(this)
                        }
                        val notif = builder
                            .setSmallIcon(android.R.drawable.ic_menu_share)
                            .setContentTitle(title)
                            .setContentText(body)
                            .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                            .setContentIntent(pi)
                            .setAutoCancel(true)
                            .build()
                        nm.notify(reqCode, notif)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                } else if (call.method == "getAppCacheDir") {
                    result.success(cacheDir.absolutePath)
                } else if (call.method == "getAppFilesDir") {
                    result.success(filesDir.absolutePath)
                } else if (call.method == "installApk") {
                    val path = call.argument<String>("path") ?: ""
                    result.success(launchApkInstaller(path))
                } else if (call.method == "verifyApkIntegrity") {
                    val path = call.argument<String>("path") ?: ""
                    val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                    val expectedSha256 = call.argument<String>("expectedSha256") ?: ""
                    Thread {
                        val res = verifyApkIntegrityStatic(this, path, expectedSize, expectedSha256)
                        mainHandler.post { result.success(res) }
                    }.start()
                } else if (call.method == "showUpdateProgressNotification") {
                    val version = (call.argument<String>("version") ?: "").trim()
                    val percent = (call.argument<Number>("percent"))?.toInt() ?: -1
                    val receivedBytes = (call.argument<Number>("receivedBytes"))?.toLong() ?: 0L
                    val totalBytes = (call.argument<Number>("totalBytes"))?.toLong() ?: 0L
                    showUpdateProgressNotifStatic(this, version, percent, receivedBytes, totalBytes)
                    result.success(true)
                } else if (call.method == "cancelUpdateProgressNotification") {
                    cancelUpdateProgressNotifStatic(this)
                    result.success(true)
                } else if (call.method == "showUpdateReadyNotification") {
                    try {
                        cancelUpdateProgressNotifStatic(this)
                        val version = (call.argument<String>("version") ?: "").trim()
                        val path = (call.argument<String>("path") ?: "").trim()
                        val rawNotes = (call.argument<String>("notes") ?: "").trim()
                        val sizeLabel = (call.argument<String>("sizeLabel") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                        if (nm == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val chId = "zalo_dnt_app_update_v2"
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {
                            val ch = android.app.NotificationChannel(
                                chId,
                                "Cập nhật ứng dụng Zalo Tools",
                                android.app.NotificationManager.IMPORTANCE_HIGH
                            ).apply {
                                description = "Thông báo nổi khi đã tải xong phiên bản mới để chạm cài đặt ngay"
                                enableVibration(true)
                                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                            }
                            nm.createNotificationChannel(ch)
                        }
                        // Dùng MainActivity làm trampoline để đảm bảo Android 14+ / HyperOS luôn mở trình cài đặt APK ngay khi chạm thông báo
                        val tapIntent = Intent(this, MainActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                            putExtra("extra_install_apk_path", file.absolutePath)
                            putExtra("extra_install_apk_version", version)
                        }
                        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                        } else {
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT
                        }
                        val pi = android.app.PendingIntent.getActivity(this, 99401, tapIntent, piFlags)
                        val titleTxt = if (version.isNotEmpty()) "Zalo Tools v$version đã sẵn sàng" else "Bản cập nhật mới đã sẵn sàng"
                        val previewLines = rawNotes
                            .split("\n")
                            .map { it.trim() }
                            .filter { it.isNotEmpty() }
                            .take(3)
                        val firstLine = previewLines.firstOrNull() ?: "Đã tải xong gói cài đặt. Chạm để cập nhật ngay."
                        val expandedBody = if (previewLines.isNotEmpty()) {
                            previewLines.joinToString("\n")
                        } else {
                            "Đã tải xong gói cài đặt. Chạm để cập nhật ngay."
                        }
                        val subTxt = if (sizeLabel.isNotEmpty()) "Cập nhật mới • $sizeLabel" else "Cập nhật mới"
                        val notif = androidx.core.app.NotificationCompat.Builder(this, chId)
                            .setSmallIcon(android.R.drawable.stat_sys_download_done)
                            .setColor(0xFF0068FF.toInt())
                            .setSubText(subTxt)
                            .setContentTitle(titleTxt)
                            .setContentText(firstLine)
                            .setStyle(
                                androidx.core.app.NotificationCompat.BigTextStyle()
                                    .setBigContentTitle(titleTxt)
                                    .setSummaryText(subTxt)
                                    .bigText(expandedBody)
                            )
                            .setContentIntent(pi)
                            .addAction(0, "Cài đặt ngay", pi)
                            .setCategory(androidx.core.app.NotificationCompat.CATEGORY_STATUS)
                            .setShowWhen(true)
                            .setAutoCancel(true)
                            .setDefaults(androidx.core.app.NotificationCompat.DEFAULT_ALL)
                            .setVisibility(androidx.core.app.NotificationCompat.VISIBILITY_PUBLIC)
                            .setPriority(androidx.core.app.NotificationCompat.PRIORITY_HIGH)
                            .build()
                        nm.notify(99401, notif)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                } else if (call.method == "saveBackupFile") {
                    val fileName = (call.argument<String>("fileName") ?: "ZaloTools_DNT_Backup.json").trim()
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    pendingBackupResult?.success(null)
                    pendingBackupResult = result
                    pendingBackupBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/json"
                        putExtra(Intent.EXTRA_TITLE, fileName)
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqSaveBackup)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vaultChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVaultDir" -> {
                        try {
                            val dir = File(filesDir, "zalo_vault")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        } catch (e: Exception) {
                            result.success("")
                        }
                    }
                    "getFilesCacheStats" -> {
                        try {
                            val dir = File(filesDir, "zalo_files")
                            var count = 0
                            var totalBytes = 0L
                            if (dir.exists() && dir.isDirectory) {
                                dir.listFiles()?.forEach { f ->
                                    if (f.isFile) {
                                        count++
                                        totalBytes += f.length()
                                    }
                                }
                            }
                            result.success(mapOf("fileCount" to count, "totalBytes" to totalBytes))
                        } catch (e: Exception) {
                            result.success(mapOf("fileCount" to 0, "totalBytes" to 0L))
                        }
                    }
                    "cleanOldCachedFiles" -> {
                        try {
                            val days = (call.argument<Int>("days") ?: 30).coerceAtLeast(1)
                            val cutoff = System.currentTimeMillis() - days.toLong() * 86400000L
                            val dir = File(filesDir, "zalo_files")
                            var deleted = 0
                            var freed = 0L
                            if (dir.exists() && dir.isDirectory) {
                                dir.listFiles()?.forEach { f ->
                                    if (f.isFile && f.lastModified() < cutoff) {
                                        val sz = f.length()
                                        if (f.delete()) {
                                            deleted++
                                            freed += sz
                                        }
                                    }
                                }
                            }
                            result.success(mapOf("deletedCount" to deleted, "freedBytes" to freed))
                        } catch (e: Exception) {
                            result.success(mapOf("deletedCount" to 0, "freedBytes" to 0L))
                        }
                    }
                    "encrypt" -> {
                        try {
                            val data = call.argument<ByteArray>("data")
                            if (data == null) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            val key = getOrCreateVaultSecretKey()
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.ENCRYPT_MODE, key)
                            val iv = cipher.iv
                            val cipherText = cipher.doFinal(data)
                            val out = ByteArray(iv.size + cipherText.size)
                            System.arraycopy(iv, 0, out, 0, iv.size)
                            System.arraycopy(cipherText, 0, out, iv.size, cipherText.size)
                            result.success(out)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    "decrypt" -> {
                        try {
                            val data = call.argument<ByteArray>("data")
                            if (data == null || data.size <= 12) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            val key = getOrCreateVaultSecretKey()
                            val iv = data.copyOfRange(0, 12)
                            val cipherText = data.copyOfRange(12, data.size)
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
                            val plain = cipher.doFinal(cipherText)
                            result.success(plain)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    "getSttModelDir" -> {
                        try {
                            val dir = File(filesDir, "stt_models")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        } catch (e: Exception) {
                            result.success("")
                        }
                    }
                    "extractAudioToWav16k" -> {
                        val inputPath = call.argument<String>("inputPath") ?: ""
                        if (inputPath.isBlank() || !File(inputPath).exists()) {
                            result.success(mapOf("ok" to false, "error" to "Không tìm thấy tệp âm thanh/video đầu vào."))
                            return@setMethodCallHandler
                        }
                        Thread {
                            val resMap = extractMediaAudioToWav16k(inputPath)
                            mainHandler.post { result.success(resMap) }
                        }.start()
                    }
                    "extractVideoKeyframes" -> {
                        val inputPath = call.argument<String>("inputPath") ?: ""
                        val count = (call.argument<Int>("count") ?: 3).coerceIn(1, 5)
                        if (inputPath.isBlank() || !File(inputPath).exists()) {
                            result.success(mapOf("ok" to false, "frames" to emptyList<ByteArray>(), "durationSec" to 0.0))
                            return@setMethodCallHandler
                        }
                        Thread {
                            val resMap = extractVideoKeyframesNative(inputPath, count)
                            mainHandler.post { result.success(resMap) }
                        }.start()
                    }
                    "authenticateDeviceLock" -> {
                        try {
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isKeyguardSecure) {
                                result.success(mapOf("ok" to false, "reason" to "no_lock"))
                                return@setMethodCallHandler
                            }
                            val title = call.argument<String>("title") ?: "Xác nhận khóa màn hình"
                            val subtitle = call.argument<String>("subtitle") ?: "Xác thực vân tay, khuôn mặt hoặc mã PIN để xóa dữ liệu tin nhắn"
                            @Suppress("DEPRECATION")
                            val intent = km.createConfirmDeviceCredentialIntent(title, subtitle)
                            if (intent == null) {
                                result.success(mapOf("ok" to false, "reason" to "no_lock"))
                                return@setMethodCallHandler
                            }
                            pendingLockResult?.success(mapOf("ok" to false, "reason" to "cancelled"))
                            pendingLockResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqConfirmLock)
                        } catch (e: Exception) {
                            result.success(mapOf("ok" to false, "reason" to "error"))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, permChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkPermissions" -> {
                        val notifGranted = NotificationManagerCompat.from(this).areNotificationsEnabled()
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                        } else {
                            true
                        }
                        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                        val canExactAlarm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            am?.canScheduleExactAlarms() ?: true
                        } else {
                            true
                        }
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        val canFullScreen = if (Build.VERSION.SDK_INT >= 34) {
                            nm?.canUseFullScreenIntent() ?: true
                        } else {
                            true
                        }
                        val storageGranted = if (Build.VERSION.SDK_INT <= 32) {
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.READ_EXTERNAL_STORAGE
                            ) == PackageManager.PERMISSION_GRANTED
                        } else {
                            true
                        }
                        result.success(
                            mapOf(
                                "notificationsGranted" to notifGranted,
                                "ignoringBatteryOptimizations" to ignoringBattery,
                                "canScheduleExactAlarms" to canExactAlarm,
                                "canUseFullScreenIntent" to canFullScreen,
                                "storageGranted" to storageGranted,
                                "notificationListenerGranted" to (
                                    Settings.Secure.getString(
                                        contentResolver,
                                        "enabled_notification_listeners"
                                    )?.contains(packageName) == true
                                ),
                                "manufacturer" to (Build.MANUFACTURER ?: "")
                            )
                        )
                    }
                    "requestNotificationPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 33) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    5102
                                )
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "requestNotificationListenerPermission" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openLockScreenPermissionSettings" -> {
                        try {
                            val miuiIntent = Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                                setClassName(
                                    "com.miui.securitycenter",
                                    "com.miui.permcenter.permissions.PermissionsEditorActivity"
                                )
                                putExtra("extra_pkgname", packageName)
                            }
                            startActivity(miuiIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    }
                                } else {
                                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                        data = Uri.parse("package:$packageName")
                                    }
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "openAppNotificationSettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "requestExactAlarmPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                if (pm == null || !pm.isIgnoringBatteryOptimizations(packageName)) {
                                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                        data = Uri.parse("package:$packageName")
                                    }
                                    startActivity(intent)
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "requestFullScreenIntentPermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 34) {
                                val intent = Intent("android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT").apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "requestStoragePermission" -> {
                        try {
                            if (Build.VERSION.SDK_INT <= 32) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                                    5103
                                )
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppBatterySettings" -> {
                        val oemIntents = listOf(
                            Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")),
                            Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                            Intent().setComponent(ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity")),
                            Intent().setComponent(ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")),
                            Intent().setComponent(ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")),
                        )
                        var opened = false
                        for (oi in oemIntents) {
                            try {
                                if (packageManager.resolveActivity(oi, 0) != null) {
                                    startActivity(oi)
                                    opened = true
                                    break
                                }
                            } catch (_: Exception) {}
                        }
                        if (!opened) {
                            try {
                                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                                opened = true
                            } catch (_: Exception) {}
                        }
                        result.success(opened)
                    }
                    else -> result.notImplemented()
                }
            }

        val notifCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, zaloNotifChannelName)
        zaloNotifChannel = notifCh
        notifCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "sendQuickReply" -> {
                    val key = call.argument<String>("key") ?: ""
                    val title = call.argument<String>("title") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    val ok = ZaloNotificationListenerService.sendQuickReply(this, key, title, text)
                    result.success(ok)
                }
                "setKeepAliveService" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    try {
                        if (enabled) {
                            ZaloKeepAliveService.start(this)
                            ZaloNotificationListenerService.ensureBound(this)
                        } else {
                            ZaloKeepAliveService.stop(this)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "drainPendingNotifications" -> {
                    val list = synchronized(pendingNotifs) {
                        val copy = pendingNotifs.toList()
                        pendingNotifs.clear()
                        copy
                    }
                    result.success(list)
                }
                "getActiveZaloConversations" -> {
                    result.success(ZaloNotificationListenerService.getActiveZaloConversations())
                }
                "drainNativeReplyLogs" -> {
                    result.success(ZaloNotificationListenerService.drainNativeReplyLogs(this))
                }
                "getNotifDebugSnapshots" -> {
                    result.success(ZaloNotificationListenerService.getDebugSnapshots())
                }
                "clearNotifDebugSnapshots" -> {
                    ZaloNotificationListenerService.clearDebugSnapshots()
                    result.success(true)
                }
                "getLearnedNotifChannels" -> {
                    result.success(ZaloNotificationListenerService.getLearnedChannels(this))
                }
                "isNotificationsTempMuted" -> {
                    result.success(ZaloKeepAliveService.isNotificationsTempMuted(this))
                }
                "rebindNotificationListener" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            val cn = ComponentName(this, ZaloNotificationListenerService::class.java)
                            android.service.notification.NotificationListenerService.requestRebind(cn)
                        }
                        if (ZaloKeepAliveService.isNotificationsTempMuted(this)) {
                            // Keep user mute state as-is, only rebind listener
                        }
                        ZaloKeepAliveService.start(this)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "setNotificationsTempMuted" -> {
                    val muted = call.argument<Boolean>("muted") ?: false
                    ZaloKeepAliveService.setNotificationsTempMuted(this, muted)
                    ZaloKeepAliveService.refreshNotification(this)
                    result.success(true)
                }
                "isAccessibilityEnabled" -> {
                    result.success(ZaloAccessibilityService.isServiceEnabled(this))
                }
                "openAccessibilitySettings" -> {
                    result.success(ZaloAccessibilityService.openAccessibilitySettings(this))
                }
                "openZaloApp" -> {
                    result.success(ZaloAccessibilityService.openZaloApp(this))
                }
                "setAccessibilityCaptureEnabled" -> {
                    val en = call.argument<Boolean>("enabled") ?: true
                    ZaloAccessibilityService.captureEnabled = en
                    result.success(true)
                }
                "getAccessibilityStatus" -> {
                    result.success(
                        mapOf(
                            "enabled" to ZaloAccessibilityService.isServiceEnabled(this),
                            "running" to ZaloAccessibilityService.isRunning,
                            "captureEnabled" to ZaloAccessibilityService.captureEnabled,
                            "lastConversation" to ZaloAccessibilityService.lastActiveConversation,
                            "totalCaptured" to ZaloAccessibilityService.totalCapturedCount,
                            "eventCount" to ZaloAccessibilityService.totalEventCount,
                            "debugInfo" to ZaloAccessibilityService.lastDebugInfo
                        )
                    )
                }
                "drainAccessibilityMessages" -> {
                    result.success(ZaloAccessibilityService.drainCapturedMessages())
                }
                "scanLocalZaloFiles" -> {
                    val maxFiles = call.argument<Int>("maxFiles") ?: 120
                    Thread {
                        val files = ZaloAccessibilityService.scanLocalZaloFiles(maxFiles)
                        mainHandler.post { result.success(files) }
                    }.start()
                }
                "isVoiceTempMuted" -> {
                    result.success(ZaloKeepAliveService.isVoiceTempMuted(this))
                }
                "getQuickControlsState" -> {
                    result.success(
                        mapOf(
                            "notifMuted" to ZaloKeepAliveService.isNotificationsTempMuted(this),
                            "voiceMuted" to ZaloKeepAliveService.isVoiceTempMuted(this),
                            "autoReplyPaused" to ZaloKeepAliveService.isAutoReplyPaused(this)
                        )
                    )
                }
                "syncQuickControls" -> {
                    val notifMuted = call.argument<Boolean>("notifMuted")
                    val voiceMuted = call.argument<Boolean>("voiceMuted")
                    val autoReplyPaused = call.argument<Boolean>("autoReplyPaused")
                    if (notifMuted != null) {
                        ZaloKeepAliveService.setNotificationsTempMuted(this, notifMuted)
                    }
                    if (voiceMuted != null) {
                        ZaloKeepAliveService.setVoiceTempMuted(this, voiceMuted)
                    }
                    if (autoReplyPaused != null) {
                        ZaloKeepAliveService.setAutoReplyPaused(this, autoReplyPaused)
                    }
                    ZaloKeepAliveService.refreshNotification(this)
                    result.success(true)
                }
                "showAlertWithInlineButtons" -> {
                    val notifId = call.argument<Int>("notifId") ?: (System.currentTimeMillis() % 100000).toInt()
                    val channelId = call.argument<String>("channelId") ?: "zalo_dnt_alerts_inline_v1"
                    val channelName = call.argument<String>("channelName") ?: "Thông báo Zalo Tools"
                    val title = call.argument<String>("title") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    val summary = call.argument<String>("summary") ?: ""
                    val target = call.argument<String>("target") ?: ""
                    val rawTitle = call.argument<String>("rawTitle") ?: title
                    val snippet = call.argument<String>("snippet") ?: body
                    val sig = call.argument<String>("sig") ?: ""
                    val includeDone = call.argument<Boolean>("includeDone") ?: true
                    val urgent = call.argument<Boolean>("urgent") ?: false
                    val onlyAlertOnce = call.argument<Boolean>("onlyAlertOnce") ?: false
                    val ok = ZaloKeepAliveService.showAlertWithInlineButtons(
                        context = this,
                        notifId = notifId,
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
                        onlyAlertOnce = onlyAlertOnce
                    )
                    result.success(ok)
                }
                "scheduleNativeAlertWithInlineButtons" -> {
                    val alarmRequestCode = call.argument<Int>("alarmRequestCode") ?: 0
                    val notifId = call.argument<Int>("notifId") ?: 0
                    val triggerAtMs = (call.argument<Number>("triggerAtMs"))?.toLong() ?: 0L
                    val channelId = call.argument<String>("channelId") ?: "zalo_dnt_alerts_inline_v1"
                    val channelName = call.argument<String>("channelName") ?: "Thông báo Zalo Tools"
                    val title = call.argument<String>("title") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    val summary = call.argument<String>("summary") ?: ""
                    val target = call.argument<String>("target") ?: ""
                    val rawTitle = call.argument<String>("rawTitle") ?: title
                    val snippet = call.argument<String>("snippet") ?: body
                    val sig = call.argument<String>("sig") ?: ""
                    val includeDone = call.argument<Boolean>("includeDone") ?: true
                    val urgent = call.argument<Boolean>("urgent") ?: false
                    val ok = ZaloKeepAliveService.scheduleNativeAlertWithInlineButtons(
                        context = this,
                        alarmRequestCode = alarmRequestCode,
                        notifId = notifId,
                        triggerAtMs = triggerAtMs,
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
                        urgent = urgent
                    )
                    result.success(ok)
                }
                "cancelNativeScheduledAlerts" -> {
                    val baseId = call.argument<Int>("baseId") ?: 0
                    val maxSlots = call.argument<Int>("maxSlots") ?: 10
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(this, baseId, maxSlots)
                    result.success(true)
                }
                "getNativeMutedSigs" -> {
                    result.success(ZaloKeepAliveService.getMutedMessageSigs(this))
                }
                "setNativeMessageMuted" -> {
                    val sig = call.argument<String>("sig") ?: ""
                    val muted = call.argument<Boolean>("muted") ?: true
                    if (sig.isNotBlank()) {
                        if (muted) {
                            ZaloKeepAliveService.addMutedMessageSig(this, sig)
                        } else {
                            ZaloKeepAliveService.removeMutedMessageSig(this, sig)
                        }
                    }
                    result.success(true)
                }
                "consumePendingAlertActions" -> {
                    result.success(ZaloKeepAliveService.consumePendingAlertActions(this))
                }
                "consumePendingOpenTarget" -> {
                    val t = pendingOpenTarget
                    pendingOpenTarget = null
                    result.success(t)
                }
                "speakTts" -> {
                    if (ZaloKeepAliveService.isNotificationsTempMuted(this) ||
                        ZaloKeepAliveService.isVoiceTempMuted(this)
                    ) {
                        result.success(true)
                    } else {
                        val text = call.argument<String>("text") ?: ""
                        val volume = (call.argument<Double>("volume") ?: 1.0).toFloat()
                        val speechRate = (call.argument<Double>("speechRate") ?: 0.48).toFloat()
                        val stream = call.argument<String>("stream") ?: "alarm"
                        val boostDb = call.argument<Int>("boostDb") ?: 10
                        val maxStreamVol = call.argument<Boolean>("maxStreamVolume") ?: true
                        speakViaNativeTts(text, volume, speechRate, stream, boostDb, maxStreamVol)
                        result.success(true)
                    }
                }
                "stopTts" -> {
                    pendingTtsSpeak = null
                    mainHandler.post { clearTtsQueueAndStop() }
                    result.success(true)
                }
                "showSimulatedBubble" -> {
                    val targetName = call.argument<String>("targetName") ?: ""
                    val incomingSummary = call.argument<String>("incomingSummary") ?: ""
                    val replyText = call.argument<String>("replyText") ?: ""
                    val usedApiName = call.argument<String>("usedApiName") ?: "Zalo Web"
                    val isGroup = call.argument<Boolean>("isGroup") ?: false
                    if (targetName.isNotBlank() && replyText.isNotBlank()) {
                        ZaloNotificationListenerService.showSimulatedBubbleNotification(
                            this,
                            targetName,
                            incomingSummary,
                            replyText,
                            usedApiName,
                            isGroup
                        )
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == reqPickFile) {
            val pending = pendingPickResult
            pendingPickResult = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                pending?.success(null)
                return
            }
            try {
                val name = resolveDisplayName(uri) ?: "file"
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes != null && bytes.isNotEmpty()) {
                    pending?.success(mapOf("name" to name, "bytes" to bytes))
                } else {
                    pending?.success(null)
                }
            } catch (e: Exception) {
                pending?.error("READ_ERR", e.message, null)
            }
            return
        }
        if (requestCode == reqSaveBackup) {
            val pending = pendingBackupResult
            val bytes = pendingBackupBytes
            pendingBackupResult = null
            pendingBackupBytes = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null || bytes == null) {
                pending?.success(null)
                return
            }
            try {
                contentResolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                val savedName = resolveDisplayName(uri) ?: "backup.json"
                pending?.success(savedName)
            } catch (e: Exception) {
                pending?.error("WRITE_ERR", e.message, null)
            }
            return
        }
        if (requestCode == reqPickMedia) {
            val pending = pendingPickMediaResult
            pendingPickMediaResult = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                pending?.success(null)
                return
            }
            Thread {
                try {
                    val name = resolveDisplayName(uri) ?: "media_file"
                    val ext = name.substringAfterLast('.', "bin").lowercase()
                        .replace(Regex("[^a-z0-9]"), "").ifEmpty { "bin" }
                    val outFile = File(cacheDir, "stt_pick_${System.currentTimeMillis()}.$ext")
                    contentResolver.openInputStream(uri)?.use { inp ->
                        FileOutputStream(outFile).use { out -> inp.copyTo(out) }
                    }
                    mainHandler.post {
                        if (outFile.exists() && outFile.length() > 0) {
                            pending?.success(mapOf("name" to name, "path" to outFile.absolutePath))
                        } else {
                            pending?.success(null)
                        }
                    }
                } catch (e: Exception) {
                    mainHandler.post { pending?.success(null) }
                }
            }.start()
            return
        }
        if (requestCode == reqConfirmLock) {
            val pending = pendingLockResult
            pendingLockResult = null
            if (resultCode == Activity.RESULT_OK) {
                pending?.success(mapOf("ok" to true, "reason" to "verified"))
            } else {
                pending?.success(mapOf("ok" to false, "reason" to "cancelled"))
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun extractMediaAudioToWav16k(inputPath: String): Map<String, Any> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(inputPath)
            var audioTrackIdx = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIdx = i
                    format = f
                    break
                }
            }
            if (audioTrackIdx < 0 || format == null) {
                return mapOf("ok" to false, "error" to "Tệp không chứa rãnh âm thanh (audio track).")
            }
            extractor.selectTrack(audioTrackIdx)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return mapOf("ok" to false, "error" to "Không xác định được định dạng âm thanh.")
            var srcSampleRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) format.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 16000
            var srcChannels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) else 1

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val monoPcmOut = ByteArrayOutputStream()
            val bufInfo = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            val targetRate = 16000
            // Giới hạn an toàn tối đa 20 phút audio để không tràn bộ nhớ
            val maxMonoSamples = targetRate * 60 * 20
            var writtenMonoSamples = 0

            while (!sawOutputEos && writtenMonoSamples < maxMonoSamples) {
                if (!sawInputEos) {
                    val inIdx = codec.dequeueInputBuffer(10000L)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEos = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(bufInfo, 10000L)
                if (outIdx >= 0) {
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && bufInfo.size > 0) {
                        outBuf.position(bufInfo.offset)
                        outBuf.limit(bufInfo.offset + bufInfo.size)
                        val chunk = ByteArray(bufInfo.size)
                        outBuf.get(chunk)
                        val shortCount = chunk.size / 2
                        val frameCount = if (srcChannels > 0) shortCount / srcChannels else shortCount
                        if (frameCount > 0) {
                            val bb = ByteBuffer.wrap(chunk).order(ByteOrder.LITTLE_ENDIAN)
                            val monoSrc = ShortArray(frameCount)
                            for (fi in 0 until frameCount) {
                                var acc = 0
                                for (ch in 0 until srcChannels) {
                                    acc += bb.short.toInt()
                                }
                                monoSrc[fi] = (acc / srcChannels.coerceAtLeast(1)).coerceIn(-32768, 32767).toShort()
                            }
                            if (srcSampleRate == targetRate) {
                                val outB = ByteBuffer.allocate(frameCount * 2).order(ByteOrder.LITTLE_ENDIAN)
                                for (s in monoSrc) outB.putShort(s)
                                monoPcmOut.write(outB.array())
                                writtenMonoSamples += frameCount
                            } else {
                                val ratio = srcSampleRate.toDouble() / targetRate.toDouble()
                                val dstCount = (frameCount / ratio).toInt().coerceAtLeast(1)
                                val outB = ByteBuffer.allocate(dstCount * 2).order(ByteOrder.LITTLE_ENDIAN)
                                for (di in 0 until dstCount) {
                                    val srcPos = di * ratio
                                    val i0 = srcPos.toInt().coerceIn(0, frameCount - 1)
                                    val i1 = (i0 + 1).coerceIn(0, frameCount - 1)
                                    val frac = srcPos - i0
                                    val v = monoSrc[i0] * (1.0 - frac) + monoSrc[i1] * frac
                                    outB.putShort(v.toInt().coerceIn(-32768, 32767).toShort())
                                }
                                monoPcmOut.write(outB.array())
                                writtenMonoSamples += dstCount
                            }
                        }
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((bufInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        sawOutputEos = true
                    }
                } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val newFmt = codec.outputFormat
                    if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        srcSampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        srcChannels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                }
            }

            val pcmBytes = monoPcmOut.toByteArray()
            if (pcmBytes.isEmpty()) {
                return mapOf("ok" to false, "error" to "Không giải mã được dữ liệu âm thanh từ tệp này.")
            }
            val wavFile = File(cacheDir, "stt_16k_${System.currentTimeMillis()}.wav")
            FileOutputStream(wavFile).use { fos ->
                val dataLen = pcmBytes.size
                val totalLen = dataLen + 36
                val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
                header.put("RIFF".toByteArray(Charsets.US_ASCII))
                header.putInt(totalLen)
                header.put("WAVE".toByteArray(Charsets.US_ASCII))
                header.put("fmt ".toByteArray(Charsets.US_ASCII))
                header.putInt(16)
                header.putShort(1)
                header.putShort(1)
                header.putInt(targetRate)
                header.putInt(targetRate * 2)
                header.putShort(2)
                header.putShort(16)
                header.put("data".toByteArray(Charsets.US_ASCII))
                header.putInt(dataLen)
                fos.write(header.array())
                fos.write(pcmBytes)
                fos.flush()
            }
            val durSec = writtenMonoSamples.toDouble() / targetRate.toDouble()
            return mapOf("ok" to true, "wavPath" to wavFile.absolutePath, "durationSec" to durSec)
        } catch (e: Exception) {
            return mapOf("ok" to false, "error" to "Lỗi tách âm thanh MediaCodec: ${e.message ?: e.javaClass.simpleName}")
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun extractVideoKeyframesNative(inputPath: String, count: Int): Map<String, Any> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(inputPath)
            val durMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val durSec = durMs / 1000.0
            val fractions = when (count) {
                1 -> listOf(0.3)
                2 -> listOf(0.25, 0.75)
                4 -> listOf(0.12, 0.38, 0.65, 0.88)
                5 -> listOf(0.10, 0.30, 0.50, 0.70, 0.90)
                else -> listOf(0.15, 0.50, 0.85)
            }
            val frames = mutableListOf<ByteArray>()
            for (frac in fractions) {
                val timeUs = if (durMs > 0L) (durMs * 1000L * frac).toLong() else 0L
                val rawBmp = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: retriever.getFrameAtTime(timeUs)
                    ?: continue
                val maxW = 720
                val bmp = if (rawBmp.width > maxW) {
                    val nh = (rawBmp.height * maxW / rawBmp.width.coerceAtLeast(1)).coerceAtLeast(1)
                    val scaled = Bitmap.createScaledBitmap(rawBmp, maxW, nh, true)
                    if (scaled !== rawBmp) rawBmp.recycle()
                    scaled
                } else {
                    rawBmp
                }
                val baos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 76, baos)
                bmp.recycle()
                val bytes = baos.toByteArray()
                if (bytes.isNotEmpty()) frames.add(bytes)
            }
            return mapOf("ok" to frames.isNotEmpty(), "frames" to frames, "durationSec" to durSec)
        } catch (e: Exception) {
            return mapOf("ok" to false, "frames" to emptyList<ByteArray>(), "durationSec" to 0.0)
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }
    }

    private fun getOrCreateVaultSecretKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore")
        ks.load(null)
        val existing = ks.getEntry(vaultKeyAlias, null) as? KeyStore.SecretKeyEntry
        if (existing != null) return existing.secretKey
        val kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            vaultKeyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        kg.init(spec)
        return kg.generateKey()
    }

    private fun resolveDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return c.getString(idx)
            }
        }
        return uri.lastPathSegment
    }
}

private val VI_TTS_LETTER_MAP = mapOf(
    "a" to "a",
    "b" to "bê",
    "c" to "xê",
    "d" to "dê",
    "đ" to "đê",
    "e" to "e",
    "f" to "ép",
    "g" to "gờ",
    "h" to "hát",
    "i" to "i",
    "k" to "ca",
    "l" to "lờ",
    "m" to "mờ",
    "n" to "nờ",
    "o" to "o",
    "p" to "pê",
    "q" to "quy",
    "r" to "rờ",
    "s" to "ét",
    "t" to "tê",
    "u" to "u",
    "v" to "vê",
    "w" to "vê đúp",
    "x" to "ích",
    "y" to "i",
    "z" to "dét"
)

private val VI_TTS_ALWAYS_SAFE_LETTERS = setOf("a", "b", "c", "e", "đ")
private val VI_TTS_UPPER_SAFE_LETTERS = setOf("D", "G", "I", "L", "N", "Q", "V")
private val VI_TTS_UPPER_WITH_SUB_LETTERS = setOf("H", "K", "M", "P", "R", "S", "T", "X")

private const val VI_TTS_LB = "(?<![A-Za-z0-9À-ỹĐđ°])"
private const val VI_TTS_LA = "(?![A-Za-z0-9À-ỹĐđ])"

private val VI_TTS_CONTEXT_CLASS_LIST_RE = Regex(
    "$VI_TTS_LB(các\\s+lớp|lớp|khối|phòng|tổ|nhóm|chi\\s+đội)(\\s+(?:\\d{1,2}\\s*[A-ZĐ](?:\\s*\\d{1,2})?|\\d{1,2}[a-zđ]\\d{0,2})(?:(?:\\s*[,/&\\-]\\s*|\\s+và\\s+|\\s+)(?:\\d{1,2}\\s*[A-ZĐ](?:\\s*\\d{1,2})?|\\d{1,2}[a-zđ]\\d{0,2}))*)$VI_TTS_LA",
    RegexOption.IGNORE_CASE
)
private val VI_TTS_INNER_CLASS_TOKEN_RE = Regex(
    "(\\d{1,2})(?:\\s*([A-ZĐ])|([a-zđ]))(?:\\s*(\\d{1,2}))?$VI_TTS_LA"
)
private val VI_TTS_TIME_HHMM_RE = Regex(
    "$VI_TTS_LB([01]?\\d|2[0-3])[hH]([0-5]\\d)$VI_TTS_LA"
)
private val VI_TTS_TIME_HH_RE = Regex(
    "$VI_TTS_LB([01]?\\d|2[0-3])h$VI_TTS_LA"
)
private val VI_TTS_TIME_MM_RE = Regex(
    "$VI_TTS_LB(\\d{1,3})p$VI_TTS_LA"
)
private val VI_TTS_STANDALONE_CLASS_RE = Regex(
    "$VI_TTS_LB(1[0-2]|[1-9])([A-Za-zĐđ])(\\d{1,2})?$VI_TTS_LA"
)
private val VI_TTS_LABEL_LETTER_RE = Regex(
    "$VI_TTS_LB(lớp|khối|phòng|tổ|nhóm|khu|dãy|bảng|phần|mục|câu|loại|hạng|mức|bậc|nhà)\\s+([A-ZĐ])$VI_TTS_LA",
    RegexOption.IGNORE_CASE
)
private val VI_TTS_DC_SLASH_RE = Regex("$VI_TTS_LB[Đđ]/[Cc]$VI_TTS_LA")
private val VI_TTS_ABBREV_RULES = listOf(
    Regex("${VI_TTS_LB}gvcn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo viên chủ nhiệm",
    Regex("${VI_TTS_LB}cbgvnv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "cán bộ giáo viên nhân viên",
    Regex("${VI_TTS_LB}cbgv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "cán bộ giáo viên",
    Regex("${VI_TTS_LB}gv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo viên",
    Regex("${VI_TTS_LB}bgh$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ban giám hiệu",
    Regex("${VI_TTS_LB}pht$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phó hiệu trưởng",
    Regex("${VI_TTS_LB}ht$VI_TTS_LA", RegexOption.IGNORE_CASE) to "hiệu trưởng",
    Regex("${VI_TTS_LB}phhs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phụ huynh học sinh",
    Regex("${VI_TTS_LB}hs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học sinh",
    Regex("${VI_TTS_LB}ph$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phụ huynh",
    Regex("${VI_TTS_LB}thcs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "trung học cơ sở",
    Regex("${VI_TTS_LB}thpt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "trung học phổ thông",
    Regex("${VI_TTS_LB}pgdđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phòng giáo dục và đào tạo",
    Regex("${VI_TTS_LB}pgd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phòng giáo dục",
    Regex("${VI_TTS_LB}sgdđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sở giáo dục và đào tạo",
    Regex("${VI_TTS_LB}sgd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sở giáo dục",
    Regex("${VI_TTS_LB}ubnd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ủy ban nhân dân",
    Regex("${VI_TTS_LB}tcm$VI_TTS_LA", RegexOption.IGNORE_CASE) to "tổ chuyên môn",
    Regex("${VI_TTS_LB}tpt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "tổng phụ trách",
    Regex("${VI_TTS_LB}bch$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ban chấp hành",
    Regex("${VI_TTS_LB}đtn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "đoàn thanh niên",
    Regex("${VI_TTS_LB}sđb$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sổ đầu bài",
    Regex("${VI_TTS_LB}lbg$VI_TTS_LA", RegexOption.IGNORE_CASE) to "lịch báo giảng",
    Regex("${VI_TTS_LB}tkb$VI_TTS_LA", RegexOption.IGNORE_CASE) to "thời khóa biểu",
    Regex("${VI_TTS_LB}sđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "số điện thoại",
    Regex("${VI_TTS_LB}sdt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "số điện thoại",
    Regex("${VI_TTS_LB}khtn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "khoa học tự nhiên",
    Regex("${VI_TTS_LB}khxh$VI_TTS_LA", RegexOption.IGNORE_CASE) to "khoa học xã hội",
    Regex("${VI_TTS_LB}cntt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "công nghệ thông tin",
    Regex("${VI_TTS_LB}gdcd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo dục công dân",
    Regex("${VI_TTS_LB}gdtc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo dục thể chất",
    Regex("${VI_TTS_LB}hk1$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 1",
    Regex("${VI_TTS_LB}hki$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 1",
    Regex("${VI_TTS_LB}hk2$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 2",
    Regex("${VI_TTS_LB}hkii$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 2",
    Regex("${VI_TTS_LB}cccd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "căn cước công dân",
    Regex("${VI_TTS_LB}cmnd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "chứng minh nhân dân",
    Regex("${VI_TTS_LB}ko$VI_TTS_LA", RegexOption.IGNORE_CASE) to "không",
    Regex("${VI_TTS_LB}đc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "được",
    Regex("${VI_TTS_LB}dc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "được",
    Regex("${VI_TTS_LB}mn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "mọi người",
    Regex("${VI_TTS_LB}đt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "điện thoại",
    Regex("${VI_TTS_LB}dt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "điện thoại"
)

private fun formatViClassCode(grade: String, letter: String, sub: String): String {
    val vi = VI_TTS_LETTER_MAP[letter.lowercase()] ?: letter.lowercase()
    return if (sub.isNotEmpty()) "$grade $vi $sub" else "$grade $vi"
}

internal fun normalizeVietnameseForTts(raw: String): String {
    var s = raw.trim()
    if (s.isEmpty()) return ""
    s = VI_TTS_CONTEXT_CLASS_LIST_RE.replace(s) { m ->
        val prefix = m.groupValues[1]
        val listPart = m.groupValues[2]
        val converted = VI_TTS_INNER_CLASS_TOKEN_RE.replace(listPart) { tm ->
            val grade = tm.groupValues[1]
            val letter = tm.groupValues[2].ifEmpty { tm.groupValues[3] }
            val sub = tm.groupValues[4]
            if (grade.isEmpty() || letter.isEmpty()) tm.value else formatViClassCode(grade, letter, sub)
        }
        "$prefix$converted"
    }
    s = VI_TTS_TIME_HHMM_RE.replace(s) { m ->
        val hh = m.groupValues[1]
        val mm = m.groupValues[2]
        if (mm == "00") "$hh giờ" else "$hh giờ $mm"
    }
    s = VI_TTS_TIME_HH_RE.replace(s) { m -> "${m.groupValues[1]} giờ" }
    s = VI_TTS_TIME_MM_RE.replace(s) { m -> "${m.groupValues[1]} phút" }
    s = VI_TTS_STANDALONE_CLASS_RE.replace(s) { m ->
        val grade = m.groupValues[1]
        val letter = m.groupValues[2]
        val sub = m.groupValues[3]
        val lower = letter.lowercase()
        val hasSub = sub.isNotEmpty()
        val shouldConvert = VI_TTS_ALWAYS_SAFE_LETTERS.contains(lower) ||
            VI_TTS_UPPER_SAFE_LETTERS.contains(letter) ||
            (hasSub && (VI_TTS_UPPER_WITH_SUB_LETTERS.contains(letter) || lower == "d"))
        if (!shouldConvert) m.value else formatViClassCode(grade, letter, sub)
    }
    s = VI_TTS_LABEL_LETTER_RE.replace(s) { m ->
        val label = m.groupValues[1]
        val letter = m.groupValues[2]
        if (letter.isEmpty() || letter != letter.uppercase()) {
            m.value
        } else {
            val vi = VI_TTS_LETTER_MAP[letter.lowercase()] ?: letter.lowercase()
            "$label $vi"
        }
    }
    s = VI_TTS_DC_SLASH_RE.replace(s, "đồng chí")
    for ((re, rep) in VI_TTS_ABBREV_RULES) {
        s = re.replace(s, rep)
    }
    return s.replace(Regex("\\s+"), " ").trim()
}
