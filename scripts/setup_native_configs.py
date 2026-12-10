#!/usr/bin/env python3
"""
Tự động cấu hình Android/iOS và vá tương thích AGP 9+ sau khi chạy
`flutter create` và `flutter pub get`.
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

    # Vá proguard-android.txt trong app/build.gradle(.kts) nếu có
    for app_gradle in ["build.gradle", "build.gradle.kts"]:
        ag_path = ROOT / "android/app" / app_gradle
        if ag_path.exists():
            g = ag_path.read_text(encoding="utf-8")
            if "proguard-android.txt" in g:
                g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
                ag_path.write_text(g, encoding="utf-8")
                print(f"[OK] Patched proguard in {ag_path}")

    # Nâng compileSdk >= 36 cho mọi plugin subproject nếu có plugin nào khai báo thấp hơn (VD: jni 35 -> 36)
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
    configure_ios()
