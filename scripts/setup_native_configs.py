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
            '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />',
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
                '        <package android:name="com.zing.zalo" />\n'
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
            'android:label="Zalo Tools - DNT"',
            content,
            count=1,
        )
        if "ZaloNotificationListenerService" not in content:
            services_xml = (
                '        <service\n'
                '            android:name=".ZaloNotificationListenerService"\n'
                '            android:label="Zalo Tools - Đọc thông báo Zalo"\n'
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
                '        <receiver\n'
                '            android:name=".ZaloKeepAliveActionReceiver"\n'
                '            android:exported="false" />\n'
                '        <activity\n'
                '            android:name=".ZaloBubbleActivity"\n'
                '            android:theme="@android:style/Theme.DeviceDefault.Light.NoActionBar"\n'
                '            android:allowEmbedded="true"\n'
                '            android:resizeableActivity="true"\n'
                '            android:documentLaunchMode="always"\n'
                '            android:exported="false" />\n'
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
        if "ZaloAccessibilityService" not in content:
            a11y_xml = (
                '        <service\n'
                '            android:name=".ZaloAccessibilityService"\n'
                '            android:label="Zalo Tools - Đọc lịch sử Zalo"\n'
                '            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"\n'
                '            android:exported="false">\n'
                '            <intent-filter>\n'
                '                <action android:name="android.accessibilityservice.AccessibilityService" />\n'
                '            </intent-filter>\n'
                '            <meta-data\n'
                '                android:name="android.accessibilityservice"\n'
                '                android:resource="@xml/zalo_accessibility_config" />\n'
                '        </service>\n'
                '    </application>'
            )
            content = content.replace("    </application>", a11y_xml, 1)
        (xml_dir / "file_paths.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<paths xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <cache-path name="shared_cache" path="." />\n'
            '    <files-path name="shared_files" path="." />\n'
            '</paths>\n',
            encoding="utf-8",
        )
        (xml_dir / "zalo_accessibility_config.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"\n'
            '    android:packageNames="com.zing.zalo,com.zing.zalo.beta"\n'
            '    android:accessibilityEventTypes="typeWindowContentChanged|typeWindowStateChanged|typeViewScrolled"\n'
            '    android:accessibilityFeedbackType="feedbackGeneric"\n'
            '    android:accessibilityFlags="flagReportViewIds|flagRetrieveInteractiveWindows|flagIncludeNotImportantViews"\n'
            '    android:canRetrieveWindowContent="true"\n'
            '    android:notificationTimeout="250" />\n',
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


def configure_gradle_properties():
    """Tối ưu gradle.properties để tăng tốc biên dịch Kotlin/R8 trên GitHub Actions."""
    gp = ROOT / "android/gradle.properties"
    if not gp.exists():
        return
    text = gp.read_text(encoding="utf-8")
    if re.search(r"^org\.gradle\.jvmargs=", text, re.M):
        text = re.sub(
            r"^org\.gradle\.jvmargs=.*$",
            "org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError",
            text,
            flags=re.M,
        )
    else:
        text += "\norg.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError\n"
    for key, val in [
        ("org.gradle.parallel", "true"),
        ("org.gradle.caching", "true"),
        ("kotlin.incremental", "true"),
        ("systemProp.org.gradle.internal.http.connectionTimeout", "120000"),
        ("systemProp.org.gradle.internal.http.socketTimeout", "120000"),
    ]:
        if re.search(rf"^{re.escape(key)}=", text, re.M):
            text = re.sub(rf"^{re.escape(key)}=.*$", f"{key}={val}", text, flags=re.M)
        else:
            text += f"{key}={val}\n"
    gp.write_text(text, encoding="utf-8")
    print("[OK] Optimized android/gradle.properties (parallel, caching, -Xmx4G)")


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

class MainActivity : FlutterActivity() {{
    companion object {{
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
        ): Map<String, Any> {{
            val file = File(path)
            if (!file.exists() || !file.isFile) {{
                return mapOf("ok" to false, "reason" to "Tệp APK không tồn tại", "size" to 0L, "sha256" to "")
            }}
            val len = file.length()
            val minApkBytes = 5L * 1024L * 1024L
            if (len < minApkBytes) {{
                return mapOf("ok" to false, "reason" to "Dung lượng APK quá nhỏ ($len bytes < 5MB)", "size" to len, "sha256" to "")
            }}
            if (expectedSize > 0L && len != expectedSize) {{
                return mapOf("ok" to false, "reason" to "Sai dung lượng APK ($len != $expectedSize)", "size" to len, "sha256" to "")
            }}
            // Kiểm tra 4 byte đầu chữ ký ZIP/APK (PK\x03\x04)
            try {{
                val head = ByteArray(4)
                java.io.FileInputStream(file).use {{ fis ->
                    val n = fis.read(head)
                    if (n < 4 || head[0] != 0x50.toByte() || head[1] != 0x4B.toByte() || head[2] != 0x03.toByte() || head[3] != 0x04.toByte()) {{
                        return mapOf("ok" to false, "reason" to "Sai chữ ký đầu tệp ZIP/APK (PK 03 04)", "size" to len, "sha256" to "")
                    }}
                }}
            }} catch (e: Exception) {{
                return mapOf("ok" to false, "reason" to "Không đọc được header APK: ${{e.message}}", "size" to len, "sha256" to "")
            }}

            var actualSha = ""
            val wantSha = expectedSha256.trim().removePrefix("sha256:").lowercase()
            if (wantSha.length == 64) {{
                try {{
                    val md = java.security.MessageDigest.getInstance("SHA-256")
                    val buf = ByteArray(65536)
                    java.io.FileInputStream(file).use {{ fis ->
                        while (true) {{
                            val r = fis.read(buf)
                            if (r <= 0) break
                            md.update(buf, 0, r)
                        }}
                    }}
                    actualSha = md.digest().joinToString("") {{ "%02x".format(it) }}
                    if (!actualSha.equals(wantSha, ignoreCase = true)) {{
                        return mapOf("ok" to false, "reason" to "Sai mã kiểm tra SHA-256", "size" to len, "sha256" to actualSha)
                    }}
                }} catch (e: Exception) {{
                    return mapOf("ok" to false, "reason" to "Lỗi tính SHA-256: ${{e.message}}", "size" to len, "sha256" to "")
                }}
            }}

            // Kiểm tra cấu trúc ZIP có AndroidManifest.xml
            try {{
                java.util.zip.ZipFile(file).use {{ zf ->
                    if (zf.getEntry("AndroidManifest.xml") == null) {{
                        return mapOf("ok" to false, "reason" to "Gói APK thiếu AndroidManifest.xml", "size" to len, "sha256" to actualSha)
                    }}
                }}
            }} catch (e: Exception) {{
                return mapOf("ok" to false, "reason" to "Cấu trúc ZIP/APK bị hỏng: ${{e.message}}", "size" to len, "sha256" to actualSha)
            }}

            // Kiểm tra Android PackageManager đọc được gói APK
            try {{
                val pkgInfo = context.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
                if (pkgInfo == null) {{
                    return mapOf("ok" to false, "reason" to "Android PackageManager không đọc được gói APK", "size" to len, "sha256" to actualSha)
                }}
            }} catch (e: Exception) {{
                return mapOf("ok" to false, "reason" to "Lỗi xác thực gói APK: ${{e.message}}", "size" to len, "sha256" to actualSha)
            }}

            return mapOf("ok" to true, "reason" to "OK", "size" to len, "sha256" to actualSha)
        }}

        fun showUpdateProgressNotifStatic(
            context: Context,
            version: String,
            percent: Int,
            receivedBytes: Long,
            totalBytes: Long
        ) {{
            try {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager ?: return
                val chId = "zalo_dnt_app_update_progress_v1"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {{
                    val ch = android.app.NotificationChannel(
                        chId,
                        "Tiến trình tải bản cập nhật",
                        android.app.NotificationManager.IMPORTANCE_LOW
                    ).apply {{
                        description = "Hiển thị tiến trình tải ngầm bản cập nhật Zalo Tools"
                        setSound(null, null)
                        enableVibration(false)
                    }}
                    nm.createNotificationChannel(ch)
                }}
                val title = if (version.isNotEmpty()) "Đang tải Zalo Tools v$version..." else "Đang tải bản cập nhật..."
                val body = if (totalBytes > 0L) {{
                    val rMb = String.format(Locale.US, "%.1f", receivedBytes / (1024.0 * 1024.0))
                    val tMb = String.format(Locale.US, "%.1f", totalBytes / (1024.0 * 1024.0))
                    "${{percent.coerceIn(0, 100)}}% ($rMb / $tMb MB)"
                }} else {{
                    "Đang tải xuống..."
                }}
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
            }} catch (_: Exception) {{}}
        }}

        fun cancelUpdateProgressNotifStatic(context: Context) {{
            try {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                nm?.cancel(99402)
            }} catch (_: Exception) {{}}
        }}

        fun showUpdateReadyNotifStatic(
            context: Context,
            version: String,
            path: String,
            rawNotes: String = "",
            sizeLabel: String = ""
        ): Boolean {{
            return try {{
                cancelUpdateProgressNotifStatic(context)
                val file = File(path)
                if (!file.exists()) return false
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager ?: return false
                val chId = "zalo_dnt_app_update_v2"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {{
                    val ch = android.app.NotificationChannel(
                        chId,
                        "Cập nhật ứng dụng Zalo Tools",
                        android.app.NotificationManager.IMPORTANCE_HIGH
                    ).apply {{
                        description = "Thông báo nổi khi đã tải xong phiên bản mới để chạm cài đặt ngay"
                        enableVibration(true)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    }}
                    nm.createNotificationChannel(ch)
                }}
                val tapIntent = Intent(context, MainActivity::class.java).apply {{
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putExtra("extra_install_apk_path", file.absolutePath)
                    putExtra("extra_install_apk_version", version)
                }}
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                }} else {{
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT
                }}
                val pi = android.app.PendingIntent.getActivity(context, 99401, tapIntent, piFlags)
                val titleTxt = if (version.isNotEmpty()) "Đã tải xong bản cập nhật v$version" else "Bản cập nhật mới đã sẵn sàng"
                val previewLines = rawNotes
                    .split("\\n")
                    .map {{ it.trim() }}
                    .filter {{ it.isNotEmpty() }}
                    .take(3)
                val firstLine = "Chạm để cài đặt ngay."
                val expandedBody = if (previewLines.isNotEmpty()) {{
                    "Chạm để cài đặt ngay.\\n" + previewLines.joinToString("\\n")
                }} else {{
                    "Chạm để cài đặt ngay."
                }}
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
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun enqueueTtsFromNative(
            text: String,
            volume: Float,
            speechRate: Float,
            streamName: String,
            boostDb: Int,
            maxStreamVolume: Boolean
        ): Boolean {{
            val act = activeMainActivityRef?.get() ?: return false
            if (act.isFinishing || act.isDestroyed) return false
            act.speakViaNativeTts(text, volume, speechRate, streamName, boostDb, maxStreamVolume)
            return true
        }}

        fun dispatchQuickControlsChanged(context: Context) {{
            val payload = mapOf(
                "notifMuted" to ZaloKeepAliveService.isNotificationsTempMuted(context),
                "voiceMuted" to ZaloKeepAliveService.isVoiceTempMuted(context),
                "autoReplyPaused" to ZaloKeepAliveService.isAutoReplyPaused(context)
            )
            mainHandler.post {{
                try {{
                    zaloNotifChannel?.invokeMethod("onQuickControlsChanged", payload)
                }} catch (_: Exception) {{}}
            }}
        }}

        fun dispatchAlertAction(
            context: Context,
            actionType: String,
            target: String,
            title: String,
            snippet: String
        ) {{
            val payload = mapOf(
                "action" to actionType,
                "target" to target,
                "title" to title,
                "snippet" to snippet
            )
            mainHandler.post {{
                try {{
                    zaloNotifChannel?.invokeMethod("onNativeAlertAction", payload)
                }} catch (_: Exception) {{}}
            }}
        }}

        fun dispatchOpenQuickTarget(target: String) {{
            val clean = target.trim()
            if (clean.isEmpty()) return
            pendingOpenTarget = clean
            mainHandler.post {{
                val ch = zaloNotifChannel
                if (ch != null) {{
                    try {{
                        ch.invokeMethod("openQuickTarget", clean)
                        pendingOpenTarget = null
                    }} catch (_: Exception) {{}}
                }}
            }}
        }}

        fun dispatchAccessibilityMessages(items: List<Map<String, Any?>>) {{
            if (items.isEmpty()) return
            mainHandler.post {{
                try {{
                    zaloNotifChannel?.invokeMethod("onAccessibilityMessages", items)
                }} catch (_: Exception) {{}}
            }}
        }}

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

    private fun resolveAudioStreamConfig(streamName: String): Pair<Int, Int> {{
        return when (streamName.lowercase()) {{
            "media", "music" -> Pair(AudioAttributes.USAGE_MEDIA, AudioManager.STREAM_MUSIC)
            "notification", "ring" -> Pair(AudioAttributes.USAGE_NOTIFICATION, AudioManager.STREAM_NOTIFICATION)
            else -> Pair(AudioAttributes.USAGE_ALARM, AudioManager.STREAM_ALARM)
        }}
    }}

    private fun cleanupTtsPlayback() {{
        try {{ ttsLoudnessEnhancer?.enabled = false }} catch (_: Exception) {{}}
        try {{ ttsLoudnessEnhancer?.release() }} catch (_: Exception) {{}}
        ttsLoudnessEnhancer = null
        try {{ ttsMediaPlayer?.stop() }} catch (_: Exception) {{}}
        try {{ ttsMediaPlayer?.release() }} catch (_: Exception) {{}}
        ttsMediaPlayer = null
        try {{ activeTtsWavFile?.delete() }} catch (_: Exception) {{}}
        activeTtsWavFile = null
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val sType = savedStreamType
        val sVol = savedStreamVol
        savedStreamType = null
        savedStreamVol = null
        if (am != null && sType != null && sVol != null) {{
            try {{ am.setStreamVolume(sType, sVol, 0) }} catch (_: Exception) {{}}
        }}
        if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            ttsFocusRequest?.let {{ req ->
                try {{ am.abandonAudioFocusRequest(req) }} catch (_: Exception) {{}}
            }}
            ttsFocusRequest = null
        }}
    }}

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

    private fun clearTtsQueueAndStop() {{
        ttsQueue.clear()
        isTtsSpeaking = false
        currentTtsText = ""
        ttsWatchdog?.let {{ mainHandler.removeCallbacks(it) }}
        ttsWatchdog = null
        cleanupTtsPlayback()
        try {{ nativeTts?.stop() }} catch (_: Exception) {{}}
    }}

    private fun finishCurrentTtsAndAdvance() {{
        ttsWatchdog?.let {{ mainHandler.removeCallbacks(it) }}
        ttsWatchdog = null
        cleanupTtsPlayback()
        isTtsSpeaking = false
        currentTtsText = ""
        if (ttsQueue.isNotEmpty()) {{
            mainHandler.postDelayed({{ playNextTtsInQueue() }}, 350L)
        }}
    }}

    private fun playNextTtsInQueue() {{
        if (isTtsSpeaking) return
        if (ZaloNotificationListenerService.isBgSpeaking) {{
            mainHandler.postDelayed({{ playNextTtsInQueue() }}, 350L)
            return
        }}
        val item = ttsQueue.pollFirst() ?: return
        val ttsEngine = nativeTts
        if (ttsEngine == null || !nativeTtsReady) {{
            ttsQueue.addFirst(item)
            return
        }}
        isTtsSpeaking = true
        currentTtsText = item.text
        val wd = Runnable {{
            if (isTtsSpeaking) {{
                finishCurrentTtsAndAdvance()
            }}
        }}
        ttsWatchdog?.let {{ mainHandler.removeCallbacks(it) }}
        ttsWatchdog = wd
        mainHandler.postDelayed(wd, 45000L)

        try {{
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

            val directFallback = {{
                try {{
                    val fgUttId = "zalo_fg_${{System.currentTimeMillis()}}"
                    ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                        override fun onStart(utteranceId: String?) {{}}
                        override fun onDone(utteranceId: String?) {{
                            if (utteranceId == fgUttId) {{
                                mainHandler.post {{ finishCurrentTtsAndAdvance() }}
                            }}
                        }}
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {{
                            if (utteranceId == fgUttId) {{
                                mainHandler.post {{ finishCurrentTtsAndAdvance() }}
                            }}
                        }}
                    }})
                    val spRes = ttsEngine.speak(item.text, TextToSpeech.QUEUE_FLUSH, params, fgUttId)
                    if (spRes != TextToSpeech.SUCCESS) {{
                        finishCurrentTtsAndAdvance()
                    }}
                }} catch (_: Exception) {{
                    finishCurrentTtsAndAdvance()
                }}
            }}

            if (safeBoost <= 0 && !item.maxStreamVolume) {{
                directFallback()
            }} else {{
                val uttId = "zalo_wav_${{System.currentTimeMillis()}}"
                val wavFile = File(cacheDir, "$uttId.wav")
                activeTtsWavFile = wavFile
                ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                    override fun onStart(utteranceId: String?) {{}}
                    override fun onDone(utteranceId: String?) {{
                        if (utteranceId != uttId) return
                        mainHandler.post {{
                            if (!wavFile.exists() || wavFile.length() < 64L) {{
                                directFallback()
                                return@post
                            }}
                            try {{
                                val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                                if (am != null) {{
                                    if (item.maxStreamVolume) {{
                                        try {{
                                            savedStreamType = streamType
                                            savedStreamVol = am.getStreamVolume(streamType)
                                            val maxV = am.getStreamMaxVolume(streamType)
                                            val targetStreamVol = Math.round(maxV * safeVol).coerceIn(1, maxV)
                                            am.setStreamVolume(streamType, targetStreamVol, 0)
                                        }} catch (_: Exception) {{}}
                                    }}
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                                            .setAudioAttributes(attrs)
                                            .build()
                                        ttsFocusRequest = req
                                        try {{ am.requestAudioFocus(req) }} catch (_: Exception) {{}}
                                    }}
                                }}
                                val mp = MediaPlayer()
                                ttsMediaPlayer = mp
                                mp.setAudioAttributes(attrs)
                                mp.setDataSource(wavFile.absolutePath)
                                val mpGain = if (item.maxStreamVolume) 1.0f else (safeVol * safeVol).coerceIn(0.02f, 1.0f)
                                mp.setVolume(mpGain, mpGain)
                                mp.setOnCompletionListener {{
                                    finishCurrentTtsAndAdvance()
                                }}
                                mp.setOnErrorListener {{ _, _, _ ->
                                    finishCurrentTtsAndAdvance()
                                    true
                                }}
                                mp.prepare()
                                val effectiveBoost = if (safeBoost > 0 && safeVol >= 0.75f) Math.round(safeBoost * ((safeVol - 0.75f) / 0.25f)) else 0
                                if (effectiveBoost > 0) {{
                                    try {{
                                        val le = LoudnessEnhancer(mp.audioSessionId)
                                        le.setTargetGain(effectiveBoost * 100)
                                        le.enabled = true
                                        ttsLoudnessEnhancer = le
                                    }} catch (_: Exception) {{}}
                                }}
                                mp.start()
                            }} catch (_: Exception) {{
                                cleanupTtsPlayback()
                                directFallback()
                            }}
                        }}
                    }}
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {{
                        if (utteranceId == uttId) {{
                            mainHandler.post {{
                                cleanupTtsPlayback()
                                directFallback()
                            }}
                        }}
                    }}
                }})
                val res = ttsEngine.synthesizeToFile(item.text, params, wavFile, uttId)
                if (res != TextToSpeech.SUCCESS) {{
                    cleanupTtsPlayback()
                    directFallback()
                }}
            }}
        }} catch (_: Exception) {{
            finishCurrentTtsAndAdvance()
        }}
    }}

    private fun speakViaNativeTts(
        text: String,
        volume: Float,
        speechRate: Float,
        streamName: String,
        boostDb: Int,
        maxStreamVolume: Boolean
    ) {{
        val clean = normalizeVietnameseForTts(text)
        if (clean.isEmpty()) return
        mainHandler.post {{
            if (clean == currentTtsText || ttsQueue.peekLast()?.text == clean) {{
                return@post
            }}
            while (ttsQueue.size >= 6) {{
                ttsQueue.pollFirst()
            }}
            ttsQueue.addLast(
                TtsQueueItem(clean, volume, speechRate, streamName, boostDb, maxStreamVolume)
            )
            if (nativeTts == null) {{
                try {{
                    nativeTts = TextToSpeech(applicationContext) {{ status ->
                        if (status == TextToSpeech.SUCCESS) {{
                            nativeTtsReady = true
                            try {{ nativeTts?.language = Locale("vi", "VN") }} catch (_: Exception) {{}}
                            mainHandler.post {{ playNextTtsInQueue() }}
                        }}
                    }}
                }} catch (_: Exception) {{}}
            }} else if (nativeTtsReady && !isTtsSpeaking) {{
                playNextTtsInQueue()
            }}
        }}
    }}

    private var pendingInstallApkPath: String? = null

    private fun launchApkInstaller(path: String): String {{
        return try {{
            val file = File(path)
            if (!file.exists()) return "ERROR"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {{
                pendingInstallApkPath = path
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    android.net.Uri.parse("package:$packageName")
                ).apply {{
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }}
                startActivity(settingsIntent)
                return "NEED_PERMISSION"
            }}
            pendingInstallApkPath = null
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {{
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }}
            startActivity(installIntent)
            try {{
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                nm?.cancel(99401)
            }} catch (_: Exception) {{}}
            "OK"
        }} catch (_: Exception) {{
            "ERROR"
        }}
    }}

    override fun onCreate(savedInstanceState: Bundle?) {{
        super.onCreate(savedInstanceState)
        activeMainActivityRef = WeakReference(this)
        handleQuickLaunchIntent(intent)
    }}

    override fun onResume() {{
        super.onResume()
        val pendingApk = pendingInstallApkPath
        if (pendingApk != null && (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())) {{
            pendingInstallApkPath = null
            mainHandler.postDelayed({{ launchApkInstaller(pendingApk) }}, 250L)
        }}
    }}

    override fun onNewIntent(intent: Intent) {{
        super.onNewIntent(intent)
        setIntent(intent)
        handleQuickLaunchIntent(intent)
    }}

    private fun handleQuickLaunchIntent(intent: Intent?) {{
        val apkPath = intent?.getStringExtra("extra_install_apk_path")
        if (!apkPath.isNullOrBlank()) {{
            intent.removeExtra("extra_install_apk_path")
            mainHandler.postDelayed({{ launchApkInstaller(apkPath) }}, 200L)
            return
        }}
        val target = intent?.getStringExtra("extra_open_target") ?: return
        if (target.isNotBlank()) {{
            dispatchOpenQuickTarget(target)
        }}
    }}

    override fun onDestroy() {{
        if (activeMainActivityRef?.get() === this) {{
            activeMainActivityRef = null
        }}
        cleanupTtsPlayback()
        try {{
            nativeTts?.stop()
            nativeTts?.shutdown()
        }} catch (_: Exception) {{}}
        nativeTts = null
        nativeTtsReady = false
        pendingTtsSpeak = null
        super.onDestroy()
    }}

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
                    }}
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqPickFile)
                }} else if (call.method == "pickMediaToTempPath") {{
                    pendingPickMediaResult?.success(null)
                    pendingPickMediaResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*"))
                    }}
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqPickMedia)
                }} else if (call.method == "saveFileToCache") {{
                    try {{
                        val rawName = (call.argument<String>("fileName") ?: "file.bin").replace(Regex("[^a-zA-Z0-9._ \u00C0-\u1EF9-]"), "_")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {{
                            result.success("")
                            return@setMethodCallHandler
                        }}
                        val dir = File(filesDir, "zalo_files")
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
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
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
                }} else if (call.method == "shareFileToZalo") {{
                    try {{
                        val path = (call.argument<String>("path") ?: "").trim()
                        val mimeHint = (call.argument<String>("mimeType") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val zaloIntent = Intent(Intent.ACTION_SEND).apply {{
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            setPackage("com.zing.zalo")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }}
                        try {{
                            startActivity(zaloIntent)
                        }} catch (_: Exception) {{
                            val fallback = Intent(Intent.ACTION_SEND).apply {{
                                type = mime
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }}
                            startActivity(Intent.createChooser(fallback, "Gửi tệp qua Zalo"))
                        }}
                        result.success(true)
                    }} catch (e: Exception) {{
                        result.success(false)
                    }}
                }} else if (call.method == "notifyShareFileToZalo") {{
                    try {{
                        val path = (call.argument<String>("path") ?: "").trim()
                        val fileName = (call.argument<String>("fileName") ?: "").trim()
                        val mimeHint = (call.argument<String>("mimeType") ?: "").trim()
                        val targetName = (call.argument<String>("targetName") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                        if (nm == null) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val chId = "zalo_dnt_share_file_v1"
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {{
                            val ch = android.app.NotificationChannel(
                                chId,
                                "Gửi nhanh tệp qua app Zalo",
                                android.app.NotificationManager.IMPORTANCE_HIGH
                            )
                            nm.createNotificationChannel(ch)
                        }}
                        val ext = file.extension.lowercase()
                        val guessedMime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        val mime = if (mimeHint.isNotBlank() && mimeHint != "application/octet-stream") mimeHint else (guessedMime ?: "*/*")
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            setPackage("com.zing.zalo")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }}
                        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                        }} else {{
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT
                        }}
                        val reqCode = (fileName.hashCode() and 0x7FFF) + 9100
                        val pi = android.app.PendingIntent.getActivity(this, reqCode, shareIntent, piFlags)
                        val title = "Gửi nhanh qua app Zalo: " + (if (fileName.isNotEmpty()) fileName else file.name)
                        val body = if (targetName.isNotEmpty()) {{
                            "Chạm để gửi thẳng tệp này cho $targetName qua app Zalo (không cần Zalo Web)."
                        }} else {{
                            "Chạm để gửi thẳng tệp này qua app Zalo (không cần Zalo Web)."
                        }}
                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                            android.app.Notification.Builder(this, chId)
                        }} else {{
                            @Suppress("DEPRECATION")
                            android.app.Notification.Builder(this)
                        }}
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
                    }} catch (e: Exception) {{
                        result.success(false)
                    }}
                }} else if (call.method == "getAppCacheDir") {{
                    result.success(cacheDir.absolutePath)
                }} else if (call.method == "getAppFilesDir") {{
                    result.success(filesDir.absolutePath)
                }} else if (call.method == "installApk") {{
                    val path = call.argument<String>("path") ?: ""
                    result.success(launchApkInstaller(path))
                }} else if (call.method == "verifyApkIntegrity") {{
                    val path = call.argument<String>("path") ?: ""
                    val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                    val expectedSha256 = call.argument<String>("expectedSha256") ?: ""
                    Thread {{
                        val res = verifyApkIntegrityStatic(this, path, expectedSize, expectedSha256)
                        mainHandler.post {{ result.success(res) }}
                    }}.start()
                }} else if (call.method == "showUpdateProgressNotification") {{
                    val version = (call.argument<String>("version") ?: "").trim()
                    val percent = (call.argument<Number>("percent"))?.toInt() ?: -1
                    val receivedBytes = (call.argument<Number>("receivedBytes"))?.toLong() ?: 0L
                    val totalBytes = (call.argument<Number>("totalBytes"))?.toLong() ?: 0L
                    showUpdateProgressNotifStatic(this, version, percent, receivedBytes, totalBytes)
                    result.success(true)
                }} else if (call.method == "cancelUpdateProgressNotification") {{
                    cancelUpdateProgressNotifStatic(this)
                    result.success(true)
                }} else if (call.method == "showUpdateReadyNotification") {{
                    try {{
                        cancelUpdateProgressNotifStatic(this)
                        val version = (call.argument<String>("version") ?: "").trim()
                        val path = (call.argument<String>("path") ?: "").trim()
                        val rawNotes = (call.argument<String>("notes") ?: "").trim()
                        val sizeLabel = (call.argument<String>("sizeLabel") ?: "").trim()
                        val file = File(path)
                        if (!file.exists()) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
                        if (nm == null) {{
                            result.success(false)
                            return@setMethodCallHandler
                        }}
                        val chId = "zalo_dnt_app_update_v2"
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(chId) == null) {{
                            val ch = android.app.NotificationChannel(
                                chId,
                                "Cập nhật ứng dụng Zalo Tools",
                                android.app.NotificationManager.IMPORTANCE_HIGH
                            ).apply {{
                                description = "Thông báo nổi khi đã tải xong phiên bản mới để chạm cài đặt ngay"
                                enableVibration(true)
                                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                            }}
                            nm.createNotificationChannel(ch)
                        }}
                        // Dùng MainActivity làm trampoline để đảm bảo Android 14+ / HyperOS luôn mở trình cài đặt APK ngay khi chạm thông báo
                        val tapIntent = Intent(this, MainActivity::class.java).apply {{
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                            putExtra("extra_install_apk_path", file.absolutePath)
                            putExtra("extra_install_apk_version", version)
                        }}
                        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE
                        }} else {{
                            android.app.PendingIntent.FLAG_UPDATE_CURRENT
                        }}
                        val pi = android.app.PendingIntent.getActivity(this, 99401, tapIntent, piFlags)
                        val titleTxt = if (version.isNotEmpty()) "Zalo Tools v$version đã sẵn sàng" else "Bản cập nhật mới đã sẵn sàng"
                        val previewLines = rawNotes
                            .split("\\n")
                            .map {{ it.trim() }}
                            .filter {{ it.isNotEmpty() }}
                            .take(3)
                        val firstLine = previewLines.firstOrNull() ?: "Đã tải xong gói cài đặt. Chạm để cập nhật ngay."
                        val expandedBody = if (previewLines.isNotEmpty()) {{
                            previewLines.joinToString("\\n")
                        }} else {{
                            "Đã tải xong gói cài đặt. Chạm để cập nhật ngay."
                        }}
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
                    }} catch (_: Exception) {{
                        result.success(false)
                    }}
                }} else if (call.method == "saveBackupFile") {{
                    val fileName = (call.argument<String>("fileName") ?: "ZaloTools_DNT_Backup.json").trim()
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {{
                        result.success(null)
                        return@setMethodCallHandler
                    }}
                    pendingBackupResult?.success(null)
                    pendingBackupResult = result
                    pendingBackupBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {{
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/json"
                        putExtra(Intent.EXTRA_TITLE, fileName)
                    }}
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, reqSaveBackup)
                }} else {{
                    result.notImplemented()
                }}
            }}

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vaultChannelName)
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "getVaultDir" -> {{
                        try {{
                            val dir = File(filesDir, "zalo_vault")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        }} catch (e: Exception) {{
                            result.success("")
                        }}
                    }}
                    "getFilesCacheStats" -> {{
                        try {{
                            val dir = File(filesDir, "zalo_files")
                            var count = 0
                            var totalBytes = 0L
                            if (dir.exists() && dir.isDirectory) {{
                                dir.listFiles()?.forEach {{ f ->
                                    if (f.isFile) {{
                                        count++
                                        totalBytes += f.length()
                                    }}
                                }}
                            }}
                            result.success(mapOf("fileCount" to count, "totalBytes" to totalBytes))
                        }} catch (e: Exception) {{
                            result.success(mapOf("fileCount" to 0, "totalBytes" to 0L))
                        }}
                    }}
                    "cleanOldCachedFiles" -> {{
                        try {{
                            val days = (call.argument<Int>("days") ?: 30).coerceAtLeast(1)
                            val cutoff = System.currentTimeMillis() - days.toLong() * 86400000L
                            val dir = File(filesDir, "zalo_files")
                            var deleted = 0
                            var freed = 0L
                            if (dir.exists() && dir.isDirectory) {{
                                dir.listFiles()?.forEach {{ f ->
                                    if (f.isFile && f.lastModified() < cutoff) {{
                                        val sz = f.length()
                                        if (f.delete()) {{
                                            deleted++
                                            freed += sz
                                        }}
                                    }}
                                }}
                            }}
                            result.success(mapOf("deletedCount" to deleted, "freedBytes" to freed))
                        }} catch (e: Exception) {{
                            result.success(mapOf("deletedCount" to 0, "freedBytes" to 0L))
                        }}
                    }}
                    "encrypt" -> {{
                        try {{
                            val data = call.argument<ByteArray>("data")
                            if (data == null) {{
                                result.success(null)
                                return@setMethodCallHandler
                            }}
                            val key = getOrCreateVaultSecretKey()
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.ENCRYPT_MODE, key)
                            val iv = cipher.iv
                            val cipherText = cipher.doFinal(data)
                            val out = ByteArray(iv.size + cipherText.size)
                            System.arraycopy(iv, 0, out, 0, iv.size)
                            System.arraycopy(cipherText, 0, out, iv.size, cipherText.size)
                            result.success(out)
                        }} catch (e: Exception) {{
                            result.success(null)
                        }}
                    }}
                    "decrypt" -> {{
                        try {{
                            val data = call.argument<ByteArray>("data")
                            if (data == null || data.size <= 12) {{
                                result.success(null)
                                return@setMethodCallHandler
                            }}
                            val key = getOrCreateVaultSecretKey()
                            val iv = data.copyOfRange(0, 12)
                            val cipherText = data.copyOfRange(12, data.size)
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
                            val plain = cipher.doFinal(cipherText)
                            result.success(plain)
                        }} catch (e: Exception) {{
                            result.success(null)
                        }}
                    }}
                    "getSttModelDir" -> {{
                        try {{
                            val dir = File(filesDir, "stt_models")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        }} catch (e: Exception) {{
                            result.success("")
                        }}
                    }}
                    "extractAudioToWav16k" -> {{
                        val inputPath = call.argument<String>("inputPath") ?: ""
                        if (inputPath.isBlank() || !File(inputPath).exists()) {{
                            result.success(mapOf("ok" to false, "error" to "Không tìm thấy tệp âm thanh/video đầu vào."))
                            return@setMethodCallHandler
                        }}
                        Thread {{
                            val resMap = extractMediaAudioToWav16k(inputPath)
                            mainHandler.post {{ result.success(resMap) }}
                        }}.start()
                    }}
                    "extractVideoKeyframes" -> {{
                        val inputPath = call.argument<String>("inputPath") ?: ""
                        val count = (call.argument<Int>("count") ?: 3).coerceIn(1, 5)
                        if (inputPath.isBlank() || !File(inputPath).exists()) {{
                            result.success(mapOf("ok" to false, "frames" to emptyList<ByteArray>(), "durationSec" to 0.0))
                            return@setMethodCallHandler
                        }}
                        Thread {{
                            val resMap = extractVideoKeyframesNative(inputPath, count)
                            mainHandler.post {{ result.success(resMap) }}
                        }}.start()
                    }}
                    "authenticateDeviceLock" -> {{
                        try {{
                            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                            if (km == null || !km.isKeyguardSecure) {{
                                result.success(mapOf("ok" to false, "reason" to "no_lock"))
                                return@setMethodCallHandler
                            }}
                            val title = call.argument<String>("title") ?: "Xác nhận khóa màn hình"
                            val subtitle = call.argument<String>("subtitle") ?: "Xác thực vân tay, khuôn mặt hoặc mã PIN để xóa dữ liệu tin nhắn"
                            @Suppress("DEPRECATION")
                            val intent = km.createConfirmDeviceCredentialIntent(title, subtitle)
                            if (intent == null) {{
                                result.success(mapOf("ok" to false, "reason" to "no_lock"))
                                return@setMethodCallHandler
                            }}
                            pendingLockResult?.success(mapOf("ok" to false, "reason" to "cancelled"))
                            pendingLockResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqConfirmLock)
                        }} catch (e: Exception) {{
                            result.success(mapOf("ok" to false, "reason" to "error"))
                        }}
                    }}
                    else -> result.notImplemented()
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
                    "openLockScreenPermissionSettings" -> {{
                        try {{
                            val miuiIntent = Intent("miui.intent.action.APP_PERM_EDITOR").apply {{
                                setClassName(
                                    "com.miui.securitycenter",
                                    "com.miui.permcenter.permissions.PermissionsEditorActivity"
                                )
                                putExtra("extra_pkgname", packageName)
                            }}
                            startActivity(miuiIntent)
                            result.success(true)
                        }} catch (_: Exception) {{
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
                            ZaloNotificationListenerService.ensureBound(this)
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
                "drainNativeReplyLogs" -> {{
                    result.success(ZaloNotificationListenerService.drainNativeReplyLogs(this))
                }}
                "getNotifDebugSnapshots" -> {{
                    result.success(ZaloNotificationListenerService.getDebugSnapshots())
                }}
                "clearNotifDebugSnapshots" -> {{
                    ZaloNotificationListenerService.clearDebugSnapshots()
                    result.success(true)
                }}
                "getLearnedNotifChannels" -> {{
                    result.success(ZaloNotificationListenerService.getLearnedChannels(this))
                }}
                "isNotificationsTempMuted" -> {{
                    result.success(ZaloKeepAliveService.isNotificationsTempMuted(this))
                }}
                "rebindNotificationListener" -> {{
                    try {{
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {{
                            val cn = ComponentName(this, ZaloNotificationListenerService::class.java)
                            android.service.notification.NotificationListenerService.requestRebind(cn)
                        }}
                        if (ZaloKeepAliveService.isNotificationsTempMuted(this)) {{
                            // Keep user mute state as-is, only rebind listener
                        }}
                        ZaloKeepAliveService.start(this)
                        result.success(true)
                    }} catch (_: Exception) {{
                        result.success(false)
                    }}
                }}
                "setNotificationsTempMuted" -> {{
                    val muted = call.argument<Boolean>("muted") ?: false
                    ZaloKeepAliveService.setNotificationsTempMuted(this, muted)
                    ZaloKeepAliveService.refreshNotification(this)
                    result.success(true)
                }}
                "isAccessibilityEnabled" -> {{
                    result.success(ZaloAccessibilityService.isServiceEnabled(this))
                }}
                "openAccessibilitySettings" -> {{
                    result.success(ZaloAccessibilityService.openAccessibilitySettings(this))
                }}
                "openZaloApp" -> {{
                    result.success(ZaloAccessibilityService.openZaloApp(this))
                }}
                "setAccessibilityCaptureEnabled" -> {{
                    val en = call.argument<Boolean>("enabled") ?: true
                    ZaloAccessibilityService.captureEnabled = en
                    result.success(true)
                }}
                "getAccessibilityStatus" -> {{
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
                }}
                "drainAccessibilityMessages" -> {{
                    result.success(ZaloAccessibilityService.drainCapturedMessages())
                }}
                "scanLocalZaloFiles" -> {{
                    val maxFiles = call.argument<Int>("maxFiles") ?: 120
                    Thread {{
                        val files = ZaloAccessibilityService.scanLocalZaloFiles(maxFiles)
                        mainHandler.post {{ result.success(files) }}
                    }}.start()
                }}
                "isVoiceTempMuted" -> {{
                    result.success(ZaloKeepAliveService.isVoiceTempMuted(this))
                }}
                "getQuickControlsState" -> {{
                    result.success(
                        mapOf(
                            "notifMuted" to ZaloKeepAliveService.isNotificationsTempMuted(this),
                            "voiceMuted" to ZaloKeepAliveService.isVoiceTempMuted(this),
                            "autoReplyPaused" to ZaloKeepAliveService.isAutoReplyPaused(this)
                        )
                    )
                }}
                "syncQuickControls" -> {{
                    val notifMuted = call.argument<Boolean>("notifMuted")
                    val voiceMuted = call.argument<Boolean>("voiceMuted")
                    val autoReplyPaused = call.argument<Boolean>("autoReplyPaused")
                    if (notifMuted != null) {{
                        ZaloKeepAliveService.setNotificationsTempMuted(this, notifMuted)
                    }}
                    if (voiceMuted != null) {{
                        ZaloKeepAliveService.setVoiceTempMuted(this, voiceMuted)
                    }}
                    if (autoReplyPaused != null) {{
                        ZaloKeepAliveService.setAutoReplyPaused(this, autoReplyPaused)
                    }}
                    ZaloKeepAliveService.refreshNotification(this)
                    result.success(true)
                }}
                "showAlertWithInlineButtons" -> {{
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
                }}
                "scheduleNativeAlertWithInlineButtons" -> {{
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
                }}
                "cancelNativeScheduledAlerts" -> {{
                    val baseId = call.argument<Int>("baseId") ?: 0
                    val maxSlots = call.argument<Int>("maxSlots") ?: 10
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(this, baseId, maxSlots)
                    result.success(true)
                }}
                "getNativeMutedSigs" -> {{
                    result.success(ZaloKeepAliveService.getMutedMessageSigs(this))
                }}
                "setNativeMessageMuted" -> {{
                    val sig = call.argument<String>("sig") ?: ""
                    val muted = call.argument<Boolean>("muted") ?: true
                    if (sig.isNotBlank()) {{
                        if (muted) {{
                            ZaloKeepAliveService.addMutedMessageSig(this, sig)
                        }} else {{
                            ZaloKeepAliveService.removeMutedMessageSig(this, sig)
                        }}
                    }}
                    result.success(true)
                }}
                "consumePendingAlertActions" -> {{
                    result.success(ZaloKeepAliveService.consumePendingAlertActions(this))
                }}
                "consumePendingOpenTarget" -> {{
                    val t = pendingOpenTarget
                    pendingOpenTarget = null
                    result.success(t)
                }}
                "speakTts" -> {{
                    if (ZaloKeepAliveService.isNotificationsTempMuted(this) ||
                        ZaloKeepAliveService.isVoiceTempMuted(this)
                    ) {{
                        result.success(true)
                    }} else {{
                        val text = call.argument<String>("text") ?: ""
                        val volume = (call.argument<Double>("volume") ?: 1.0).toFloat()
                        val speechRate = (call.argument<Double>("speechRate") ?: 0.48).toFloat()
                        val stream = call.argument<String>("stream") ?: "alarm"
                        val boostDb = call.argument<Int>("boostDb") ?: 10
                        val maxStreamVol = call.argument<Boolean>("maxStreamVolume") ?: true
                        speakViaNativeTts(text, volume, speechRate, stream, boostDb, maxStreamVol)
                        result.success(true)
                    }}
                }}
                "stopTts" -> {{
                    pendingTtsSpeak = null
                    mainHandler.post {{ clearTtsQueueAndStop() }}
                    result.success(true)
                }}
                "showSimulatedBubble" -> {{
                    val targetName = call.argument<String>("targetName") ?: ""
                    val incomingSummary = call.argument<String>("incomingSummary") ?: ""
                    val replyText = call.argument<String>("replyText") ?: ""
                    val usedApiName = call.argument<String>("usedApiName") ?: "Zalo Web"
                    val isGroup = call.argument<Boolean>("isGroup") ?: false
                    if (targetName.isNotBlank() && replyText.isNotBlank()) {{
                        ZaloNotificationListenerService.showSimulatedBubbleNotification(
                            this,
                            targetName,
                            incomingSummary,
                            replyText,
                            usedApiName,
                            isGroup
                        )
                        result.success(true)
                    }} else {{
                        result.success(false)
                    }}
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
        if (requestCode == reqSaveBackup) {{
            val pending = pendingBackupResult
            val bytes = pendingBackupBytes
            pendingBackupResult = null
            pendingBackupBytes = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null || bytes == null) {{
                pending?.success(null)
                return
            }}
            try {{
                contentResolver.openOutputStream(uri)?.use {{ out ->
                    out.write(bytes)
                    out.flush()
                }}
                val savedName = resolveDisplayName(uri) ?: "backup.json"
                pending?.success(savedName)
            }} catch (e: Exception) {{
                pending?.error("WRITE_ERR", e.message, null)
            }}
            return
        }}
        if (requestCode == reqPickMedia) {{
            val pending = pendingPickMediaResult
            pendingPickMediaResult = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {{
                pending?.success(null)
                return
            }}
            Thread {{
                try {{
                    val name = resolveDisplayName(uri) ?: "media_file"
                    val ext = name.substringAfterLast('.', "bin").lowercase()
                        .replace(Regex("[^a-z0-9]"), "").ifEmpty {{ "bin" }}
                    val outFile = File(cacheDir, "stt_pick_${{System.currentTimeMillis()}}.$ext")
                    contentResolver.openInputStream(uri)?.use {{ inp ->
                        FileOutputStream(outFile).use {{ out -> inp.copyTo(out) }}
                    }}
                    mainHandler.post {{
                        if (outFile.exists() && outFile.length() > 0) {{
                            pending?.success(mapOf("name" to name, "path" to outFile.absolutePath))
                        }} else {{
                            pending?.success(null)
                        }}
                    }}
                }} catch (e: Exception) {{
                    mainHandler.post {{ pending?.success(null) }}
                }}
            }}.start()
            return
        }}
        if (requestCode == reqConfirmLock) {{
            val pending = pendingLockResult
            pendingLockResult = null
            if (resultCode == Activity.RESULT_OK) {{
                pending?.success(mapOf("ok" to true, "reason" to "verified"))
            }} else {{
                pending?.success(mapOf("ok" to false, "reason" to "cancelled"))
            }}
            return
        }}
        super.onActivityResult(requestCode, resultCode, data)
    }}

    private fun extractMediaAudioToWav16k(inputPath: String): Map<String, Any> {{
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {{
            extractor.setDataSource(inputPath)
            var audioTrackIdx = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {{
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {{
                    audioTrackIdx = i
                    format = f
                    break
                }}
            }}
            if (audioTrackIdx < 0 || format == null) {{
                return mapOf("ok" to false, "error" to "Tệp không chứa rãnh âm thanh (audio track).")
            }}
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

            while (!sawOutputEos && writtenMonoSamples < maxMonoSamples) {{
                if (!sawInputEos) {{
                    val inIdx = codec.dequeueInputBuffer(10000L)
                    if (inIdx >= 0) {{
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {{
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {{
                                codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEos = true
                            }} else {{
                                codec.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                                extractor.advance()
                            }}
                        }}
                    }}
                }}
                val outIdx = codec.dequeueOutputBuffer(bufInfo, 10000L)
                if (outIdx >= 0) {{
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && bufInfo.size > 0) {{
                        outBuf.position(bufInfo.offset)
                        outBuf.limit(bufInfo.offset + bufInfo.size)
                        val chunk = ByteArray(bufInfo.size)
                        outBuf.get(chunk)
                        val shortCount = chunk.size / 2
                        val frameCount = if (srcChannels > 0) shortCount / srcChannels else shortCount
                        if (frameCount > 0) {{
                            val bb = ByteBuffer.wrap(chunk).order(ByteOrder.LITTLE_ENDIAN)
                            val monoSrc = ShortArray(frameCount)
                            for (fi in 0 until frameCount) {{
                                var acc = 0
                                for (ch in 0 until srcChannels) {{
                                    acc += bb.short.toInt()
                                }}
                                monoSrc[fi] = (acc / srcChannels.coerceAtLeast(1)).coerceIn(-32768, 32767).toShort()
                            }}
                            if (srcSampleRate == targetRate) {{
                                val outB = ByteBuffer.allocate(frameCount * 2).order(ByteOrder.LITTLE_ENDIAN)
                                for (s in monoSrc) outB.putShort(s)
                                monoPcmOut.write(outB.array())
                                writtenMonoSamples += frameCount
                            }} else {{
                                val ratio = srcSampleRate.toDouble() / targetRate.toDouble()
                                val dstCount = (frameCount / ratio).toInt().coerceAtLeast(1)
                                val outB = ByteBuffer.allocate(dstCount * 2).order(ByteOrder.LITTLE_ENDIAN)
                                for (di in 0 until dstCount) {{
                                    val srcPos = di * ratio
                                    val i0 = srcPos.toInt().coerceIn(0, frameCount - 1)
                                    val i1 = (i0 + 1).coerceIn(0, frameCount - 1)
                                    val frac = srcPos - i0
                                    val v = monoSrc[i0] * (1.0 - frac) + monoSrc[i1] * frac
                                    outB.putShort(v.toInt().coerceIn(-32768, 32767).toShort())
                                }}
                                monoPcmOut.write(outB.array())
                                writtenMonoSamples += dstCount
                            }}
                        }}
                    }}
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((bufInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {{
                        sawOutputEos = true
                    }}
                }} else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {{
                    val newFmt = codec.outputFormat
                    if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {{
                        srcSampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }}
                    if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {{
                        srcChannels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }}
                }}
            }}

            val pcmBytes = monoPcmOut.toByteArray()
            if (pcmBytes.isEmpty()) {{
                return mapOf("ok" to false, "error" to "Không giải mã được dữ liệu âm thanh từ tệp này.")
            }}
            val wavFile = File(cacheDir, "stt_16k_${{System.currentTimeMillis()}}.wav")
            FileOutputStream(wavFile).use {{ fos ->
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
            }}
            val durSec = writtenMonoSamples.toDouble() / targetRate.toDouble()
            return mapOf("ok" to true, "wavPath" to wavFile.absolutePath, "durationSec" to durSec)
        }} catch (e: Exception) {{
            return mapOf("ok" to false, "error" to "Lỗi tách âm thanh MediaCodec: ${{e.message ?: e.javaClass.simpleName}}")
        }} finally {{
            try {{ codec?.stop() }} catch (_: Exception) {{}}
            try {{ codec?.release() }} catch (_: Exception) {{}}
            try {{ extractor.release() }} catch (_: Exception) {{}}
        }}
    }}

    private fun extractVideoKeyframesNative(inputPath: String, count: Int): Map<String, Any> {{
        val retriever = MediaMetadataRetriever()
        try {{
            retriever.setDataSource(inputPath)
            val durMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val durSec = durMs / 1000.0
            val fractions = when (count) {{
                1 -> listOf(0.3)
                2 -> listOf(0.25, 0.75)
                4 -> listOf(0.12, 0.38, 0.65, 0.88)
                5 -> listOf(0.10, 0.30, 0.50, 0.70, 0.90)
                else -> listOf(0.15, 0.50, 0.85)
            }}
            val frames = mutableListOf<ByteArray>()
            for (frac in fractions) {{
                val timeUs = if (durMs > 0L) (durMs * 1000L * frac).toLong() else 0L
                val rawBmp = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: retriever.getFrameAtTime(timeUs)
                    ?: continue
                val maxW = 720
                val bmp = if (rawBmp.width > maxW) {{
                    val nh = (rawBmp.height * maxW / rawBmp.width.coerceAtLeast(1)).coerceAtLeast(1)
                    val scaled = Bitmap.createScaledBitmap(rawBmp, maxW, nh, true)
                    if (scaled !== rawBmp) rawBmp.recycle()
                    scaled
                }} else {{
                    rawBmp
                }}
                val baos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 76, baos)
                bmp.recycle()
                val bytes = baos.toByteArray()
                if (bytes.isNotEmpty()) frames.add(bytes)
            }}
            return mapOf("ok" to frames.isNotEmpty(), "frames" to frames, "durationSec" to durSec)
        }} catch (e: Exception) {{
            return mapOf("ok" to false, "frames" to emptyList<ByteArray>(), "durationSec" to 0.0)
        }} finally {{
            try {{ retriever.release() }} catch (_: Exception) {{}}
        }}
    }}

    private fun getOrCreateVaultSecretKey(): SecretKey {{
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
    "$VI_TTS_LB(các\\\\s+lớp|lớp|khối|phòng|tổ|nhóm|chi\\\\s+đội)(\\\\s+(?:\\\\d{{1,2}}\\\\s*[A-ZĐ](?:\\\\s*\\\\d{{1,2}})?|\\\\d{{1,2}}[a-zđ]\\\\d{{0,2}})(?:(?:\\\\s*[,/&\\\\-]\\\\s*|\\\\s+và\\\\s+|\\\\s+)(?:\\\\d{{1,2}}\\\\s*[A-ZĐ](?:\\\\s*\\\\d{{1,2}})?|\\\\d{{1,2}}[a-zđ]\\\\d{{0,2}}))*)$VI_TTS_LA",
    RegexOption.IGNORE_CASE
)
private val VI_TTS_INNER_CLASS_TOKEN_RE = Regex(
    "(\\\\d{{1,2}})(?:\\\\s*([A-ZĐ])|([a-zđ]))(?:\\\\s*(\\\\d{{1,2}}))?$VI_TTS_LA"
)
private val VI_TTS_TIME_HHMM_RE = Regex(
    "$VI_TTS_LB([01]?\\\\d|2[0-3])[hH]([0-5]\\\\d)$VI_TTS_LA"
)
private val VI_TTS_TIME_HH_RE = Regex(
    "$VI_TTS_LB([01]?\\\\d|2[0-3])h$VI_TTS_LA"
)
private val VI_TTS_TIME_MM_RE = Regex(
    "$VI_TTS_LB(\\\\d{{1,3}})p$VI_TTS_LA"
)
private val VI_TTS_STANDALONE_CLASS_RE = Regex(
    "$VI_TTS_LB(1[0-2]|[1-9])([A-Za-zĐđ])(\\\\d{{1,2}})?$VI_TTS_LA"
)
private val VI_TTS_LABEL_LETTER_RE = Regex(
    "$VI_TTS_LB(lớp|khối|phòng|tổ|nhóm|khu|dãy|bảng|phần|mục|câu|loại|hạng|mức|bậc|nhà)\\\\s+([A-ZĐ])$VI_TTS_LA",
    RegexOption.IGNORE_CASE
)
private val VI_TTS_DC_SLASH_RE = Regex("$VI_TTS_LB[Đđ]/[Cc]$VI_TTS_LA")
private val VI_TTS_ABBREV_RULES = listOf(
    Regex("${{VI_TTS_LB}}gvcn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo viên chủ nhiệm",
    Regex("${{VI_TTS_LB}}cbgvnv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "cán bộ giáo viên nhân viên",
    Regex("${{VI_TTS_LB}}cbgv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "cán bộ giáo viên",
    Regex("${{VI_TTS_LB}}gv$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo viên",
    Regex("${{VI_TTS_LB}}bgh$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ban giám hiệu",
    Regex("${{VI_TTS_LB}}pht$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phó hiệu trưởng",
    Regex("${{VI_TTS_LB}}ht$VI_TTS_LA", RegexOption.IGNORE_CASE) to "hiệu trưởng",
    Regex("${{VI_TTS_LB}}phhs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phụ huynh học sinh",
    Regex("${{VI_TTS_LB}}hs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học sinh",
    Regex("${{VI_TTS_LB}}ph$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phụ huynh",
    Regex("${{VI_TTS_LB}}thcs$VI_TTS_LA", RegexOption.IGNORE_CASE) to "trung học cơ sở",
    Regex("${{VI_TTS_LB}}thpt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "trung học phổ thông",
    Regex("${{VI_TTS_LB}}pgdđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phòng giáo dục và đào tạo",
    Regex("${{VI_TTS_LB}}pgd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "phòng giáo dục",
    Regex("${{VI_TTS_LB}}sgdđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sở giáo dục và đào tạo",
    Regex("${{VI_TTS_LB}}sgd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sở giáo dục",
    Regex("${{VI_TTS_LB}}ubnd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ủy ban nhân dân",
    Regex("${{VI_TTS_LB}}tcm$VI_TTS_LA", RegexOption.IGNORE_CASE) to "tổ chuyên môn",
    Regex("${{VI_TTS_LB}}tpt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "tổng phụ trách",
    Regex("${{VI_TTS_LB}}bch$VI_TTS_LA", RegexOption.IGNORE_CASE) to "ban chấp hành",
    Regex("${{VI_TTS_LB}}đtn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "đoàn thanh niên",
    Regex("${{VI_TTS_LB}}sđb$VI_TTS_LA", RegexOption.IGNORE_CASE) to "sổ đầu bài",
    Regex("${{VI_TTS_LB}}lbg$VI_TTS_LA", RegexOption.IGNORE_CASE) to "lịch báo giảng",
    Regex("${{VI_TTS_LB}}tkb$VI_TTS_LA", RegexOption.IGNORE_CASE) to "thời khóa biểu",
    Regex("${{VI_TTS_LB}}sđt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "số điện thoại",
    Regex("${{VI_TTS_LB}}sdt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "số điện thoại",
    Regex("${{VI_TTS_LB}}khtn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "khoa học tự nhiên",
    Regex("${{VI_TTS_LB}}khxh$VI_TTS_LA", RegexOption.IGNORE_CASE) to "khoa học xã hội",
    Regex("${{VI_TTS_LB}}cntt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "công nghệ thông tin",
    Regex("${{VI_TTS_LB}}gdcd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo dục công dân",
    Regex("${{VI_TTS_LB}}gdtc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "giáo dục thể chất",
    Regex("${{VI_TTS_LB}}hk1$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 1",
    Regex("${{VI_TTS_LB}}hki$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 1",
    Regex("${{VI_TTS_LB}}hk2$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 2",
    Regex("${{VI_TTS_LB}}hkii$VI_TTS_LA", RegexOption.IGNORE_CASE) to "học kỳ 2",
    Regex("${{VI_TTS_LB}}cccd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "căn cước công dân",
    Regex("${{VI_TTS_LB}}cmnd$VI_TTS_LA", RegexOption.IGNORE_CASE) to "chứng minh nhân dân",
    Regex("${{VI_TTS_LB}}ko$VI_TTS_LA", RegexOption.IGNORE_CASE) to "không",
    Regex("${{VI_TTS_LB}}đc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "được",
    Regex("${{VI_TTS_LB}}dc$VI_TTS_LA", RegexOption.IGNORE_CASE) to "được",
    Regex("${{VI_TTS_LB}}mn$VI_TTS_LA", RegexOption.IGNORE_CASE) to "mọi người",
    Regex("${{VI_TTS_LB}}đt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "điện thoại",
    Regex("${{VI_TTS_LB}}dt$VI_TTS_LA", RegexOption.IGNORE_CASE) to "điện thoại"
)

private fun formatViClassCode(grade: String, letter: String, sub: String): String {{
    val vi = VI_TTS_LETTER_MAP[letter.lowercase()] ?: letter.lowercase()
    return if (sub.isNotEmpty()) "$grade $vi $sub" else "$grade $vi"
}}

internal fun normalizeVietnameseForTts(raw: String): String {{
    var s = raw.trim()
    if (s.isEmpty()) return ""
    s = VI_TTS_CONTEXT_CLASS_LIST_RE.replace(s) {{ m ->
        val prefix = m.groupValues[1]
        val listPart = m.groupValues[2]
        val converted = VI_TTS_INNER_CLASS_TOKEN_RE.replace(listPart) {{ tm ->
            val grade = tm.groupValues[1]
            val letter = tm.groupValues[2].ifEmpty {{ tm.groupValues[3] }}
            val sub = tm.groupValues[4]
            if (grade.isEmpty() || letter.isEmpty()) tm.value else formatViClassCode(grade, letter, sub)
        }}
        "$prefix$converted"
    }}
    s = VI_TTS_TIME_HHMM_RE.replace(s) {{ m ->
        val hh = m.groupValues[1]
        val mm = m.groupValues[2]
        if (mm == "00") "$hh giờ" else "$hh giờ $mm"
    }}
    s = VI_TTS_TIME_HH_RE.replace(s) {{ m -> "${{m.groupValues[1]}} giờ" }}
    s = VI_TTS_TIME_MM_RE.replace(s) {{ m -> "${{m.groupValues[1]}} phút" }}
    s = VI_TTS_STANDALONE_CLASS_RE.replace(s) {{ m ->
        val grade = m.groupValues[1]
        val letter = m.groupValues[2]
        val sub = m.groupValues[3]
        val lower = letter.lowercase()
        val hasSub = sub.isNotEmpty()
        val shouldConvert = VI_TTS_ALWAYS_SAFE_LETTERS.contains(lower) ||
            VI_TTS_UPPER_SAFE_LETTERS.contains(letter) ||
            (hasSub && (VI_TTS_UPPER_WITH_SUB_LETTERS.contains(letter) || lower == "d"))
        if (!shouldConvert) m.value else formatViClassCode(grade, letter, sub)
    }}
    s = VI_TTS_LABEL_LETTER_RE.replace(s) {{ m ->
        val label = m.groupValues[1]
        val letter = m.groupValues[2]
        if (letter.isEmpty() || letter != letter.uppercase()) {{
            m.value
        }} else {{
            val vi = VI_TTS_LETTER_MAP[letter.lowercase()] ?: letter.lowercase()
            "$label $vi"
        }}
    }}
    s = VI_TTS_DC_SLASH_RE.replace(s, "đồng chí")
    for ((re, rep) in VI_TTS_ABBREV_RULES) {{
        s = re.replace(s, rep)
    }}
    return s.replace(Regex("\\\\s+"), " ").trim()
}}
"""
    target.write_text(kt_code, encoding="utf-8")
    print(f"[OK] Patched {target} with file_picker + permissions + zalo_notif MethodChannels")

    # Generate ZaloNotificationListenerService.kt (Full Native Background / Lock-Screen AI Auto-Reply + TTS Engine)
    listener_kt = f"""package {pkg_name}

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

class ZaloNotificationListenerService : NotificationListenerService() {{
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

    companion object {{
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

        private fun stripCountSuffix(raw: String): String {{
            return raw.trim()
                .replace(Regex("[ \\t]*[(][0-9]+[^)]*[)][ \\t]*$"), "")
                .replace(Regex("[ \\t]*•[ \\t]*[0-9]+[ \\t]+tin.*$", RegexOption.IGNORE_CASE), "")
                .trim()
        }}

        private fun normalizeTitle(raw: String): String =
            stripCountSuffix(raw).lowercase().replace(Regex("[ \\t\\n\\r]+"), " ")

        private val debugSnapshots = java.util.Collections.synchronizedList(mutableListOf<Map<String, Any>>())

        fun getDebugSnapshots(): List<Map<String, Any>> {{
            synchronized(debugSnapshots) {{
                return debugSnapshots.map {{ HashMap(it) }}
            }}
        }}

        fun clearDebugSnapshots() {{
            synchronized(debugSnapshots) {{
                debugSnapshots.clear()
            }}
        }}

        private const val LEARNED_CH_PREFS = "zalo_learned_msg_channels_v1"
        private const val LEARNED_CH_KEY = "channels"
        private val learnedMsgChannels = java.util.Collections.synchronizedSet(mutableSetOf<String>())
        @Volatile
        private var learnedChannelsLoaded = false

        private fun ensureLearnedChannelsLoaded(context: Context) {{
            if (learnedChannelsLoaded) return
            synchronized(learnedMsgChannels) {{
                if (learnedChannelsLoaded) return
                try {{
                    val sp = context.getSharedPreferences(LEARNED_CH_PREFS, Context.MODE_PRIVATE)
                    val saved = sp.getStringSet(LEARNED_CH_KEY, emptySet()) ?: emptySet()
                    learnedMsgChannels.addAll(saved.filter {{ it.isNotBlank() }})
                }} catch (_: Exception) {{}}
                learnedChannelsLoaded = true
            }}
        }}

        private fun learnMessageChannel(context: Context, channelId: String) {{
            val clean = channelId.trim()
            if (clean.isEmpty()) return
            ensureLearnedChannelsLoaded(context)
            var added = false
            synchronized(learnedMsgChannels) {{
                if (learnedMsgChannels.add(clean)) {{
                    added = true
                }}
            }}
            if (added) {{
                try {{
                    val sp = context.getSharedPreferences(LEARNED_CH_PREFS, Context.MODE_PRIVATE)
                    val copy = synchronized(learnedMsgChannels) {{ HashSet(learnedMsgChannels) }}
                    sp.edit().putStringSet(LEARNED_CH_KEY, copy).apply()
                }} catch (_: Exception) {{}}
            }}
        }}

        fun getLearnedChannels(context: Context): List<String> {{
            ensureLearnedChannelsLoaded(context)
            synchronized(learnedMsgChannels) {{
                return learnedMsgChannels.sorted()
            }}
        }}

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
        ) {{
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
            synchronized(debugSnapshots) {{
                debugSnapshots.add(0, snap)
                while (debugSnapshots.size > 25) {{
                    debugSnapshots.removeAt(debugSnapshots.size - 1)
                }}
            }}
        }}

        private fun isBlockedNonMessageChannelOrCategory(notification: Notification): String? {{
            val cat = (notification.category ?: "").lowercase()
            if (cat in setOf("call", "progress", "service", "status", "promo", "recommendation", "transport", "alarm", "sys")) {{
                return "blocked_category:$cat"
            }}
            val ch = if (Build.VERSION.SDK_INT >= 26) (notification.channelId ?: "").lowercase() else ""
            if (ch.isNotEmpty()) {{
                val badTokens = listOf("call", "voip", "ring", "download", "upload", "sync", "backup", "birthday", "feed", "diary", "promo", "service", "foreground", "media_player")
                for (tok in badTokens) {{
                    if (ch.contains(tok)) return "blocked_channel:$ch"
                }}
            }}
            return null
        }}

        private fun isNoiseLine(raw: String): Boolean {{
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
            for (n in noiseExactOrSub) {{
                if (low.contains(n)) return true
            }}
            if (Regex("^[0-9]+[ \\t]+tin nhắn mới").containsMatchIn(low)) return true
            if (Regex("^bạn có[ \\t]+[0-9]+[ \\t]+tin nhắn").containsMatchIn(low)) return true
            if (Regex("^có[ \\t]+[0-9]+[ \\t]+tin nhắn").containsMatchIn(low)) return true
            return false
        }}

        fun ensureBound(context: Context) {{
            if (activeInstance != null) return
            try {{
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    "enabled_notification_listeners"
                )?.contains(context.packageName) == true
                if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {{
                    requestRebind(
                        ComponentName(context, ZaloNotificationListenerService::class.java)
                    )
                }}
            }} catch (_: Exception) {{}}
        }}

        fun acquireShortWakeLock(context: Context, durationMs: Long = 30000L) {{
            try {{
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
                val wl = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "ZaloToolsDNT:LockScreenReply"
                )
                wl.setReferenceCounted(false)
                wl.acquire(durationMs)
            }} catch (_: Exception) {{}}
        }}

        fun sendQuickReply(context: Context, key: String, title: String, replyText: String): Boolean {{
            val cleanText = replyText.trim()
            if (cleanText.isEmpty()) return false
            val now = System.currentTimeMillis()
            var cached = if (key.isNotEmpty()) replyByKey[key] else null
            if (cached != null && now - cached.timestamp > REPLY_TTL_MS) {{
                cached = null
            }}
            if (cached == null && title.isNotEmpty()) {{
                val norm = normalizeTitle(title)
                val byTitle = replyByTitle[norm]
                if (byTitle != null && now - byTitle.timestamp <= REPLY_TTL_MS) {{
                    cached = byTitle
                }} else if (norm.length >= 2) {{
                    for ((k, v) in replyByTitle.entries) {{
                        if (now - v.timestamp <= REPLY_TTL_MS && (k == norm || k.startsWith("$norm (") || k.endsWith("@ $norm"))) {{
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
                if (title.isNotEmpty()) {{
                    selfEchoCache["${{normalizeTitle(title)}}|${{cleanText.lowercase()}}"] = now
                }}
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        private const val AUTO_REPLY_CHANNEL_ID = "zalo_dnt_auto_reply_v1"
        private const val SIMULATED_BUBBLE_CHANNEL_ID = "zalo_dnt_bubble_v2"
        private val cachedZaloIntents = ConcurrentHashMap<String, PendingIntent>()

        fun cacheZaloContentIntent(targetName: String, pi: PendingIntent?) {{
            val k = targetName.trim().lowercase()
            if (k.isNotEmpty() && pi != null) {{
                cachedZaloIntents[k] = pi
            }}
        }}

        fun openZaloConversation(context: Context, targetName: String): Boolean {{
            val k = targetName.trim().lowercase()
            val cached = cachedZaloIntents[k]
            if (cached != null) {{
                try {{
                    cached.send()
                    return true
                }} catch (_: Exception) {{}}
            }}
            return try {{
                val launch = context.packageManager.getLaunchIntentForPackage("com.zing.zalo")
                if (launch != null) {{
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    context.startActivity(launch)
                    true
                }} else {{
                    false
                }}
            }} catch (_: Exception) {{
                false
            }}
        }}

        private fun conversationNotificationId(targetName: String): Int {{
            val key = targetName.trim().lowercase()
            var h = 0
            for (ch in key) {{
                h = ((h * 31) + ch.code) and 0x7fffffff
            }}
            return 700000 + (h % 20000)
        }}

        private fun showAutoReplyNotification(
            context: Context,
            targetName: String,
            incomingSummary: String,
            replyText: String,
            usedApiName: String
        ) {{
            showSimulatedBubbleNotification(
                context = context,
                targetName = targetName,
                incomingSummary = incomingSummary,
                replyText = replyText,
                usedApiName = usedApiName,
                isGroup = false
            )
        }}

        fun showSimulatedBubbleNotification(
            context: Context,
            targetName: String,
            incomingSummary: String,
            replyText: String,
            usedApiName: String,
            isGroup: Boolean = false
        ) {{
            if (ZaloKeepAliveService.isNotificationsTempMuted(context)) return
            try {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(SIMULATED_BUBBLE_CHANNEL_ID) == null) {{
                    val ch = NotificationChannel(
                        SIMULATED_BUBBLE_CHANNEL_ID,
                        "Bóng chat Zalo giả lập (AI)",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {{
                        description = "Hiện bóng chat & thông báo sau khi AI đọc và trả lời xong tin nhắn Zalo"
                        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
                            setAllowBubbles(true)
                        }}
                    }}
                    nm.createNotificationChannel(ch)
                }}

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

                val bubbleIntent = Intent(context, ZaloBubbleActivity::class.java).apply {{
                    action = Intent.ACTION_VIEW
                    putExtra("targetName", targetName)
                    putExtra("incomingSummary", incomingSummary)
                    putExtra("replyText", replyText)
                    putExtra("usedApiName", usedApiName)
                    putExtra("isGroup", isGroup)
                }}
                val bubbleFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {{
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                }} else {{
                    PendingIntent.FLAG_UPDATE_CURRENT
                }}
                val bubblePi = PendingIntent.getActivity(context, convId, bubbleIntent, bubbleFlags)

                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                }} else {{
                    PendingIntent.FLAG_UPDATE_CURRENT
                }}

                val shortcut = ShortcutInfoCompat.Builder(context, shortcutId)
                    .setShortLabel(targetName)
                    .setLongLabel("Zalo • $targetName")
                    .setIcon(icon)
                    .setPerson(senderPerson)
                    .setLongLived(true)
                    .setIntent(bubbleIntent)
                    .build()
                try {{
                    ShortcutManagerCompat.pushDynamicShortcut(context, shortcut)
                }} catch (_: Exception) {{}}

                val bubbleData = NotificationCompat.BubbleMetadata.Builder(bubblePi, icon)
                    .setDesiredHeight(420)
                    .setAutoExpandBubble(false)
                    .setSuppressNotification(false)
                    .build()

                val nowMs = System.currentTimeMillis()
                val msgStyle = NotificationCompat.MessagingStyle(mePerson)
                msgStyle.setGroupConversation(isGroup)
                if (isGroup) msgStyle.setConversationTitle(targetName)
                if (incomingSummary.isNotBlank()) {{
                    msgStyle.addMessage(incomingSummary, nowMs - 1000L, senderPerson)
                }}
                msgStyle.addMessage("🤖 $replyText", nowMs, mePerson)

                val cachedZaloPi = cachedZaloIntents[targetName.trim().lowercase()]
                val openZaloPi = cachedZaloPi ?: run {{
                    val zaloLaunch = context.packageManager.getLaunchIntentForPackage("com.zing.zalo")
                        ?: Intent(context, ZaloBubbleActivity::class.java).apply {{
                            putExtra("targetName", targetName)
                            putExtra("incomingSummary", incomingSummary)
                            putExtra("replyText", replyText)
                            putExtra("autoOpenZalo", true)
                        }}
                    PendingIntent.getActivity(context, convId + 50000, zaloLaunch, piFlags)
                }}

                val muteIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ZaloKeepAliveService.ACTION_TOGGLE_MUTE_NOTIF
                }}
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
            }} catch (_: Exception) {{}}
        }}

        private fun appendNativeLog(
            context: Context,
            isError: Boolean,
            targetName: String,
            title: String,
            content: String,
            triggerSummary: String,
            usedApiName: String
        ) {{
            synchronized(logLock) {{
                try {{
                    val prefs = context.getSharedPreferences(NATIVE_LOG_PREFS, Context.MODE_PRIVATE)
                    val existing = prefs.getString(NATIVE_LOG_KEY, "[]") ?: "[]"
                    val arr = try {{ JSONArray(existing) }} catch (_: Exception) {{ JSONArray() }}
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
                    for (i in start until arr.length()) {{
                        trimmed.put(arr.get(i))
                    }}
                    prefs.edit().putString(NATIVE_LOG_KEY, trimmed.toString()).apply()
                }} catch (_: Exception) {{}}
            }}
        }}

        fun drainNativeReplyLogs(context: Context): List<Map<String, Any>> {{
            val out = mutableListOf<Map<String, Any>>()
            synchronized(logLock) {{
                try {{
                    val prefs = context.getSharedPreferences(NATIVE_LOG_PREFS, Context.MODE_PRIVATE)
                    val raw = prefs.getString(NATIVE_LOG_KEY, "[]") ?: "[]"
                    prefs.edit().remove(NATIVE_LOG_KEY).apply()
                    val arr = JSONArray(raw)
                    for (i in 0 until arr.length()) {{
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
                    }}
                }} catch (_: Exception) {{}}
            }}
            return out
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

    private var tts: TextToSpeech? = null
    @Volatile
    private var ttsReady = false

    override fun onListenerConnected() {{
        super.onListenerConnected()
        activeInstance = this
        initTtsIfNeeded()
    }}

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

    override fun onListenerDisconnected() {{
        super.onListenerDisconnected()
        if (activeInstance === this) activeInstance = null
        bgTtsHandler.post {{
            bgTtsQueue.clear()
            bgTtsWatchdog?.let {{ bgTtsHandler.removeCallbacks(it) }}
            bgTtsWatchdog = null
            isBgSpeaking = false
            bgCurrentText = ""
            cleanupBgPlayback()
        }}
        try {{
            tts?.stop()
            tts?.shutdown()
        }} catch (_: Exception) {{}}
        tts = null
        ttsReady = false
    }}

    private fun initTtsIfNeeded() {{
        if (tts != null) return
        try {{
            tts = TextToSpeech(applicationContext) {{ status ->
                if (status == TextToSpeech.SUCCESS) {{
                    try {{
                        tts?.language = Locale("vi", "VN")
                        ttsReady = true
                        bgTtsHandler.post {{ playNextBgTts() }}
                    }} catch (_: Exception) {{}}
                }}
            }}
        }} catch (_: Exception) {{}}
    }}

    private var bgMediaPlayer: MediaPlayer? = null
    private var bgLoudness: LoudnessEnhancer? = null
    private var bgFocusReq: AudioFocusRequest? = null
    private var bgSavedStreamType: Int? = null
    private var bgSavedStreamVol: Int? = null
    private var bgWavFile: File? = null

    private fun cleanupBgPlayback() {{
        try {{ bgLoudness?.enabled = false }} catch (_: Exception) {{}}
        try {{ bgLoudness?.release() }} catch (_: Exception) {{}}
        bgLoudness = null
        try {{ bgMediaPlayer?.stop() }} catch (_: Exception) {{}}
        try {{ bgMediaPlayer?.release() }} catch (_: Exception) {{}}
        bgMediaPlayer = null
        try {{ bgWavFile?.delete() }} catch (_: Exception) {{}}
        bgWavFile = null
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val sType = bgSavedStreamType
        val sVol = bgSavedStreamVol
        bgSavedStreamType = null
        bgSavedStreamVol = null
        if (am != null && sType != null && sVol != null) {{
            try {{ am.setStreamVolume(sType, sVol, 0) }} catch (_: Exception) {{}}
        }}
        if (am != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            bgFocusReq?.let {{ req ->
                try {{ am.abandonAudioFocusRequest(req) }} catch (_: Exception) {{}}
            }}
            bgFocusReq = null
        }}
    }}

    private fun finishBgTtsAndAdvance() {{
        bgTtsWatchdog?.let {{ bgTtsHandler.removeCallbacks(it) }}
        bgTtsWatchdog = null
        cleanupBgPlayback()
        isBgSpeaking = false
        bgCurrentText = ""
        if (bgTtsQueue.isNotEmpty()) {{
            bgTtsHandler.postDelayed({{ playNextBgTts() }}, 400L)
        }}
    }}

    private fun speakNative(
        text: String,
        volume: Float,
        streamName: String = "alarm",
        speechRate: Float = 0.48f,
        boostDb: Int = 10,
        maxStreamVolume: Boolean = true
    ) {{
        val clean = normalizeVietnameseForTts(text)
        if (clean.isEmpty()) return
        // Prefer MainActivity's unified FIFO TTS queue when alive and bg queue is idle
        // so incoming message TTS and "Đã trả lời..." TTS strictly play sequentially.
        if (!isBgSpeaking && bgTtsQueue.isEmpty() && MainActivity.enqueueTtsFromNative(
                clean, volume, speechRate, streamName, boostDb, maxStreamVolume
            )
        ) {{
            return
        }}
        bgTtsHandler.post {{
            if (clean == bgCurrentText || bgTtsQueue.peekLast()?.text == clean) {{
                return@post
            }}
            while (bgTtsQueue.size >= 6) {{
                bgTtsQueue.pollFirst()
            }}
            bgTtsQueue.addLast(
                BgTtsItem(clean, volume, streamName, speechRate, boostDb, maxStreamVolume)
            )
            initTtsIfNeeded()
            if (ttsReady && !isBgSpeaking) {{
                playNextBgTts()
            }}
        }}
    }}

    private fun playNextBgTts() {{
        if (isBgSpeaking) return
        val item = bgTtsQueue.pollFirst() ?: return
        val ttsEngine = tts
        if (ttsEngine == null || !ttsReady) {{
            bgTtsQueue.addFirst(item)
            return
        }}
        isBgSpeaking = true
        bgCurrentText = item.text
        val wd = Runnable {{
            if (isBgSpeaking) {{
                finishBgTtsAndAdvance()
            }}
        }}
        bgTtsWatchdog?.let {{ bgTtsHandler.removeCallbacks(it) }}
        bgTtsWatchdog = wd
        bgTtsHandler.postDelayed(wd, 45000L)

        try {{
            cleanupBgPlayback()
            val (usage, streamType) = when (item.streamName.lowercase()) {{
                "media", "music" -> Pair(AudioAttributes.USAGE_MEDIA, AudioManager.STREAM_MUSIC)
                "notification", "ring" -> Pair(AudioAttributes.USAGE_NOTIFICATION, AudioManager.STREAM_NOTIFICATION)
                else -> Pair(AudioAttributes.USAGE_ALARM, AudioManager.STREAM_ALARM)
            }}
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

            val fallback = {{
                val fbId = "zalo_bg_fb_${{System.currentTimeMillis()}}"
                try {{
                    ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                        override fun onStart(utteranceId: String?) {{}}
                        override fun onDone(utteranceId: String?) {{
                            if (utteranceId == fbId) {{
                                bgTtsHandler.post {{ finishBgTtsAndAdvance() }}
                            }}
                        }}
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {{
                            if (utteranceId == fbId) {{
                                bgTtsHandler.post {{ finishBgTtsAndAdvance() }}
                            }}
                        }}
                    }})
                    val r = ttsEngine.speak(item.text, TextToSpeech.QUEUE_ADD, params, fbId)
                    if (r != TextToSpeech.SUCCESS) {{
                        bgTtsHandler.post {{ finishBgTtsAndAdvance() }}
                    }}
                }} catch (_: Exception) {{
                    bgTtsHandler.post {{ finishBgTtsAndAdvance() }}
                }}
            }}

            if (safeBoost <= 0 && !item.maxStreamVolume) {{
                fallback()
                return
            }}

            val uttId = "zalo_bg_wav_${{System.currentTimeMillis()}}"
            val wavFile = File(cacheDir, "$uttId.wav")
            bgWavFile = wavFile
            ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {{
                override fun onStart(utteranceId: String?) {{}}
                override fun onDone(utteranceId: String?) {{
                    if (utteranceId != uttId) return
                    if (!wavFile.exists() || wavFile.length() < 64L) {{
                        bgTtsHandler.post {{ fallback() }}
                        return
                    }}
                    bgTtsHandler.post {{
                        try {{
                            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                            if (am != null) {{
                                if (item.maxStreamVolume) {{
                                    try {{
                                        bgSavedStreamType = streamType
                                        bgSavedStreamVol = am.getStreamVolume(streamType)
                                        val maxV = am.getStreamMaxVolume(streamType)
                                        val targetStreamVol = Math.round(maxV * safeVol).coerceIn(1, maxV)
                                        am.setStreamVolume(streamType, targetStreamVol, 0)
                                    }} catch (_: Exception) {{}}
                                }}
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                    val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                                        .setAudioAttributes(attrs)
                                        .build()
                                    bgFocusReq = req
                                    try {{ am.requestAudioFocus(req) }} catch (_: Exception) {{}}
                                }}
                            }}
                            val mp = MediaPlayer()
                            bgMediaPlayer = mp
                            mp.setAudioAttributes(attrs)
                            mp.setDataSource(wavFile.absolutePath)
                            val mpGain = if (item.maxStreamVolume) 1.0f else (safeVol * safeVol).coerceIn(0.02f, 1.0f)
                            mp.setVolume(mpGain, mpGain)
                            mp.setOnCompletionListener {{ bgTtsHandler.post {{ finishBgTtsAndAdvance() }} }}
                            mp.setOnErrorListener {{ _, _, _ ->
                                bgTtsHandler.post {{ finishBgTtsAndAdvance() }}
                                true
                            }}
                            mp.prepare()
                            val effectiveBoost = if (safeBoost > 0 && safeVol >= 0.75f) Math.round(safeBoost * ((safeVol - 0.75f) / 0.25f)) else 0
                            if (effectiveBoost > 0) {{
                                try {{
                                    val le = LoudnessEnhancer(mp.audioSessionId)
                                    le.setTargetGain(effectiveBoost * 100)
                                    le.enabled = true
                                    bgLoudness = le
                                }} catch (_: Exception) {{}}
                            }}
                            mp.start()
                        }} catch (_: Exception) {{
                            cleanupBgPlayback()
                            fallback()
                        }}
                    }}
                }}
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {{
                    if (utteranceId == uttId) {{
                        bgTtsHandler.post {{
                            cleanupBgPlayback()
                            fallback()
                        }}
                    }}
                }}
            }})
            val res = ttsEngine.synthesizeToFile(item.text, params, wavFile, uttId)
            if (res != TextToSpeech.SUCCESS) {{
                cleanupBgPlayback()
                fallback()
            }}
        }} catch (_: Exception) {{
            finishBgTtsAndAdvance()
        }}
    }}

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {{
        if (sbn == null) return
        if (!zaloPackages.contains(sbn.packageName)) return
        replyByKey.remove(sbn.key)
    }}

    private fun loadFlutterPrefs(): Pair<JSONObject?, List<NativeTarget>> {{
        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val settingsRaw = prefs.getString("flutter.zalo_ai_settings_v1", null)
        val targetsRaw = prefs.getString("flutter.zalo_ai_targets_v1", null)
        val settingsJson = try {{
            if (!settingsRaw.isNullOrEmpty()) JSONObject(settingsRaw) else null
        }} catch (_: Exception) {{ null }}

        val targetsList = mutableListOf<NativeTarget>()
        try {{
            if (!targetsRaw.isNullOrEmpty()) {{
                val arr = JSONArray(targetsRaw)
                for (i in 0 until arr.length()) {{
                    val o = arr.optJSONObject(i) ?: continue
                    val name = o.optString("name", "").trim()
                    if (name.isEmpty()) continue
                    val lvl = o.optString("alertLevel", "phoneNotification")
                    val speakDefault = lvl == "soundAndVoice"
                    val kbList = mutableListOf<Pair<String, String>>()
                    val kbArr = o.optJSONArray("knowledgeFiles")
                    if (kbArr != null) {{
                        for (j in 0 until kbArr.length()) {{
                            val kf = kbArr.optJSONObject(j) ?: continue
                            val kName = kf.optString("name", "").trim()
                            val kText = kf.optString("contentText", "").trim()
                            if (kName.isNotEmpty() && kText.isNotEmpty()) {{
                                kbList.add(Pair(kName, kText))
                            }}
                        }}
                    }}
                    val mpMap = mutableMapOf<String, Pair<String, String>>()
                    val mpArr = o.optJSONArray("memberPronouns")
                    if (mpArr != null) {{
                        for (mi in 0 until mpArr.length()) {{
                            val mo = mpArr.optJSONObject(mi) ?: continue
                            val mName = normalizeTitle(mo.optString("memberName", ""))
                            val myP = mo.optString("myPronoun", "").trim()
                            val theirP = mo.optString("theirPronoun", "").trim()
                            if (mName.isNotEmpty() && myP.isNotEmpty() && theirP.isNotEmpty()) {{
                                mpMap[mName] = Pair(myP, theirP)
                            }}
                        }}
                    }}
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
                }}
            }}
        }} catch (_: Exception) {{}}
        return Pair(settingsJson, targetsList)
    }}

    private fun matchTarget(title: String, targets: List<NativeTarget>): NativeTarget? {{
        val wanted = normalizeTitle(title)
        if (wanted.isEmpty()) return null
        for (t in targets) {{
            if (!t.isMonitored) continue
            if (normalizeTitle(t.name) == wanted) return t
        }}
        for (t in targets) {{
            if (!t.isMonitored) continue
            val tn = normalizeTitle(t.name)
            if (tn.length >= 2 && (wanted.startsWith("$tn (") || wanted.endsWith("@ $tn"))) {{
                return t
            }}
        }}
        return null
    }}

    private fun loadActiveProfiles(settingsJson: JSONObject): List<NativeApiProfile> {{
        val out = mutableListOf<NativeApiProfile>()
        val arr = settingsJson.optJSONArray("apiProfiles") ?: return out
        val dedicatedAutoReplyId = settingsJson.optString("apiIdForAutoReply", "").trim()
        val primaryId = if (dedicatedAutoReplyId.isNotEmpty()) dedicatedAutoReplyId else settingsJson.optString("activeApiId", settingsJson.optString("primaryApiProfileId", ""))
        val all = mutableListOf<Pair<Boolean, NativeApiProfile>>()
        for (i in 0 until arr.length()) {{
            val o = arr.optJSONObject(i) ?: continue
            if (!o.optBoolean("enabled", true)) continue
            val key = o.optString("apiKey", "").trim()
            if (key.isEmpty()) continue
            val provider = o.optString("provider", "gemini")
            var model = o.optString("model", "").trim()
            if (provider == "gemini" && (model.isEmpty() || model.contains("2.5-flash") || model.contains("2.0-flash") || model.contains("1.5-"))) {{
                model = "gemini-3.5-flash-lite"
            }}
            val profile = NativeApiProfile(
                name = o.optString("name", provider),
                provider = provider,
                apiKey = key,
                model = if (model.isNotEmpty()) model else "gemini-3.5-flash-lite",
                baseUrl = o.optString("baseUrl", "").trim()
            )
            all.add(Pair(o.optString("id", "") == primaryId, profile))
        }}
        all.sortedByDescending {{ it.first }}.forEach {{ out.add(it.second) }}
        return out
    }}

    private fun foldVietnamese(raw: String): String {{
        val nfd = java.text.Normalizer.normalize(raw.lowercase(), java.text.Normalizer.Form.NFD)
        val out = StringBuilder(nfd.length)
        for (ch in nfd) {{
            if (Character.getType(ch) != Character.NON_SPACING_MARK.toInt()) {{
                out.append(if (ch == 'đ') 'd' else ch)
            }}
        }}
        return out.toString()
    }}

    private fun selectRelevantKnowledge(content: String, queryText: String, maxChars: Int): String {{
        val trimmed = content.trim()
        if (trimmed.length <= maxChars) return trimmed
        val lines = trimmed.lines()
        if (lines.size <= 15) return trimmed.substring(0, maxChars) + "..."
        val tokens = foldVietnamese(queryText)
            .split(Regex("[^a-z0-9]+"))
            .filter {{ it.length >= 2 }}
            .distinct()
        val picked = LinkedHashSet<Int>()
        val headerCount = minOf(10, lines.size)
        for (i in 0 until headerCount) picked.add(i)
        if (tokens.isNotEmpty()) {{
            val scored = mutableListOf<Pair<Int, Int>>()
            for (i in headerCount until lines.size) {{
                val ln = lines[i].trim()
                if (ln.isEmpty()) continue
                val folded = foldVietnamese(ln)
                var score = 0
                for (tok in tokens) {{
                    if (folded.contains(tok)) score += if (tok.length >= 4) 3 else 1
                }}
                if (score > 0) scored.add(Pair(i, score))
            }}
            scored.sortByDescending {{ it.second }}
            for (entry in scored.take(55)) {{
                val idx = entry.first
                if (idx > 0) picked.add(idx - 1)
                picked.add(idx)
                if (idx + 1 < lines.size) picked.add(idx + 1)
            }}
        }}
        val ordered = picked.sorted()
        val out = StringBuilder()
        var prev = -1
        for (idx in ordered) {{
            val ln = lines[idx]
            if (out.length + ln.length + 8 > maxChars) break
            if (prev >= 0 && idx > prev + 1) out.append("...\\n")
            out.append(ln).append("\\n")
            prev = idx
        }}
        return out.toString().trim()
    }}

    private fun formatIsoShortDate(iso: String): String {{
        val t = iso.trim()
        if (t.length >= 10 && t[4] == '-' && t[7] == '-') {{
            val dd = t.substring(8, 10)
            val mm = t.substring(5, 7)
            val hhmm = if (t.length >= 16 && (t[10] == 'T' || t[10] == ' ')) " " + t.substring(11, 16) else ""
            return "$dd/$mm$hhmm"
        }}
        return ""
    }}

    private fun resolveDirectionalPronouns(
        target: NativeTarget,
        hist: List<String>?,
        batch: List<BufferedMsg>
    ): Pair<String, String>? {{
        val primarySender = normalizeTitle(batch.lastOrNull()?.sender ?: target.name)
        val targetNorm = normalizeTitle(target.name)
        target.memberPronouns[primarySender]?.let {{ return it }}
        target.memberPronouns[targetNorm]?.let {{ return it }}
        for ((k, v) in target.memberPronouns) {{
            if (k.length >= 2 && (primarySender.contains(k) || k.contains(primarySender))) {{
                return v
            }}
        }}

        val notesCombined = (target.myRoleNote + "\\n" + target.aiPersonaNotes).trim()
        if (notesCombined.isNotEmpty()) {{
            val explicitDirRe = Regex(
                "xưng\\\\s+(cháu|con|em|anh|chị|tôi|mình|thầy|cô)\\\\s*[-–—,/]\\\\s*(?:gọi|xưng hô với)?\\\\s*(?:đối phương|người nhắn|họ|mọi người)?\\\\s*(?:là\\\\s+)?(cô|chú|bác|ông|bà|anh|chị|em|thầy|bạn|phụ huynh|cháu|con)",
                RegexOption.IGNORE_CASE
            )
            explicitDirRe.find(notesCombined)?.let {{ m ->
                val me = m.groupValues[1].lowercase()
                val peer = m.groupValues[2].lowercase()
                if (me != peer) return Pair(me, peer)
            }}
        }}

        val peerTexts = mutableListOf<String>()
        for (m in batch) peerTexts.add(m.text)
        if (hist != null) {{
            for (line in hist.takeLast(8)) {{
                if (!line.startsWith("Tôi:")) peerTexts.add(line)
            }}
        }}
        val myTexts = mutableListOf<String>()
        if (hist != null) {{
            for (line in hist.takeLast(8)) {{
                if (line.startsWith("Tôi:")) myTexts.add(line)
            }}
        }}
        val peerAll = " " + peerTexts.joinToString(" ").lowercase() + " "
        val myAll = " " + myTexts.joinToString(" ").lowercase() + " "

        val peerSelfPatterns = listOf(
            Regex("(?:cho|gửi|giúp|bảo|nhờ|xem|hỏi)\\\\s+(cô|chú|bác|ông|bà)\\\\b"),
            Regex("\\\\b(cô|chú|bác|ông|bà)\\\\s+(?:xem|hỏi|nhờ|bảo|cần|muốn|đang|vừa|gửi)\\\\b")
        )
        for (re in peerSelfPatterns) {{
            re.find(peerAll)?.let {{ m ->
                val peerP = m.groupValues[1].lowercase()
                val meP = if (myAll.contains(" con ") || notesCombined.lowercase().contains("xưng con")) "con" else "cháu"
                return Pair(meP, peerP)
            }}
        }}
        if (Regex("(?:cho|gửi|giúp|nhờ)\\\\s+em\\\\b|\\\\bem\\\\s+(?:xem|hỏi|nhờ|cần)\\\\b").containsMatchIn(peerAll)) {{
            val meP = if (myAll.contains(" chị ") || notesCombined.lowercase().contains("xưng chị")) "chị" else "anh"
            return Pair(meP, "em")
        }}
        if (Regex("(?:cho|gửi|giúp|nhờ)\\\\s+(anh|chị)\\\\b|\\\\b(anh|chị)\\\\s+(?:xem|hỏi|nhờ|cần)\\\\b").containsMatchIn(peerAll)) {{
            val m = Regex("(?:cho|gửi|giúp|nhờ)\\\\s+(anh|chị)\\\\b|\\\\b(anh|chị)\\\\s+(?:xem|hỏi|nhờ|cần)\\\\b").find(peerAll)
            val peerP = (m?.groupValues?.getOrNull(1) ?: "").ifEmpty {{ m?.groupValues?.getOrNull(2) ?: "anh" }}
            return Pair("em", peerP)
        }}

        if (Regex("\\\\bcháu\\\\b").containsMatchIn(myAll) && Regex("\\\\b(cô|chú|bác|ông|bà)\\\\b").containsMatchIn(myAll)) {{
            val pm = Regex("\\\\b(cô|chú|bác|ông|bà)\\\\b").find(myAll)
            if (pm != null) return Pair("cháu", pm.groupValues[1])
        }}
        if (Regex("\\\\bem\\\\b").containsMatchIn(myAll) && Regex("\\\\b(anh|chị|thầy|cô)\\\\b").containsMatchIn(myAll)) {{
            val pm = Regex("\\\\b(anh|chị|thầy|cô)\\\\b").find(myAll)
            if (pm != null) return Pair("em", pm.groupValues[1])
        }}
        return null
    }}

    private fun buildNativeSharedContext(
        target: NativeTarget,
        batch: List<BufferedMsg>,
        recentHist: List<String>? = null
    ): String {{
        val batchQ = batch.joinToString(" ") {{ it.text }}.trim()
        val histTailQ = (recentHist ?: emptyList()).takeLast(4).joinToString(" ").trim()
        val rawQ = if (histTailQ.isNotEmpty()) "$batchQ $histTailQ".trim() else batchQ
        val foldedQ = foldVietnamese(rawQ)
        val foldedBatch = foldVietnamese(batchQ)
        if (foldedQ.length <= 6) return ""

        val isDocQ = Regex("(cong van|van ban|tai lieu|quyet dinh|ke hoach|huong dan|to trinh|bieu mau|file|pdf|word|excel|bao cao|thong bao|nghi dinh|quy che|cuoc thi|khoi nghiep|noi dung|cu the|chi tiet|nhu nao|ra sao)").containsMatchIn(foldedQ)
        val asksLeaderHt = Regex("\\\\bhieu truong\\\\b").containsMatchIn(foldedQ) && !Regex("\\\\bpho hieu truong\\\\b").containsMatchIn(foldedQ)
        val asksLeaderPht = Regex("\\\\bpho hieu truong\\\\b").containsMatchIn(foldedQ)
        val isSchoolWorkQ = isDocQ || asksLeaderHt || asksLeaderPht || Regex(
            "(truong|thcs|thpt|lich|hop|thi dua|nghi|day|lop|hoc sinh|chuyen mon|giao vien|\\\\bgv\\\\b|bgh|cong doan|chi bo|nop|han|phu huynh|diem|kiem tra|co quan|hom nay|ngay mai|tuan nay|tuan truoc|tuan roi|ca tuan|thang truoc|thang roi|gan day|dao nay|tong ket|hoat dong|su kien|co tin gi|viec gi|co gi moi|nhan gi|gui gi|vu gi|chuyen gi|tinh hinh|lien hoan|khen thuong|xem nao|the nao|bao gio|o dau|yeu cau|thay |co |chu |anh |chi )"
        ).containsMatchIn(foldedQ) || Regex("(cu the|chi tiet|nhu nao|ra sao|xem nao|noi dung)").containsMatchIn(foldedBatch)
        if (!isSchoolWorkQ) return ""

        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val targetNorm = normalizeTitle(target.name)

        // 1. Xác định các nhóm nguồn được theo dõi/chia sẻ + gom knowledgeFiles của các nhóm nguồn
        val groupPriority = mutableMapOf<String, Int>()
        val sharedGroupKbFiles = mutableListOf<Triple<String, String, String>>()
        val targetsRaw = prefs.getString("flutter.zalo_ai_targets_v1", null)
        try {{
            if (!targetsRaw.isNullOrEmpty()) {{
                val tArr = JSONArray(targetsRaw)
                for (i in 0 until tArr.length()) {{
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
                    if (Regex("(truong|thcs|thpt|muong bam|hoi dong|bgh|giao vien|gv|cong doan|chi bo|to |mb)").containsMatchIn(fName)) {{
                        prio += 10
                    }}
                    if (isGrp || isShr || prio >= 10) {{
                        groupPriority[nNorm] = prio
                        val kbArr = o.optJSONArray("knowledgeFiles")
                        if (kbArr != null) {{
                            for (ki in 0 until kbArr.length()) {{
                                val ko = kbArr.optJSONObject(ki) ?: continue
                                val kn = ko.optString("name", "").trim()
                                val kt = ko.optString("contentText", "").trim()
                                if (kn.isNotEmpty() && kt.isNotEmpty()) {{
                                    sharedGroupKbFiles.add(Triple(kn, n, kt))
                                }}
                            }}
                        }}
                    }}
                }}
            }}
        }} catch (_: Exception) {{}}

        val sb = StringBuilder()
        val maxChars = 14500

        // 2. Công việc & Lịch hẹn đang có thực tế
        val taskLines = mutableListOf<String>()
        try {{
            val tasksRaw = prefs.getString("flutter.zalo_ai_tasks_v1", null)
            if (!tasksRaw.isNullOrEmpty()) {{
                val arr = JSONArray(tasksRaw)
                for (i in arr.length() - 1 downTo 0) {{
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
                }}
            }}
        }} catch (_: Exception) {{}}

        val remLines = mutableListOf<String>()
        try {{
            val remRaw = prefs.getString("flutter.zalo_ai_reminders_v1", null)
            if (!remRaw.isNullOrEmpty()) {{
                val arr = JSONArray(remRaw)
                for (i in arr.length() - 1 downTo 0) {{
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
                }}
            }}
        }} catch (_: Exception) {{}}

        if (taskLines.isNotEmpty() || remLines.isNotEmpty()) {{
            sb.append("[VIỆC & LỊCH HẸN ĐANG CÓ THỰC TẾ]:\\n")
            for (l in taskLines) sb.append(l).append("\\n")
            for (l in remLines) sb.append(l).append("\\n")
            sb.append("\\n")
        }}

        // 3. Công văn / Tài liệu đã phân tích + ĐỌC SÂU NỘI DUNG CHI TIẾT (extractedText & knowledgeFiles)
        val qTokens = foldedQ.split(Regex("[^a-z0-9]+"))
            .filter {{ it.length >= 2 && it !in setOf("cua", "cho", "voi", "nhu", "nao", "xem", "the", "mot", "cac", "nay", "kia", "vay", "thi", "khong", "duoc", "hon", "cu", "la", "co", "gi", "anh", "chi", "em", "chu", "chau", "thay") }}
            .toSet()
        fun scoreTextRelevance(title: String, body: String): Int {{
            if (qTokens.isEmpty()) return 0
            val fTitle = foldVietnamese(title)
            val fBody = foldVietnamese(body.take(8000))
            var sc = 0
            for (tk in qTokens) {{
                if (fTitle.contains(tk)) sc += 5
                else if (fBody.contains(tk)) sc += 2
            }}
            return sc
        }}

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
        try {{
            val filesRaw = prefs.getString("flutter.zalo_ai_files_v1", null)
            if (!filesRaw.isNullOrEmpty()) {{
                val arr = JSONArray(filesRaw)
                for (i in 0 until arr.length()) {{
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
                    if (kpArr != null) {{
                        for (k in 0 until minOf(4, kpArr.length())) {{
                            val kv = kpArr.optString(k, "").trim()
                            if (kv.isNotEmpty()) kps.add(kv)
                        }}
                    }}
                    val line = StringBuilder("- ")
                    if (dtTag.isNotEmpty()) line.append("(").append(dtTag).append(") ")
                    if (isOff) line.append("[CÔNG VĂN] ")
                    line.append("\\"").append(fName).append("\\"")
                    if (src.isNotEmpty()) line.append(" [từ ").append(src).append("]")
                    if (sum.isNotEmpty()) line.append(": ").append(sum.take(260))
                    if (kps.isNotEmpty()) line.append(" | Ý chính: ").append(kps.joinToString(" ; ").take(240))
                    val fullBody = if (extText.isNotEmpty()) extText else (sum + "\\n" + kps.joinToString("\\n"))
                    val sc = scoreTextRelevance(fName, fullBody)
                    seenDocNames.add(fName.lowercase())
                    allFileDocs.add(NativeFileDoc(iso, fName, src, line.toString(), fullBody, sc))
                }}
            }}
        }} catch (_: Exception) {{}}

        for (kb in sharedGroupKbFiles) {{
            if (seenDocNames.contains(kb.first.lowercase())) continue
            val sc = scoreTextRelevance(kb.first, kb.third)
            if (sc > 0) {{
                seenDocNames.add(kb.first.lowercase())
                allFileDocs.add(
                    NativeFileDoc(
                        iso = "",
                        fileName = kb.first,
                        sourceTarget = kb.second,
                        summaryLine = "- [BỘ NÃO NHÓM] \\"" + kb.first + "\\" [từ " + kb.second + "]",
                        fullText = kb.third,
                        score = sc
                    )
                )
            }}
        }}

        val deepMatches = allFileDocs.filter {{ it.score >= 4 && it.fullText.length >= 60 }}
            .sortedByDescending {{ it.score }}
            .take(2)
        if (deepMatches.isNotEmpty()) {{
            sb.append("[NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI]:\\n")
            for (dm in deepMatches) {{
                if (sb.length >= maxChars - 3500) break
                val excerpt = selectRelevantKnowledge(dm.fullText, rawQ, 3800)
                sb.append("=== FILE: ").append(dm.fileName).append(" (từ ").append(dm.sourceTarget).append(") ===\\n")
                sb.append(excerpt).append("\\n\\n")
            }}
        }}

        if (allFileDocs.isNotEmpty()) {{
            val recentDocs = allFileDocs.sortedByDescending {{ it.iso }}
            sb.append("[CÔNG VĂN / TÀI LIỆU MỚI NHẤT ĐÃ NHẬN]:\\n")
            val capFiles = if (isDocQ) 8 else 5
            for (fi in recentDocs.take(capFiles)) {{
                if (sb.length >= maxChars - 2200) break
                sb.append(fi.summaryLine).append("\\n")
            }}
            sb.append("\\n")
        }}

        // 4. Tin nhắn / Thông báo mới nhất từ nhóm trường & lãnh đạo (HT/PHT)
        val leaderHits = mutableListOf<String>()
        val recentGroupMsgs = mutableListOf<Pair<Int, String>>()
        try {{
            val msgsRaw = prefs.getString("flutter.zalo_ai_messages_v1", null)
            if (!msgsRaw.isNullOrEmpty()) {{
                val arr = JSONArray(msgsRaw)
                val trivialRe = Regex("^(ok|oke|vang|da|u|cam on|thanks|haha|hihi|👍|❤️|🙏)+[!.,\\\\s]*$")
                for (i in arr.length() - 1 downTo 0) {{
                    val o = arr.optJSONObject(i) ?: continue
                    if (o.optBoolean("isSelf", false)) continue
                    val src = o.optString("targetName", "").trim()
                    val srcNorm = normalizeTitle(src)
                    if (srcNorm.isEmpty() || srcNorm == targetNorm) continue
                    val prio = groupPriority[srcNorm] ?: continue
                    val txt = o.optString("text", "").trim()
                    val attArr = o.optJSONArray("attachments")
                    val attNames = mutableListOf<String>()
                    if (attArr != null) {{
                        for (a in 0 until attArr.length()) {{
                            val ao = attArr.optJSONObject(a) ?: continue
                            val an = ao.optString("name", "").trim()
                            if (an.isNotEmpty()) attNames.add(an)
                        }}
                    }}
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
                    val isHt = Regex("(\\\\bht\\\\b|hieu truong|truong nhom)").containsMatchIn(fSenderRole) && !Regex("(\\\\bpht\\\\b|pho hieu truong)").containsMatchIn(fSenderRole)
                    val isPht = Regex("(\\\\bpht\\\\b|pho hieu truong|pho nhom)").containsMatchIn(fSenderRole)
                    if ((asksLeaderHt && isHt) || (asksLeaderPht && isPht)) {{
                        if (leaderHits.size < 10) leaderHits.add(formatted)
                    }}
                    if (recentGroupMsgs.size < 22) {{
                        recentGroupMsgs.add(Pair(prio, formatted))
                    }}
                    if (recentGroupMsgs.size >= 22 && (!asksLeaderHt && !asksLeaderPht || leaderHits.size >= 10)) {{
                        break
                    }}
                }}
            }}
        }} catch (_: Exception) {{}}

        if (leaderHits.isNotEmpty() && sb.length < maxChars - 300) {{
            sb.append("[THÔNG BÁO TỪ LÃNH ĐẠO / HIỆU TRƯỞNG]:\\n")
            for (lh in leaderHits.reversed()) {{
                if (sb.length + lh.length + 4 > maxChars) break
                sb.append(lh).append("\\n")
            }}
            sb.append("\\n")
        }}

        if (recentGroupMsgs.isNotEmpty() && sb.length < maxChars - 300) {{
            recentGroupMsgs.sortByDescending {{ it.first }}
            sb.append("[TIN NHẮN / THÔNG BÁO MỚI NHẤT TỪ CÁC NHÓM TRƯỜNG & NGUỒN CHUNG]:\\n")
            for (rm in recentGroupMsgs.take(16)) {{
                if (sb.length + rm.second.length + 4 > maxChars) break
                sb.append(rm.second).append("\\n")
            }}
        }}

        return sb.toString().trim()
    }}

    private fun callAiForReply(
        settingsJson: JSONObject,
        target: NativeTarget,
        batch: List<BufferedMsg>
    ): Pair<String, String>? {{
        val profiles = loadActiveProfiles(settingsJson)
        if (profiles.isEmpty()) return null

        val userFullName = settingsJson.optString("userFullName", "").trim()
        val userAliases = settingsJson.optString("userAliases", "").trim()
        val userRoles = settingsJson.optString("userRoles", "").trim()
        val userOtherInfo = settingsJson.optString("userOtherInfo", "").trim()

        val sb = StringBuilder()
        val nowStr = java.text.SimpleDateFormat("HH:mm dd/MM/yyyy", java.util.Locale.getDefault()).format(java.util.Date())
        sb.append("Thời gian hiện tại: ").append(nowStr).append(".\\n")
        sb.append("Bạn là trợ lý trả lời tin nhắn Zalo tự động cho người dùng (Tôi).\\n")
        if (userFullName.isNotEmpty()) sb.append("- Tên của Tôi: ").append(userFullName).append("\\n")
        if (userAliases.isNotEmpty()) sb.append("- Biệt danh: ").append(userAliases).append("\\n")
        if (userRoles.isNotEmpty()) sb.append("- Chức vụ/Công việc: ").append(userRoles).append("\\n")
        if (userOtherInfo.isNotEmpty()) sb.append("- Thông tin khác: ").append(userOtherInfo).append("\\n")
        if (target.myRoleNote.isNotEmpty()) sb.append("- Vai trò của Tôi trong hội thoại '").append(target.name).append("': ").append(target.myRoleNote).append("\\n")
        if (target.aiPersonaNotes.isNotEmpty()) {{
            sb.append("\\nHồ sơ giao tiếp & phong cách nói chuyện đã học của Tôi trong '").append(target.name).append("' (BẮT BUỘC mô phỏng sát vai trò, cách xưng hô và giọng điệu này):\\n")
            sb.append(target.aiPersonaNotes).append("\\n")
        }}

        val globalKb = mutableListOf<Pair<String, String>>()
        val gArr = settingsJson.optJSONArray("globalKnowledgeFiles")
        if (gArr != null) {{
            for (gi in 0 until gArr.length()) {{
                val gf = gArr.optJSONObject(gi) ?: continue
                val gn = gf.optString("name", "").trim()
                val gt = gf.optString("contentText", "").trim()
                if (gn.isNotEmpty() && gt.isNotEmpty()) {{
                    globalKb.add(Pair(gn, gt))
                }}
            }}
        }}
        if (target.knowledgeFiles.isNotEmpty() || globalKb.isNotEmpty()) {{
            val queryHint = batch.joinToString(" ") {{ it.text }}
            val totalFiles = target.knowledgeFiles.size + globalKb.size
            var kbBudget = 14000
            val perFileFair = if (totalFiles > 1) (kbBudget / totalFiles).coerceIn(2500, 8000) else kbBudget
            sb.append("\\nKHO TRI THỨC / BỘ NÃO DỮ LIỆU CỦA TÔI (ưu tiên tra cứu số liệu, danh sách Excel, bảng biểu, văn bản từ đây nếu câu hỏi liên quan):\\n")
            for (pair in target.knowledgeFiles) {{
                if (kbBudget < 160) break
                val cap = minOf(kbBudget, perFileFair)
                val slice = selectRelevantKnowledge(pair.second, queryHint, cap)
                sb.append("[Tài liệu nhóm: ").append(pair.first).append("]\\n").append(slice).append("\\n")
                kbBudget -= slice.length
            }}
            for (pair in globalKb) {{
                if (kbBudget < 160) break
                val cap = minOf(kbBudget, perFileFair)
                val slice = selectRelevantKnowledge(pair.second, queryHint, cap)
                sb.append("[Tài liệu chung: ").append(pair.first).append("]\\n").append(slice).append("\\n")
                kbBudget -= slice.length
            }}
        }}

        val tKey = normalizeTitle(target.name)
        val hist = nativeHistory[tKey]
        val lockedPronouns = resolveDirectionalPronouns(target, hist, batch)
        val sharedCtx = buildNativeSharedContext(target, batch, hist)
        if (sharedCtx.isNotEmpty()) {{
            sb.append("\\n=== DỮ LIỆU THỰC TẾ TỪ NHÓM TRƯỜNG, CÔNG VĂN & LỊCH VIỆC ===\\n")
            sb.append("(QUY TẮC BẮT BUỘC: Khi đối phương hỏi tình hình trường, công văn/văn bản, lịch họp, cuộc thi, quy chế, nghị định hay hỏi 'cụ thể hơn / như nào / chi tiết', BẮT BUỘC đọc kỹ mục [NỘI DUNG CHI TIẾT ĐỌC TRỰC TIẾP TỪ FILE KHỚP CÂU HỎI] và trả lời CỤ THỂ các con số, điều khoản, mốc ngày giờ, đối tượng, yêu cầu có thật trong file (được phép viết 3-5 câu gọn rõ khi giải thích chi tiết). Nếu trong dữ liệu chỉ có tên văn bản mà CHƯA có nội dung chi tiết bên trong, hãy nói thẳng là chưa mở xem kỹ chi tiết văn bản đó để xem lại rồi báo sau — TUYỆT ĐỐI KHÔNG chém gió chung chung hay bịa nội dung! Lưu ý: HT/(Trưởng nhóm) là Hiệu trưởng; PHT là Phó Hiệu trưởng. KHÔNG dùng đại từ thiếu tôn trọng như 'ổng', 'bả', 'lão'.)\\n")
            sb.append(sharedCtx).append("\\n")
        }}
        if (hist != null && hist.isNotEmpty()) {{
            sb.append("\\nNgữ cảnh gần đây trong hội thoại:\\n")
            val startIdx = maxOf(0, hist.size - 8)
            for (i in startIdx until hist.size) {{
                sb.append(hist[i]).append("\\n")
            }}
        }}

        sb.append("\\nTin nhắn MỚI chưa được Tôi trả lời từ '").append(target.name).append("':\\n")
        for (m in batch) {{
            sb.append("- ").append(m.sender).append(": ").append(m.text).append("\\n")
        }}

        sb.append("\\nYêu cầu bắt buộc:\\n")
        sb.append("1. Chỉ trả lời các tin nhắn MỚI chưa được trả lời. Nếu chỉ là câu kết thúc hội thoại không cần đáp lại (như Ừ, Ok, Cảm ơn, 👍) và chế độ không bắt buộc thì trả về đúng từ NO_REPLY.\\n")
        sb.append("2. Nếu nhiều tin hỏi cùng một chủ đề, gộp gọn trả lời trong 1 câu ngắn gọn tự nhiên.\\n")
        sb.append("3. Nếu có nhiều câu hỏi khác chủ đề, xuống dòng trích dẫn ngắn theo dạng: ↩ 'ý hỏi': câu trả lời.\\n")
        if (target.autoReplyMode == "always") {{
            sb.append("4. Chế độ: Luôn trả lời tin nhắn mới.\\n")
        }} else {{
            sb.append("4. Chế độ: Chỉ trả lời khi có câu hỏi, lời nhắn hoặc yêu cầu cần phản hồi.\\n")
        }}
        if (target.autoReplyPrompt.isNotEmpty()) {{
            sb.append("5. Kịch bản hướng dẫn: ").append(target.autoReplyPrompt).append("\\n")
        }}
        sb.append("6. Viết tự nhiên như người Việt gõ Zalo hằng ngày (1-2 câu với câu hỏi ngắn; 3-5 câu rõ số liệu/mốc ngày/điều khoản khi đối phương hỏi chi tiết văn bản). TUYỆT ĐỐI KHÔNG tự xưng là AI/trợ lý, KHÔNG lặp đi lặp lại từ mở đầu 'Thì...' ở các câu trả lời liên tiếp.\\n")
        if (lockedPronouns != null) {{
            val myP = lockedPronouns.first
            val peerP = lockedPronouns.second
            sb.append("7. KHÓA XƯNG HÔ TUYỆT ĐỐI (CẤM ĐẢO NGƯỢC VAI VẾ): TÔI (người đang nhắn tin trả lời này) BẮT BUỘC tự xưng là '").append(myP).append("', và BẮT BUỘC gọi đối phương ('").append(target.name).append("') là '").append(peerP).append("' (VD: '").append(peerP).append(" ạ', '").append(myP).append(" gửi ").append(peerP).append("'). TUYỆT ĐỐI CẤM gọi đối phương là '").append(myP).append("'!\\n")
        }}
        sb.append("CHỈ trả về đúng nội dung tin nhắn sẽ gửi bằng tiếng Việt (không giải thích, không bọc dấu ngoặc kép, không markdown). Nếu không cần trả lời thì trả về đúng: NO_REPLY")

        val prompt = sb.toString()

        for (p in profiles) {{
            try {{
                val ans = if (p.provider == "gemini") {{
                    callGeminiNative(p.apiKey, p.model, prompt)
                }} else {{
                    val base = when {{
                        p.baseUrl.isNotEmpty() -> p.baseUrl.trimEnd('/')
                        p.provider == "groq" -> "https://api.groq.com/openai/v1"
                        else -> "https://api.openai.com/v1"
                    }}
                    callOpenAiNative(base, p.apiKey, p.model, prompt)
                }}
                if (!ans.isNullOrBlank()) {{
                    return Pair(ans.trim(), p.name)
                }}
            }} catch (_: Exception) {{}}
        }}
        return null
    }}

    private fun callGeminiNative(apiKey: String, model: String, prompt: String): String? {{
        val modelsToTry = linkedSetOf(model, "gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-2.5-flash")
        for (m in modelsToTry) {{
            try {{
                val url = URL("https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$apiKey")
                val conn = (url.openConnection() as HttpURLConnection).apply {{
                    requestMethod = "POST"
                    connectTimeout = 12000
                    readTimeout = 18000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=utf-8")
                }}
                val body = JSONObject().apply {{
                    put("contents", JSONArray().put(
                        JSONObject().put("parts", JSONArray().put(
                            JSONObject().put("text", prompt)
                        ))
                    ))
                    put("generationConfig", JSONObject().put("temperature", 0.35))
                }}
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use {{ it.write(body.toString()) }}
                val code = conn.responseCode
                if (code in 200..299) {{
                    val respText = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use {{ it.readText() }}
                    val rootJson = JSONObject(respText)
                    val cands = rootJson.optJSONArray("candidates") ?: continue
                    if (cands.length() == 0) continue
                    val parts = cands.getJSONObject(0).optJSONObject("content")?.optJSONArray("parts") ?: continue
                    if (parts.length() == 0) continue
                    val txt = parts.getJSONObject(0).optString("text", "").trim()
                    if (txt.isNotEmpty()) return txt
                }}
                conn.disconnect()
                if (code != 404) break
            }} catch (_: Exception) {{}}
        }}
        return null
    }}

    private fun callOpenAiNative(baseUrl: String, apiKey: String, model: String, prompt: String): String? {{
        val url = URL("$baseUrl/chat/completions")
        val conn = (url.openConnection() as HttpURLConnection).apply {{
            requestMethod = "POST"
            connectTimeout = 12000
            readTimeout = 18000
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("Authorization", "Bearer $apiKey")
        }}
        val body = JSONObject().apply {{
            put("model", model)
            put("temperature", 0.35)
            put("messages", JSONArray().put(
                JSONObject().put("role", "user").put("content", prompt)
            ))
        }}
        OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use {{ it.write(body.toString()) }}
        val code = conn.responseCode
        if (code in 200..299) {{
            val respText = BufferedReader(InputStreamReader(conn.inputStream, Charsets.UTF_8)).use {{ it.readText() }}
            val rootJson = JSONObject(respText)
            val choices = rootJson.optJSONArray("choices") ?: return null
            if (choices.length() == 0) return null
            return choices.getJSONObject(0).optJSONObject("message")?.optString("content", "")?.trim()
        }}
        conn.disconnect()
        return null
    }}

    private fun normalizeViSimple(raw: String): String {{
        val nfd = java.text.Normalizer.normalize(raw.lowercase().replace('đ', 'd'), java.text.Normalizer.Form.NFD)
        return nfd.replace(Regex("\\\\p{{InCombiningDiacriticalMarks}}+"), "")
            .replace(Regex("[^a-z0-9\\\\s?]"), " ")
            .replace(Regex("\\\\s+"), " ")
            .trim()
    }}

    private fun isPotentialBurstStarterNative(text: String): Boolean {{
        val norm = normalizeViSimple(text).replace("?", "").trim()
        if (norm.isEmpty() || norm.length > 16) return false
        return Regex("^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi)$").matches(norm)
    }}

    private fun isSubstantiveNative(raw: String): Boolean {{
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return false
        val noSym = trimmed.replace(Regex("[\\\\s\\\\p{{P}}\\\\p{{S}}]"), "")
        if (noSym.isEmpty()) return false
        val norm = normalizeViSimple(trimmed)
        if (norm.isEmpty()) return false
        val workRegex = Regex("(truong|thcs|lich|hop|thi dua|bao cao|cong van|ke hoach|nghi|day|lop|hoc sinh|to |chuyen mon|giao vien|\\\\bgv\\\\b|bgh|hieu truong|nop|han|may gio|khi nao|o dau|bao nhieu|chuyen tien|stk|tai khoan|gui file|tai lieu|diem|thi|kiem tra|phu huynh|cong doan|chi bo|so |ngay |thang |nam |tuan |mai |hom nay|chieu nay|sang mai|toi nay|thu [2-7]|chu nhat|\\\\d{{1,2}}[:h]\\\\d{{0,2}}|\\\\d{{1,2}}/\\\\d{{1,2}})")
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
    }}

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
    ): Pair<String, String>? {{
        if (batch.isEmpty()) return Pair("NO_REPLY", "Local 0-Token")
        val tKey = normalizeTitle(target.name)
        val now = System.currentTimeMillis()

        // 1. Chỉ cần 1 tin trong batch có nội dung thật hoặc chứa thẻ file/ảnh -> luôn gọi AI thật
        for (m in batch) {{
            if (m.text.contains("[Hình ảnh]") || m.text.contains("[File]") || m.text.contains("[Tệp]") || isSubstantiveNative(m.text)) {{
                lastSubstantiveAt[tKey] = now
                return null
            }}
        }}
        val combined = batch.joinToString(" ") {{ it.text.trim() }}.trim()
        if (batch.size > 1 && isSubstantiveNative(combined)) {{
            lastSubstantiveAt[tKey] = now
            return null
        }}

        // 2. Đang trong mạch hội thoại có nghĩa (3 phút gần nhất) -> lên AI thật để hiểu ngữ cảnh
        val prevSub = lastSubstantiveAt[tKey] ?: 0L
        if (prevSub > 0L && (now - prevSub) <= 180_000L) {{
            return null
        }}

        val lastText = batch.last().text.trim()
        val noSym = lastText.replace(Regex("[\\\\s\\\\p{{P}}\\\\p{{S}}]"), "")
        val norm = normalizeViSimple(lastText).replace("?", "").trim()
        val ackRe = Regex("^(ok|oke|okay|okie|okela|ok nhe|ok nha|ok anh|ok chi|ok em|ok ban|ok thay|u|uh|uhm|um|uk|ukm|vang|da|da vang|da ok|da em cam on|da ro|da biet|da nhan|ro roi|biet roi|duoc roi|dc roi|tot qua|hay qua|tuyet voi|nhat tri|dong y|haha|hihi|hehe|kaka|huhu|kkk|hi|he|lol)+$")
        if (noSym.isEmpty() || ackRe.matches(norm)) {{
            return Pair("NO_REPLY", "Local 0-Token")
        }}

        // 3. Trong nhóm đông người: không nhảy vào đáp tiếng gọi chung nếu không nhắc tới chủ máy
        if (target.isGroup && target.autoReplyMode != "always") {{
            val userDisplay = normalizeViSimple(settingsJson.optString("userFullName", ""))
            val given = userDisplay.split(" ").lastOrNull {{ it.length >= 2 }} ?: ""
            val mentionsMe = norm.contains("thay tu") || norm.contains("anh tu") || norm.contains("tu oi") ||
                (given.isNotEmpty() && Regex("\\\\b" + Regex.escape(given) + "\\\\b").containsMatchIn(norm))
            if (!mentionsMe) return Pair("NO_REPLY", "Local 0-Token")
        }}

        // 4. Chống lặp cục bộ trong 45 giây
        val prevLocal = lastLocalQuickReplyAt[tKey] ?: 0L
        if (now - prevLocal < 45_000L) {{
            return Pair("NO_REPLY", "Local 0-Token")
        }}

        // 5. Xác định phong cách & xưng hô từ tên + vai trò + hồ sơ đã học
        val profile = normalizeViSimple("${{target.name}} ${{target.myRoleNote}} ${{target.aiPersonaNotes}}")
        var selfP = "mình"
        var otherP = "bạn"
        var formal = false
        var intimate = false
        var isParent = false
        var isStudent = false
        when {{
            Regex("(vo|ba xa|vk|gia dinh|nguoi yeu|chong)").containsMatchIn(profile) -> {{ selfP = "anh"; otherP = "em"; intimate = true }}
            Regex("(hieu truong|pho hieu truong|pht|bgh|lanh dao|phong gd|so gd|sep|cap tren|chi bo)").containsMatchIn(profile) -> {{
                selfP = "em"; otherP = if (profile.contains("co ")) "cô" else if (profile.contains("thay")) "thầy" else "anh/chị"; formal = true
            }}
            Regex("(phu huynh|phhs|bo |me |cha me)").containsMatchIn(profile) -> {{ selfP = "tôi"; otherP = "phụ huynh"; formal = true; isParent = true }}
            Regex("(hoc sinh|lop |hs |tro )").containsMatchIn(profile) -> {{ selfP = "thầy"; otherP = "em"; isStudent = true }}
            Regex("(xung em|goi thay|thay )").containsMatchIn(profile) -> {{ selfP = "em"; otherP = "thầy"; formal = true }}
            Regex("(xung em|goi co|co )").containsMatchIn(profile) -> {{ selfP = "em"; otherP = "cô"; formal = true }}
            Regex("(xung em|goi chi|chi )").containsMatchIn(profile) -> {{ selfP = "em"; otherP = "chị"; formal = true }}
            Regex("(xung em|goi anh|anh )").containsMatchIn(profile) -> {{ selfP = "em"; otherP = "anh"; formal = true }}
            Regex("(xung anh|goi em|em )").containsMatchIn(profile) -> {{ selfP = "anh"; otherP = "em" }}
            Regex("(xung chau|goi bac|goi chu|bac |chu )").containsMatchIn(profile) -> {{ selfP = "cháu"; otherP = if (profile.contains("bac")) "bác" else "chú"; formal = true }}
        }}

        val cal = java.util.Calendar.getInstance()
        val hour = cal.get(java.util.Calendar.HOUR_OF_DAY)
        val seed = ((now / 1000L).toInt() + target.name.length) and 0x7fffffff

        val calloutRe = Regex("^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi|em tu oi|bac oi|chu oi|sep oi|co day khong|co o day khong|ranh khong|ranh ko|co ranh ko|ban khong|ban ko|ngu chua|day chua)$")
        val greetRe = Regex("^(chao|chao buoi sang|chao buoi trua|chao buoi chieu|chao buoi toi|chao ngay moi|hello|hi|hey|chao anh|chao chi|chao em|chao thay|chao co|chao ban|em chao anh|em chao chi|em chao thay|em chao co|con chao|chau chao|good morning|morning)$")
        val thanksRe = Regex("^(cam on|cam on nhieu|cam on nhe|cam on nha|cam on anh|cam on chi|cam on em|cam on thay|cam on co|cam on ban|em cam on|em cam on anh|em cam on chi|em cam on thay|em cam on co|minh cam on|thanks|thank you|thank|tks|da cam on)$")
        val gnRe = Regex("^(ngu ngon|chuc ngu ngon|ngu ngon nhe|ngu ngon nha|ngu som di|g9|good night|chuc anh ngu ngon|chuc chi ngu ngon|chuc em ngu ngon|chuc thay ngu ngon|chuc ban ngu ngon)$")
        val mealRe = Regex("^(an com chua|an gi chua|an sang chua|an trua chua|an toi chua|dang lam gi day|dang lam gi the|dang lam gi vay|lam gi day|lam gi the)$")

        val reply: String? = when {{
            calloutRe.matches(norm) -> when {{
                norm.contains("ngu chua") -> if (formal) "Dạ $selfP chưa ngủ ạ, có việc gì thế $otherP?" else if (intimate) "$selfP chưa ngủ, sao thế $otherP?" else "Chưa ngủ đâu, có chuyện gì thế?"
                isParent -> listOf("Vâng, thầy nghe đây ạ. Phụ huynh có việc gì cần trao đổi ạ?", "Vâng ạ, có việc gì thế phụ huynh?")[seed % 2]
                isStudent -> listOf("Ơi em, có chuyện gì thế?", "Thầy nghe đây, có việc gì vậy em?")[seed % 2]
                formal -> listOf("Dạ $selfP nghe đây ạ.", "Dạ vâng, có việc gì thế $otherP?")[seed % 2]
                intimate -> listOf("Ơi $otherP, sao thế?", "Ơi, $selfP nghe đây.")[seed % 2]
                selfP == "anh" && otherP == "em" -> listOf("Ơi em, có việc gì thế?", "Anh nghe đây, sao thế em?")[seed % 2]
                else -> listOf("Ơi, gì thế?", "Nghe đây, có chuyện gì thế?", "Ơi, sao đấy?")[seed % 3]
            }}
            greetRe.matches(norm) -> {{
                val part = if (hour < 11) "buổi sáng vui vẻ" else if (hour < 14) "buổi trưa vui vẻ" else if (hour < 18) "buổi chiều vui vẻ" else "buổi tối vui vẻ"
                when {{
                    isParent -> "Chào phụ huynh ạ, chúc gia đình $part ạ."
                    isStudent -> "Chào em nhé, có việc gì thế em?"
                    formal -> "Dạ $selfP chào $otherP ạ!"
                    intimate -> "Chào $otherP nhé, chúc $otherP $part!"
                    else -> "Chào $otherP nhé!"
                }}
            }}
            thanksRe.matches(norm) -> when {{
                isParent -> "Dạ không có gì đâu phụ huynh ạ."
                isStudent -> "Ừ không có gì đâu em nhé."
                formal -> "Dạ không có gì đâu $otherP ạ."
                intimate -> "Có gì đâu mà cảm ơn $otherP."
                else -> "Không có gì đâu nhé."
            }}
            gnRe.matches(norm) -> if (formal) "Dạ chúc $otherP ngủ ngon ạ!" else "Chúc $otherP ngủ ngon nhé!"
            mealRe.matches(norm) -> if (norm.contains("an")) {{
                val ate = (hour in 8..10) || (hour in 12..16) || hour >= 20
                if (formal) (if (ate) "Dạ $selfP ăn rồi ạ, $otherP ăn chưa ạ?" else "Dạ $selfP chuẩn bị ăn ạ, $otherP ăn chưa ạ?")
                else (if (ate) "Ăn rồi, bên đấy ăn chưa?" else "Chưa, chuẩn bị ăn đây.")
            }} else {{
                if (formal) "Dạ $selfP đang làm việc chút ạ, có việc gì thế $otherP?" else "Đang ngồi máy chút, có việc gì thế?"
            }}
            else -> null
        }}

        if (!reply.isNullOrBlank()) {{
            lastLocalQuickReplyAt[tKey] = now
            return Pair(reply, "Local 0-Token")
        }}
        return null
    }}

    private fun scheduleNativeFlush(target: NativeTarget, settingsJson: JSONObject, delayMs: Long = 2500L) {{
        val tKey = normalizeTitle(target.name)
        debounceTasks.remove(tKey)?.cancel(false)
        val future = worker.schedule({{
            try {{
                acquireShortWakeLock(applicationContext, 25000L)
                val batch = synchronized(debounceBuffers) {{
                    val list = debounceBuffers.remove(tKey) ?: mutableListOf()
                    list.toList()
                }}
                if (batch.isEmpty()) return@schedule

                val now = System.currentTimeMillis()
                val prevReply = lastNativeReplyAt[tKey] ?: 0L
                // Nếu tin mới đến trong khoảng cooldown 4 giây: đẩy lại vào bộ đệm và hẹn chạy tiếp thay vì bỏ qua
                val cooldownMs = 4000L
                if (now - prevReply < cooldownMs) {{
                    val waitMs = (cooldownMs - (now - prevReply) + 400L).coerceIn(500L, 5000L)
                    synchronized(debounceBuffers) {{
                        val buf = debounceBuffers.computeIfAbsent(tKey) {{ mutableListOf() }}
                        buf.addAll(0, batch)
                    }}
                    scheduleNativeFlush(target, settingsJson, delayMs = waitMs)
                    return@schedule
                }}

                val hist = nativeHistory.computeIfAbsent(tKey) {{ mutableListOf() }}
                synchronized(hist) {{
                    for (m in batch) {{
                        hist.add("${{m.sender}}: ${{m.text}}")
                    }}
                    while (hist.size > 16) hist.removeAt(0)
                }}

                val tempMuted = ZaloKeepAliveService.isNotificationsTempMuted(applicationContext)
                val streamName = settingsJson.optString("ttsAudioStream", "alarm")
                val rate = settingsJson.optDouble("ttsSpeechRate", 0.48).toFloat()
                val boostDb = settingsJson.optInt("ttsBoostDb", 10)
                val maxVol = settingsJson.optBoolean("ttsMaxStreamVolume", true)
                val lockAutoReply = settingsJson.optBoolean("lockScreenAutoReplyEnabled", true)
                val globalPaused = settingsJson.optBoolean("globalAutoReplyPaused", false) || ZaloKeepAliveService.isAutoReplyPaused(applicationContext)
                val willTryReply = lockAutoReply && !globalPaused && target.autoReplyEnabled

                if (!willTryReply) {{
                    // Không bật Tự trả lời: KHÔNG đọc thô nội dung tin nhắn/tên tệp ở nền Kotlin;
                    // để Flutter tóm tắt bằng AI và chỉ đọc nội dung thực sự có ý nghĩa.
                    return@schedule
                }}

                val localRes = tryLocalQuickReply(target, batch, settingsJson)
                val aiResult = localRes ?: callAiForReply(settingsJson, target, batch)
                if (aiResult == null) {{
                    appendNativeLog(
                        applicationContext,
                        isError = true,
                        targetName = target.name,
                        title = "Lỗi AI trả lời ở màn hình khóa",
                        content = "Không nhận được phản hồi từ API AI khi xử lý tin nhắn mới.",
                        triggerSummary = batch.take(3).joinToString(" | ") {{ "${{it.sender}}: ${{it.text}}" }},
                        usedApiName = "Zalo ĐT"
                    )
                    return@schedule
                }}
                val replyText = aiResult.first.trim()
                val apiName = aiResult.second
                if (replyText.isEmpty() || replyText.equals("NO_REPLY", ignoreCase = true)) {{
                    return@schedule
                }}

                val key = latestKeyByTarget[tKey] ?: ""
                val rawTitle = latestTitleByTarget[tKey] ?: target.name
                val sent = sendQuickReply(applicationContext, key, rawTitle, replyText)
                val triggerSummary = batch.take(3).joinToString(" | ") {{ "${{it.sender}}: ${{it.text}}" }}
                if (sent) {{
                    lastNativeReplyAt[tKey] = System.currentTimeMillis()
                    synchronized(hist) {{
                        hist.add("Tôi: $replyText")
                        while (hist.size > 16) hist.removeAt(0)
                    }}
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
                    if (target.speakNotification && !tempMuted && !ZaloKeepAliveService.isVoiceTempMuted(applicationContext)) {{
                        val spokenAll = "Đã trả lời ${{target.name}}: $replyText"
                        speakNative(spokenAll, target.voiceVolume, streamName, rate, boostDb, maxVol)
                    }}
                }} else if (MainActivity.isFlutterAttached()) {{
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
                }} else {{
                    appendNativeLog(
                        applicationContext,
                        true,
                        target.name,
                        "Chưa gửi được trả lời nhanh (Nền)",
                        "Thông báo Zalo từ '${{target.name}}' không có nút Trả lời nhanh hoặc đã hết hạn. Nội dung AI soạn: '$replyText'",
                        triggerSummary,
                        "$apiName • Zalo ĐT Nền"
                    )
                }}
            }} catch (e: Exception) {{
                appendNativeLog(
                    applicationContext,
                    true,
                    target.name,
                    "Lỗi tự trả lời nền",
                    e.message ?: "Lỗi không xác định",
                    "",
                    "Zalo ĐT Nền"
                )
            }}
        }}, delayMs, TimeUnit.MILLISECONDS)
        debounceTasks[tKey] = future
    }}

    override fun onNotificationPosted(sbn: StatusBarNotification?) {{
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (!zaloPackages.contains(pkg)) return

        val notification = sbn.notification ?: return
        val channelId = if (Build.VERSION.SDK_INT >= 26) (notification.channelId ?: "") else ""
        val category = notification.category ?: ""
        val isGroupSummary = (notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        val isOngoing = (notification.flags and Notification.FLAG_ONGOING_EVENT) != 0
        val extras = notification.extras ?: return
        val extraKeys = try {{ extras.keySet().sorted() }} catch (_: Exception) {{ emptyList() }}
        val convTitleRaw = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE) ?: "").toString().trim()
        val plainTitleRaw = (extras.getCharSequence(Notification.EXTRA_TITLE) ?: "").toString().trim()
        val rawTitle = if (convTitleRaw.isNotEmpty()) convTitleRaw else plainTitleRaw
        val title = stripCountSuffix(rawTitle)
        val isGroupConv = extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false) || convTitleRaw.isNotEmpty()
        val earlyHasReply = notification.actions?.any {{ a -> a.remoteInputs?.isNotEmpty() == true }} == true

        if (isGroupSummary) {{
            recordDebugSnapshot(pkg, channelId, category, notification.flags, true, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:group_summary")
            return
        }}
        if (isOngoing) {{
            recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:ongoing")
            return
        }}
        ensureLearnedChannelsLoaded(applicationContext)
        val isAlreadyLearnedCh = channelId.isNotEmpty() && learnedMsgChannels.contains(channelId)
        val hasMessagingBundle = extras.containsKey(Notification.EXTRA_MESSAGES)
        val blockedReason = if (isAlreadyLearnedCh) null else isBlockedNonMessageChannelOrCategory(notification)
        if (blockedReason != null) {{
            recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:$blockedReason")
            return
        }}
        // Tự học channelId tin nhắn thật ngay khi phát hiện thông báo có nút QuickReply (RemoteInput) hoặc MessagingStyle
        if (channelId.isNotEmpty() && (earlyHasReply || hasMessagingBundle)) {{
            learnMessageChannel(applicationContext, channelId)
        }} else if (channelId.isNotEmpty() && learnedMsgChannels.isNotEmpty() && !isAlreadyLearnedCh) {{
            val chLow = channelId.lowercase()
            val looksLikeMsg = chLow.contains("msg") || chLow.contains("chat") || chLow.contains("message") || chLow.contains("group") || chLow.contains("inbox")
            if (!looksLikeMsg) {{
                recordDebugSnapshot(pkg, channelId, category, notification.flags, false, isGroupConv, title, convTitleRaw, extraKeys, 0, earlyHasReply, "dropped:unlearned_non_reply_channel:$channelId")
                return
            }}
        }}
        if (title.isEmpty()) return

        var selfDisplayName = (extras.getCharSequence(Notification.EXTRA_SELF_DISPLAY_NAME) ?: "").toString().trim()
        if (selfDisplayName.isEmpty() && Build.VERSION.SDK_INT >= 28) {{
            try {{
                val mePerson = if (Build.VERSION.SDK_INT >= 33) {{
                    extras.getParcelable(Notification.EXTRA_MESSAGING_PERSON, Person::class.java)
                }} else {{
                    @Suppress("DEPRECATION")
                    extras.getParcelable(Notification.EXTRA_MESSAGING_PERSON) as? Person
                }}
                selfDisplayName = mePerson?.name?.toString()?.trim() ?: ""
            }} catch (_: Exception) {{}}
        }}

        val extracted = mutableListOf<Map<String, Any>>()

        // 1. Đọc đầy đủ mảng EXTRA_MESSAGES (MessagingStyle Android)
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
                    val lowSender = msgSender.lowercase()
                    if (lowSender in setOf("bạn", "tôi", "me", "you") || (selfDisplayName.isNotEmpty() && msgSender.equals(selfDisplayName, ignoreCase = true))) {{
                        continue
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

        // 2. Fallback: EXTRA_TEXT_LINES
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

        cacheZaloContentIntent(title, notification.contentIntent)
        val now = System.currentTimeMillis()
        selfEchoCache.entries.removeIf {{ now - it.value > 120000L }}
        val normTitle = normalizeTitle(title)
        val freshItems = mutableListOf<Map<String, Any>>()
        for (item in extracted) {{
            val itemText = (item["text"] as? String) ?: continue
            val lowItem = itemText.lowercase()
            if (selfEchoCache.containsKey("$normTitle|$lowItem")) continue
            val itemTs = (item["timestamp"] as? Long) ?: sbn.postTime
            val exactKey = "$normTitle|$lowItem|${{itemTs / 1000L}}"
            val prevExact = recentDedup[exactKey]
            if (prevExact != null && now - prevExact < 60000L) continue
            val burstKey = "$normTitle|$lowItem"
            val prevBurst = recentDedup[burstKey]
            if (prevBurst != null && now - prevBurst < 3500L) continue
            recentDedup[exactKey] = now
            recentDedup[burstKey] = now
            freshItems.add(item)
        }}
        if (recentDedup.size > 250) {{
            recentDedup.entries.removeIf {{ now - it.value > 180000L }}
        }}
        if (freshItems.isEmpty()) return

        acquireShortWakeLock(applicationContext, 30000L)

        // Xử lý tự trả lời & đọc giọng nói TRỰC TIẾP bằng Native Kotlin (chạy 100% ở màn hình khóa & màn hình chính)
        var handledByNative = false
        val (settingsJson, targetsList) = loadFlutterPrefs()
        if (settingsJson != null && settingsJson.optBoolean("phoneNotifListenerEnabled", true)) {{
            val matched = matchTarget(title, targetsList)
            if (matched != null) {{
                val tKey = normalizeTitle(matched.name)
                val prevKey = latestKeyByTarget[tKey]
                val prevValid = prevKey != null && (replyByKey[prevKey]?.let {{ now - it.timestamp <= REPLY_TTL_MS }} == true)
                if (hasReplyAction || !prevValid) {{
                    latestKeyByTarget[tKey] = sbn.key
                }}
                latestTitleByTarget[tKey] = title
                synchronized(debounceBuffers) {{
                    val buf = debounceBuffers.computeIfAbsent(tKey) {{ mutableListOf() }}
                    for (it in freshItems) {{
                        buf.add(
                            BufferedMsg(
                                sender = (it["sender"] as? String) ?: title,
                                text = (it["text"] as? String) ?: "",
                                timestamp = (it["timestamp"] as? Long) ?: sbn.postTime
                            )
                        )
                    }}
                }}
                val lockAutoReply = settingsJson.optBoolean("lockScreenAutoReplyEnabled", true)
                val globalPaused = settingsJson.optBoolean("globalAutoReplyPaused", false) || ZaloKeepAliveService.isAutoReplyPaused(applicationContext)
                val cachedByKeyValid = replyByKey[latestKeyByTarget[tKey] ?: sbn.key]?.let {{ now - it.timestamp <= REPLY_TTL_MS }} == true
                val cachedByTitleValid = replyByTitle[normTitle]?.let {{ now - it.timestamp <= REPLY_TTL_MS }} == true
                val canQuickReply = hasReplyAction || cachedByKeyValid || cachedByTitleValid
                if (lockAutoReply && !globalPaused && matched.autoReplyEnabled && canQuickReply) {{
                    handledByNative = true
                }}
                val dynDelay = if (freshItems.size == 1 && isPotentialBurstStarterNative((freshItems.last()["text"] as? String) ?: "")) 3800L else 2500L
                scheduleNativeFlush(matched, settingsJson, delayMs = dynDelay)
            }}
        }}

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
    }}
}}
"""
    (target.parent / "ZaloNotificationListenerService.kt").write_text(listener_kt, encoding="utf-8")

    # Generate ZaloKeepAliveService.kt + ZaloKeepAliveActionReceiver (4-button Quick Control Notification Bar)
    keepalive_kt = f"""package {pkg_name}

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

class ZaloKeepAliveService : Service() {{
    companion object {{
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

        fun isNotificationsTempMuted(context: Context): Boolean {{
            return try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_TEMP_MUTE, false)
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun setNotificationsTempMuted(context: Context, muted: Boolean) {{
            try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_TEMP_MUTE, muted)
                    .apply()
            }} catch (_: Exception) {{}}
        }}

        fun isVoiceTempMuted(context: Context): Boolean {{
            return try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_VOICE_MUTED, false)
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun setVoiceTempMuted(context: Context, muted: Boolean) {{
            try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_VOICE_MUTED, muted)
                    .apply()
            }} catch (_: Exception) {{}}
        }}

        fun isAutoReplyPaused(context: Context): Boolean {{
            return try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getBoolean(KEY_AUTO_REPLY_PAUSED, false)
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun setAutoReplyPaused(context: Context, paused: Boolean) {{
            try {{
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_AUTO_REPLY_PAUSED, paused)
                    .apply()
            }} catch (_: Exception) {{}}
        }}

        fun syncAutoReplyPausedToFlutterPrefs(context: Context, paused: Boolean) {{
            try {{
                val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val raw = fp.getString("flutter.zalo_ai_settings_v1", null) ?: return
                val obj = JSONObject(raw)
                obj.put("globalAutoReplyPaused", paused)
                fp.edit().putString("flutter.zalo_ai_settings_v1", obj.toString()).apply()
            }} catch (_: Exception) {{}}
        }}

        fun createChannelIfNeeded(context: Context) {{
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                try {{ nm.deleteNotificationChannel(OLD_CHANNEL_ID) }} catch (_: Exception) {{}}
                try {{ nm.deleteNotificationChannel(OLD_CHANNEL_MIN_ID) }} catch (_: Exception) {{}}
                if (nm.getNotificationChannel(CHANNEL_ID) == null) {{
                    val ch = NotificationChannel(
                        CHANNEL_ID,
                        "Thanh điều khiển nhanh (Zalo Tools)",
                        NotificationManager.IMPORTANCE_LOW
                    ).apply {{
                        description = "Thanh 4 nút bật/tắt nhanh Thông báo, Giọng đọc, Tự trả lời AI và Hỏi AI"
                        setShowBadge(false)
                        setSound(null, null)
                        enableVibration(false)
                        lockscreenVisibility = Notification.VISIBILITY_SECRET
                    }}
                    nm.createNotificationChannel(ch)
                }}
            }}
        }}

        fun buildNotification(context: Context): Notification {{
            createChannelIfNeeded(context)
            val isNotifMuted = isNotificationsTempMuted(context)
            val isVoiceMuted = isVoiceTempMuted(context)
            val isAutoPaused = isAutoReplyPaused(context)

            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            }} else {{
                PendingIntent.FLAG_UPDATE_CURRENT
            }}

            val openIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val openPi = if (openIntent != null) {{
                PendingIntent.getActivity(context, 0, openIntent, pendingFlags)
            }} else {{
                null
            }}

            val toggleNotifPi = PendingIntent.getBroadcast(
                context,
                201,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_TOGGLE_MUTE_NOTIF
                }},
                pendingFlags
            )
            val toggleVoicePi = PendingIntent.getBroadcast(
                context,
                202,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_TOGGLE_VOICE_MUTE
                }},
                pendingFlags
            )
            val toggleAutoPi = PendingIntent.getBroadcast(
                context,
                203,
                Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_TOGGLE_AUTO_REPLY
                }},
                pendingFlags
            )
            val openAiIntent = Intent(context, MainActivity::class.java).apply {{
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("extra_open_target", "ai_chat")
            }}
            val openAiPi = PendingIntent.getActivity(context, 204, openAiIntent, pendingFlags)

            val rv = RemoteViews(context.packageName, R.layout.notif_keep_alive_bar).apply {{
                if (openPi != null) {{
                    setOnClickPendingIntent(R.id.btn_brand_open, openPi)
                }}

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
            }}

            val statusSummary = buildString {{
                append(if (isNotifMuted) "T.báo: TẮT" else "T.báo: BẬT")
                append(" • ")
                append(if (isVoiceMuted) "Giọng: IM" else "Giọng: BẬT")
                append(" • ")
                append(if (isAutoPaused) "Auto: DỪNG" else "Auto: BẬT")
            }}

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
                .apply {{ if (openPi != null) setContentIntent(openPi) }}
                .build()
        }}

        fun refreshNotification(context: Context) {{
            try {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                nm.notify(NOTIF_ID, buildNotification(context))
            }} catch (_: Exception) {{}}
        }}

        fun start(context: Context) {{
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                context.startForegroundService(intent)
            }} else {{
                context.startService(intent)
            }}
        }}

        fun getMutedMessageSigs(context: Context): List<String> {{
            return try {{
                val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getString(KEY_MUTED_MSG_SIGS, "[]") ?: "[]"
                val arr = org.json.JSONArray(raw)
                val out = mutableListOf<String>()
                for (i in 0 until arr.length()) {{
                    val s = arr.optString(i, "").trim()
                    if (s.isNotEmpty()) out.add(s)
                }}
                out
            }} catch (_: Exception) {{
                emptyList()
            }}
        }}

        fun addMutedMessageSig(context: Context, sig: String) {{
            val clean = sig.trim()
            if (clean.isEmpty()) return
            try {{
                val current = getMutedMessageSigs(context).toMutableList()
                if (!current.contains(clean)) {{
                    current.add(clean)
                    while (current.size > 200) current.removeAt(0)
                    val arr = org.json.JSONArray()
                    current.forEach {{ arr.put(it) }}
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putString(KEY_MUTED_MSG_SIGS, arr.toString()).apply()
                }}
            }} catch (_: Exception) {{}}
        }}

        fun removeMutedMessageSig(context: Context, sig: String) {{
            val clean = sig.trim()
            if (clean.isEmpty()) return
            try {{
                val current = getMutedMessageSigs(context).toMutableList()
                if (current.removeAll {{ it == clean }}) {{
                    val arr = org.json.JSONArray()
                    current.forEach {{ arr.put(it) }}
                    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit().putString(KEY_MUTED_MSG_SIGS, arr.toString()).apply()
                }}
            }} catch (_: Exception) {{}}
        }}

        fun enqueuePendingAlertAction(
            context: Context,
            actionType: String,
            target: String,
            title: String,
            snippet: String
        ) {{
            try {{
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_ALERT_ACTIONS, "[]") ?: "[]"
                val arr = org.json.JSONArray(raw)
                val obj = org.json.JSONObject().apply {{
                    put("action", actionType)
                    put("target", target)
                    put("title", title)
                    put("snippet", snippet)
                }}
                arr.put(obj)
                while (arr.length() > 60) {{
                    arr.remove(0)
                }}
                prefs.edit().putString(KEY_PENDING_ALERT_ACTIONS, arr.toString()).apply()
            }} catch (_: Exception) {{}}
        }}

        fun consumePendingAlertActions(context: Context): List<Map<String, String>> {{
            return try {{
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_ALERT_ACTIONS, "[]") ?: "[]"
                prefs.edit().remove(KEY_PENDING_ALERT_ACTIONS).apply()
                val arr = org.json.JSONArray(raw)
                val out = mutableListOf<Map<String, String>>()
                for (i in 0 until arr.length()) {{
                    val o = arr.optJSONObject(i) ?: continue
                    out.add(
                        mapOf(
                            "action" to o.optString("action", ""),
                            "target" to o.optString("target", ""),
                            "title" to o.optString("title", ""),
                            "snippet" to o.optString("snippet", "")
                        )
                    )
                }}
                out
            }} catch (_: Exception) {{
                emptyList()
            }}
        }}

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
        ): Boolean {{
            return try {{
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                    if (nm.getNotificationChannel(channelId) == null) {{
                        val ch = NotificationChannel(
                            channelId,
                            channelName,
                            NotificationManager.IMPORTANCE_HIGH
                        ).apply {{
                            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                            enableVibration(true)
                        }}
                        nm.createNotificationChannel(ch)
                    }}
                }}
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                }} else {{
                    PendingIntent.FLAG_UPDATE_CURRENT
                }}
                val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {{
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                }} ?: Intent(context, MainActivity::class.java)
                val openPi = PendingIntent.getActivity(context, (notifId and 0x7FFF) + 40000, launchIntent, piFlags)

                val muteIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_ALERT_MUTE_ITEM
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }}
                val mutePi = PendingIntent.getBroadcast(context, (notifId and 0x7FFF) * 2 + 1, muteIntent, piFlags)

                val doneIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_ALERT_MARK_DONE
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }}
                val donePi = PendingIntent.getBroadcast(context, (notifId and 0x3FFF) * 3 + 2, doneIntent, piFlags)

                val cancelIntent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                    action = ACTION_ALERT_CANCEL_ITEM
                    putExtra("notifId", notifId)
                    putExtra("sig", sig)
                    putExtra("target", target)
                    putExtra("title", rawTitle)
                    putExtra("snippet", snippet)
                }}
                val cancelPi = PendingIntent.getBroadcast(context, (notifId and 0x3FFF) * 3 + 3, cancelIntent, piFlags)

                val cleanTitle = title
                    .replace("🚨 ", "")
                    .replace("🔔 ", "")
                    .replace("📌 ", "")
                    .replace("📅 ", "")
                    .trim()
                val accentColor = if (urgent) 0xFFDC2626.toInt() else 0xFF0068FF.toInt()
                val subTxt = summary.ifBlank {{ if (target.isNotBlank()) target else "Việc & Hẹn" }}
                val builder = NotificationCompat.Builder(context, channelId)
                    .setSmallIcon(android.R.drawable.ic_popup_reminder)
                    .setColor(accentColor)
                    .setSubText(subTxt)
                    .setContentTitle(cleanTitle.ifBlank {{ title }})
                    .setContentText(body)
                    .setStyle(
                        NotificationCompat.BigTextStyle()
                            .setBigContentTitle(cleanTitle.ifBlank {{ title }})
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
                if (includeDone) {{
                    builder.addAction(0, "Hoàn thành", donePi)
                    builder.addAction(0, "Hủy", cancelPi)
                    builder.addAction(0, "Tắt TB", mutePi)
                }} else {{
                    builder.addAction(0, "Đã xem", mutePi)
                }}

                nm.notify(notifId, builder.build())
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun isMessageSigMuted(context: Context, sig: String): Boolean {{
            val clean = sig.trim()
            if (clean.isEmpty()) return false
            return getMutedMessageSigs(context).contains(clean)
        }}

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
        ): Boolean {{
            if (triggerAtMs <= System.currentTimeMillis() + 500L) return false
            return try {{
                val am = context.getSystemService(Context.ALARM_SERVICE) as? android.app.AlarmManager ?: return false
                val intent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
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
                }}
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                }} else {{
                    PendingIntent.FLAG_UPDATE_CURRENT
                }}
                val pi = PendingIntent.getBroadcast(context, alarmRequestCode, intent, piFlags)
                try {{
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {{
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                            am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                        }} else {{
                            am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                        }}
                    }} else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                        am.setExactAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }} else {{
                        am.setExact(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }}
                }} catch (_: SecurityException) {{
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                        am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }} else {{
                        am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                    }}
                }}
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun cancelNativeScheduledAlerts(context: Context, baseId: Int, maxSlots: Int = 10) {{
            if (baseId <= 0) return
            try {{
                val am = context.getSystemService(Context.ALARM_SERVICE) as? android.app.AlarmManager
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                }} else {{
                    PendingIntent.FLAG_NO_CREATE
                }}
                val slots = maxSlots.coerceIn(1, 12)
                for (k in 0 until slots) {{
                    val reqCode = (baseId and 0x1FFFF) * 10 + k
                    val intent = Intent(context, ZaloKeepAliveActionReceiver::class.java).apply {{
                        action = ACTION_FIRE_SCHEDULED_ALERT
                    }}
                    val pi = PendingIntent.getBroadcast(context, reqCode, intent, piFlags)
                    if (pi != null) {{
                        am?.cancel(pi)
                        pi.cancel()
                    }}
                }}
                if (baseId != 9901) {{
                    nm?.cancel(baseId)
                }}
            }} catch (_: Exception) {{}}
        }}

        fun stop(context: Context) {{
            val intent = Intent(context, ZaloKeepAliveService::class.java)
            context.stopService(intent)
        }}
    }}

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {{
        when (intent?.action) {{
            ACTION_TOGGLE_MUTE_NOTIF -> {{
                setNotificationsTempMuted(this, !isNotificationsTempMuted(this))
                MainActivity.dispatchQuickControlsChanged(this)
            }}
            ACTION_TOGGLE_VOICE_MUTE -> {{
                setVoiceTempMuted(this, !isVoiceTempMuted(this))
                MainActivity.dispatchQuickControlsChanged(this)
            }}
            ACTION_TOGGLE_AUTO_REPLY -> {{
                val next = !isAutoReplyPaused(this)
                setAutoReplyPaused(this, next)
                syncAutoReplyPausedToFlutterPrefs(this, next)
                MainActivity.dispatchQuickControlsChanged(this)
            }}
        }}
        val notif = buildNotification(this)
        if (Build.VERSION.SDK_INT >= 34) {{
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        }} else {{
            startForeground(NOTIF_ID, notif)
        }}
        ensureBgUpdateSchedulerStarted()
        return START_STICKY
    }}

    override fun onDestroy() {{
        try {{ bgUpdateScheduler?.shutdownNow() }} catch (_: Exception) {{}}
        bgUpdateScheduler = null
        super.onDestroy()
    }}

    private var bgUpdateScheduler: java.util.concurrent.ScheduledExecutorService? = null

    private fun ensureBgUpdateSchedulerStarted() {{
        if (bgUpdateScheduler != null) return
        try {{
            val exec = java.util.concurrent.Executors.newSingleThreadScheduledExecutor()
            bgUpdateScheduler = exec
            exec.scheduleWithFixedDelay({{
                try {{ runBackgroundUpdateCheck() }} catch (_: Exception) {{}}
            }}, 90L, 4L * 60L * 60L, java.util.concurrent.TimeUnit.SECONDS)
        }} catch (_: Exception) {{}}
    }}

    private fun compareSemVer(latest: String, current: String): Int {{
        val re = Regex("(\\\\d+)\\\\.(\\\\d+)(?:\\\\.(\\\\d+))?")
        val m1 = re.find(latest) ?: return 0
        val m2 = re.find(current) ?: return 0
        for (i in 1..3) {{
            val a = m1.groupValues.getOrNull(i)?.toIntOrNull() ?: 0
            val b = m2.groupValues.getOrNull(i)?.toIntOrNull() ?: 0
            if (a != b) return a.compareTo(b)
        }}
        return 0
    }}

    private fun runBackgroundUpdateCheck() {{
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!flutterPrefs.getBoolean("flutter.zalo_ai_auto_update_enabled_v1", true)) return

        val updateDir = java.io.File(filesDir, "updates")
        if (!updateDir.exists()) updateDir.mkdirs()

        // Tránh xung đột nếu foreground Flutter đang ghi tệp .apk.part (sửa trong 120s gần nhất)
        val now = System.currentTimeMillis()
        val activePart = updateDir.listFiles()?.any {{ f ->
            f.isFile && f.name.endsWith(".apk.part") && (now - f.lastModified()) < 120_000L
        }} == true
        if (activePart) return

        val currentVer = try {{
            packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
        }} catch (_: Exception) {{ "0.0.0" }}

        val owner = "ngoctusl"
        val repo = "Zalo-tools---DNT-Mobile"
        val savedEtag = flutterPrefs.getString("flutter.zalo_ai_update_etag_v1", null)
        val savedJsonStr = flutterPrefs.getString("flutter.zalo_ai_update_json_v1", null)

        var latestVer = ""
        var apkUrl = ""
        var expectedSize = 0L
        var expectedSha256 = ""
        var releaseNotes = ""

        try {{
            val apiUrl = java.net.URL("https://api.github.com/repos/$owner/$repo/releases/latest")
            val conn = (apiUrl.openConnection() as java.net.HttpURLConnection).apply {{
                requestMethod = "GET"
                connectTimeout = 15000
                readTimeout = 15000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                if (!savedEtag.isNullOrBlank() && !savedJsonStr.isNullOrBlank()) {{
                    setRequestProperty("If-None-Match", savedEtag)
                }}
            }}
            val code = conn.responseCode
            var jsonBody: String? = null
            if (code == 304 && !savedJsonStr.isNullOrBlank()) {{
                jsonBody = savedJsonStr
            }} else if (code == 200) {{
                jsonBody = conn.inputStream.bufferedReader().use {{ it.readText() }}
                val newEtag = conn.getHeaderField("ETag")
                flutterPrefs.edit()
                    .apply {{
                        if (!newEtag.isNullOrBlank()) putString("flutter.zalo_ai_update_etag_v1", newEtag)
                        putString("flutter.zalo_ai_update_json_v1", jsonBody)
                    }}
                    .apply()
            }} else if (code == 403 || code == 429) {{
                // Dự phòng khi gặp 403/Rate Limit: gọi /releases/latest với followRedirects=false
                val webConn = (java.net.URL("https://github.com/$owner/$repo/releases/latest").openConnection() as java.net.HttpURLConnection).apply {{
                    requestMethod = "GET"
                    instanceFollowRedirects = false
                    connectTimeout = 15000
                    readTimeout = 15000
                    setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                }}
                val loc = webConn.getHeaderField("Location") ?: ""
                webConn.disconnect()
                val tagM = Regex("/releases/tag/[vV]?(\\\\d+\\\\.\\\\d+\\\\.\\\\d+)").find(loc)
                if (tagM != null) {{
                    latestVer = tagM.groupValues[1]
                    apkUrl = "https://github.com/$owner/$repo/releases/download/v$latestVer/Zalo-Tools-DNT-v$latestVer-Android.apk"
                    try {{
                        val headConn = (java.net.URL(apkUrl).openConnection() as java.net.HttpURLConnection).apply {{
                            requestMethod = "HEAD"
                            instanceFollowRedirects = true
                            connectTimeout = 15000
                            readTimeout = 15000
                            setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                        }}
                        if (headConn.responseCode in 200..299) {{
                            expectedSize = headConn.contentLengthLong.coerceAtLeast(0L)
                        }}
                        headConn.disconnect()
                    }} catch (_: Exception) {{}}
                }}
            }}
            conn.disconnect()

            if (!jsonBody.isNullOrBlank()) {{
                val obj = org.json.JSONObject(jsonBody)
                val tag = obj.optString("tag_name", "").trim()
                val m = Regex("(\\\\d+\\\\.\\\\d+\\\\.\\\\d+)").find(tag)
                latestVer = m?.groupValues?.get(1) ?: tag.removePrefix("v").removePrefix("V")
                releaseNotes = obj.optString("body", "")
                val assets = obj.optJSONArray("assets")
                if (assets != null) {{
                    for (i in 0 until assets.length()) {{
                        val a = assets.optJSONObject(i) ?: continue
                        val name = a.optString("name", "")
                        if (name.lowercase().endsWith(".apk")) {{
                            apkUrl = a.optString("browser_download_url", "")
                            expectedSize = a.optLong("size", 0L)
                            val dig = a.optString("digest", "").trim()
                            if (dig.lowercase().startsWith("sha256:")) {{
                                val h = dig.substring(7).trim()
                                if (h.length == 64) expectedSha256 = h
                            }}
                            break
                        }}
                    }}
                }}
            }}
        }} catch (_: Exception) {{
            return
        }}

        if (latestVer.isBlank() || apkUrl.isBlank() || compareSemVer(latestVer, currentVer) <= 0) return

        val safeVer = latestVer.replace(Regex("[^0-9A-Za-z._-]"), "_")
        val outFile = java.io.File(updateDir, "zalo_tools_dnt_v$safeVer.apk")
        val tmpFile = java.io.File(updateDir, "zalo_tools_dnt_v$safeVer.apk.part")

        // Kiểm tra lại file .apk đã lưu sẵn trước khi báo sẵn sàng cài
        if (outFile.exists()) {{
            val check = MainActivity.verifyApkIntegrityStatic(this, outFile.absolutePath, expectedSize, expectedSha256)
            if (check["ok"] == true) {{
                val sizeLbl = String.format(java.util.Locale.US, "%.1f MB", outFile.length() / (1024.0 * 1024.0))
                MainActivity.showUpdateReadyNotifStatic(this, latestVer, outFile.absolutePath, releaseNotes, sizeLbl)
                return
            }} else {{
                try {{ outFile.delete() }} catch (_: Exception) {{}}
            }}
        }}

        // Dọn các file .apk bản cũ
        updateDir.listFiles()?.forEach {{ f ->
            if (f.isFile && f.name.endsWith(".apk") && f.name != outFile.name) {{
                try {{ f.delete() }} catch (_: Exception) {{}}
            }}
        }}

        // Tải an toàn: Atomic .part + Range Resume + Fail-Fast Header/Magic/Overflow + Streaming SHA-256 + 3x clean retry
        for (attempt in 0 until 3) {{
            var conn: java.net.HttpURLConnection? = null
            try {{
                var existing = if (tmpFile.exists()) tmpFile.length() else 0L
                if (existing > 0L) {{
                    var validPartHead = false
                    if (existing >= 4L && (expectedSize <= 0L || existing < expectedSize)) {{
                        try {{
                            val h = ByteArray(4)
                            java.io.FileInputStream(tmpFile).use {{ fis ->
                                if (fis.read(h) == 4 && h[0] == 0x50.toByte() && h[1] == 0x4B.toByte() && h[2] == 0x03.toByte() && h[3] == 0x04.toByte()) {{
                                    validPartHead = true
                                }}
                            }}
                        }} catch (_: Exception) {{}}
                    }}
                    if (!validPartHead) {{
                        try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                        existing = 0L
                    }}
                }}

                conn = (java.net.URL(apkUrl).openConnection() as java.net.HttpURLConnection).apply {{
                    requestMethod = "GET"
                    instanceFollowRedirects = true
                    connectTimeout = 25000
                    readTimeout = 45000
                    setRequestProperty("User-Agent", "ZaloToolsDNT/$currentVer")
                    if (existing > 0L) {{
                        setRequestProperty("Range", "bytes=$existing-")
                    }}
                }}
                val code = conn.responseCode
                if (code == 416) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    conn.disconnect()
                    Thread.sleep(1500L)
                    continue
                }}
                if (code !in 200..299) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                val ctype = (conn.contentType ?: "").lowercase()
                if (ctype.startsWith("text/") || ctype.contains("application/json")) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                val isResume = (code == 206 && existing > 0L)
                if (!isResume && existing > 0L) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    existing = 0L
                }}
                val respLen = conn.contentLengthLong
                if (expectedSize > 0L && respLen > 0L && (existing + respLen) != expectedSize) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    conn.disconnect()
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                val totalTarget = if (expectedSize > 0L) expectedSize else if (respLen > 0L) (existing + respLen) else 0L
                val md = java.security.MessageDigest.getInstance("SHA-256")
                if (isResume && existing > 0L) {{
                    val preBuf = ByteArray(65536)
                    java.io.FileInputStream(tmpFile).use {{ fis ->
                        while (true) {{
                            val r = fis.read(preBuf)
                            if (r <= 0) break
                            md.update(preBuf, 0, r)
                        }}
                    }}
                }}

                var received = existing
                var checkedHead = isResume
                var lastNotifMs = 0L
                val buf = ByteArray(65536)
                var aborted = false

                conn.inputStream.use {{ inp ->
                    java.io.FileOutputStream(tmpFile, isResume).use {{ fos ->
                        while (true) {{
                            val n = inp.read(buf)
                            if (n <= 0) break
                            if (!checkedHead) {{
                                checkedHead = true
                                val isPk = n >= 4 && buf[0] == 0x50.toByte() && buf[1] == 0x4B.toByte() && buf[2] == 0x03.toByte() && buf[3] == 0x04.toByte()
                                if (!isPk) {{
                                    aborted = true
                                    break
                                }}
                            }}
                            received += n
                            if (expectedSize > 0L && received > expectedSize) {{
                                aborted = true
                                break
                            }}
                            md.update(buf, 0, n)
                            fos.write(buf, 0, n)
                            val tNow = System.currentTimeMillis()
                            if (tNow - lastNotifMs >= 700L) {{
                                lastNotifMs = tNow
                                val pct = if (totalTarget > 0L) ((received * 100L) / totalTarget).toInt().coerceIn(0, 100) else -1
                                MainActivity.showUpdateProgressNotifStatic(this, latestVer, pct, received, totalTarget)
                            }}
                        }}
                        fos.flush()
                    }}
                }}
                conn.disconnect()

                if (aborted) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                val streamSha = md.digest().joinToString("") {{ "%02x".format(it) }}
                if (expectedSha256.length == 64 && !streamSha.equals(expectedSha256, ignoreCase = true)) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                val check = MainActivity.verifyApkIntegrityStatic(this, tmpFile.absolutePath, expectedSize, expectedSha256)
                if (check["ok"] != true) {{
                    try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                    MainActivity.cancelUpdateProgressNotifStatic(this)
                    Thread.sleep(if (attempt == 0) 1500L else 3000L)
                    continue
                }}

                if (outFile.exists()) try {{ outFile.delete() }} catch (_: Exception) {{}}
                if (tmpFile.renameTo(outFile)) {{
                    val sizeLbl = String.format(java.util.Locale.US, "%.1f MB", outFile.length() / (1024.0 * 1024.0))
                    MainActivity.showUpdateReadyNotifStatic(this, latestVer, outFile.absolutePath, releaseNotes, sizeLbl)
                    return
                }}
            }} catch (_: Exception) {{
                try {{ conn?.disconnect() }} catch (_: Exception) {{}}
                try {{ tmpFile.delete() }} catch (_: Exception) {{}}
                MainActivity.cancelUpdateProgressNotifStatic(this)
                if (attempt < 2) {{
                    try {{ Thread.sleep(if (attempt == 0) 1500L else 3000L) }} catch (_: Exception) {{}}
                }}
            }}
        }}
        MainActivity.cancelUpdateProgressNotifStatic(this)
    }}
}}

class ZaloKeepAliveActionReceiver : BroadcastReceiver() {{
    override fun onReceive(context: Context, intent: Intent?) {{
        val appCtx = context.applicationContext
        when (intent?.action) {{
            ZaloKeepAliveService.ACTION_TOGGLE_MUTE_NOTIF -> {{
                val next = !ZaloKeepAliveService.isNotificationsTempMuted(appCtx)
                ZaloKeepAliveService.setNotificationsTempMuted(appCtx, next)
                if (next && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    try {{
                        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        nm?.activeNotifications?.forEach {{ sbn ->
                            if (sbn.id != 9901) {{
                                try {{ nm.cancel(sbn.tag, sbn.id) }} catch (_: Exception) {{}}
                            }}
                        }}
                    }} catch (_: Exception) {{}}
                }}
                ZaloKeepAliveService.refreshNotification(appCtx)
                MainActivity.dispatchQuickControlsChanged(appCtx)
                Toast.makeText(
                    appCtx,
                    if (next) "🔕 Đã tạm tắt thông báo Zalo Tools" else "🔔 Đã bật lại thông báo Zalo Tools",
                    Toast.LENGTH_SHORT
                ).show()
            }}
            ZaloKeepAliveService.ACTION_TOGGLE_VOICE_MUTE -> {{
                val next = !ZaloKeepAliveService.isVoiceTempMuted(appCtx)
                ZaloKeepAliveService.setVoiceTempMuted(appCtx, next)
                ZaloKeepAliveService.refreshNotification(appCtx)
                MainActivity.dispatchQuickControlsChanged(appCtx)
                Toast.makeText(
                    appCtx,
                    if (next) "🔇 Đã tạm tắt giọng đọc Zalo Tools" else "🔊 Đã bật lại giọng đọc Zalo Tools",
                    Toast.LENGTH_SHORT
                ).show()
            }}
            ZaloKeepAliveService.ACTION_TOGGLE_AUTO_REPLY -> {{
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
            }}
            ZaloKeepAliveService.ACTION_ALERT_MUTE_ITEM -> {{
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {{
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {{
                        nm?.cancel(notifId)
                        for (i in -3..3) {{
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {{
                                try {{ nm?.cancel(cand) }} catch (_: Exception) {{}}
                            }}
                        }}
                    }}
                }} catch (_: Exception) {{}}
                if (notifId > 0) {{
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }}
                if (sig.isNotBlank()) {{
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }}
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "mute_item", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "mute_item", target, title, snippet)
                Toast.makeText(appCtx, "🔕 Đã tắt thông báo tin này", Toast.LENGTH_SHORT).show()
            }}
            ZaloKeepAliveService.ACTION_ALERT_MARK_DONE -> {{
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {{
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {{
                        nm?.cancel(notifId)
                        for (i in -3..3) {{
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {{
                                try {{ nm?.cancel(cand) }} catch (_: Exception) {{}}
                            }}
                        }}
                    }}
                }} catch (_: Exception) {{}}
                if (notifId > 0) {{
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }}
                if (sig.isNotBlank()) {{
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }}
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "mark_done", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "mark_done", target, title, snippet)
                Toast.makeText(appCtx, "✅ Đã đánh dấu hoàn thành", Toast.LENGTH_SHORT).show()
            }}
            ZaloKeepAliveService.ACTION_ALERT_CANCEL_ITEM -> {{
                val notifId = intent.getIntExtra("notifId", -1)
                val sig = intent.getStringExtra("sig") ?: ""
                val target = intent.getStringExtra("target") ?: ""
                val title = intent.getStringExtra("title") ?: ""
                val snippet = intent.getStringExtra("snippet") ?: ""
                try {{
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0) {{
                        nm?.cancel(notifId)
                        for (i in -3..3) {{
                            val cand = notifId + i
                            if (cand > 0 && cand != 9901) {{
                                try {{ nm?.cancel(cand) }} catch (_: Exception) {{}}
                            }}
                        }}
                    }}
                }} catch (_: Exception) {{}}
                if (notifId > 0) {{
                    ZaloKeepAliveService.cancelNativeScheduledAlerts(appCtx, notifId, 10)
                }}
                if (sig.isNotBlank()) {{
                    ZaloKeepAliveService.addMutedMessageSig(appCtx, sig)
                }}
                ZaloKeepAliveService.enqueuePendingAlertAction(appCtx, "cancel_item", target, title, snippet)
                MainActivity.dispatchAlertAction(appCtx, "cancel_item", target, title, snippet)
                Toast.makeText(appCtx, "❌ Đã hủy lịch hẹn", Toast.LENGTH_SHORT).show()
            }}
            ZaloKeepAliveService.ACTION_FIRE_SCHEDULED_ALERT -> {{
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
                try {{
                    // Xóa thẻ cũ cùng notifId trước khi hiện thẻ lần mới (lần 2 tự thay thế lần 1, không chồng nhiều thẻ)
                    val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    if (notifId > 0 && notifId != 9901) {{
                        nm?.cancel(notifId)
                    }}
                }} catch (_: Exception) {{}}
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
            }}
        }}
    }}
}}
"""
    (target.parent / "ZaloKeepAliveService.kt").write_text(keepalive_kt, encoding="utf-8")

    bubble_kt = f"""package {pkg_name}

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

class ZaloBubbleActivity : Activity() {{
    override fun onCreate(savedInstanceState: Bundle?) {{
        super.onCreate(savedInstanceState)

        val targetName = intent.getStringExtra("targetName") ?: "Zalo"
        val incoming = intent.getStringExtra("incomingSummary") ?: ""
        val replyText = intent.getStringExtra("replyText") ?: ""
        val usedApi = intent.getStringExtra("usedApiName") ?: "Zalo Web"
        val autoOpen = intent.getBooleanExtra("autoOpenZalo", false)

        if (autoOpen) {{
            ZaloNotificationListenerService.openZaloConversation(this, targetName)
            finish()
            return
        }}

        val dp = resources.displayMetrics.density
        fun px(v: Int): Int = (v * dp).toInt()

        val root = LinearLayout(this).apply {{
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#F1F5F9"))
        }}

        val header = LinearLayout(this).apply {{
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0068FF"))
            setPadding(px(16), px(14), px(16), px(14))
        }}
        header.addView(TextView(this).apply {{
            text = "💬 $targetName"
            setTextColor(Color.WHITE)
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
        }})
        header.addView(TextView(this).apply {{
            text = "Bóng chat giả lập • $usedApi"
            setTextColor(Color.parseColor("#DBEAFE"))
            textSize = 12f
        }})
        root.addView(header)

        val scroll = ScrollView(this).apply {{
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }}
        val body = LinearLayout(this).apply {{
            orientation = LinearLayout.VERTICAL
            setPadding(px(14), px(14), px(14), px(14))
        }}

        if (incoming.isNotBlank()) {{
            val inCard = LinearLayout(this).apply {{
                orientation = LinearLayout.VERTICAL
                background = GradientDrawable().apply {{
                    setColor(Color.WHITE)
                    cornerRadius = px(12).toFloat()
                }}
                setPadding(px(12), px(10), px(12), px(10))
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                lp.bottomMargin = px(10)
                layoutParams = lp
            }}
            inCard.addView(TextView(this).apply {{
                text = "📩 Tin nhắn mới"
                setTextColor(Color.parseColor("#475569"))
                textSize = 12f
                setTypeface(null, Typeface.BOLD)
            }})
            inCard.addView(TextView(this).apply {{
                text = incoming
                setTextColor(Color.parseColor("#0F172A"))
                textSize = 14f
                setPadding(0, px(4), 0, 0)
            }})
            body.addView(inCard)
        }}

        if (replyText.isNotBlank()) {{
            val outCard = LinearLayout(this).apply {{
                orientation = LinearLayout.VERTICAL
                background = GradientDrawable().apply {{
                    setColor(Color.parseColor("#E0F2FE"))
                    cornerRadius = px(12).toFloat()
                }}
                setPadding(px(12), px(10), px(12), px(10))
            }}
            outCard.addView(TextView(this).apply {{
                text = "🤖 AI đã trả lời"
                setTextColor(Color.parseColor("#0369A1"))
                textSize = 12f
                setTypeface(null, Typeface.BOLD)
            }})
            outCard.addView(TextView(this).apply {{
                text = replyText
                setTextColor(Color.parseColor("#0F172A"))
                textSize = 14f
                setPadding(0, px(4), 0, 0)
            }})
            body.addView(outCard)
        }}

        scroll.addView(body)
        root.addView(scroll)

        val footer = LinearLayout(this).apply {{
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.WHITE)
            setPadding(px(12), px(10), px(12), px(10))
        }}

        val btnZalo = Button(this).apply {{
            text = "Mở Zalo"
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {{
                setColor(Color.parseColor("#0068FF"))
                cornerRadius = px(8).toFloat()
            }}
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {{
                marginEnd = px(8)
            }}
            setOnClickListener {{
                ZaloNotificationListenerService.openZaloConversation(this@ZaloBubbleActivity, targetName)
            }}
        }}
        val btnApp = Button(this).apply {{
            text = "Mở Trợ lý AI"
            setTextColor(Color.parseColor("#0F172A"))
            background = GradientDrawable().apply {{
                setColor(Color.parseColor("#E2E8F0"))
                cornerRadius = px(8).toFloat()
            }}
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener {{
                val launch = packageManager.getLaunchIntentForPackage(packageName)
                if (launch != null) startActivity(launch)
            }}
        }}
        footer.addView(btnZalo)
        footer.addView(btnApp)
        root.addView(footer)

        setContentView(root)
    }}
}}
"""
    (target.parent / "ZaloBubbleActivity.kt").write_text(bubble_kt, encoding="utf-8")

    a11y_kt = f"""package {pkg_name}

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

class ZaloAccessibilityService : AccessibilityService() {{
    companion object {{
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

        private val timeOnlyRegex = Regex("^\\\\d{{1,2}}:\\\\d{{2}}(\\\\s*(AM|PM|SA|CH))?$", RegexOption.IGNORE_CASE)
        private val fullDateTimeRegex = Regex("(\\\\d{{1,2}}):(\\\\d{{2}})\\\\s+(\\\\d{{1,2}})/(\\\\d{{1,2}})/(\\\\d{{4}})")
        private val dateOnlyRegex = Regex("(\\\\d{{1,2}})/(\\\\d{{1,2}})/(\\\\d{{4}})")
        private val trailingTimeRegex = Regex("\\\\s+(\\\\d{{1,2}}):(\\\\d{{2}})\\\\s*$")
        private val leadingTimeRegex = Regex("^(\\\\d{{1,2}}):(\\\\d{{2}})\\\\s+")
        private val fileAfterTagRegex = Regex("\\\\[File\\\\]\\\\s*([^\\\\n]+?\\\\.(pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt|csv))", RegexOption.IGNORE_CASE)
        private val fileTokenRegex = Regex("([A-Za-z0-9_\\\\-\\\\.\\\\u00C0-\\\\u024F\\\\u1E00-\\\\u1EFF]+\\\\.(pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt|csv))", RegexOption.IGNORE_CASE)
        private val statusNoiseRegex = Regex("\\\\[(i|s)\\\\]|Đã có trên máy|GỌI LẠI|Đã gửi|Đã nhận|Đã xem", RegexOption.IGNORE_CASE)

        fun isServiceEnabled(context: Context): Boolean {{
            return try {{
                val expected = ComponentName(context, ZaloAccessibilityService::class.java).flattenToString()
                val expectedShort = "${{context.packageName}}/.ZaloAccessibilityService"
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false
                enabled.split(':').any {{
                    val item = it.trim()
                    item.equals(expected, ignoreCase = true) || item.equals(expectedShort, ignoreCase = true)
                }}
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun openAccessibilitySettings(context: Context): Boolean {{
            return try {{
                val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun openZaloApp(context: Context): Boolean {{
            return try {{
                val pm = context.packageManager
                val launch = pm.getLaunchIntentForPackage("com.zing.zalo")
                    ?: pm.getLaunchIntentForPackage("com.zing.zalo.beta")
                    ?: return false
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(launch)
                true
            }} catch (_: Exception) {{
                false
            }}
        }}

        fun drainCapturedMessages(): List<Map<String, Any?>> {{
            return synchronized(pendingCaptured) {{
                val copy = pendingCaptured.toList()
                pendingCaptured.clear()
                copy
            }}
        }}

        private fun buildEpochMs(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long {{
            return try {{
                val cal = Calendar.getInstance()
                cal.set(Calendar.YEAR, year)
                cal.set(Calendar.MONTH, (month - 1).coerceIn(0, 11))
                cal.set(Calendar.DAY_OF_MONTH, day.coerceIn(1, 31))
                cal.set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
                cal.set(Calendar.MINUTE, minute.coerceIn(0, 59))
                cal.set(Calendar.SECOND, 0)
                cal.set(Calendar.MILLISECOND, 0)
                cal.timeInMillis
            }} catch (_: Exception) {{
                0L
            }}
        }}

        private fun findMatchingLocalZaloFile(fileName: String): String {{
            val clean = fileName.trim().lowercase()
            if (clean.isEmpty()) return ""
            val root = Environment.getExternalStorageDirectory() ?: return ""
            val dirs = listOf(
                File(root, "Download/Zalo"),
                File(root, "zalo/file"),
                File(root, "zalo/download"),
                File(root, "Documents/Zalo")
            )
            for (d in dirs) {{
                if (!d.exists() || !d.isDirectory) continue
                val exact = File(d, fileName.trim())
                if (exact.exists() && exact.isFile && exact.length() > 0L) {{
                    return exact.absolutePath
                }}
                val list = d.listFiles() ?: continue
                for (f in list) {{
                    if (!f.isFile || f.length() <= 0L) continue
                    val fn = f.name.lowercase()
                    if (fn == clean || fn.endsWith(clean) || clean.endsWith(fn)) return f.absolutePath
                }}
            }}
            return ""
        }}

        fun scanLocalZaloFiles(maxFiles: Int = 120): List<Map<String, Any?>> {{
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
            for ((dir, folderLabel) in scanDirs) {{
                if (!dir.exists() || !dir.isDirectory) continue
                val children = dir.listFiles() ?: continue
                for (f in children) {{
                    if (!f.isFile || f.length() <= 0L || f.name.startsWith(".")) continue
                    val p = f.absolutePath
                    if (seenPaths.add(p)) {{
                        allFiles.add(Triple(f, folderLabel, dir.name))
                    }}
                }}
            }}
            allFiles.sortByDescending {{ it.first.lastModified() }}
            val limit = maxFiles.coerceIn(10, 300)
            for (i in 0 until minOf(allFiles.size, limit)) {{
                val (f, folderLabel, folderName) = allFiles[i]
                val ext = f.extension.lowercase()
                val category = when (ext) {{
                    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "zip", "rar", "7z" -> "document"
                    "jpg", "jpeg", "png", "webp", "heic", "gif" -> "image"
                    "mp4", "mov", "mkv", "avi", "3gp" -> "video"
                    else -> if (folderLabel == "Ảnh") "image" else if (folderLabel == "Video") "video" else "document"
                }}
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
            }}
            return out
        }}
    }}

    private var lastParseAtMs: Long = 0L

    override fun onServiceConnected() {{
        super.onServiceConnected()
        isRunning = true
    }}

    override fun onUnbind(intent: Intent?): Boolean {{
        isRunning = false
        return super.onUnbind(intent)
    }}

    override fun onDestroy() {{
        isRunning = false
        super.onDestroy()
    }}

    override fun onInterrupt() {{}}

    private data class CapturedNode(
        val text: String,
        val rect: Rect,
        val viewId: String,
        val innerLeft: Int,
        val innerRight: Int
    )

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {{
        if (!captureEnabled) return
        val pkgName = event?.packageName?.toString() ?: ""
        if (pkgName.isNotEmpty() && !zaloPackages.contains(pkgName)) return

        val now = System.currentTimeMillis()
        if (now - lastParseAtMs < 380L) return
        lastParseAtMs = now
        totalEventCount++

        var root: AccessibilityNodeInfo? = rootInActiveWindow
        if (root == null || !zaloPackages.contains(root.packageName?.toString() ?: "")) {{
            try {{
                val wins = windows
                if (wins != null) {{
                    for (w in wins) {{
                        val wr = w.root
                        if (wr != null && zaloPackages.contains(wr.packageName?.toString() ?: "")) {{
                            root = wr
                            break
                        }}
                    }}
                }}
            }} catch (_: Exception) {{}}
        }}
        if (root == null) {{
            lastDebugInfo = "Sự kiện #$totalEventCount: chưa lấy được cửa sổ Zalo"
            return
        }}
        val activeRoot = root!!
        try {{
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

            fun walk(node: AccessibilityNodeInfo?, depth: Int) {{
                if (node == null || depth > 40) return
                val t1 = node.text?.toString()?.trim() ?: ""
                val t2 = node.contentDescription?.toString()?.trim() ?: ""
                val text = if (t1.isNotEmpty()) t1 else t2
                val viewId = node.viewIdResourceName ?: ""
                val cls = node.className?.toString() ?: ""

                val r = Rect()
                node.getBoundsInScreen(r)
                if (r.width() > 0 && r.height() > 0 && r.bottom > 0 && r.top < screenH) {{
                    val lowCheck = text.lowercase()
                    // Detect Zalo main screen bottom tabs so we NEVER capture chat list previews into a conversation
                    if (r.top > (screenH * 0.85f).toInt() && (lowCheck == "danh bạ" || lowCheck == "khám phá" || lowCheck == "nhật ký" || lowCheck == "cá nhân")) {{
                        hasBottomNavTab = true
                    }}
                    // Detect real chat input box (EditText or message input bar in lower half)
                    if (r.top > (screenH * 0.45f).toInt() && (cls.contains("EditText", ignoreCase = true) || lowCheck == "tin nhắn" || lowCheck == "nhập tin nhắn" || viewId.contains("chat_input", ignoreCase = true) || viewId.contains("input_msg", ignoreCase = true))) {{
                        hasChatInputBox = true
                    }}
                }}

                if (text.isNotEmpty()) {{
                    if (r.width() > 0 && r.height() > 0 && r.bottom > 0 && r.top < screenH) {{
                        val rectKey = "${{r.left}},${{r.top}},${{text.take(40)}}"
                        if (seenNodeRects.add(rectKey)) {{
                            val low = text.lowercase()
                            if (r.top in headerTopMin..headerTopMax && r.bottom <= headerBottomMax) {{
                                val isIgnored = ignoredHeaders.any {{ low == it || low.startsWith("truy cập") || low.startsWith("hoạt động") || low.startsWith("quay lại") || low.startsWith("gọi") || low.startsWith("tìm kiếm") || low.startsWith("menu") || low.startsWith("tùy chọn") || low.startsWith("tin nhắn ghim") || low.startsWith("đang gọi") || low.startsWith("đang kết nối") }} ||
                                    low.endsWith("thành viên") ||
                                    timeOnlyRegex.matches(text) ||
                                    text.length > 60
                                if (!isIgnored && text.length >= 2) {{
                                    var score = 10
                                    if (viewId.contains("title", ignoreCase = true) || viewId.contains("name", ignoreCase = true) || viewId.contains("header", ignoreCase = true) || viewId.contains("action_bar", ignoreCase = true)) score += 35
                                    if (t1.isNotEmpty()) score += 10
                                    if (r.left < screenW * 0.45f) score += 10
                                    if (score > bestHeaderScore) {{
                                        bestHeaderScore = score
                                        detectedTitle = text
                                    }}
                                }}
                            }} else if (r.top >= bodyTopMin && r.bottom <= bodyBottomMax) {{
                                // Inspect child bounds when parent container spans nearly full screen width
                                var innerL = r.left
                                var innerR = r.right
                                if (r.width() > (screenW * 0.85f).toInt() && node.childCount > 0) {{
                                    for (ci in 0 until node.childCount) {{
                                        val ch = try {{ node.getChild(ci) }} catch (_: Exception) {{ null }}
                                        if (ch != null) {{
                                            val cr = Rect()
                                            ch.getBoundsInScreen(cr)
                                            if (cr.width() > 40 && cr.width() < (screenW * 0.80f).toInt()) {{
                                                innerL = cr.left
                                                innerR = cr.right
                                                try {{ ch.recycle() }} catch (_: Exception) {{}}
                                                break
                                            }}
                                            try {{ ch.recycle() }} catch (_: Exception) {{}}
                                        }}
                                    }}
                                }}
                                val clsName = node.className?.toString() ?: ""
                                val isActionBtn = clsName.contains("Button", ignoreCase = true) ||
                                    viewId.contains("btn", ignoreCase = true) ||
                                    viewId.contains("action", ignoreCase = true)
                                if (!isActionBtn) {{
                                    rawNodes.add(CapturedNode(text, r, viewId, innerL, innerR))
                                }}
                            }}
                        }}
                    }}
                }}
                val count = node.childCount
                for (i in 0 until count) {{
                    val child = try {{ node.getChild(i) }} catch (_: Exception) {{ null }}
                    if (child != null) {{
                        walk(child, depth + 1)
                        try {{ child.recycle() }} catch (_: Exception) {{}}
                    }}
                }}
            }}

            walk(activeRoot, 0)
            // Strict guard: only capture on a confirmed open chat screen (has input bar, no main-screen bottom tabs)
            if (hasBottomNavTab || !hasChatInputBox) {{
                lastActiveConversation = ""
                lastActiveConvAtMs = 0L
                lastDebugInfo = "SK #$totalEventCount • Đang ở danh sách/màn hình ngoài (bỏ qua để không lưu nhầm nhóm)"
                return
            }}
            // Short 2.5s grace only during fast scroll inside the same open chat
            if (detectedTitle.isBlank() && lastActiveConversation.isNotBlank() && (now - lastActiveConvAtMs) < 2500L) {{
                detectedTitle = lastActiveConversation
            }}
            lastDebugInfo = "SK #$totalEventCount • ${{rawNodes.size}} khung chữ • Nhóm: ${{if (detectedTitle.isNotEmpty()) detectedTitle else "(chưa thấy tiêu đề)"}}"
            if (detectedTitle.isBlank() || rawNodes.isEmpty()) return
            // Transition settle guard: when switching to a different conversation, skip the first frame so animating messages from the previous chat are never saved into the new chat
            if (lastActiveConversation.isNotEmpty() && !detectedTitle.equals(lastActiveConversation, ignoreCase = true)) {{
                lastActiveConversation = detectedTitle
                lastActiveConvAtMs = now
                return
            }}
            lastActiveConversation = detectedTitle
            lastActiveConvAtMs = now

            if (recentDedup.size > 1200) {{
                val cutoff = now - dedupTtlMs
                val it = recentDedup.entries.iterator()
                while (it.hasNext()) {{
                    if (it.next().value < cutoff) it.remove()
                }}
            }}

            rawNodes.sortWith(compareBy<CapturedNode> {{ it.rect.top }}.thenBy {{ it.rect.left }})

            val nowCal = Calendar.getInstance()
            var ctxYear = nowCal.get(Calendar.YEAR)
            var ctxMonth = nowCal.get(Calendar.MONTH) + 1
            var ctxDay = nowCal.get(Calendar.DAY_OF_MONTH)
            var lastKnownEpochMs = 0L

            val batch = mutableListOf<Map<String, Any?>>()
            var lastSenderCandidate = ""
            var lastTimeCandidate = ""
            var seqOffsetMs = 0L

            for (nodeItem in rawNodes) {{
                val rawClean = nodeItem.text.replace('\u00A0', ' ').replace(Regex("\\\\s+"), " ").trim()
                if (rawClean.length < 2) continue
                val lowRaw = rawClean.lowercase()

                // 1. Standalone time pill
                if (timeOnlyRegex.matches(rawClean)) {{
                    lastTimeCandidate = rawClean.take(5)
                    continue
                }}

                // 2. Centered date separator pill (e.g. "15/12/2025", "Hôm qua", "Hôm nay")
                val dmOnly = dateOnlyRegex.find(rawClean)
                if (dmOnly != null && rawClean.length <= 28 && !fullDateTimeRegex.containsMatchIn(rawClean)) {{
                    ctxDay = dmOnly.groupValues[1].toIntOrNull() ?: ctxDay
                    ctxMonth = dmOnly.groupValues[2].toIntOrNull() ?: ctxMonth
                    ctxYear = dmOnly.groupValues[3].toIntOrNull() ?: ctxYear
                    continue
                }}
                if (lowRaw == "hôm qua" || lowRaw.startsWith("hôm qua ")) {{
                    val yCal = Calendar.getInstance()
                    yCal.add(Calendar.DAY_OF_MONTH, -1)
                    ctxYear = yCal.get(Calendar.YEAR)
                    ctxMonth = yCal.get(Calendar.MONTH) + 1
                    ctxDay = yCal.get(Calendar.DAY_OF_MONTH)
                    if (rawClean.length <= 16) continue
                }}
                if (ignoredBubbleTexts.contains(lowRaw)) continue
                if (rawClean.equals(detectedTitle, ignoreCase = true)) continue

                // 3. Small sender label above incoming group bubble
                val isSenderId = nodeItem.viewId.contains("sender", ignoreCase = true) || nodeItem.viewId.contains("author", ignoreCase = true)
                if (isSenderId && rawClean.length <= 42) {{
                    lastSenderCandidate = rawClean
                    continue
                }}

                // 4. Parse real timestamp embedded inside Zalo's contentDescription/text
                var msgEpochMs = 0L
                var displayTimeLabel = ""
                var working = rawClean

                val fdt = fullDateTimeRegex.find(working)
                if (fdt != null) {{
                    val hh = fdt.groupValues[1].toIntOrNull() ?: 0
                    val mm = fdt.groupValues[2].toIntOrNull() ?: 0
                    val dd = fdt.groupValues[3].toIntOrNull() ?: ctxDay
                    val mo = fdt.groupValues[4].toIntOrNull() ?: ctxMonth
                    val yy = fdt.groupValues[5].toIntOrNull() ?: ctxYear
                    ctxDay = dd; ctxMonth = mo; ctxYear = yy
                    msgEpochMs = buildEpochMs(yy, mo, dd, hh, mm)
                    displayTimeLabel = "${{hh.toString().padStart(2, '0')}}:${{mm.toString().padStart(2, '0')}} ${{dd.toString().padStart(2, '0')}}/${{mo.toString().padStart(2, '0')}}/$yy"
                    working = working.replace(fdt.value, " ").trim()
                }} else {{
                    val tmTrail = trailingTimeRegex.find(working)
                    val tmLead = if (tmTrail == null) leadingTimeRegex.find(working) else null
                    val tm = tmTrail ?: tmLead
                    if (tm != null) {{
                        val hh = tm.groupValues[1].toIntOrNull() ?: 0
                        val mm = tm.groupValues[2].toIntOrNull() ?: 0
                        msgEpochMs = buildEpochMs(ctxYear, ctxMonth, ctxDay, hh, mm)
                        val hhmm = "${{hh.toString().padStart(2, '0')}}:${{mm.toString().padStart(2, '0')}}"
                        val isToday = (ctxYear == nowCal.get(Calendar.YEAR) && ctxMonth == (nowCal.get(Calendar.MONTH) + 1) && ctxDay == nowCal.get(Calendar.DAY_OF_MONTH))
                        displayTimeLabel = if (isToday) hhmm else "$hhmm ${{ctxDay.toString().padStart(2, '0')}}/${{ctxMonth.toString().padStart(2, '0')}}/$ctxYear"
                        working = working.replace(tm.value, " ").trim()
                    }} else if (lastTimeCandidate.contains(":")) {{
                        val parts = lastTimeCandidate.split(":")
                        val hh = parts[0].toIntOrNull() ?: 0
                        val mm = parts.getOrNull(1)?.toIntOrNull() ?: 0
                        msgEpochMs = buildEpochMs(ctxYear, ctxMonth, ctxDay, hh, mm)
                        val isToday = (ctxYear == nowCal.get(Calendar.YEAR) && ctxMonth == (nowCal.get(Calendar.MONTH) + 1) && ctxDay == nowCal.get(Calendar.DAY_OF_MONTH))
                        displayTimeLabel = if (isToday) lastTimeCandidate else "$lastTimeCandidate ${{ctxDay.toString().padStart(2, '0')}}/${{ctxMonth.toString().padStart(2, '0')}}/$ctxYear"
                    }}
                }}

                // Strip trailing duplicate HH:mm if both fullDateTime and trailing HH:mm appeared
                working = trailingTimeRegex.replace(working, "").trim()

                // 5. Extract clean attachment filename BEFORE stripping [File]
                var attName = ""
                var attPath = ""
                val fmTag = fileAfterTagRegex.find(working)
                val fmTok = if (fmTag == null) fileTokenRegex.find(working) else null
                if (fmTag != null) {{
                    attName = fmTag.groupValues[1].trim()
                }} else if (fmTok != null) {{
                    attName = fmTok.groupValues[1].trim()
                }}
                if (attName.isNotEmpty()) {{
                    attPath = findMatchingLocalZaloFile(attName)
                }}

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

                val isSelf = when {{
                    explicitSelf -> true
                    explicitOther -> false
                    else -> geomSelf
                }}

                // Clean Zalo accessibility markers ([i], [s], GỌI LẠI, Đã có trên máy) from display text
                var cleanDisplay = statusNoiseRegex.replace(working, " ").replace(Regex("\\\\s+"), " ").trim()
                if (cleanDisplay.isEmpty() && attName.isNotEmpty()) cleanDisplay = "[Tệp] $attName"
                if (cleanDisplay.length < 2) continue
                if (ignoredBubbleTexts.contains(cleanDisplay.lowercase())) continue

                // Anchor epoch ms so messages without explicit timestamp stay ordered right next to their screen neighbors
                if (msgEpochMs <= 0L) {{
                    msgEpochMs = if (lastKnownEpochMs > 0L) (lastKnownEpochMs + 1000L) else now
                }}
                seqOffsetMs += 100L
                val finalEpochMs = msgEpochMs + seqOffsetMs
                lastKnownEpochMs = msgEpochMs

                val sender = if (isSelf) "Tôi" else (if (lastSenderCandidate.isNotEmpty()) lastSenderCandidate else detectedTitle)
                if (!isSelf) lastSenderCandidate = ""

                // Dedup on normalized clean text (ignoring timestamp noise)
                val dedupKey = "${{detectedTitle.lowercase()}}|${{cleanDisplay.lowercase()}}"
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
            }}

            if (batch.isNotEmpty()) {{
                totalCapturedCount += batch.size
                synchronized(pendingCaptured) {{
                    for (it in batch) {{
                        if (pendingCaptured.size >= 400) pendingCaptured.removeFirst()
                        pendingCaptured.addLast(it)
                    }}
                }}
                if (MainActivity.isFlutterAttached()) {{
                    val toDispatch = drainCapturedMessages()
                    if (toDispatch.isNotEmpty()) {{
                        MainActivity.dispatchAccessibilityMessages(toDispatch)
                    }}
                }}
            }}
        }} catch (_: Exception) {{
        }} finally {{
            try {{ activeRoot.recycle() }} catch (_: Exception) {{}}
        }}
    }}
}}
"""
    (target.parent / "ZaloAccessibilityService.kt").write_text(a11y_kt, encoding="utf-8")
    print("[OK] Generated ZaloNotificationListenerService.kt, ZaloKeepAliveService.kt, ZaloBubbleActivity.kt and ZaloAccessibilityService.kt")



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
            "<string>Zalo Tools - DNT</string>",
        )
        plist_path.write_text(plist, encoding="utf-8")
        print(f"[OK] Updated {plist_path}")




def configure_notification_bar_resources():
    """Tạo thanh điều khiển 4 nút đồng bộ thẩm mỹ kính mờ HyperOS: 1 bảng màu nhất quán, icon tròn mềm mại và logo kính mờ tinh tế."""
    res_dir = ROOT / "android/app/src/main/res"
    drawable_dir = res_dir / "drawable"
    layout_dir = res_dir / "layout"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    layout_dir.mkdir(parents=True, exist_ok=True)

    # Unified cohesive glassmorphic tile drawables:
    # - brand: soft frosted dark-glass emblem matching HyperOS card
    # - active: unified cool aqua-indigo translucent glass (all 3 ON toggles share 1 sleek family)
    # - muted: unified soft coral-rose translucent glass (all 3 OFF/Tạm dừng toggles share 1 family)
    # - ai: signature dreamy violet-blue glass accent for Hỏi AI
    tile_styles = {
        "bg_notif_brand_badge.xml": ("#4038BDF8", "#306366F1", "#D9E0F2FE", "14dp"),
        "bg_notif_tile_active.xml": ("#4738BDF8", "#2E6366F1", "#78BAE6FD", "15dp"),
        "bg_notif_tile_muted.xml": ("#4DFB7185", "#33E11D48", "#80FDA4AF", "15dp"),
        "bg_notif_tile_ai.xml": ("#CC7C3AED", "#CC3B82F6", "#99DDD6FE", "15dp"),
    }
    for fname, (start_c, end_c, stroke_c, rad) in tile_styles.items():
        (drawable_dir / fname).write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">\n'
            f'    <gradient android:type="linear" android:angle="315" android:startColor="{start_c}" android:endColor="{end_c}" />\n'
            f'    <stroke android:width="{"1.4dp" if fname == "bg_notif_brand_badge.xml" else "1dp"}" android:color="{stroke_c}" />\n'
            f'    <corners android:radius="{rad}" />\n'
            '</shape>\n',
            encoding="utf-8",
        )

    # Crisp unified vector icons (24dp viewport)
    vectors = {
        "ic_notif_bell_on.xml": (
            "#F0F9FF",
            "M12,22c1.1,0 2,-0.9 2,-2h-4c0,1.1 0.9,2 2,2zM18,16v-5c0,-3.07 -1.63,-5.64 -4.5,-6.32V4c0,-0.83 -0.67,-1.5 -1.5,-1.5s-1.5,0.67 -1.5,1.5v0.68C7.64,5.36 6,7.92 6,11v5l-1.29,1.29c-0.63,0.63 -0.19,1.71 0.7,1.71h13.17c0.89,0 1.34,-1.08 0.71,-1.71L18,16z",
        ),
        "ic_notif_bell_off.xml": (
            "#FFE4E6",
            "M12,22c1.1,0 2,-0.9 2,-2h-4c0,1.1 0.9,2 2,2zM18,11c0,-3.07 -1.63,-5.64 -4.5,-6.32V4c0,-0.83 -0.67,-1.5 -1.5,-1.5s-1.5,0.67 -1.5,1.5v0.68c-0.24,0.06 -0.47,0.15 -0.69,0.23L18,13.1V11zM5.41,3.35L4,4.76l2.81,2.81C6.29,8.57 6,9.74 6,11v5l-1.29,1.29c-0.63,0.63 -0.19,1.71 0.7,1.71h11.73l2.1,2.1 1.41,-1.41L5.41,3.35z",
        ),
        "ic_notif_voice_on.xml": (
            "#F0F9FF",
            "M3,9v6h4l5,5V4L7,9H3zM16.5,12c0,-1.77 -1.02,-3.29 -2.5,-4.03v8.05c1.48,-0.73 2.5,-2.25 2.5,-4.02zM14,3.23v2.06c2.89,0.86 5,3.54 5,6.71s-2.11,5.85 -5,6.71v2.06c4.01,-0.91 7,-4.49 7,-8.77s-2.99,-7.86 -7,-8.77z",
        ),
        "ic_notif_voice_off.xml": (
            "#FFE4E6",
            "M16.5,12c0,-1.77 -1.02,-3.29 -2.5,-4.03v2.21l2.45,2.45c0.03,-0.2 0.05,-0.41 0.05,-0.63zM19,12c0,0.94 -0.2,1.82 -0.54,2.64l1.51,1.51C20.63,14.91 21,13.5 21,12c0,-4.28 -2.99,-7.86 -7,-8.77v2.06c2.89,0.86 5,3.54 5,6.71zM4.27,3L3,4.27 7.73,9H3v6h4l5,5v-6.73l4.25,4.25c-0.67,0.52 -1.42,0.93 -2.25,1.18v2.06c1.38,-0.31 2.63,-0.95 3.69,-1.81L19.73,21 21,19.73l-9,-9L4.27,3zM12,4L9.91,6.09 12,8.18V4z",
        ),
        "ic_notif_auto_on.xml": (
            "#F0F9FF",
            "M10,9V5l-7,7 7,7v-4.1c5,0 8.5,1.6 11,5.1 -1,-5 -4,-10 -11,-11z",
        ),
        "ic_notif_auto_off.xml": (
            "#FFE4E6",
            "M12,2C6.48,2 2,6.48 2,12s4.48,10 10,10 10,-4.48 10,-10S17.52,2 12,2zM11,16H9V8h2V16zM15,16h-2V8h2V16z",
        ),
        "ic_notif_sparkle_ai.xml": (
            "#FFFFFF",
            "M12,2L14.2,8.6L21,10.5L14.2,12.4L12,19L9.8,12.4L3,10.5L9.8,8.6L12,2zM19,15l1.1,2.9L23,19l-2.9,1.1L19,23l-1.1,-2.9L15,19l2.9,-1.1L19,15z",
        ),
    }
    for fname, (fill_hex, path_data) in vectors.items():
        (drawable_dir / fname).write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
            '    android:width="20dp"\n'
            '    android:height="20dp"\n'
            '    android:viewportWidth="24"\n'
            '    android:viewportHeight="24">\n'
            f'    <path android:fillColor="{fill_hex}" android:pathData="{path_data}" />\n'
            '</vector>\n',
            encoding="utf-8",
        )

    # Exact Zalo squircle-hugging speech bubble contour (matching Tools DNT app icon) in frosted #E0F2FE glass
    (drawable_dir / "ic_notif_brand_zalo.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="48dp"\n'
        '    android:height="48dp"\n'
        '    android:viewportWidth="48"\n'
        '    android:viewportHeight="48">\n'
        '    <path\n'
        '        android:fillColor="#30FFFFFF"\n'
        '        android:pathData="M13.5,1.2L33.5,1.2C41.5,1.2 46.8,6.5 46.8,14.5L46.8,33.5C46.8,37.0 45.4,39.8 42.8,41.5C38.0,43.8 31.4,44.6 25.0,44.0C19.8,43.5 15.8,42.0 13.0,40.0C11.2,41.0 8.8,41.7 6.4,41.7C8.0,40.4 9.2,38.6 9.0,36.6C8.8,34.4 6.8,31.7 5.6,28.0C3.6,21.4 4.4,12.2 9.6,4.4C10.8,2.7 12.1,1.7 13.5,1.2Z" />\n'
        '</vector>\n',
        encoding="utf-8",
    )

    bar_xml = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="horizontal"
    android:gravity="center_vertical"
    android:paddingStart="10dp"
    android:paddingEnd="10dp"
    android:paddingTop="8dp"
    android:paddingBottom="8dp">

    <FrameLayout
        android:id="@+id/btn_brand_open"
        android:layout_width="46dp"
        android:layout_height="46dp"
        android:layout_marginEnd="8dp"
        android:background="@drawable/bg_notif_brand_badge">

        <ImageView
            android:id="@+id/ic_brand"
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:scaleType="fitXY"
            android:src="@drawable/ic_notif_brand_zalo"
            android:contentDescription="Tools DNT" />

        <LinearLayout
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_gravity="center"
            android:paddingStart="4dp"
            android:paddingBottom="1dp"
            android:gravity="end"
            android:orientation="vertical">

            <TextView
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:includeFontPadding="false"
                android:maxLines="1"
                android:text="Tools"
                android:textColor="#F0F9FF"
                android:textSize="10sp"
                android:textStyle="bold" />

            <TextView
                android:layout_width="wrap_content"
                android:layout_height="wrap_content"
                android:includeFontPadding="false"
                android:maxLines="1"
                android:text="DNT"
                android:textColor="#BAE6FD"
                android:textSize="6.8sp"
                android:textStyle="bold" />
        </LinearLayout>
    </FrameLayout>

    <LinearLayout
        android:id="@+id/btn_toggle_notif"
        android:layout_width="0dp"
        android:layout_height="46dp"
        android:layout_weight="1"
        android:layout_marginEnd="6dp"
        android:background="@drawable/bg_notif_tile_active"
        android:gravity="center"
        android:orientation="vertical"
        android:paddingStart="3dp"
        android:paddingEnd="3dp">

        <ImageView
            android:id="@+id/ic_notif"
            android:layout_width="18dp"
            android:layout_height="18dp"
            android:src="@drawable/ic_notif_bell_on"
            android:contentDescription="Thông báo" />

        <TextView
            android:id="@+id/tv_notif"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:maxLines="1"
            android:ellipsize="end"
            android:text="T.báo"
            android:textColor="#F0F9FF"
            android:textSize="10sp"
            android:textStyle="bold" />
    </LinearLayout>

    <LinearLayout
        android:id="@+id/btn_toggle_voice"
        android:layout_width="0dp"
        android:layout_height="46dp"
        android:layout_weight="1"
        android:layout_marginEnd="6dp"
        android:background="@drawable/bg_notif_tile_active"
        android:gravity="center"
        android:orientation="vertical"
        android:paddingStart="3dp"
        android:paddingEnd="3dp">

        <ImageView
            android:id="@+id/ic_voice"
            android:layout_width="18dp"
            android:layout_height="18dp"
            android:src="@drawable/ic_notif_voice_on"
            android:contentDescription="Giọng đọc" />

        <TextView
            android:id="@+id/tv_voice"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:maxLines="1"
            android:ellipsize="end"
            android:text="Giọng"
            android:textColor="#F0F9FF"
            android:textSize="10sp"
            android:textStyle="bold" />
    </LinearLayout>

    <LinearLayout
        android:id="@+id/btn_toggle_auto"
        android:layout_width="0dp"
        android:layout_height="46dp"
        android:layout_weight="1"
        android:layout_marginEnd="6dp"
        android:background="@drawable/bg_notif_tile_active"
        android:gravity="center"
        android:orientation="vertical"
        android:paddingStart="3dp"
        android:paddingEnd="3dp">

        <ImageView
            android:id="@+id/ic_auto"
            android:layout_width="18dp"
            android:layout_height="18dp"
            android:src="@drawable/ic_notif_auto_on"
            android:contentDescription="Auto Rep" />

        <TextView
            android:id="@+id/tv_auto"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:maxLines="1"
            android:ellipsize="end"
            android:text="Auto Rep"
            android:textColor="#F0F9FF"
            android:textSize="10sp"
            android:textStyle="bold" />
    </LinearLayout>

    <LinearLayout
        android:id="@+id/btn_open_ai"
        android:layout_width="0dp"
        android:layout_height="46dp"
        android:layout_weight="1"
        android:background="@drawable/bg_notif_tile_ai"
        android:gravity="center"
        android:orientation="vertical"
        android:paddingStart="3dp"
        android:paddingEnd="3dp">

        <ImageView
            android:id="@+id/ic_ai"
            android:layout_width="18dp"
            android:layout_height="18dp"
            android:src="@drawable/ic_notif_sparkle_ai"
            android:contentDescription="Hỏi AI" />

        <TextView
            android:id="@+id/tv_ai"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:maxLines="1"
            android:ellipsize="end"
            android:text="Hỏi AI"
            android:textColor="#FFFFFF"
            android:textSize="10sp"
            android:textStyle="bold" />
    </LinearLayout>

</LinearLayout>
"""
    (layout_dir / "notif_keep_alive_bar.xml").write_text(bar_xml, encoding="utf-8")
    # Inline alert notification button pills (3 distinct colors) & compact/expanded RemoteViews
    (drawable_dir / "bg_notif_alert_btn_mute.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">\n'
        '    <solid android:color="#D9334155" />\n'
        '    <stroke android:width="1dp" android:color="#B394A3B8" />\n'
        '    <corners android:radius="12dp" />\n'
        '</shape>\n',
        encoding="utf-8",
    )
    (drawable_dir / "bg_notif_alert_btn_cancel.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">\n'
        '    <solid android:color="#D9BE123C" />\n'
        '    <stroke android:width="1dp" android:color="#B3FDA4AF" />\n'
        '    <corners android:radius="12dp" />\n'
        '</shape>\n',
        encoding="utf-8",
    )
    (drawable_dir / "bg_notif_alert_btn_done.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">\n'
        '    <solid android:color="#D9047857" />\n'
        '    <stroke android:width="1dp" android:color="#B36EE7B7" />\n'
        '    <corners android:radius="12dp" />\n'
        '</shape>\n',
        encoding="utf-8",
    )

    alert_compact_xml = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical"
    android:paddingTop="1dp"
    android:paddingBottom="1dp">

    <TextView
        android:id="@+id/tv_alert_title"
        style="@style/TextAppearance.Compat.Notification.Title"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="Thông báo Zalo Tools"
        android:textSize="12.5sp"
        android:textStyle="bold"
        android:maxLines="1"
        android:ellipsize="end" />

    <TextView
        android:id="@+id/tv_alert_body"
        style="@style/TextAppearance.Compat.Notification.Line2"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="1dp"
        android:text=""
        android:textSize="11sp"
        android:maxLines="1"
        android:ellipsize="end" />

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="4dp"
        android:orientation="horizontal"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/btn_alert_mute"
            android:layout_width="0dp"
            android:layout_height="24dp"
            android:layout_weight="1"
            android:background="@drawable/bg_notif_alert_btn_mute"
            android:gravity="center"
            android:text="🔕 Tắt báo"
            android:textColor="#FFFFFF"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_cancel"
            android:layout_width="0dp"
            android:layout_height="24dp"
            android:layout_weight="1"
            android:layout_marginStart="5dp"
            android:background="@drawable/bg_notif_alert_btn_cancel"
            android:gravity="center"
            android:text="❌ Hủy hẹn"
            android:textColor="#FFFFFF"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_done"
            android:layout_width="0dp"
            android:layout_height="24dp"
            android:layout_weight="1"
            android:layout_marginStart="5dp"
            android:background="@drawable/bg_notif_alert_btn_done"
            android:gravity="center"
            android:text="✅ Xong"
            android:textColor="#FFFFFF"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />
    </LinearLayout>
</LinearLayout>
"""
    (layout_dir / "layout_notif_alert_compact.xml").write_text(alert_compact_xml, encoding="utf-8")

    layout_land_dir = layout_dir.parent / "layout-land"
    layout_land_dir.mkdir(parents=True, exist_ok=True)
    alert_compact_land_xml = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="horizontal"
    android:gravity="center_vertical"
    android:paddingTop="1dp"
    android:paddingBottom="1dp">

    <LinearLayout
        android:layout_width="0dp"
        android:layout_height="wrap_content"
        android:layout_weight="1"
        android:orientation="vertical"
        android:paddingEnd="8dp">

        <TextView
            android:id="@+id/tv_alert_title"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:text="Thông báo Zalo Tools"
            android:textColor="#FFFFFF"
            android:textSize="12sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/tv_alert_body"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="1dp"
            android:text=""
            android:textColor="#E2E8F0"
            android:textSize="10.5sp"
            android:maxLines="1"
            android:ellipsize="end" />
    </LinearLayout>

    <LinearLayout
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/btn_alert_mute"
            android:layout_width="wrap_content"
            android:layout_height="28dp"
            android:minWidth="68dp"
            android:paddingStart="8dp"
            android:paddingEnd="8dp"
            android:background="@drawable/bg_notif_alert_btn_mute"
            android:gravity="center"
            android:text="🔕 Tắt"
            android:textColor="#F1F5F9"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1" />

        <TextView
            android:id="@+id/btn_alert_cancel"
            android:layout_width="wrap_content"
            android:layout_height="28dp"
            android:minWidth="68dp"
            android:layout_marginStart="5dp"
            android:paddingStart="8dp"
            android:paddingEnd="8dp"
            android:background="@drawable/bg_notif_alert_btn_cancel"
            android:gravity="center"
            android:text="❌ Hủy"
            android:textColor="#FFE4E6"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1" />

        <TextView
            android:id="@+id/btn_alert_done"
            android:layout_width="wrap_content"
            android:layout_height="28dp"
            android:minWidth="74dp"
            android:layout_marginStart="5dp"
            android:paddingStart="8dp"
            android:paddingEnd="8dp"
            android:background="@drawable/bg_notif_alert_btn_done"
            android:gravity="center"
            android:text="✅ Xong"
            android:textColor="#D1FAE5"
            android:textSize="10.5sp"
            android:textStyle="bold"
            android:maxLines="1" />
    </LinearLayout>
</LinearLayout>
"""
    (layout_land_dir / "layout_notif_alert_compact.xml").write_text(alert_compact_land_xml, encoding="utf-8")

    alert_expanded_land_xml = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical"
    android:paddingStart="10dp"
    android:paddingEnd="10dp"
    android:paddingTop="6dp"
    android:paddingBottom="6dp">

    <TextView
        android:id="@+id/tv_alert_title"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="Thông báo Zalo Tools"
        android:textColor="#FFFFFF"
        android:textSize="13sp"
        android:textStyle="bold"
        android:maxLines="1"
        android:ellipsize="end" />

    <TextView
        android:id="@+id/tv_alert_summary"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="1dp"
        android:text=""
        android:textColor="#94A3B8"
        android:textSize="10sp"
        android:maxLines="1"
        android:ellipsize="end" />

    <TextView
        android:id="@+id/tv_alert_body"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="3dp"
        android:text=""
        android:textColor="#F1F5F9"
        android:textSize="11.5sp"
        android:maxLines="2"
        android:ellipsize="end" />

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="6dp"
        android:orientation="horizontal"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/btn_alert_mute"
            android:layout_width="0dp"
            android:layout_height="28dp"
            android:layout_weight="1"
            android:background="@drawable/bg_notif_alert_btn_mute"
            android:gravity="center"
            android:text="🔕 Tắt thông báo"
            android:textColor="#F1F5F9"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_cancel"
            android:layout_width="0dp"
            android:layout_height="28dp"
            android:layout_weight="1"
            android:layout_marginStart="6dp"
            android:background="@drawable/bg_notif_alert_btn_cancel"
            android:gravity="center"
            android:text="❌ Hủy lịch hẹn"
            android:textColor="#FFE4E6"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_done"
            android:layout_width="0dp"
            android:layout_height="28dp"
            android:layout_weight="1"
            android:layout_marginStart="6dp"
            android:background="@drawable/bg_notif_alert_btn_done"
            android:gravity="center"
            android:text="✅ Hoàn thành"
            android:textColor="#D1FAE5"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />
    </LinearLayout>
</LinearLayout>
"""
    (layout_land_dir / "layout_notif_alert_expanded.xml").write_text(alert_expanded_land_xml, encoding="utf-8")

    alert_expanded_xml = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="vertical"
    android:paddingStart="12dp"
    android:paddingEnd="12dp"
    android:paddingTop="10dp"
    android:paddingBottom="10dp">

    <TextView
        android:id="@+id/tv_alert_title"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="Thông báo Zalo Tools"
        android:textColor="#FFFFFF"
        android:textSize="13.5sp"
        android:textStyle="bold"
        android:maxLines="2"
        android:ellipsize="end" />

    <TextView
        android:id="@+id/tv_alert_summary"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="2dp"
        android:text=""
        android:textColor="#94A3B8"
        android:textSize="10.5sp"
        android:maxLines="1"
        android:ellipsize="end" />

    <TextView
        android:id="@+id/tv_alert_body"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="5dp"
        android:text=""
        android:textColor="#F1F5F9"
        android:textSize="12sp"
        android:maxLines="6"
        android:ellipsize="end" />

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="8dp"
        android:orientation="horizontal"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/btn_alert_mute"
            android:layout_width="0dp"
            android:layout_height="30dp"
            android:layout_weight="1"
            android:background="@drawable/bg_notif_alert_btn_mute"
            android:gravity="center"
            android:text="🔕 Tắt thông báo"
            android:textColor="#F1F5F9"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_cancel"
            android:layout_width="0dp"
            android:layout_height="30dp"
            android:layout_weight="1"
            android:layout_marginStart="6dp"
            android:background="@drawable/bg_notif_alert_btn_cancel"
            android:gravity="center"
            android:text="❌ Hủy lịch hẹn"
            android:textColor="#FFE4E6"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/btn_alert_done"
            android:layout_width="0dp"
            android:layout_height="30dp"
            android:layout_weight="1"
            android:layout_marginStart="6dp"
            android:background="@drawable/bg_notif_alert_btn_done"
            android:gravity="center"
            android:text="✅ Hoàn thành"
            android:textColor="#D1FAE5"
            android:textSize="11sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />
    </LinearLayout>
</LinearLayout>
"""
    (layout_dir / "layout_notif_alert_expanded.xml").write_text(alert_expanded_xml, encoding="utf-8")

    print("[OK] Generated unified frosted-glass notification bar XML + inline alert layouts")

if __name__ == "__main__":
    patch_pub_cache_proguard()
    configure_android()
    configure_android_signing()
    configure_gradle_properties()
    configure_main_activity()
    configure_app_icons()
    configure_notification_bar_resources()
    configure_ios()
