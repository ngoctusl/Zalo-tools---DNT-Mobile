#!/usr/bin/env python3
"""
Tự động cấu hình AndroidManifest.xml, settings.gradle, build.gradle(.kts), và ios/Runner/Info.plist
sau khi chạy `flutter create --platforms=android .` (hoặc android,ios khi cần)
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

    # Nâng Android Gradle Plugin (AGP) lên 8.2.2 để tương thích androidx.webkit:webkit:1.14.0 (>= 8.1.1)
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

    for root_gradle in ["build.gradle", "build.gradle.kts"]:
        rg_path = ROOT / "android" / root_gradle
        if rg_path.exists():
            rg = rg_path.read_text(encoding="utf-8")
            rg_new = re.sub(
                r'(com\.android\.tools\.build:gradle:)8\.[01]\.\d+',
                r"\g<1>8.2.2",
                rg,
            )
            if rg_new != rg:
                rg_path.write_text(rg_new, encoding="utf-8")
                print(f"Updated AGP classpath in {rg_path} -> 8.2.2")

    for gradle_name in ["build.gradle", "build.gradle.kts"]:
        gradle_path = ROOT / "android/app" / gradle_name
        if gradle_path.exists():
            g = gradle_path.read_text(encoding="utf-8")
            g = re.sub(
                r"minSdk\s*=?\s*flutter\.minSdkVersion",
                "minSdk = 21" if gradle_name.endswith(".kts") else "minSdkVersion 21",
                g,
            )
            g = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 21", g)
            gradle_path.write_text(g, encoding="utf-8")
            print(f"Updated {gradle_path}")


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
