package io.github.sharon_xa.cinemakom

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.graphics.drawable.StateListDrawable
import android.net.ConnectivityManager
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Locale

/**
 * What the app shows after two bad starts (docs/CRASHES.md §5.2). Plain
 * Android views: Flutter or a plugin may be what's broken. It deletes and
 * resets nothing. Colours are Marquee's (`marquee_colors.dart`); everything is
 * centred, so it's the same in both directions.
 */
class RecoveryScreen(private val activity: Activity, private val retry: () -> Unit) {
    /** Its texts in the app's language, which may not be the device's. */
    private val texts: Context = activity.createConfigurationContext(
        Configuration(activity.resources.configuration).apply {
            setLocale(Locale(CrashReports.language))
        },
    )

    private val status = text(16f, SOFT).apply {
        visibility = View.GONE
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }

    fun show() {
        val column = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(32), dp(24), dp(32))
        }
        column.add(text(26f, CREAM, R.string.recovery_title).apply {
            typeface = Typeface.DEFAULT_BOLD
            if (android.os.Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        })
        column.add(text(17f, SOFT, R.string.recovery_safe), top = 12)
        val again = button(R.string.recovery_try_again, main = !CrashReports.canSend) { retry() }
        val first = if (CrashReports.canSend) {
            button(R.string.recovery_send, main = true) { send(it as TextView) }
                .also { column.add(it, top = 32) }
        } else {
            again
        }
        column.add(again, top = if (first === again) 32 else 12)
        column.add(status, top = 16)
        column.add(text(15f, DUST, R.string.recovery_newest), top = 24)
        column.add(text(13f, DUST).apply { text = CrashReports.VERSION }, top = 4)

        val screen = ScrollView(activity).apply {
            isFillViewport = true
            setBackgroundColor(NIGHT)
            fitsSystemWindows = true
            isFocusable = false
            addView(column, ViewGroup.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        }
        activity.setContentView(screen)
        // A TV remote has something to press at once. After a touch nothing
        // has the focus, and with the buttons below a small screen Android 9
        // sent the keys nowhere: the first key puts it back.
        first.requestFocus()
        screen.viewTreeObserver.addOnTouchModeChangeListener { touched ->
            if (!touched) first.requestFocus()
        }
    }

    private fun send(button: TextView) {
        // Still focusable: a remote mustn't lose its place.
        if (sending) return
        sending = true
        say(R.string.recovery_sending)
        val online = (activity.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager)
            .activeNetwork != null
        CrashReports.sendNow(CinemakomApplication.lastStart, online) { sent ->
            sending = false
            say(
                when {
                    sent -> R.string.recovery_sent
                    CrashReports.state == "on" -> R.string.recovery_later
                    else -> R.string.recovery_not_sent
                },
            )
            if (sent) {
                button.setOnClickListener { }
                button.alpha = 0.5f
                (button.parent as ViewGroup).findViewWithTag<View>(R.string.recovery_try_again)
                    ?.requestFocus()
            }
        }
    }

    private var sending = false

    private fun say(words: Int) {
        status.text = texts.getString(words)
        status.visibility = View.VISIBLE
    }

    private fun text(size: Float, colour: Int, words: Int? = null) = TextView(activity).apply {
        words?.let { text = texts.getString(it) }
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(colour)
        gravity = Gravity.CENTER
        setLineSpacing(0f, 1.2f)
    }

    /** A plain [TextView]: a [android.widget.Button] brings the device's own
     * look, capitals and shadow. */
    private fun button(words: Int, main: Boolean, press: (View) -> Unit) =
        text(18f, if (main) ON_BULB else CREAM, words).apply {
            tag = words
            typeface = Typeface.DEFAULT_BOLD
            minHeight = dp(56)
            setPadding(dp(24), dp(12), dp(24), dp(12))
            background = background(if (main) BULB else VELVET)
            isFocusable = true
            // A TV may think it's touched, and then nothing gets the focus.
            // On a phone it would take the first tap to focus the button.
            if (activity.isTvDevice()) isFocusableInTouchMode = true
            isClickable = true
            setOnClickListener(press)
            accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun onInitializeAccessibilityNodeInfo(
                    host: View,
                    info: android.view.accessibility.AccessibilityNodeInfo,
                ) {
                    super.onInitializeAccessibilityNodeInfo(host, info)
                    info.className = "android.widget.Button"
                }
            }
        }

    /** With a ring outside a gap while it's focused, as on the TV pages. */
    private fun background(fill: Int): Drawable {
        fun shape(ring: Boolean) = android.graphics.drawable.LayerDrawable(
            arrayOf(
                GradientDrawable().apply {
                    cornerRadius = dp(16).toFloat()
                    setColor(0)
                    setStroke(dp(3), if (ring) CREAM else 0)
                },
                GradientDrawable().apply {
                    cornerRadius = dp(12).toFloat()
                    setColor(fill)
                },
            ),
        ).apply { setLayerInset(1, dp(6), dp(6), dp(6), dp(6)) }
        val states = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_focused), shape(ring = true))
            addState(intArrayOf(), shape(ring = false))
        }
        return RippleDrawable(ColorStateList.valueOf(0x33000000), states, null)
    }

    private fun LinearLayout.add(view: View, top: Int = 0) = addView(
        view,
        LinearLayout.LayoutParams(
            minOf(dp(420), resources.displayMetrics.widthPixels - dp(48)),
            WRAP_CONTENT,
        ).apply { topMargin = dp(top) },
    )

    private fun dp(n: Int) =
        (n * activity.resources.displayMetrics.density + 0.5f).toInt()

    private companion object {
        const val NIGHT = 0xFF15100C.toInt()
        const val VELVET = 0xFF3A2C21.toInt()
        const val CREAM = 0xFFF4EAD7.toInt()
        const val SOFT = 0xFFCDBEA5.toInt()
        const val DUST = 0xFFB9A88E.toInt()
        const val BULB = 0xFFF4B740.toInt()
        const val ON_BULB = 0xFF1A1208.toInt()
    }
}
