#!/usr/bin/env python3
"""
Cấu hình gọn nhẹ cho Android/iOS trên GitHub Actions sau khi đã tách sẵn toàn bộ
mã Kotlin, AndroidManifest.xml, XML tài nguyên, icon, keystore và gradle.properties
vào thư mục android/.

Script này chỉ làm 3 việc nhanh:
1. Vá proguard-android.txt cũ trong pub-cache cho AGP 9+.
2. Vá android/app/build.gradle(.kts) từ khung Gradle cache (desugaring, ký số release cố định,
   tắt R8 minify/shrinkResources và tắt Android Lint Release để tối ưu tốc độ build).
3. Đảm bảo android/gradle.properties luôn có đầy đủ cờ Turbo Gradle/Kotlin.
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


def patch_android_build_gradle():
    """Cấu hình desugaring, ký số cố định và cờ Turbo (tắt R8 minify/shrink + Lint) cho build.gradle(.kts)."""
    jks_in_app = ROOT / "android/app/zalo_dnt_upload_key.jks"
    jks_in_scripts = ROOT / "scripts/zalo_dnt_upload_key.jks"
    jks_rel = "zalo_dnt_upload_key.jks" if jks_in_app.exists() else "../../scripts/zalo_dnt_upload_key.jks"
    has_jks = jks_in_app.exists() or jks_in_scripts.exists()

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

        if has_jks and 'create("release")' not in g:
            signing_block = f'''    signingConfigs {{
        create("release") {{
            storeFile = file("{jks_rel}")
            storePassword = "dnt_zalo_2026"
            keyAlias = "zalo_dnt_key"
            keyPassword = "dnt_zalo_2026"
        }}
    }}

    buildTypes {{'''
            g = g.replace("    buildTypes {", signing_block, 1)
            g = g.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )

        if "isMinifyEnabled = false" not in g:
            g = re.sub(
                r'(getByName\("release"\)\s*\{)',
                r'\1\n            isMinifyEnabled = false\n            isShrinkResources = false',
                g,
                count=1,
            )

        if "checkReleaseBuilds = false" not in g:
            lint_block = (
                "\n    lint {\n"
                "        checkReleaseBuilds = false\n"
                "        abortOnError = false\n"
                "    }\n"
            )
            if "    buildTypes {" in g:
                g = g.replace("    buildTypes {", lint_block + "\n    buildTypes {", 1)

        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'

        kts_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {kts_path} (desugaring + fixed signing + turbo no-R8/no-Lint)")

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

        if has_jks and "signingConfigs {" not in g:
            signing_block = f'''    signingConfigs {{
        release {{
            storeFile file("{jks_rel}")
            storePassword "dnt_zalo_2026"
            keyAlias "zalo_dnt_key"
            keyPassword "dnt_zalo_2026"
        }}
    }}

    buildTypes {{'''
            g = g.replace("    buildTypes {", signing_block, 1)
            g = g.replace(
                "signingConfig signingConfigs.debug",
                "signingConfig signingConfigs.release",
            )

        if "minifyEnabled false" not in g:
            g = re.sub(
                r'(release\s*\{)',
                r'\1\n            minifyEnabled false\n            shrinkResources false',
                g,
                count=1,
            )

        if "checkReleaseBuilds false" not in g:
            lint_block = (
                "\n    lint {\n"
                "        checkReleaseBuilds false\n"
                "        abortOnError false\n"
                "    }\n"
            )
            if "    buildTypes {" in g:
                g = g.replace("    buildTypes {", lint_block + "\n    buildTypes {", 1)

        if "desugar_jdk_libs" not in g:
            g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'

        groovy_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {groovy_path} (desugaring + fixed signing + turbo no-R8/no-Lint)")


def ensure_turbo_gradle_properties():
    """Đảm bảo android/gradle.properties có đầy đủ cờ tăng tốc Gradle Daemon + ParallelGC + Kotlin in-process."""
    gp = ROOT / "android/gradle.properties"
    gp.parent.mkdir(parents=True, exist_ok=True)
    text = gp.read_text(encoding="utf-8") if gp.exists() else ""
    props = [
        (
            "org.gradle.jvmargs",
            "-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError -XX:+UseParallelGC",
        ),
        ("org.gradle.daemon", "true"),
        ("org.gradle.parallel", "true"),
        ("org.gradle.caching", "true"),
        ("org.gradle.configureondemand", "true"),
        ("org.gradle.vfs.watch", "false"),
        ("kotlin.incremental", "true"),
        ("kotlin.compiler.execution.strategy", "in-process"),
        ("android.useAndroidX", "true"),
        ("android.enableJetifier", "true"),
        ("android.enableDexingArtifactTransform", "true"),
        ("systemProp.org.gradle.internal.http.connectionTimeout", "120000"),
        ("systemProp.org.gradle.internal.http.socketTimeout", "120000"),
    ]
    for key, val in props:
        if re.search(rf"^{re.escape(key)}=", text, re.M):
            text = re.sub(rf"^{re.escape(key)}=.*$", f"{key}={val}", text, flags=re.M)
        else:
            if text and not text.endswith("\n"):
                text += "\n"
            text += f"{key}={val}\n"
    gp.write_text(text, encoding="utf-8")
    print("[OK] Ensured Turbo android/gradle.properties")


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


if __name__ == "__main__":
    patch_pub_cache_proguard()
    patch_android_build_gradle()
    ensure_turbo_gradle_properties()
    configure_ios()
    print("[DONE] Turbo native setup complete.")
