package jp.callguard.app

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.role.RoleManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat

class MainActivity : Activity() {
    private lateinit var webView: WebView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WebView.setWebContentsDebuggingEnabled(false)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(20, bars.top + 16, 20, bars.bottom)
            insets
        }
        val title = TextView(this).apply { text = "Call Guard"; textSize = 24f }
        val activate = Button(this).apply {
            text = "着信識別機能を設定する"
            setOnClickListener { requestScreeningRole() }
        }
        webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) settings.safeBrowsingEnabled = true
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (uri.scheme == "https" && uri.host == ALLOWED_WEB_HOST) return false
                    if (uri.scheme == "https" || uri.scheme == "http") {
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                    }
                    return true
                }
            }
            webChromeClient = WebChromeClient()
            loadUrl(HOME_URL)
        }
        root.addView(title)
        root.addView(activate)
        root.addView(webView, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f
        ))
        setContentView(root)
    }

    private fun requestScreeningRole() {
        AlertDialog.Builder(this)
            .setTitle("着信識別機能について")
            .setMessage("この機能を有効にすると、着信した電話番号をCall GuardのSupabaseサーバーへ送信し、管理者が承認した注意情報と照合します。照合結果がある場合は通知します。通話内容は取得せず、電話を自動拒否することもありません。番号照合のための通信に同意して続けますか？")
            .setNegativeButton("キャンセル", null)
            .setPositiveButton("同意して続ける") { _, _ ->
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
                } else {
                    launchScreeningRoleRequest()
                }
            }
            .show()
    }

    private fun launchScreeningRoleRequest() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            Toast.makeText(this, "着信識別の設定にはAndroid 10以降が必要です。", Toast.LENGTH_LONG).show()
            return
        }
        val manager = getSystemService(RoleManager::class.java)
        if (!manager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)) {
            Toast.makeText(this, "この端末では着信識別機能を利用できません。", Toast.LENGTH_LONG).show()
            return
        }
        if (manager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)) {
            Toast.makeText(this, "Call Guardは着信識別アプリに設定済みです。", Toast.LENGTH_SHORT).show()
            return
        }
        @Suppress("DEPRECATION")
        startActivityForResult(manager.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING), REQUEST_SCREENING)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                launchScreeningRoleRequest()
            } else {
                Toast.makeText(
                    this,
                    "通知が許可されていないため、着信識別機能は有効にしません。通知を許可してから再度設定してください。",
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }

    @Deprecated("Uses the Android role request result for broad device compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_SCREENING) {
            val message = if (resultCode == RESULT_OK) "着信識別アプリに設定されました。" else "設定は変更されませんでした。"
            Toast.makeText(this, message, Toast.LENGTH_LONG).show()
        }
    }

    override fun onBackPressed() {
        if (::webView.isInitialized && webView.canGoBack()) webView.goBack() else super.onBackPressed()
    }

    companion object {
        private const val HOME_URL = "https://yongtai089-ops.github.io/call-guard--/"
        private const val ALLOWED_WEB_HOST = "yongtai089-ops.github.io"
        private const val REQUEST_SCREENING = 4201
        private const val REQUEST_NOTIFICATIONS = 4202
    }
}
