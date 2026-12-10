import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


INSTALLER = Path(__file__).resolve().parents[1] / "install_android_native.py"


class AndroidNativeInstallerTests(unittest.TestCase):
    def run_installer(self, gradle_name, gradle_content):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        app = root / "mobile/android/app"
        main = app / "src/main"
        main.mkdir(parents=True)
        (main / "AndroidManifest.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            'package="jp.callguard.app">\n'
            '    <application android:label="app">\n'
            '        <activity android:name=".MainActivity" android:exported="true"></activity>\n'
            '    </application>\n'
            '</manifest>\n',
            encoding="utf-8",
        )
        (app / gradle_name).write_text(gradle_content, encoding="utf-8")
        result = subprocess.run(
            [sys.executable, str(INSTALLER)],
            cwd=root,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return app, main

    def assert_manifest_installed(self, main):
        manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
        self.assertIn('android:label="Call Guard"', manifest)
        self.assertEqual(manifest.count("android.permission.POST_NOTIFICATIONS"), 1)
        self.assertIn("CallScreeningService", manifest)
        self.assertIn('android:scheme="jp.callguard.app"', manifest)
        self.assertIn('android:host="auth-callback"', manifest)
        self.assertIn("android.intent.action.VIEW", manifest)
        self.assertIn("android.intent.category.BROWSABLE", manifest)
        self.assertTrue((main / "kotlin/jp/callguard/app/MainActivity.kt").exists())
        self.assertTrue((main / "kotlin/jp/callguard/app/CallGuardScreeningService.kt").exists())

    def test_kotlin_gradle_enforces_android_10_minimum_and_api_36(self):
        app, main = self.run_installer(
            "build.gradle.kts",
            """
android {
    namespace = "jp.callguard.app"
    compileSdk = flutter.compileSdkVersion
    defaultConfig {
        applicationId = "jp.callguard.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
    }
}
""",
        )
        gradle = (app / "build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn("compileSdk = 36", gradle)
        self.assertIn("minSdk = 29", gradle)
        self.assertIn("targetSdk = 36", gradle)
        self.assertNotIn("flutter.compileSdkVersion", gradle)
        self.assertNotIn("flutter.targetSdkVersion", gradle)
        self.assert_manifest_installed(main)

    def test_groovy_gradle_enforces_android_10_minimum_and_api_36(self):
        app, main = self.run_installer(
            "build.gradle",
            """
android {
    namespace 'jp.callguard.app'
    compileSdkVersion flutter.compileSdkVersion
    defaultConfig {
        applicationId 'jp.callguard.app'
        minSdkVersion flutter.minSdkVersion
        targetSdkVersion flutter.targetSdkVersion
    }
}
""",
        )
        gradle = (app / "build.gradle").read_text(encoding="utf-8")
        self.assertIn("compileSdkVersion 36", gradle)
        self.assertIn("minSdkVersion 29", gradle)
        self.assertIn("targetSdkVersion 36", gradle)
        self.assertNotIn("flutter.compileSdkVersion", gradle)
        self.assertNotIn("flutter.targetSdkVersion", gradle)
        self.assert_manifest_installed(main)


    def test_screening_service_only_warns_for_incoming_calls_and_always_allows_them(self):
        app, main = self.run_installer(
            "build.gradle.kts",
            """
android {
    namespace = "jp.callguard.app"
    compileSdk = flutter.compileSdkVersion
    defaultConfig {
        applicationId = "jp.callguard.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
    }
}
""",
        )
        service = (main / "kotlin/jp/callguard/app/CallGuardScreeningService.kt").read_text(encoding="utf-8")
        self.assertIn("details.callDirection != Call.Details.DIRECTION_INCOMING) return", service)
        allow_call = "respondToCall(details, CallResponse.Builder().setDisallowCall(false).build())"
        self.assertIn(allow_call, service)
        activity = (main / "kotlin/jp/callguard/app/MainActivity.kt").read_text(encoding="utf-8")
        self.assertIn("override fun onActivityResult", activity)
        self.assertIn("pending?.success(isHeld)", activity)
        self.assertIn("ROLE_REQUEST_IN_PROGRESS", activity)
        role_launch = activity[activity.index("callScreeningRoleResult = result"):activity.index('"hasNotificationPermission"')]
        self.assertNotIn("result.success(true)", role_launch)
        self.assertLess(service.index(allow_call), service.index("getSharedPreferences"))
        self.assertNotIn("setDisallowCall(true)", service)
        self.assertIn("Notification.VISIBILITY_PRIVATE", service)
        manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
        self.assertNotIn("READ_CALL_LOG", manifest)
        self.assertNotIn("READ_CONTACTS", manifest)
        self.assertIn('android:permission="android.permission.BIND_SCREENING_SERVICE"', manifest)
        self.assertIn('android:exported="true"', manifest)
        self.assertIn('android:name=".CallGuardScreeningService"', manifest)
        self.assertIn('android:name="android.telecom.CallScreeningService"', manifest)

    def test_screening_service_normalizes_unicode_decimal_digits(self):
        app, main = self.run_installer(
            "build.gradle.kts",
            """
android {
    namespace = "jp.callguard.app"
    compileSdk = flutter.compileSdkVersion
    defaultConfig {
        applicationId = "jp.callguard.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
    }
}
""",
        )
        service = (main / "kotlin/jp/callguard/app/CallGuardScreeningService.kt").read_text(encoding="utf-8")
        self.assertIn("it.digitToIntOrNull()", service)
        self.assertIn('joinToString("")', service)
        self.assertNotIn("filter(Char::isDigit)", service)

    def test_installer_fails_closed_when_min_sdk_cannot_be_verified(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        app = root / "mobile/android/app"
        main = app / "src/main"
        main.mkdir(parents=True)
        manifest_path = main / "AndroidManifest.xml"
        original_manifest = (
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            'package="jp.callguard.app"><application android:label="app"></application></manifest>'
        )
        manifest_path.write_text(original_manifest, encoding="utf-8")
        (app / "build.gradle.kts").write_text(
            "android { defaultConfig { applicationId = \"jp.callguard.app\" } }",
            encoding="utf-8",
        )
        result = subprocess.run(
            [sys.executable, str(INSTALLER)],
            cwd=root,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Could not identify the app minSdk setting", result.stderr)
        self.assertEqual(manifest_path.read_text(encoding="utf-8"), original_manifest)

    def test_installer_refuses_duplicate_service_injection(self):
        app, main = self.run_installer(
            "build.gradle.kts",
            """
android {
    namespace = "jp.callguard.app"
    compileSdk = flutter.compileSdkVersion
    defaultConfig {
        applicationId = "jp.callguard.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
    }
}
""",
        )
        result = subprocess.run(
            [sys.executable, str(INSTALLER)],
            cwd=app.parents[2],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("already installed", result.stderr)
        manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
        self.assertEqual(manifest.count("android.telecom.CallScreeningService"), 1)
        self.assertEqual(manifest.count(".CallGuardScreeningService"), 1)

if __name__ == "__main__":
    unittest.main()
