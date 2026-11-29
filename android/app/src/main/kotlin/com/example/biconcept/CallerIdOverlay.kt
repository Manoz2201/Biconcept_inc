package com.example.biconcept

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.os.Build
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

object CallerIdOverlay {
    private var window: View? = null

    fun canDraw(context: Context): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)
    }

    fun show(context: Context, hit: CallerIdHit) {
        if (!canDraw(context)) return
        hide(context)
        val app = context.applicationContext
        val density = app.resources.displayMetrics.density
        val card = LinearLayout(app).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xF1161822.toInt())
            setPadding((20 * density).toInt(), (16 * density).toInt(), (20 * density).toInt(), (16 * density).toInt())
            elevation = 12 * density
        }
        card.addView(
            TextView(app).apply {
                text = "BiConcept client"
                setTextColor(0xFFE8877A.toInt())
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setTypeface(typeface, Typeface.BOLD)
            },
        )
        card.addView(
            TextView(app).apply {
                text = hit.name
                setTextColor(0xFFF5F6FA.toInt())
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 22f)
                setTypeface(typeface, Typeface.BOLD)
                setPadding(0, (6 * density).toInt(), 0, 0)
            },
        )
        if (hit.project.isNotEmpty()) {
            card.addView(
                TextView(app).apply {
                    text = hit.project
                    setTextColor(0xFF9AA3B8.toInt())
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                    setPadding(0, (4 * density).toInt(), 0, 0)
                },
            )
        }
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP
            y = (48 * density).toInt()
        }
        try {
            val manager = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            manager.addView(card, params)
            window = card
        } catch (_: Exception) {
            window = null
        }
    }

    fun hide(context: Context) {
        val view = window ?: return
        window = null
        try {
            val manager = context.applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            manager.removeView(view)
        } catch (_: Exception) {
        }
    }
}
