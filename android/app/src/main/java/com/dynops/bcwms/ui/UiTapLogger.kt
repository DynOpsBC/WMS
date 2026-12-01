package com.dynops.bcwms.ui

import android.os.Build
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.Window
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.window.DialogWindowProvider
import com.dynops.bcwms.ActivityLog
import kotlin.math.hypot

/**
 * Operatörün bastığı her tuşu WMS İşlem Günlüğü'ne yazar. Dokunulan yerdeki
 * tıklanabilir öğenin yazısı okunur. Alanlara yazılan metin okunmaz: yazı
 * alanında yalnız alanın adı tutulur, şifre hiçbir koşulda günlüğe girmez.
 */
internal class UiTapLogger {
    private var downX = 0f
    private var downY = 0f

    fun onTouch(root: View, event: MotionEvent) {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> { downX = event.x; downY = event.y }
            MotionEvent.ACTION_UP -> if (hypot(event.x - downX, event.y - downY) < 24f * root.resources.displayMetrics.density)
                runCatching { log(root, downX, downY) }
        }
    }

    private fun log(root: View, x: Float, y: Float) {
        val hit = composeRoots(root).flatMap { runCatching { it.semanticsOwner.getAllSemanticsNodes(mergingEnabled = true) }.getOrDefault(emptyList()) }
            .filter { (it.config.contains(SemanticsActions.OnClick) || it.config.contains(SemanticsActions.SetText)) && it.boundsInWindow.contains(Offset(x, y)) }
            .minByOrNull { it.boundsInWindow.width * it.boundsInWindow.height } ?: return
        ActivityLog.button(root.context, label(hit), !hit.config.contains(SemanticsProperties.Disabled))
    }

    private fun label(node: SemanticsNode): String = semanticsLabel(
        node.config.getOrNull(SemanticsProperties.Text)?.map { it.text }.orEmpty(),
        node.config.getOrNull(SemanticsProperties.ContentDescription).orEmpty(),
        isField = node.config.contains(SemanticsActions.SetText),
    )

    private fun composeRoots(view: View): List<ViewRootForTest> = when (view) {
        is ViewRootForTest -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { composeRoots(view.getChildAt(it)) }
        else -> emptyList()
    }

    /** Alt sayfa ve uyarı pencereleri ayrı penceredir; açıldıklarında onlara da bağlanılır. */
    fun attachToDialogs() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        runCatching { android.view.inspector.WindowInspector.getGlobalWindowViews().forEach { root -> dialogWindow(root)?.let { attach(it) } } }
    }

    private fun dialogWindow(view: View): Window? = when {
        view is DialogWindowProvider -> view.window
        view is ViewGroup -> (0 until view.childCount).firstNotNullOfOrNull { dialogWindow(view.getChildAt(it)) }
        else -> null
    }

    private fun attach(window: Window) {
        val current = window.callback ?: return
        if (current is LoggingCallback) return
        window.callback = LoggingCallback(current, window, this)
    }

    private class LoggingCallback(private val base: Window.Callback, private val window: Window, private val logger: UiTapLogger) : Window.Callback by base {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            logger.onTouch(window.decorView, event)
            return base.dispatchTouchEvent(event)
        }
    }
}

/** Tuşun günlükteki adı. Yazı alanında ilk etiket (alan adı) alınır; kullanıcının yazdığı metin alınmaz. */
internal fun semanticsLabel(texts: List<String>, descriptions: List<String>, isField: Boolean): String {
    if (isField) return "Alan: " + (descriptions.firstOrNull { it.isNotBlank() } ?: texts.firstOrNull { it.isNotBlank() } ?: "adsız")
    val parts = (texts.filter { it.isNotBlank() }.ifEmpty { descriptions.filter { it.isNotBlank() } }).map { it.replace('\n', ' ').trim() }
    return parts.joinToString(" · ").take(130)
}
