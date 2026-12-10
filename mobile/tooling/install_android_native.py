from pathlib import Path
import xml.etree.ElementTree as ET

root = Path("mobile/android/app/src/main")
manifest_path = root / "AndroidManifest.xml"
manifest = manifest_path.read_text(encoding="utf-8")
if "CallScreeningService" in manifest:
    raise SystemExit("Call screening service is already installed; refusing duplicate injection.")

permission_block = """    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
"""
if "<application" not in manifest:
    raise SystemExit("AndroidManifest.xml has no application element.")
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
            <meta-data
                android:name="android.telecom.SERVICE_META_DATA"
                android:resource="@xml/call_screening_service" />
        </service>
"""
manifest = manifest.replace("</application>", service_block + "    </application>", 1)
manifest_path.write_text(manifest, encoding="utf-8")

kotlin_dir = root / "kotlin/jp/callguard/app"
kotlin_dir.mkdir(parents=True, exist_ok=True)
(kotlin_dir / "MainActivity.kt").write_text(r'''package jp.callguard.app

import android.Manifest
import android.app.Activity
import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.TelephonyManager
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "jp.callguard/native"
    private val roleRequestCode = 7401
    private val notificationRequestCode = 7402

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isCallScreeningSupported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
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
                            } else {
                                startActivityForResult(
                                    manager.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING),
                                    roleRequestCode
                                )
                                result.success(true)
                            }
                        }
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            ActivityCompat.requestPermissions(
                                this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode
                            )
                        }
                        result.success(true)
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
        val number = details.handle?.schemeSpecificPart.orEmpty()
        val normalized = number.filter(Char::isDigit)
        val knownNumbers = getSharedPreferences("call_guard", Context.MODE_PRIVATE)
            .getStringSet("reported_numbers", emptySet()) ?: emptySet()
        if (normalized.length in 7..20 && normalized in knownNumbers) {
            showWarning(number)
        }
        // Never block, reject, or silence a call automatically.
        respondToCall(details, CallResponse.Builder().setDisallowCall(false).build())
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
            .setContentText("$number は迷惑電話として報告されています。")
            .setAutoCancel(true)
            .build()
        manager.notify(number.hashCode(), notification)
    }
}
''', encoding="utf-8")

xml_dir = root / "res/xml"
xml_dir.mkdir(parents=True, exist_ok=True)
(xml_dir / "call_screening_service.xml").write_text('''<?xml version="1.0" encoding="utf-8"?>
<call-screening-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:phoneNumber="true" />
''', encoding="utf-8")
print("Installed Android CallScreeningService, role bridge, and notification permission.")
