package com.dnt.zalowatch.zalo_ai_assistant

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.Environment
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.io.File
import java.util.Calendar
import java.util.concurrent.ConcurrentHashMap

class ZaloAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile
        var isRunning: Boolean = false
        @Volatile
        var captureEnabled: Boolean = true
        @Volatile
        var lastActiveConversation: String = ""
        @Volatile
        var lastActiveConvAtMs: Long = 0L
        @Volatile
        var totalCapturedCount: Int = 0
        @Volatile
        var totalEventCount: Int = 0
        @Volatile
        var lastDebugInfo: String = ""

        private val zaloPackages = setOf("com.zing.zalo", "com.zing.zalo.beta")
        private val pendingCaptured = ArrayDeque<Map<String, Any?>>()
        private val recentDedup = ConcurrentHashMap<String, Long>()
        private val dedupTtlMs = 20L * 60L * 1000L

        private val ignoredHeaders = setOf(
            "tin nhắn", "danh bạ", "khám phá", "nhật ký", "cá nhân", "tìm kiếm",
            "zalo", "đang hoạt động", "truy cập", "vừa mới truy cập", "thành viên",
            "tất cả", "chưa đọc", "phân loại", "cloud của tôi", "my cloud"
        )

        private val ignoredBubbleTexts = setOf(
            "nhập tin nhắn", "tin nhắn", "đã gửi", "đã nhận", "đã xem", "trả lời",
            "chuyển tiếp", "thu hồi", "sao chép", "xóa", "ghim", "thích", "gửi",
            "hình ảnh", "nhãn dán", "ghi âm", "cuộc gọi thoại", "cuộc gọi video",
            "nhấn để tải", "đang tải", "mở", "xem thêm", "hôm nay", "hôm qua",
            "gọi lại", "đã có trên máy", "lưu my documents", "lưu vào my documents",
            "lưu file", "lưu về máy", "lưu vào cloud", "lưu vào cloud của tôi",
            "tải xuống", "chia sẻ", "xem trước", "mở bằng", "xem ảnh", "lưu ảnh",
            "đã lưu", "lưu vào bộ sưu tập", "chuyển đến"
        )

        private val timeOnlyRegex = Regex("^\\d{1,2}:\\d{2}(\\s*(AM|PM|SA|CH))?$", RegexOption.IGNORE_CASE)
        private val fullDateTimeRegex = Regex("(\\d{1,2}):(\\d{2})\\s+(\\d{1,2})/(\\d{1,2})/(\\d{4})")
        private val dateOnlyRegex = Regex("(\\d{1,2})/(\\d{1,2})/(\\d{4})")
        private val trailingTimeRegex = Regex("\\s+(\\d{1,2}):(\\d{2})\\s*$")
        private val leadingTimeRegex = Regex("^(\\d{1,2}):(\\d{2})\\s+")
        private val fileAfterTagRegex = Regex("\\[File\\]\\s*([^\\n]+?\\.(pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt|csv))", RegexOption.IGNORE_CASE)
        private val fileTokenRegex = Regex("([A-Za-z0-9_\\-\\.\\u00C0-\\u024F\\u1E00-\\u1EFF]+\\.(pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt|csv))", RegexOption.IGNORE_CASE)
        private val statusNoiseRegex = Regex("\\[(i|s)\\]|Đã có trên máy|GỌI LẠI|Đã gửi|Đã nhận|Đã xem", RegexOption.IGNORE_CASE)

        fun isServiceEnabled(context: Context): Boolean {
            return try {
                val expected = ComponentName(context, ZaloAccessibilityService::class.java).flattenToString()
                val expectedShort = "${context.packageName}/.ZaloAccessibilityService"
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false
                enabled.split(':').any {
                    val item = it.trim()
                    item.equals(expected, ignoreCase = true) || item.equals(expectedShort, ignoreCase = true)
                }
            } catch (_: Exception) {
                false
            }
        }

        fun openAccessibilitySettings(context: Context): Boolean {
            return try {
                val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun openZaloApp(context: Context): Boolean {
            return try {
                val pm = context.packageManager
                val launch = pm.getLaunchIntentForPackage("com.zing.zalo")
                    ?: pm.getLaunchIntentForPackage("com.zing.zalo.beta")
                    ?: return false
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(launch)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun drainCapturedMessages(): List<Map<String, Any?>> {
            return synchronized(pendingCaptured) {
                val copy = pendingCaptured.toList()
                pendingCaptured.clear()
                copy
            }
        }

        private fun buildEpochMs(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long {
            return try {
                val cal = Calendar.getInstance()
                cal.set(Calendar.YEAR, year)
                cal.set(Calendar.MONTH, (month - 1).coerceIn(0, 11))
                cal.set(Calendar.DAY_OF_MONTH, day.coerceIn(1, 31))
                cal.set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
                cal.set(Calendar.MINUTE, minute.coerceIn(0, 59))
                cal.set(Calendar.SECOND, 0)
                cal.set(Calendar.MILLISECOND, 0)
                cal.timeInMillis
            } catch (_: Exception) {
                0L
            }
        }

        private fun findMatchingLocalZaloFile(fileName: String): String {
            val clean = fileName.trim().lowercase()
            if (clean.isEmpty()) return ""
            val root = Environment.getExternalStorageDirectory() ?: return ""
            val dirs = listOf(
                File(root, "Download/Zalo"),
                File(root, "zalo/file"),
                File(root, "zalo/download"),
                File(root, "Documents/Zalo")
            )
            for (d in dirs) {
                if (!d.exists() || !d.isDirectory) continue
                val exact = File(d, fileName.trim())
                if (exact.exists() && exact.isFile && exact.length() > 0L) {
                    return exact.absolutePath
                }
                val list = d.listFiles() ?: continue
                for (f in list) {
                    if (!f.isFile || f.length() <= 0L) continue
                    val fn = f.name.lowercase()
                    if (fn == clean || fn.endsWith(clean) || clean.endsWith(fn)) return f.absolutePath
                }
            }
            return ""
        }

        fun scanLocalZaloFiles(maxFiles: Int = 120): List<Map<String, Any?>> {
            val out = mutableListOf<Map<String, Any?>>()
            val seenPaths = HashSet<String>()
            val root = Environment.getExternalStorageDirectory() ?: return out
            val scanDirs = listOf(
                Pair(File(root, "Download/Zalo"), "Tài liệu"),
                Pair(File(root, "zalo/file"), "Tài liệu"),
                Pair(File(root, "zalo/download"), "Tài liệu"),
                Pair(File(root, "Pictures/Zalo"), "Ảnh"),
                Pair(File(root, "DCIM/Zalo"), "Ảnh"),
                Pair(File(root, "Movies/Zalo"), "Video")
            )
            val allFiles = mutableListOf<Triple<File, String, String>>()
            for ((dir, folderLabel) in scanDirs) {
                if (!dir.exists() || !dir.isDirectory) continue
                val children = dir.listFiles() ?: continue
                for (f in children) {
                    if (!f.isFile || f.length() <= 0L || f.name.startsWith(".")) continue
                    val p = f.absolutePath
                    if (seenPaths.add(p)) {
                        allFiles.add(Triple(f, folderLabel, dir.name))
                    }
                }
            }
            allFiles.sortByDescending { it.first.lastModified() }
            val limit = maxFiles.coerceIn(10, 300)
            for (i in 0 until minOf(allFiles.size, limit)) {
                val (f, folderLabel, folderName) = allFiles[i]
                val ext = f.extension.lowercase()
                val category = when (ext) {
                    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "zip", "rar", "7z" -> "document"
                    "jpg", "jpeg", "png", "webp", "heic", "gif" -> "image"
                    "mp4", "mov", "mkv", "avi", "3gp" -> "video"
                    else -> if (folderLabel == "Ảnh") "image" else if (folderLabel == "Video") "video" else "document"
                }
                out.add(
                    mapOf(
                        "name" to f.name,
                        "path" to f.absolutePath,
                        "size" to f.length(),
                        "modifiedMs" to f.lastModified(),
                        "category" to category,
                        "folder" to folderName
                    )
                )
            }
            return out
        }
    }

    private var lastParseAtMs: Long = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        isRunning = true
    }

    override fun onUnbind(intent: Intent?): Boolean {
        isRunning = false
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    override fun onInterrupt() {}

    private data class CapturedNode(
        val text: String,
        val rect: Rect,
        val viewId: String,
        val innerLeft: Int,
        val innerRight: Int
    )

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!captureEnabled) return
        val pkgName = event?.packageName?.toString() ?: ""
        if (pkgName.isNotEmpty() && !zaloPackages.contains(pkgName)) return

        val now = System.currentTimeMillis()
        if (now - lastParseAtMs < 380L) return
        lastParseAtMs = now
        totalEventCount++

        var root: AccessibilityNodeInfo? = rootInActiveWindow
        if (root == null || !zaloPackages.contains(root.packageName?.toString() ?: "")) {
            try {
                val wins = windows
                if (wins != null) {
                    for (w in wins) {
                        val wr = w.root
                        if (wr != null && zaloPackages.contains(wr.packageName?.toString() ?: "")) {
                            root = wr
                            break
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        if (root == null) {
            lastDebugInfo = "Sự kiện #$totalEventCount: chưa lấy được cửa sổ Zalo"
            return
        }
        val activeRoot = root!!
        try {
            val dm = resources.displayMetrics
            val screenW = dm.widthPixels.coerceAtLeast(360)
            val screenH = dm.heightPixels.coerceAtLeast(640)

            val headerTopMin = (screenH * 0.02f).toInt()
            val headerTopMax = (screenH * 0.115f).toInt()
            val headerBottomMax = (screenH * 0.145f).toInt()
            val bodyTopMin = (screenH * 0.105f).toInt()
            val bodyBottomMax = (screenH * 0.90f).toInt()

            var detectedTitle = ""
            var bestHeaderScore = -1
            var hasChatInputBox = false
            var hasBottomNavTab = false
            val rawNodes = mutableListOf<CapturedNode>()
            val seenNodeRects = HashSet<String>()

            fun walk(node: AccessibilityNodeInfo?, depth: Int) {
                if (node == null || depth > 40) return
                val t1 = node.text?.toString()?.trim() ?: ""
                val t2 = node.contentDescription?.toString()?.trim() ?: ""
                val text = if (t1.isNotEmpty()) t1 else t2
                val viewId = node.viewIdResourceName ?: ""
                val cls = node.className?.toString() ?: ""

                val r = Rect()
                node.getBoundsInScreen(r)
                if (r.width() > 0 && r.height() > 0 && r.bottom > 0 && r.top < screenH) {
                    val lowCheck = text.lowercase()
                    // Detect Zalo main screen bottom tabs so we NEVER capture chat list previews into a conversation
                    if (r.top > (screenH * 0.85f).toInt() && (lowCheck == "danh bạ" || lowCheck == "khám phá" || lowCheck == "nhật ký" || lowCheck == "cá nhân")) {
                        hasBottomNavTab = true
                    }
                    // Detect real chat input box (EditText or message input bar in lower half)
                    if (r.top > (screenH * 0.45f).toInt() && (cls.contains("EditText", ignoreCase = true) || lowCheck == "tin nhắn" || lowCheck == "nhập tin nhắn" || viewId.contains("chat_input", ignoreCase = true) || viewId.contains("input_msg", ignoreCase = true))) {
                        hasChatInputBox = true
                    }
                }

                if (text.isNotEmpty()) {
                    if (r.width() > 0 && r.height() > 0 && r.bottom > 0 && r.top < screenH) {
                        val rectKey = "${r.left},${r.top},${text.take(40)}"
                        if (seenNodeRects.add(rectKey)) {
                            val low = text.lowercase()
                            if (r.top in headerTopMin..headerTopMax && r.bottom <= headerBottomMax) {
                                val isIgnored = ignoredHeaders.any { low == it || low.startsWith("truy cập") || low.startsWith("hoạt động") || low.startsWith("quay lại") || low.startsWith("gọi") || low.startsWith("tìm kiếm") || low.startsWith("menu") || low.startsWith("tùy chọn") || low.startsWith("tin nhắn ghim") || low.startsWith("đang gọi") || low.startsWith("đang kết nối") } ||
                                    low.endsWith("thành viên") ||
                                    timeOnlyRegex.matches(text) ||
                                    text.length > 60
                                if (!isIgnored && text.length >= 2) {
                                    var score = 10
                                    if (viewId.contains("title", ignoreCase = true) || viewId.contains("name", ignoreCase = true) || viewId.contains("header", ignoreCase = true) || viewId.contains("action_bar", ignoreCase = true)) score += 35
                                    if (t1.isNotEmpty()) score += 10
                                    if (r.left < screenW * 0.45f) score += 10
                                    if (score > bestHeaderScore) {
                                        bestHeaderScore = score
                                        detectedTitle = text
                                    }
                                }
                            } else if (r.top >= bodyTopMin && r.bottom <= bodyBottomMax) {
                                // Inspect child bounds when parent container spans nearly full screen width
                                var innerL = r.left
                                var innerR = r.right
                                if (r.width() > (screenW * 0.85f).toInt() && node.childCount > 0) {
                                    for (ci in 0 until node.childCount) {
                                        val ch = try { node.getChild(ci) } catch (_: Exception) { null }
                                        if (ch != null) {
                                            val cr = Rect()
                                            ch.getBoundsInScreen(cr)
                                            if (cr.width() > 40 && cr.width() < (screenW * 0.80f).toInt()) {
                                                innerL = cr.left
                                                innerR = cr.right
                                                try { ch.recycle() } catch (_: Exception) {}
                                                break
                                            }
                                            try { ch.recycle() } catch (_: Exception) {}
                                        }
                                    }
                                }
                                val clsName = node.className?.toString() ?: ""
                                val isActionBtn = clsName.contains("Button", ignoreCase = true) ||
                                    viewId.contains("btn", ignoreCase = true) ||
                                    viewId.contains("action", ignoreCase = true)
                                if (!isActionBtn) {
                                    rawNodes.add(CapturedNode(text, r, viewId, innerL, innerR))
                                }
                            }
                        }
                    }
                }
                val count = node.childCount
                for (i in 0 until count) {
                    val child = try { node.getChild(i) } catch (_: Exception) { null }
                    if (child != null) {
                        walk(child, depth + 1)
                        try { child.recycle() } catch (_: Exception) {}
                    }
                }
            }

            walk(activeRoot, 0)
            // Strict guard: only capture on a confirmed open chat screen (has input bar, no main-screen bottom tabs)
            if (hasBottomNavTab || !hasChatInputBox) {
                lastActiveConversation = ""
                lastActiveConvAtMs = 0L
                lastDebugInfo = "SK #$totalEventCount • Đang ở danh sách/màn hình ngoài (bỏ qua để không lưu nhầm nhóm)"
                return
            }
            // Short 2.5s grace only during fast scroll inside the same open chat
            if (detectedTitle.isBlank() && lastActiveConversation.isNotBlank() && (now - lastActiveConvAtMs) < 2500L) {
                detectedTitle = lastActiveConversation
            }
            lastDebugInfo = "SK #$totalEventCount • ${rawNodes.size} khung chữ • Nhóm: ${if (detectedTitle.isNotEmpty()) detectedTitle else "(chưa thấy tiêu đề)"}"
            if (detectedTitle.isBlank() || rawNodes.isEmpty()) return
            // Transition settle guard: when switching to a different conversation, skip the first frame so animating messages from the previous chat are never saved into the new chat
            if (lastActiveConversation.isNotEmpty() && !detectedTitle.equals(lastActiveConversation, ignoreCase = true)) {
                lastActiveConversation = detectedTitle
                lastActiveConvAtMs = now
                return
            }
            lastActiveConversation = detectedTitle
            lastActiveConvAtMs = now

            if (recentDedup.size > 1200) {
                val cutoff = now - dedupTtlMs
                val it = recentDedup.entries.iterator()
                while (it.hasNext()) {
                    if (it.next().value < cutoff) it.remove()
                }
            }

            rawNodes.sortWith(compareBy<CapturedNode> { it.rect.top }.thenBy { it.rect.left })

            val nowCal = Calendar.getInstance()
            var ctxYear = nowCal.get(Calendar.YEAR)
            var ctxMonth = nowCal.get(Calendar.MONTH) + 1
            var ctxDay = nowCal.get(Calendar.DAY_OF_MONTH)
            var lastKnownEpochMs = 0L

            val batch = mutableListOf<Map<String, Any?>>()
            var lastSenderCandidate = ""
            var lastTimeCandidate = ""
            var seqOffsetMs = 0L

            for (nodeItem in rawNodes) {
                val rawClean = nodeItem.text.replace(' ', ' ').replace(Regex("\\s+"), " ").trim()
                if (rawClean.length < 2) continue
                val lowRaw = rawClean.lowercase()

                // 1. Standalone time pill
                if (timeOnlyRegex.matches(rawClean)) {
                    lastTimeCandidate = rawClean.take(5)
                    continue
                }

                // 2. Centered date separator pill (e.g. "15/12/2025", "Hôm qua", "Hôm nay")
                val dmOnly = dateOnlyRegex.find(rawClean)
                if (dmOnly != null && rawClean.length <= 28 && !fullDateTimeRegex.containsMatchIn(rawClean)) {
                    ctxDay = dmOnly.groupValues[1].toIntOrNull() ?: ctxDay
                    ctxMonth = dmOnly.groupValues[2].toIntOrNull() ?: ctxMonth
                    ctxYear = dmOnly.groupValues[3].toIntOrNull() ?: ctxYear
                    continue
                }
                if (lowRaw == "hôm qua" || lowRaw.startsWith("hôm qua ")) {
                    val yCal = Calendar.getInstance()
                    yCal.add(Calendar.DAY_OF_MONTH, -1)
                    ctxYear = yCal.get(Calendar.YEAR)
                    ctxMonth = yCal.get(Calendar.MONTH) + 1
                    ctxDay = yCal.get(Calendar.DAY_OF_MONTH)
                    if (rawClean.length <= 16) continue
                }
                if (ignoredBubbleTexts.contains(lowRaw)) continue
                if (rawClean.equals(detectedTitle, ignoreCase = true)) continue

                // 3. Small sender label above incoming group bubble
                val isSenderId = nodeItem.viewId.contains("sender", ignoreCase = true) || nodeItem.viewId.contains("author", ignoreCase = true)
                if (isSenderId && rawClean.length <= 42) {
                    lastSenderCandidate = rawClean
                    continue
                }

                // 4. Parse real timestamp embedded inside Zalo's contentDescription/text
                var msgEpochMs = 0L
                var displayTimeLabel = ""
                var working = rawClean

                val fdt = fullDateTimeRegex.find(working)
                if (fdt != null) {
                    val hh = fdt.groupValues[1].toIntOrNull() ?: 0
                    val mm = fdt.groupValues[2].toIntOrNull() ?: 0
                    val dd = fdt.groupValues[3].toIntOrNull() ?: ctxDay
                    val mo = fdt.groupValues[4].toIntOrNull() ?: ctxMonth
                    val yy = fdt.groupValues[5].toIntOrNull() ?: ctxYear
                    ctxDay = dd; ctxMonth = mo; ctxYear = yy
                    msgEpochMs = buildEpochMs(yy, mo, dd, hh, mm)
                    displayTimeLabel = "${hh.toString().padStart(2, '0')}:${mm.toString().padStart(2, '0')} ${dd.toString().padStart(2, '0')}/${mo.toString().padStart(2, '0')}/$yy"
                    working = working.replace(fdt.value, " ").trim()
                } else {
                    val tmTrail = trailingTimeRegex.find(working)
                    val tmLead = if (tmTrail == null) leadingTimeRegex.find(working) else null
                    val tm = tmTrail ?: tmLead
                    if (tm != null) {
                        val hh = tm.groupValues[1].toIntOrNull() ?: 0
                        val mm = tm.groupValues[2].toIntOrNull() ?: 0
                        msgEpochMs = buildEpochMs(ctxYear, ctxMonth, ctxDay, hh, mm)
                        val hhmm = "${hh.toString().padStart(2, '0')}:${mm.toString().padStart(2, '0')}"
                        val isToday = (ctxYear == nowCal.get(Calendar.YEAR) && ctxMonth == (nowCal.get(Calendar.MONTH) + 1) && ctxDay == nowCal.get(Calendar.DAY_OF_MONTH))
                        displayTimeLabel = if (isToday) hhmm else "$hhmm ${ctxDay.toString().padStart(2, '0')}/${ctxMonth.toString().padStart(2, '0')}/$ctxYear"
                        working = working.replace(tm.value, " ").trim()
                    } else if (lastTimeCandidate.contains(":")) {
                        val parts = lastTimeCandidate.split(":")
                        val hh = parts[0].toIntOrNull() ?: 0
                        val mm = parts.getOrNull(1)?.toIntOrNull() ?: 0
                        msgEpochMs = buildEpochMs(ctxYear, ctxMonth, ctxDay, hh, mm)
                        val isToday = (ctxYear == nowCal.get(Calendar.YEAR) && ctxMonth == (nowCal.get(Calendar.MONTH) + 1) && ctxDay == nowCal.get(Calendar.DAY_OF_MONTH))
                        displayTimeLabel = if (isToday) lastTimeCandidate else "$lastTimeCandidate ${ctxDay.toString().padStart(2, '0')}/${ctxMonth.toString().padStart(2, '0')}/$ctxYear"
                    }
                }

                // Strip trailing duplicate HH:mm if both fullDateTime and trailing HH:mm appeared
                working = trailingTimeRegex.replace(working, "").trim()

                // 5. Extract clean attachment filename BEFORE stripping [File]
                var attName = ""
                var attPath = ""
                val fmTag = fileAfterTagRegex.find(working)
                val fmTok = if (fmTag == null) fileTokenRegex.find(working) else null
                if (fmTag != null) {
                    attName = fmTag.groupValues[1].trim()
                } else if (fmTok != null) {
                    attName = fmTok.groupValues[1].trim()
                }
                if (attName.isNotEmpty()) {
                    attPath = findMatchingLocalZaloFile(attName)
                }

                // 6. Determine isSelf accurately (text/call semantics + viewId + left/right margin geometry)
                val lowWork = working.lowercase()
                val explicitSelf = lowWork.contains("cuộc gọi thoại đi") ||
                    lowWork.contains("cuộc gọi video đi") ||
                    rawClean.contains("[s]Đã gửi", ignoreCase = true) ||
                    rawClean.contains("[s]Đã nhận", ignoreCase = true) ||
                    rawClean.contains("[s]Đã xem", ignoreCase = true) ||
                    nodeItem.viewId.contains("out", ignoreCase = true) ||
                    nodeItem.viewId.contains("self", ignoreCase = true) ||
                    nodeItem.viewId.contains("right", ignoreCase = true)
                val explicitOther = lowWork.contains("cuộc gọi thoại đến") ||
                    lowWork.contains("cuộc gọi video đến") ||
                    nodeItem.viewId.contains("recv", ignoreCase = true) ||
                    nodeItem.viewId.contains("left", ignoreCase = true)

                val leftMargin = nodeItem.innerLeft.coerceAtLeast(0)
                val rightMargin = (screenW - nodeItem.innerRight).coerceAtLeast(0)
                val geomSelf = (leftMargin > (screenW * 0.18f).toInt() && rightMargin < (screenW * 0.16f).toInt() && leftMargin > (rightMargin * 1.4f).toInt()) ||
                    (nodeItem.innerLeft > (screenW * 0.34f).toInt())

                val isSelf = when {
                    explicitSelf -> true
                    explicitOther -> false
                    else -> geomSelf
                }

                // Clean Zalo accessibility markers ([i], [s], GỌI LẠI, Đã có trên máy) from display text
                var cleanDisplay = statusNoiseRegex.replace(working, " ").replace(Regex("\\s+"), " ").trim()
                if (cleanDisplay.isEmpty() && attName.isNotEmpty()) cleanDisplay = "[Tệp] $attName"
                if (cleanDisplay.length < 2) continue
                if (ignoredBubbleTexts.contains(cleanDisplay.lowercase())) continue

                // Anchor epoch ms so messages without explicit timestamp stay ordered right next to their screen neighbors
                if (msgEpochMs <= 0L) {
                    msgEpochMs = if (lastKnownEpochMs > 0L) (lastKnownEpochMs + 1000L) else now
                }
                seqOffsetMs += 100L
                val finalEpochMs = msgEpochMs + seqOffsetMs
                lastKnownEpochMs = msgEpochMs

                val sender = if (isSelf) "Tôi" else (if (lastSenderCandidate.isNotEmpty()) lastSenderCandidate else detectedTitle)
                if (!isSelf) lastSenderCandidate = ""

                // Dedup on normalized clean text (ignoring timestamp noise)
                val dedupKey = "${detectedTitle.lowercase()}|${cleanDisplay.lowercase()}"
                val prevTs = recentDedup[dedupKey]
                if (prevTs != null && (now - prevTs) < dedupTtlMs) continue
                recentDedup[dedupKey] = now

                val item = mapOf(
                    "targetName" to detectedTitle,
                    "sender" to sender,
                    "text" to cleanDisplay,
                    "timeLabel" to displayTimeLabel,
                    "capturedAtMs" to finalEpochMs,
                    "isSelf" to isSelf,
                    "attachmentName" to attName,
                    "attachmentPath" to attPath
                )
                batch.add(item)
            }

            if (batch.isNotEmpty()) {
                totalCapturedCount += batch.size
                synchronized(pendingCaptured) {
                    for (it in batch) {
                        if (pendingCaptured.size >= 400) pendingCaptured.removeFirst()
                        pendingCaptured.addLast(it)
                    }
                }
                if (MainActivity.isFlutterAttached()) {
                    val toDispatch = drainCapturedMessages()
                    if (toDispatch.isNotEmpty()) {
                        MainActivity.dispatchAccessibilityMessages(toDispatch)
                    }
                }
            }
        } catch (_: Exception) {
        } finally {
            try { activeRoot.recycle() } catch (_: Exception) {}
        }
    }
}
