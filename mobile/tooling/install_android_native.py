from pathlib import Path
import re

root = Path("mobile/android/app/src/main")
manifest_path = root / "AndroidManifest.xml"
if not manifest_path.exists():
    raise SystemExit("AndroidManifest.xml was not found; cannot install native call screening.")
manifest = manifest_path.read_text(encoding="utf-8")
if "CallScreeningService" in manifest:
    raise SystemExit("Call screening service is already installed; refusing duplicate injection.")

# The native implementation uses Android 10 (API 29) CallScreeningService
# role APIs and Call.Details.callDirection. Do not ship it with a lower minSdk.
app_dir = root.parent.parent
gradle_candidates = [app_dir / "build.gradle.kts", app_dir / "build.gradle"]
gradle_path = next((path for path in gradle_candidates if path.exists()), None)
if gradle_path is None:
    raise SystemExit("Android app Gradle file was not found; cannot enforce Android 10 minimum.")
gradle = gradle_path.read_text(encoding="utf-8")
if gradle_path.name.endswith(".kts"):
    patterns = [
        (r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 29"),
        (r"minSdk\s*=\s*\d+", "minSdk = 29"),
    ]
else:
    patterns = [
        (r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 29"),
        (r"minSdkVersion\s+\d+", "minSdkVersion 29"),
    ]
for pattern, replacement in patterns:
    gradle, count = re.subn(pattern, replacement, gradle, count=1)
    if count:
        break
else:
    raise SystemExit("Could not identify the app minSdk setting; refusing an unverified Android build.")
# New Google Play apps must target Android 16 / API 36 or newer.
if gradle_path.name.endswith(".kts"):
    sdk_patterns = [
        (r"compileSdk\s*=\s*flutter\.compileSdkVersion", "compileSdk = 36"),
        (r"compileSdk\s*=\s*\d+", "compileSdk = 36"),
        (r"targetSdk\s*=\s*flutter\.targetSdkVersion", "targetSdk = 36"),
        (r"targetSdk\s*=\s*\d+", "targetSdk = 36"),
    ]
else:
    sdk_patterns = [
        (r"compileSdkVersion\s+flutter\.compileSdkVersion", "compileSdkVersion 36"),
        (r"compileSdkVersion\s+\d+", "compileSdkVersion 36"),
        (r"targetSdkVersion\s+flutter\.targetSdkVersion", "targetSdkVersion 36"),
        (r"targetSdkVersion\s+\d+", "targetSdkVersion 36"),
    ]
for pattern, replacement in sdk_patterns:
    gradle, count = re.subn(pattern, replacement, gradle, count=1)
    if not count:
        raise SystemExit(f"Could not enforce required Google Play SDK setting: {pattern}")
gradle_path.write_text(gradle, encoding="utf-8")

permission_block = """    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
"""
if "<application" not in manifest:
    raise SystemExit("AndroidManifest.xml has no application element.")
# flutter create uses the package project name as the launcher label; expose the product name instead.
manifest = manifest.replace('android:label="app"', 'android:label="Call Guard"', 1)
manifest = manifest.replace("<application", permission_block + "    <application", 1)
service_block = """
        <service
            android:name=".CallGuardScreeningService"
            android:label="Call Guard 着信識別"
            android:permission="android.permission.BIND_SCREENING_SERVICE"
            android:exported="true">
            <intent-filter>
                <action android:name="android.telecom.CallScreeningService" />
            </intent-filter>
        </service>
"""
manifest = manifest.replace("</application>", service_block + "    </application>", 1)
deep_link_filter = """
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="jp.callguard.app" android:host="auth-callback" />
            </intent-filter>
"""
if "<activity" not in manifest or "</activity>" not in manifest:
    raise SystemExit("MainActivity element was not found; cannot install the authentication deep link.")
if 'android:scheme="jp.callguard.app"' in manifest:
    raise SystemExit("Authentication deep link is already installed; refusing duplicate injection.")
manifest = manifest.replace("</activity>", deep_link_filter + "        </activity>", 1)
manifest_path.write_text(manifest, encoding="utf-8")

kotlin_dir = root / "kotlin/jp/callguard/app"
kotlin_dir.mkdir(parents=True, exist_ok=True)
(kotlin_dir / "MainActivity.kt").write_text(r'''package jp.callguard.app

import android.Manifest
import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "jp.callguard/native"
    private val roleRequestCode = 7401
    private val notificationRequestCode = 7402
    private var callScreeningRoleResult: MethodChannel.Result? = null
    private var notificationPermissionResult: MethodChannel.Result? = null

    @Deprecated("Deprecated in Android API; retained for the role request result callback.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == roleRequestCode) {
            val pending = callScreeningRoleResult
            callScreeningRoleResult = null
            val isHeld = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val manager = getSystemService(RoleManager::class.java)
                manager != null && manager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) &&
                    manager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)
            } else {
                false
            }
            pending?.success(isHeld)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationRequestCode) {
            notificationPermissionResult?.success(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            )
            notificationPermissionResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isCallScreeningSupported" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                        } else {
                            val manager = getSystemService(RoleManager::class.java)
                            result.success(manager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING))
                        }
                    }
                    "hasCallScreeningRole" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                        } else {
                            val manager = getSystemService(RoleManager::class.java)
                            result.success(manager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING) &&
                                manager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING))
                        }
                    }
                    "requestCallScreeningRole" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success(false)
                        } else {
                            val manager = getSystemService(RoleManager::class.java)
                            if (!manager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)) {
                                result.success(false)
                            } else if (manager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)) {
                                result.success(true)
                            } else if (callScreeningRoleResult != null) {
                                result.error("ROLE_REQUEST_IN_PROGRESS", "A call screening role request is already active.", null)
                            } else {
                                callScreeningRoleResult = result
                                try {
                                    startActivityForResult(
                                        manager.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING),
                                        roleRequestCode
                                    )
                                } catch (exception: Exception) {
                                    callScreeningRoleResult = null
                                    result.error("ROLE_REQUEST_FAILED", exception.message, null)
                                }
                            }
                        }
                    }
                    "hasNotificationPermission" -> {
                        result.success(
                            Build.VERSION.SDK_INT < 33 ||
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                        )
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else {
                            notificationPermissionResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode
                            )
                        }
                    }
                    "updateCallCache" -> {
                        val values = call.arguments as? List<*>
                        val numbers = values.orEmpty().mapNotNull { it?.toString() }
                            .map { it.filter(Char::isDigit) }.filter { it.length in 7..20 }.toSet()
                        getSharedPreferences("call_guard", Context.MODE_PRIVATE)
                            .edit().putStringSet("reported_numbers", numbers).apply()
                        result.success(numbers.size)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
''', encoding="utf-8")
(kotlin_dir / "CallGuardScreeningService.kt").write_text(r'''package jp.callguard.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telecom.Call
import android.telecom.CallScreeningService

class CallGuardScreeningService : CallScreeningService() {
    override fun onScreenCall(details: Call.Details) {
        // Call Guard identifies incoming callers only; never warn on outgoing calls.
        if (details.callDirection != Call.Details.DIRECTION_INCOMING) return
        // Allow the incoming call immediately, before any local lookup or notification work.
        respondToCall(details, CallResponse.Builder().setDisallowCall(false).build())
        val number = details.handle?.schemeSpecificPart.orEmpty()
        val normalized = normalizeJapaneseNumber(number)
        val knownNumbers = getSharedPreferences("call_guard", Context.MODE_PRIVATE)
            .getStringSet("reported_numbers", emptySet()) ?: emptySet()
        if (normalized.length in 7..20 && normalized in knownNumbers) {
            showWarning(number)
        }
    }

    private fun normalizeJapaneseNumber(raw: String): String {
        // Convert Unicode decimal digits (including full-width digits) to ASCII.
        val digits = raw.mapNotNull { it.digitToIntOrNull() }.joinToString("")
        val international = raw.trim().startsWith("+81") ||
            digits.startsWith("0081") ||
            (digits.startsWith("81") && digits.length >= 11)
        if (!international) return digits
        var national = if (digits.startsWith("0081")) digits.drop(4) else digits.drop(2)
        if (national.startsWith("0")) national = national.drop(1)
        return "0$national"
    }

    private fun showWarning(number: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "call_guard_warnings"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "迷惑電話の警告", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return
        }
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }.setSmallIcon(android.R.drawable.stat_sys_warning)
            .setContentTitle("Call Guard：報告のある番号")
            .setContentText("この番号は迷惑電話として報告されています。")
            // Keep the caller number private on lock-screen previews.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .build()
        manager.notify(number.hashCode(), notification)
    }
}
''', encoding="utf-8")

print("Installed Android CallScreeningService, role bridge, and notification permission.")
