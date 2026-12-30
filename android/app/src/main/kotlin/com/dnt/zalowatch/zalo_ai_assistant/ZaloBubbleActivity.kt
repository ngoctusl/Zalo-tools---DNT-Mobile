package com.dnt.zalowatch.zalo_ai_assistant

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

class ZaloBubbleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val targetName = intent.getStringExtra("targetName") ?: "Zalo"
        val incoming = intent.getStringExtra("incomingSummary") ?: ""
        val replyText = intent.getStringExtra("replyText") ?: ""
        val usedApi = intent.getStringExtra("usedApiName") ?: "Zalo Web"
        val autoOpen = intent.getBooleanExtra("autoOpenZalo", false)

        if (autoOpen) {
            ZaloNotificationListenerService.openZaloConversation(this, targetName)
            finish()
            return
        }

        val dp = resources.displayMetrics.density
        fun px(v: Int): Int = (v * dp).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#F1F5F9"))
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0068FF"))
            setPadding(px(16), px(14), px(16), px(14))
        }
        header.addView(TextView(this).apply {
            text = "💬 $targetName"
            setTextColor(Color.WHITE)
            textSize = 17f
            setTypeface(null, Typeface.BOLD)
        })
        header.addView(TextView(this).apply {
            text = "Bóng chat giả lập • $usedApi"
            setTextColor(Color.parseColor("#DBEAFE"))
            textSize = 12f
        })
        root.addView(header)

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(14), px(14), px(14), px(14))
        }

        if (incoming.isNotBlank()) {
            val inCard = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                background = GradientDrawable().apply {
                    setColor(Color.WHITE)
                    cornerRadius = px(12).toFloat()
                }
                setPadding(px(12), px(10), px(12), px(10))
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
                lp.bottomMargin = px(10)
                layoutParams = lp
            }
            inCard.addView(TextView(this).apply {
                text = "📩 Tin nhắn mới"
                setTextColor(Color.parseColor("#475569"))
                textSize = 12f
                setTypeface(null, Typeface.BOLD)
            })
            inCard.addView(TextView(this).apply {
                text = incoming
                setTextColor(Color.parseColor("#0F172A"))
                textSize = 14f
                setPadding(0, px(4), 0, 0)
            })
            body.addView(inCard)
        }

        if (replyText.isNotBlank()) {
            val outCard = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#E0F2FE"))
                    cornerRadius = px(12).toFloat()
                }
                setPadding(px(12), px(10), px(12), px(10))
            }
            outCard.addView(TextView(this).apply {
                text = "🤖 AI đã trả lời"
                setTextColor(Color.parseColor("#0369A1"))
                textSize = 12f
                setTypeface(null, Typeface.BOLD)
            })
            outCard.addView(TextView(this).apply {
                text = replyText
                setTextColor(Color.parseColor("#0F172A"))
                textSize = 14f
                setPadding(0, px(4), 0, 0)
            })
            body.addView(outCard)
        }

        scroll.addView(body)
        root.addView(scroll)

        val footer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.WHITE)
            setPadding(px(12), px(10), px(12), px(10))
        }

        val btnZalo = Button(this).apply {
            text = "Mở Zalo"
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#0068FF"))
                cornerRadius = px(8).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = px(8)
            }
            setOnClickListener {
                ZaloNotificationListenerService.openZaloConversation(this@ZaloBubbleActivity, targetName)
            }
        }
        val btnApp = Button(this).apply {
            text = "Mở Trợ lý AI"
            setTextColor(Color.parseColor("#0F172A"))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#E2E8F0"))
                cornerRadius = px(8).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener {
                val launch = packageManager.getLaunchIntentForPackage(packageName)
                if (launch != null) startActivity(launch)
            }
        }
        footer.addView(btnZalo)
        footer.addView(btnApp)
        root.addView(footer)

        setContentView(root)
    }
}
