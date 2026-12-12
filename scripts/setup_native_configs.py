#!/usr/bin/env python3
"""
Tự động cấu hình Android/iOS, quyền thông báo/báo thức/TTS,
desugaring + ProGuard cho flutter_local_notifications,
ký APK cố định (zalo_dnt_upload_key.jks) để cập nhật đè không cần gỡ app,
MainActivity.kt (SAF file picker + Android permissions MethodChannel),
và vá tương thích AGP 9+ sau khi chạy `flutter create` và `flutter pub get`.
"""
import os
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def patch_pub_cache_proguard():
    """Vá proguard-android.txt cũ trong pub-cache sang proguard-android-optimize.txt cho AGP 9+."""
    pub_cache = Path(os.environ.get("PUB_CACHE") or (Path.home() / ".pub-cache"))
    hosted = pub_cache / "hosted" / "pub.dev"
    if not hosted.exists():
        return
    patched = 0
    for gradle_file in hosted.rglob("build.gradle*"):
        if not gradle_file.is_file():
            continue
        try:
            text = gradle_file.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            continue
        if "proguard-android.txt" in text:
            new_text = text.replace(
                "proguard-android.txt", "proguard-android-optimize.txt"
            )
            gradle_file.write_text(new_text, encoding="utf-8")
            patched += 1
            print(f"[OK] Patched proguard-android.txt in {gradle_file}")
    if patched == 0:
        print("[INFO] No legacy proguard-android.txt found in pub-cache")


def configure_android():
    manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
    if manifest_path.exists():
        content = manifest_path.read_text(encoding="utf-8")
        permissions = [
            '<uses-permission android:name="android.permission.INTERNET" />',
            '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
            '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />',
            '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />',
            '<uses-permission android:name="android.permission.USE_EXACT_ALARM" />',
            '<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />',
            '<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />',
            '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />',
            '<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT" />',
            '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />',
            '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />',
            '<uses-permission android:name="android.permission.VIBRATE" />',
            '<uses-permission android:name="android.permission.WAKE_LOCK" />',
        ]
        for perm in permissions:
            if perm not in content:
                content = content.replace(
                    "<application",
                    f"    {perm}\n    <application",
                    1,
                )
        if "ScheduledNotificationBootReceiver" not in content:
            receivers = (
                '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
                '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
                '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
                '                <action android:name="android.intent.action.QUICKBOOT_POWERON" />\n'
                '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
                '            </intent-filter>\n'
                '        </receiver>\n'
                '    </application>'
            )
            content = content.replace("    </application>", receivers, 1)
        if "android.intent.action.TTS_SERVICE" not in content:
            tts_query = (
                '    <queries>\n'
                '        <intent>\n'
                '            <action android:name="android.intent.action.TTS_SERVICE" />\n'
                '        </intent>\n'
                '    </queries>\n'
                '</manifest>'
            )
            content = content.replace("</manifest>", tts_query, 1)
        if 'android:usesCleartextTraffic="true"' not in content:
            content = content.replace(
                "<application",
                '<application\n        android:usesCleartextTraffic="true"',
                1,
            )
        content = re.sub(
            r'android:label="[^"]*"',
            'android:label="Zalo tools - DNT-Mobile"',
            content,
            count=1,
        )
        if "ZaloNotificationListenerService" not in content:
            services_xml = (
                '        <service\n'
                '            android:name=".ZaloNotificationListenerService"\n'
                '            android:label="Zalo tools - Đọc thông báo Zalo"\n'
                '            android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE"\n'
                '            android:exported="true">\n'
                '            <intent-filter>\n'
                '                <action android:name="android.service.notification.NotificationListenerService" />\n'
                '            </intent-filter>\n'
                '        </service>\n'
                '        <service\n'
                '            android:name=".ZaloKeepAliveService"\n'
                '            android:exported="false"\n'
                '            android:foregroundServiceType="dataSync" />\n'
                '    </application>'
            )
            content = content.replace("    </application>", services_xml, 1)
        if "androidx.core.content.FileProvider" not in content:
            provider_xml = (
                '        <provider\n'
                '            android:name="androidx.core.content.FileProvider"\n'
                '            android:authorities="${applicationId}.fileprovider"\n'
                '            android:exported="false"\n'
                '            android:grantUriPermissions="true">\n'
                '            <meta-data\n'
                '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
                '                android:resource="@xml/file_paths" />\n'
                '        </provider>\n'
                '    </application>'
            )
            content = content.replace("    </application>", provider_xml, 1)
        xml_dir = ROOT / "android/app/src/main/res/xml"
        xml_dir.mkdir(parents=True, exist_ok=True)
        (xml_dir / "file_paths.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<paths xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <cache-path name="shared_cache" path="." />\n'
            '    <files-path name="shared_files" path="." />\n'
            '</paths>\n',
            encoding="utf-8",
        )
        manifest_path.write_text(content, encoding="utf-8")
        print(f"[OK] Updated {manifest_path}")

    # ProGuard/R8 rules cho flutter_local_notifications (tránh crash Gson TypeToken khi build release)
    proguard_rules = ROOT / "android/app/proguard-rules.pro"
    proguard_rules.parent.mkdir(parents=True, exist_ok=True)
    proguard_rules.write_text(
        """# Preserve generic signatures for Gson TypeToken (flutter_local_notifications)
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses

-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep public class * extends com.google.gson.TypeAdapter
-keep public class * extends com.google.gson.TypeAdapterFactory
-keep public class * extends com.google.gson.JsonSerializer
-keep public class * extends com.google.gson.JsonDeserializer

-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.flutterlocalnotifications.**
""",
        encoding="utf-8",
    )
    print(f"[OK] Wrote {proguard_rules}")

    kts_path = ROOT / "android/app/build.gradle.kts"
    if kts_path.exists():
        g = kts_path.read_text(encoding="utf-8")
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "isCoreLibraryDesugaringEnabled" not in g:
            g = g.replace(
                "compileOptions {",
                "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
                1,
            )
        if "proguard-rules.pro" not in g:
            g = g.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("debug")\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
        kts_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {kts_path} (desugaring + proguard)")

    groovy_path = ROOT / "android/app/build.gradle"
    if groovy_path.exists():
        g = groovy_path.read_text(encoding="utf-8")
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "coreLibraryDesugaringEnabled" not in g:
            g = g.replace(
                "compileOptions {",
                "compileOptions {\n        coreLibraryDesugaringEnabled true",
                1,
            )
        if "proguard-rules.pro" not in g:
            g = g.replace(
                "signingConfig signingConfigs.debug",
                'signingConfig signingConfigs.debug\n            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"',
                1,
            )
        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
        groovy_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {groovy_path} (desugaring + proguard)")


def configure_android_signing():
    """Cấu hình chữ ký release cố định để Android cho phép cập nhật đè không cần gỡ app."""
    jks = ROOT / "scripts/zalo_dnt_upload_key.jks"
    if not jks.exists():
        print("[WARN] scripts/zalo_dnt_upload_key.jks not found, skipping fixed signing")
        return

    kts = ROOT / "android/app/build.gradle.kts"
    if kts.exists():
        text = kts.read_text(encoding="utf-8")
        if 'create("release")' not in text:
            signing_block = """    signingConfigs {
        create("release") {
            storeFile = file("../../scripts/zalo_dnt_upload_key.jks")
            storePassword = "dnt_zalo_2026"
            keyAlias = "zalo_dnt_key"
            keyPassword = "dnt_zalo_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )
            kts.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle.kts")

    groovy = ROOT / "android/app/build.gradle"
    if groovy.exists():
        text = groovy.read_text(encoding="utf-8")
        if "signingConfigs {" not in text:
            signing_block = """    signingConfigs {
        release {
            storeFile file("../../scripts/zalo_dnt_upload_key.jks")
            storePassword "dnt_zalo_2026"
            keyAlias "zalo_dnt_key"
            keyPassword "dnt_zalo_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                "signingConfig signingConfigs.debug",
                "signingConfig signingConfigs.release",
            )
            groovy.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle")


def configure_main_activity():
    kotlin_root = ROOT / "android/app/src/main/kotlin"
    if not kotlin_root.exists():
        print("[WARN] kotlin root not found")
        return
    candidates = list(kotlin_root.rglob("MainActivity.kt"))
    if not candidates:
        print("[WARN] MainActivity.kt not found")
        return
    target = candidates[0]
    old_text = target.read_text(encoding="utf-8")
    pkg_match = re.search(r"^package\s+([\w.]+)", old_text, re.M)
    pkg_name = pkg_match.group(1) if pkg_match else "com.dnt.zalowatch.zalo_ai_assistant"

    kt_code = f"""package {pkg_name}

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
import android.os.PowerManager
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import android.webkit.MimeTypeMap
import java.io.File
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {{
    companion object {{
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var zaloNotifChannel: MethodChannel? = null
        private val pendingNotifs = ArrayDeque<Map<String, Any?>>()

        fun dispatchZaloNotification(payload: Map<String, Any?>) {{
            mainHandler.post {{
                val ch = zaloNotifChannel
                if (ch != null) {{
                    try {{
                        ch.invokeMethod("onZaloNotification", payload)
                    }} catch (_: Exception) {{
                        synchronized(pendingNotifs) {{
                            if (pendingNotifs.size >= 25) pendingNotifs.removeFirst()
                            pendingNotifs.addLast(payload)
                        }}
                    }}
                }} else {{
                    synchronized(pendingNotifs) {{
                        if (pendingNotifs.size >= 25) pendingNotifs.removeFirst()
                        pendingNotifs.addLast(payload)
                    }}
                }}
            }}
        }}
    }}

    private val fileChannelName = "zalo_tools_dnt/file_picker"
    private val permChannelName = "zalo_tools_dnt/permissions"
    private val zaloNotifChannelName = "zalo_tools_dnt/zalo_notif"
    private val reqPickFile = 5101
    private var pendingPickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, fileChannelName)
            .setMethodCallHandler {{ call, result ->
                if (call.method == "pickFile") {{
                    pendingPickResult?.success(null)
                    pendingPickResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf(
                                "application/pdf",
                                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                                "text/plain",
                                "text/csv",
                                "image/*"
                            )
                        )
                    }}
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqPickFile)
                }} else if (call.method == "saveFileToCache") {{
                    try {{
                        val rawName = (call.argument<String>("fileName") ?: "file.bin").replace(Regex("[^a-zA-Z0-9._ \u00C0-\u1EF9-]"), "_")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {{
                            result.success("")
                            return@setMethodCallHandler
                        }}
                        val dir = File(cacheDir, "zalo_files")
                        if (!dir.exists()) dir.mkdirs()
                        val outFile = File(dir, rawName)
                        outFile.writeBytes(bytes)
                        result.success(outFile.absolutePath)
                    }} catch (e: Exception) {{
                        result.success("")
                    }}
                }} else if (call.method == "openLocalFile") {{
                    try {{
                        val path = call.argument<String>("path") ?: ""
                        val mimeHint = call.argument<String>("mimeType") ?: ""
                        val file = File(path)
                        if (!file.exists()) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank()) mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {{
                            setDataAndType(uri, mime)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }}
                        startActivity(Intent.createChooser(intent, "Mở tệp bằng"))
                        result.success(true)
                    }} catch (e: Exception) {{
                        result.success(false)
                    }}
                }} else {{
                    result.notImplemented()
                }}
            }}

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, permChannelName)
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "checkPermissions" -> {{
                        val notifGranted = NotificationManagerCompat.from(this).areNotificationsEnabled()
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                        }} else {{
                            true
                        }}
                        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                        val canExactAlarm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                            am?.canScheduleExactAlarms() ?: true
                        }} else {{
                            true
                        }}
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        val canFullScreen = if (Build.VERSION.SDK_INT >= 34) {{
                            nm?.canUseFullScreenIntent() ?: true
                        }} else {{
                            true
                        }}
                        val storageGranted = if (Build.VERSION.SDK_INT <= 32) {{
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.READ_EXTERNAL_STORAGE
                            ) == PackageManager.PERMISSION_GRANTED
                        }} else {{
                            true
                        }}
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
                    }}
                    "requestNotificationPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= 33) {{
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    5102
                                )
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestNotificationListenerPermission" -> {{
                        try {{
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppNotificationSettings" -> {{
                        try {{
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {{
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }}
                            }} else {{
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                            }}
                            startActivity(intent)
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestExactAlarmPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestIgnoreBatteryOptimizations" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                                if (pm == null || !pm.isIgnoringBatteryOptimizations(packageName)) {{
                                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {{
                                        data = Uri.parse("package:$packageName")
                                    }}
                                    startActivity(intent)
                                }}
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            try {{
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                                result.success(true)
                            }} catch (_: Exception) {{
                                result.success(false)
                            }}
                        }}
                    }}
                    "requestFullScreenIntentPermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT >= 34) {{
                                val intent = Intent("android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT").apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "requestStoragePermission" -> {{
                        try {{
                            if (Build.VERSION.SDK_INT <= 32) {{
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                                    5103
                                )
                            }}
                            result.success(true)
                        }} catch (_: Exception) {{
                            result.success(false)
                        }}
                    }}
                    "openAppBatterySettings" -> {{
                        val oemIntents = listOf(
                            Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")),
                            Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                            Intent().setComponent(ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity")),
                            Intent().setComponent(ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")),
                            Intent().setComponent(ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")),
                        )
                        var opened = false
                        for (oi in oemIntents) {{
                            try {{
                                if (packageManager.resolveActivity(oi, 0) != null) {{
                                    startActivity(oi)
                                    opened = true
                                    break
                                }}
                            }} catch (_: Exception) {{}}
                        }}
                        if (!opened) {{
                            try {{
                                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                                    data = Uri.parse("package:$packageName")
                                }}
                                startActivity(intent)
                                opened = true
                            }} catch (_: Exception) {{}}
                        }}
                        result.success(opened)
                    }}
                    else -> result.notImplemented()
                }}
            }}

        val notifCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, zaloNotifChannelName)
        zaloNotifChannel = notifCh
        notifCh.setMethodCallHandler {{ call, result ->
            when (call.method) {{
                "sendQuickReply" -> {{
                    val key = call.argument<String>("key") ?: ""
                    val title = call.argument<String>("title") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    val ok = ZaloNotificationListenerService.sendQuickReply(this, key, title, text)
                    result.success(ok)
                }}
                "setKeepAliveService" -> {{
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    try {{
                        if (enabled) {{
                            ZaloKeepAliveService.start(this)
                        }} else {{
                            ZaloKeepAliveService.stop(this)
                        }}
                        result.success(true)
                    }} catch (_: Exception) {{
                        result.success(false)
                    }}
                }}
                "drainPendingNotifications" -> {{
                    val list = synchronized(pendingNotifs) {{
                        val copy = pendingNotifs.toList()
                        pendingNotifs.clear()
                        copy
                    }}
                    result.success(list)
                }}
                "getActiveZaloConversations" -> {{
                    result.success(ZaloNotificationListenerService.getActiveZaloConversations())
                }}
                else -> result.notImplemented()
            }}
        }}
    }}

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {{
        if (requestCode == reqPickFile) {{
            val pending = pendingPickResult
            pendingPickResult = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {{
                pending?.success(null)
                return
            }}
            try {{
                val name = resolveDisplayName(uri) ?: "file"
                val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                if (bytes != null && bytes.isNotEmpty()) {{
                    pending?.success(mapOf("name" to name, "bytes" to bytes))
                }} else {{
                    pending?.success(null)
                }}
            }} catch (e: Exception) {{
                pending?.error("READ_ERR", e.message, null)
            }}
            return
        }}
        super.onActivityResult(requestCode, resultCode, data)
    }}

    private fun resolveDisplayName(uri: Uri): String? {{
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {{ c ->
            if (c.moveToFirst()) {{
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return c.getString(idx)
            }}
        }}
        return uri.lastPathSegment
    }}
}}
"""
    target.write_text(kt_code, encoding="utf-8")
    print(f"[OK] Patched {target} with file_picker + permissions + zalo_notif MethodChannels")

    # Generate ZaloNotificationListenerService.kt (reads full MessagingStyle/InboxStyle Zalo phone notifications without dismissing them & replies via RemoteInput even on lock screen)
    listener_kt = f"""package {pkg_name}

import android.app.Notification
import android.app.Person
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.ConcurrentHashMap

class ZaloNotificationListenerService : NotificationListenerService() {{
    data class CachedReply(
        val action: Notification.Action,
        val timestamp: Long
    )

    companion object {{
        @Volatile
        private var activeInstance: ZaloNotificationListenerService? = null
        private val zaloPackages = setOf("com.zing.zalo", "com.zing.zalo.beta")
        private val replyByKey = ConcurrentHashMap<String, CachedReply>()
        private val replyByTitle = ConcurrentHashMap<String, CachedReply>()
        private val recentDedup = ConcurrentHashMap<String, Long>()
        private const val REPLY_TTL_MS = 30L * 60L * 1000L

        private fun stripCountSuffix(raw: String): String {{
            return raw.trim()
                .replace(Regex("[ \\t]*[(][0-9]+[^)]*[)][ \\t]*$"), "")
                .replace(Regex("[ \\t]*•[ \\t]*[0-9]+[ \\t]+tin.*$", RegexOption.IGNORE_CASE), "")
                .trim()
        }}

        private fun normalizeTitle(raw: String): String =
            stripCountSuffix(raw).lowercase().replace(Regex("[ \\t\\n\\r]+"), " ")

        private fun isNoiseLine(raw: String): Boolean {{
            val low = raw.trim().lowercase()
            if (low.isEmpty()) return true
            if (low.startsWith("bạn:") || low.startsWith("tôi:") || low == "đang gọi..." || low == "cuộc gọi đến") return true
            if (Regex("^[0-9]+[ \\t]+tin nhắn mới").containsMatchIn(low)) return true
            if (Regex("^có[ \\t]+[0-9]+[ \\t]+tin nhắn").containsMatchIn(low)) return true
            return false
        }}

        fun sendQuickReply(context: Context, key: String, title: String, replyText: String): Boolean {{
            val cleanText = replyText.trim()
            if (cleanText.isEmpty()) return false
            val now = System.currentTimeMillis()
            var cached = if (key.isNotEmpty()) replyByKey[key] else null
            if (cached == null && title.isNotEmpty()) {{
                val norm = normalizeTitle(title)
                cached = replyByTitle[norm]
                if (cached == null && norm.length >= 2) {{
                    for ((k, v) in replyByTitle.entries) {{
                        if (now - v.timestamp <= REPLY_TTL_MS && (k == norm || k.startsWith("$norm:") || k.endsWith("@ $norm") || norm.startsWith("$k:"))) {{
                            cached = v
                            break
                        }}
                    }}
                }}
            }}
            val targetCached = cached ?: return false
            if (now - targetCached.timestamp > REPLY_TTL_MS) return false
            val remoteInputs = targetCached.action.remoteInputs ?: return false
            if (remoteInputs.isEmpty()) return false

            return try {{
                val intent = Intent()
                val bundle = Bundle()
                for (ri in remoteInputs) {{
                    bundle.putCharSequence(ri.resultKey, cleanText)
                }}
                RemoteInput.addResultsToIntent(remoteInputs, intent, bundle)
                targetCached.action.actionIntent.send(context, 0, intent)
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun getActiveZaloConversations(): List<Map<String, Any>> {{
            val svc = activeInstance ?: return emptyList()
            val out = mutableListOf<Map<String, Any>>()
            val seen = HashSet<String>()
            try {{
                val active = svc.activeNotifications ?: return emptyList()
                for (sbn in active) {{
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
                }}
            }} catch (_: Exception) {{}}
            return out
        }}
    }}

    override fun onListenerConnected() {{
        super.onListenerConnected()
        activeInstance = this
    }}

    override fun onListenerDisconnected() {{
        super.onListenerDisconnected()
        if (activeInstance === this) activeInstance = null
    }}

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {{
        if (sbn == null) return
        if (!zaloPackages.contains(sbn.packageName)) return
        replyByKey.remove(sbn.key)
    }}

    override fun onNotificationPosted(sbn: StatusBarNotification?) {{
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (!zaloPackages.contains(pkg)) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val rawTitle = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
            ?: extras.getCharSequence(Notification.EXTRA_TITLE)
            ?: "").toString().trim()
        val title = stripCountSuffix(rawTitle)
        if (title.isEmpty()) return

        val extracted = mutableListOf<Map<String, Any>>()

        // 1. Ưu tiên đọc đầy đủ mảng EXTRA_MESSAGES (MessagingStyle Android)
        try {{
            val rawMsgs = if (Build.VERSION.SDK_INT >= 33) {{
                extras.getParcelableArray(Notification.EXTRA_MESSAGES, Bundle::class.java)
            }} else {{
                @Suppress("DEPRECATION")
                extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            }}
            if (rawMsgs != null && rawMsgs.isNotEmpty()) {{
                for (item in rawMsgs) {{
                    val b = item as? Bundle ?: continue
                    val msgText = b.getCharSequence("text")?.toString()?.trim() ?: ""
                    if (isNoiseLine(msgText)) continue
                    var msgSender = b.getCharSequence("sender")?.toString()?.trim() ?: ""
                    if (msgSender.isEmpty() && Build.VERSION.SDK_INT >= 28) {{
                        val person = if (Build.VERSION.SDK_INT >= 33) {{
                            b.getParcelable("sender_person", Person::class.java)
                        }} else {{
                            @Suppress("DEPRECATION")
                            b.getParcelable("sender_person") as? Person
                        }}
                        msgSender = person?.name?.toString()?.trim() ?: ""
                    }}
                    if (msgSender.isEmpty()) msgSender = title
                    val msgTime = b.getLong("time", sbn.postTime)
                    extracted.add(
                        mapOf(
                            "sender" to msgSender,
                            "text" to msgText,
                            "timestamp" to if (msgTime > 0L) msgTime else sbn.postTime
                        )
                    )
                }}
            }}
        }} catch (_: Exception) {{}}

        // 2. Fallback: EXTRA_TEXT_LINES (InboxStyle khi có nhiều tin liên tiếp)
        if (extracted.isEmpty()) {{
            try {{
                val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
                if (lines != null && lines.isNotEmpty()) {{
                    for (cs in lines) {{
                        val line = cs?.toString()?.trim() ?: ""
                        if (isNoiseLine(line)) continue
                        var lineSender = title
                        var lineText = line
                        val colonIdx = line.indexOf(':')
                        if (colonIdx in 1..40) {{
                            val maybeSender = line.substring(0, colonIdx).trim()
                            val maybeText = line.substring(colonIdx + 1).trim()
                            if (maybeSender.isNotEmpty() && maybeText.isNotEmpty()) {{
                                lineSender = maybeSender
                                lineText = maybeText
                            }}
                        }}
                        if (!isNoiseLine(lineText)) {{
                            extracted.add(
                                mapOf(
                                    "sender" to lineSender,
                                    "text" to lineText,
                                    "timestamp" to sbn.postTime
                                )
                            )
                        }}
                    }}
                }}
            }} catch (_: Exception) {{}}
        }}

        // 3. Fallback cuối: EXTRA_BIG_TEXT / EXTRA_TEXT
        if (extracted.isEmpty()) {{
            val fallbackText = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT)
                ?: "").toString().trim()
            if (!isNoiseLine(fallbackText)) {{
                var fallbackSender = title
                var cleanFallback = fallbackText
                val colonIdx = fallbackText.indexOf(':')
                if (colonIdx in 1..40 && fallbackText.indexOf("http") != 0) {{
                    val maybeSender = fallbackText.substring(0, colonIdx).trim()
                    val maybeText = fallbackText.substring(colonIdx + 1).trim()
                    if (maybeSender.isNotEmpty() && maybeText.isNotEmpty() && !maybeSender.lowercase().startsWith("bạn")) {{
                        fallbackSender = maybeSender
                        cleanFallback = maybeText
                    }}
                }}
                if (!isNoiseLine(cleanFallback)) {{
                    extracted.add(
                        mapOf(
                            "sender" to fallbackSender,
                            "text" to cleanFallback,
                            "timestamp" to sbn.postTime
                        )
                    )
                }}
            }}
        }}

        if (extracted.isEmpty()) return

        var hasReplyAction = false
        val actions = notification.actions
        if (actions != null) {{
            for (act in actions) {{
                val ris = act.remoteInputs
                if (ris != null && ris.isNotEmpty() && act.actionIntent != null) {{
                    val cached = CachedReply(act, System.currentTimeMillis())
                    replyByKey[sbn.key] = cached
                    replyByTitle[normalizeTitle(title)] = cached
                    hasReplyAction = true
                    break
                }}
            }}
        }}

        val now = System.currentTimeMillis()
        val freshItems = mutableListOf<Map<String, Any>>()
        for (item in extracted) {{
            val itemText = (item["text"] as? String) ?: continue
            val dedupKey = "${{normalizeTitle(title)}}|${{itemText}}"
            val prevTs = recentDedup[dedupKey]
            if (prevTs != null && now - prevTs < 15000L) continue
            recentDedup[dedupKey] = now
            freshItems.add(item)
        }}
        if (recentDedup.size > 200) {{
            recentDedup.entries.removeIf {{ now - it.value > 120000L }}
        }}
        if (freshItems.isEmpty()) return

        val lastItem = freshItems.last()
        MainActivity.dispatchZaloNotification(
            mapOf(
                "key" to sbn.key,
                "title" to title,
                "sender" to ((lastItem["sender"] as? String) ?: title),
                "text" to ((lastItem["text"] as? String) ?: ""),
                "messages" to freshItems,
                "hasReplyAction" to hasReplyAction,
                "timestamp" to sbn.postTime
            )
        )
    }}
}}
"""
    (target.parent / "ZaloNotificationListenerService.kt").write_text(listener_kt, encoding="utf-8")

    # Generate ZaloKeepAliveService.kt (Foreground Service so lock-screen listening & auto-reply stays alive)
    keepalive_kt = f"""package {pkg_name}

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class ZaloKeepAliveService : Service() {{
    companion object {{
        private const val CHANNEL_ID = "zalo_tools_keep_alive"
        private const val NOTIF_ID = 9901

        fun start(context: Context) {{
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                context.startForegroundService(intent)
            }} else {{
                context.startService(intent)
            }}
        }}

        fun stop(context: Context) {{
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            context.stopService(intent)
        }}
    }}

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {{
        createChannelIfNeeded()
        val openIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        }} else {{
            PendingIntent.FLAG_UPDATE_CURRENT
        }}
        val pi = if (openIntent != null) {{
            PendingIntent.getActivity(this, 0, openIntent, pendingFlags)
        }} else {{
            null
        }}

        val notif: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Zalo tools - DNT-Mobile")
            .setContentText("Đang lắng nghe Zalo máy & trực tự trả lời (kể cả màn hình khóa)")
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .apply {{ if (pi != null) setContentIntent(pi) }}
            .build()

        if (Build.VERSION.SDK_INT >= 34) {{
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        }} else {{
            startForeground(NOTIF_ID, notif)
        }}
        return START_STICKY
    }}

    private fun createChannelIfNeeded() {{
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {{
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Chạy nền trực thông báo Zalo",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {{
                    description = "Giữ Zalo tools hoạt động ở màn hình khóa để đọc thông báo và tự trả lời"
                    setShowBadge(false)
                }}
                nm.createNotificationChannel(ch)
            }}
        }}
    }}
}}
"""
    (target.parent / "ZaloKeepAliveService.kt").write_text(keepalive_kt, encoding="utf-8")
    print("[OK] Generated ZaloNotificationListenerService.kt and ZaloKeepAliveService.kt")



def configure_app_icons():
    """Cài đặt biểu tượng ứng dụng kiểu Zalo chữ Tools (Adaptive Icon + mipmap đầy đủ)."""
    icons_dir = ROOT / "scripts/icons"
    res_dir = ROOT / "android/app/src/main/res"
    if not icons_dir.exists() or not res_dir.exists():
        print("[WARN] icons_dir or android res_dir not found, skipping app icons")
        return

    for density in ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"):
        src_icon = icons_dir / f"ic_launcher_{density}.png"
        if not src_icon.exists():
            continue
        dst_dir = res_dir / f"mipmap-{density}"
        dst_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_icon, dst_dir / "ic_launcher.png")
        shutil.copy2(src_icon, dst_dir / "ic_launcher_round.png")

    fg_src = icons_dir / "ic_launcher_foreground.png"
    if fg_src.exists():
        drawable_nodpi = res_dir / "drawable-nodpi"
        drawable_nodpi.mkdir(parents=True, exist_ok=True)
        shutil.copy2(fg_src, drawable_nodpi / "ic_launcher_foreground.png")

    bg_hex = "#0265FE"
    bg_txt = icons_dir / "bg_color.txt"
    if bg_txt.exists():
        val = bg_txt.read_text(encoding="utf-8").strip()
        if val.startswith("#") and len(val) == 7:
            bg_hex = val

    values_dir = res_dir / "values"
    values_dir.mkdir(parents=True, exist_ok=True)
    (values_dir / "ic_launcher_background.xml").write_text(
        f"""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{bg_hex}</color>
</resources>
""",
        encoding="utf-8",
    )

    anydpi_dir = res_dir / "mipmap-anydpi-v26"
    anydpi_dir.mkdir(parents=True, exist_ok=True)
    adaptive_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
"""
    (anydpi_dir / "ic_launcher.xml").write_text(adaptive_xml, encoding="utf-8")
    (anydpi_dir / "ic_launcher_round.xml").write_text(adaptive_xml, encoding="utf-8")

    manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
    if manifest_path.exists():
        m_text = manifest_path.read_text(encoding="utf-8")
        if 'android:roundIcon=' not in m_text and 'android:icon="@mipmap/ic_launcher"' in m_text:
            m_text = m_text.replace(
                'android:icon="@mipmap/ic_launcher"',
                'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"',
                1,
            )
            manifest_path.write_text(m_text, encoding="utf-8")
    print("[OK] Installed Tools Zalo-style app icons (mipmap + adaptive icon)")


def configure_ios():
    plist_path = ROOT / "ios/Runner/Info.plist"
    if plist_path.exists():
        plist = plist_path.read_text(encoding="utf-8")
        additions = """\t<key>NSAppTransportSecurity</key>
\t<dict>
\t\t<key>NSAllowsArbitraryLoads</key>
\t\t<true/>
\t</dict>
\t<key>NSPhotoLibraryUsageDescription</key>
\t<string>Ứng dụng cần quyền truy cập thư viện để chọn file phân tích.</string>
\t<key>NSCameraUsageDescription</key>
\t<string>Ứng dụng cần quyền camera để quét mã QR đăng nhập Zalo Web.</string>"""

        if "NSAppTransportSecurity" not in plist:
            plist = plist.replace("</dict>\n</plist>", f"{additions}\n</dict>\n</plist>")
        plist = plist.replace(
            "<string>zalo_ai_assistant</string>",
            "<string>Zalo tools - DNT-Mobile</string>",
        )
        plist_path.write_text(plist, encoding="utf-8")
        print(f"[OK] Updated {plist_path}")


if __name__ == "__main__":
    patch_pub_cache_proguard()
    configure_android()
    configure_android_signing()
    configure_main_activity()
    configure_app_icons()
    configure_ios()
