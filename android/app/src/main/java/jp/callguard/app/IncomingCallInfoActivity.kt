package jp.callguard.app

import android.app.Activity
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat

class IncomingCallInfoActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24, 24, 24, 20)
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(24, bars.top + 24, 24, bars.bottom + 20)
            insets
        }

        val suffix = intent.getStringExtra(EXTRA_SUFFIX).orEmpty()
        val company = intent.getStringExtra(EXTRA_COMPANY).orEmpty()
        val category = intent.getStringExtra(EXTRA_CATEGORY).orEmpty()
        val description = intent.getStringExtra(EXTRA_DESCRIPTION).orEmpty()

        root.addView(TextView(this).apply {
            text = "Call Guard：着信に関する注意情報"
            textSize = 22f
        })
        root.addView(TextView(this).apply {
            text = "電話番号（末尾4桁）：$suffix"
            textSize = 18f
            setPadding(0, 24, 0, 12)
        })
        root.addView(TextView(this).apply {
            text = listOf(company, category).filter { it.isNotBlank() }.joinToString("・")
                .ifBlank { "承認済みの注意情報があります" }
            textSize = 18f
        })
        root.addView(TextView(this).apply {
            text = description.ifBlank { "詳細な説明は登録されていません。" }
            textSize = 16f
            setPadding(0, 16, 0, 16)
        })
        root.addView(TextView(this).apply {
            text = "この情報は承認済みの報告に基づく注意喚起です。すべての情報の正確性を保証するものではありません。Call Guardはこの通知によって通話を自動拒否していません。"
            textSize = 13f
        })
        root.addView(Button(this).apply {
            text = "閉じる"
            setOnClickListener { finish() }
        })
        setContentView(root)
    }

    companion object {
        const val EXTRA_SUFFIX = "caller_suffix"
        const val EXTRA_CATEGORY = "caller_category"
        const val EXTRA_COMPANY = "caller_company"
        const val EXTRA_DESCRIPTION = "caller_description"
    }
}
