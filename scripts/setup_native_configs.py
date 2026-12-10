#!/usr/bin/env python3
"""
Tự động cấu hình AndroidManifest.xml, gradle.properties, settings.gradle, build.gradle(.kts),
và ios/Runner/Info.plist sau khi chạy `flutter create --platforms=android .`
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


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
        )
        manifest_path.write_text(content, encoding="utf-8")
        print(f"Updated {manifest_path}")

    # Tắt Jetifier và thêm ignorelist cho byte-buddy
    gradle_props = ROOT / "android/gradle.properties"
    if gradle_props.exists():
        gp = gradle_props.read_text(encoding="utf-8")
        if "android.enableJetifier=" in gp:
            gp = re.sub(
                r"android\.enableJetifier\s*=\s*\w+",
                "android.enableJetifier=false",
                gp,
            )
        else:
            gp += "\nandroid.enableJetifier=false\n"

        if "android.jetifier.ignorelist=" not in gp:
            gp += "android.jetifier.ignorelist=byte-buddy,.*byte-buddy.*\n"

        if "android.useAndroidX=" not in gp:
            gp += "android.useAndroidX=true\n"

        gradle_props.write_text(gp, encoding="utf-8")
        print(f"Updated {gradle_props}")

    # Đảm bảo AGP tối thiểu >= 8.2.2 nếu template cũ vẫn dùng 8.0.x hoặc 8.1.x
    for settings_name in ["settings.gradle", "settings.gradle.kts"]:
        settings_path = ROOT / "android" / settings_name
        if settings_path.exists():
            s = settings_path.read_text(encoding="utf-8")
            s_new = re.sub(
                r'(id\s*\(?\s*["\']com\.android\.application["\']\s*\)?\s+version\s+["\'])8\.[01]\.\d+(["\'])',
                r"\g<1>8.2.2\g<2>",
                s,
            )
            if s_new != s:
                settings_path.write_text(s_new, encoding="utf-8")
                print(f"Updated AGP version in {settings_path} -> 8.2.2")

    # Dự phòng: tự động nâng compileSdk >= 36 cho mọi plugin subproject nếu có plugin nào khai báo thấp hơn
    # và tắt task Lint phụ trên subprojects để tránh lỗi classpath khi build release
    for root_gradle in ["build.gradle", "build.gradle.kts"]:
        rg_path = ROOT / "android" / root_gradle
        if rg_path.exists():
            rg = rg_path.read_text(encoding="utf-8")
            rg = re.sub(
                r'(com\.android\.tools\.build:gradle:)8\.[01]\.\d+',
                r"\g<1>8.2.2",
                rg,
            )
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
    tasks.configureEach {
        if (name.contains("Lint")) {
            enabled = false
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
    tasks.configureEach { task ->
        if (task.name.contains("Lint")) {
            task.enabled = false
        }
    }
}
'''
            rg_path.write_text(rg, encoding="utf-8")
            print(f"Updated {rg_path}")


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
        print(f"Updated {plist_path}")


if __name__ == "__main__":
    configure_android()
    configure_ios()
