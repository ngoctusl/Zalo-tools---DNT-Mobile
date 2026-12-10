#!/usr/bin/env python3
"""
Tự động cấu hình Android/iOS, MainActivity.kt (chọn file SAF qua MethodChannel),
và vá tương thích AGP 9+ sau khi chạy `flutter create` và `flutter pub get`.
"""
import os
import re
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
        ]
        for perm in permissions:
            if perm not in content:
                content = content.replace(
                    "<application",
                    f"    {perm}\n    <application",
                    1,
                )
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
        manifest_path.write_text(content, encoding="utf-8")
        print(f"[OK] Updated {manifest_path}")

    for app_gradle in ["build.gradle", "build.gradle.kts"]:
        ag_path = ROOT / "android/app" / app_gradle
        if ag_path.exists():
            g = ag_path.read_text(encoding="utf-8")
            if "proguard-android.txt" in g:
                g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
                ag_path.write_text(g, encoding="utf-8")
                print(f"[OK] Patched proguard in {ag_path}")

    for root_gradle in ["build.gradle", "build.gradle.kts"]:
        rg_path = ROOT / "android" / root_gradle
        if rg_path.exists():
            rg = rg_path.read_text(encoding="utf-8")
            if "Bumped compileSdk for" not in rg:
                if root_gradle.endswith(".kts"):
                    rg += '''
subprojects {
    if (!state.executed && name != "app") {
        afterEvaluate {
            val androidExt = extensions.findByName("android")
            if (androidExt != null) {
                try {
                    val getCompileSdk = androidExt.javaClass.methods.firstOrNull {
                        it.name == "getCompileSdk" && it.parameterCount == 0
                    }
                    val current = (getCompileSdk?.invoke(androidExt) as? Number)?.toInt() ?: 0
                    if (current < 36) {
                        val setCompileSdk = androidExt.javaClass.methods.firstOrNull {
                            it.name == "setCompileSdk" && it.parameterCount == 1 &&
                                (it.parameterTypes[0] == Int::class.javaPrimitiveType ||
                                    it.parameterTypes[0] == Int::class.javaObjectType)
                        }
                        setCompileSdk?.invoke(androidExt, 36)
                        println("Bumped compileSdk for ${project.name} from $current to 36")
                    }
                } catch (e: Exception) {
                    println("Skip compileSdk bump for ${project.name}: ${e.message}")
                }
            }
        }
    }
}
'''
                else:
                    rg += '''
subprojects {
    if (!state.executed && name != "app") {
        afterEvaluate { project ->
            if (project.hasProperty("android")) {
                def current = project.android.compileSdk ?: 0
                if (current < 36) {
                    project.android.compileSdk = 36
                    println("Bumped compileSdk for ${project.name} from ${current} to 36")
                }
            }
        }
    }
}
'''
            rg_path.write_text(rg, encoding="utf-8")
            print(f"[OK] Updated {rg_path}")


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

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {{
    private val channelName = "zalo_tools_dnt/file_picker"
    private val reqPickFile = 5101
    private var pendingPickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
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
                }} else {{
                    result.notImplemented()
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
    print(f"[OK] Patched {target} with native SAF file picker MethodChannel")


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
    configure_main_activity()
    configure_ios()
