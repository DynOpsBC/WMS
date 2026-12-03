package com.dynops.bcwms

import android.content.Context
import com.dynops.bcwms.feature.TerminalSession
import org.json.JSONObject

/**
 * BADE-only staged rollout. This policy is compiled only into BADE APKs.
 * 9 Eki 2026: Mal Kabul ve Yerleştirme canlıda tüm terminal kullanıcılarına açıldı
 * (karma palet mal kabulü sandbox'ta onaylandı). Diğerleri yalnız yöneticilerde.
 */
internal val ProductionManagerOnlyScreens = setOf(
    Screen.Shipping, Screen.Packing, Screen.Picking, Screen.Production,
    // Kitoko/Element4 #3338: stok düşen yeni ekran canlıda önce yöneticilere açılır.
    Screen.ProjectIssue,
    // Element 4 (3 Ara 2026): Üretim Çıktısı, Üretim ekranıyla aynı kurala bağlıdır.
    Screen.ProductionOutput,
)

internal fun productionScreenAllowed(screen: Screen, environment: String, manager: Boolean): Boolean =
    !environment.trim().equals("Production", ignoreCase = true) || manager ||
        screen !in ProductionManagerOnlyScreens

internal fun isTerminalManager(profileJson: String): Boolean = runCatching {
    JSONObject(profileJson).optBoolean("terminalAdmin", false)
}.getOrDefault(false)

internal fun canOpenOperationalScreen(context: Context, screen: Screen): Boolean {
    val manager = TerminalSession.authenticated(context) &&
        isTerminalManager(BcApi.getLocalProfileJson(context))
    return productionScreenAllowed(screen, BcApi.getEnvironment(context), manager)
}
