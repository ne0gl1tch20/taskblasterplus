from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
android = root / "android"
manifest = android / "app" / "src" / "main" / "AndroidManifest.xml"
if not manifest.exists():
    raise SystemExit("Flutter did not generate AndroidManifest.xml")

xml = manifest.read_text(encoding="utf-8")
permissions = [
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.SCHEDULE_EXACT_ALARM',
    'android.permission.USE_BIOMETRIC',
    'android.permission.USE_FINGERPRINT',
    'android.permission.VIBRATE',
]
for permission in permissions:
    tag = f'<uses-permission android:name="{permission}" />'
    if permission not in xml:
        xml = xml.replace("<application", f"    {tag}\n    <application", 1)

receivers = """
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
"""
if "ScheduledNotificationReceiver" not in xml:
    xml = xml.replace("</application>", receivers + "\n    </application>", 1)
if "ActionBroadcastReceiver" not in xml:
    xml = xml.replace(
        "</application>",
        '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />\n    </application>',
        1,
    )
manifest.write_text(xml, encoding="utf-8")

gradle = android / "app" / "build.gradle.kts"
if not gradle.exists():
    gradle = android / "app" / "build.gradle"
if not gradle.exists():
    raise SystemExit("Flutter did not generate an Android app Gradle file")
text = gradle.read_text(encoding="utf-8")
text = re.sub(r"compileSdk\s*(?:=\s*)?flutter\.compileSdkVersion", "compileSdk = 37" if gradle.suffix == ".kts" else "compileSdk 37", text)
if "compileSdk = 37" not in text and "compileSdk 37" not in text:
    raise SystemExit("Could not set Android compileSdk to 37")

def patch_block(source, header, insertion):
    start = source.find(header)
    if start < 0:
        return source + "\n" + insertion + "\n"
    brace = source.find("{", start)
    depth = 0
    end = -1
    for index in range(brace, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                end = index
                break
    if end < 0:
        raise SystemExit(f"Unclosed Gradle block: {header}")
    return source[:end] + "\n" + insertion + "\n" + source[end:]

if gradle.suffix == ".kts":
    if "multiDexEnabled = true" not in text:
        text = patch_block(text, "defaultConfig", "        multiDexEnabled = true")
    if "minSdk = 24" not in text:
        text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    if "isCoreLibraryDesugaringEnabled = true" not in text:
        block = "compileOptions" if "compileOptions {" in text else "android {"
        insertion = """        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17""" if block == "compileOptions" else """    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }"""
        text = patch_block(text, block, insertion)
    dependency = 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")'
    if dependency not in text:
        if "dependencies {" in text:
            text = patch_block(text, "dependencies {", "    " + dependency)
        else:
            text += "\ndependencies {\n    " + dependency + "\n}\n"
else:
    if "multiDexEnabled true" not in text:
        text = patch_block(text, "defaultConfig", "        multiDexEnabled true")
    if "minSdkVersion 24" not in text:
        text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", text)
    if "coreLibraryDesugaringEnabled true" not in text:
        block = "compileOptions" if "compileOptions {" in text else "android {"
        insertion = """        coreLibraryDesugaringEnabled true
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17""" if block == "compileOptions" else """    compileOptions {
        coreLibraryDesugaringEnabled true
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }"""
        text = patch_block(text, block, insertion)
    dependency = "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'"
    if dependency not in text:
        if "dependencies {" in text:
            text = patch_block(text, "dependencies {", "    " + dependency)
        else:
            text += "\ndependencies {\n    " + dependency + "\n}\n"
gradle.write_text(text, encoding="utf-8")

for activity in (android / "app" / "src" / "main" / "kotlin").rglob("MainActivity.kt"):
    source = activity.read_text(encoding="utf-8")
    source = source.replace("import io.flutter.embedding.android.FlutterActivity", "import io.flutter.embedding.android.FlutterFragmentActivity")
    source = source.replace(": FlutterActivity()", ": FlutterFragmentActivity()")
    activity.write_text(source, encoding="utf-8")

print("Android notification, exact-alarm, desugaring and biometric host setup applied.")
