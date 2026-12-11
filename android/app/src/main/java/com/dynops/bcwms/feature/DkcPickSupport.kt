package com.dynops.bcwms.feature

import com.dynops.bcwms.TenantFeature
import com.dynops.bcwms.hasFeature
import org.json.JSONObject

/**
 * DKC'nin parçalı toplaması (11 Ara 2026: Element 4'e de açıldı). Tek kuyruk,
 * satıra miktar girilir, yalnız girilen kaydedilir, kalan belgede kalır.
 */
internal fun usesPartialPick(): Boolean = hasFeature(TenantFeature.PartialPick)

internal fun pickSourceCaption(line: JSONObject): String {
    val no = line.optString("sourceNo").trim()
    if (no.isBlank() || no == "null") return ""
    val title = when {
        line.optInt("sourceType") == 37 && line.optInt("sourceSubtype") == 1 -> "Satış siparişi"
        line.optInt("sourceType") in setOf(5406, 5407) && line.optInt("sourceSubtype") == 3 -> "Serbest bırakılmış üretim emri"
        else -> "Kaynak belge"
    }
    return "$title: $no"
}

internal fun pickSourceSummary(header: JSONObject): String =
    header.optString("sourceSummary").trim().takeIf { it.isNotBlank() && it != "null" } ?: pickSourceCaption(header)

/**
 * Liste kartı için kısa kaynak: yalnız belge numaraları ("UR000382" ya da
 * "UR000382 · SS000044"). Uzun başlık belge ekranında kalır.
 */
internal fun pickSourceNumbers(header: JSONObject): String {
    val fromSummary = header.optString("sourceSummary").takeIf { it != "null" }.orEmpty().split('·')
        .map { it.substringAfterLast(':').trim() }
        .filter { it.isNotBlank() }
    val numbers = fromSummary.ifEmpty { listOf(header.optString("sourceNo").trim()).filter { it.isNotBlank() && it != "null" } }
    return numbers.distinct().joinToString(" · ")
}

/**
 * Toplama belgesi başına ürünler (liste kartında gösterilir): yalnız Take
 * satırları, ürün başına bir kez, "ÜRÜN NO — açıklama".
 */
internal fun pickItemsByDocument(lines: List<JSONObject>): Map<String, List<String>> =
    pickTakeLines(lines)
        .filter { it.optString("no").isNotBlank() && it.optString("itemNo").isNotBlank() }
        .groupBy { it.optString("no") }
        .mapValues { (_, rows) ->
            rows.distinctBy { it.optString("itemNo") }.map { row ->
                val item = row.optString("itemNo").trim()
                val description = row.optString("description").trim().takeIf { it.isNotBlank() && it != "null" && !it.equals(item, ignoreCase = true) }
                listOfNotNull(item, description).joinToString(" — ")
            }
        }

/** Tek kuyrukta (allModes) boş ve eski BC toplama modları dahil bütün toplamalar listelenir. */
internal fun pickMatchesFlow(apiMode: String, flow: OutboundFlowMode, allModes: Boolean): Boolean {
    if (allModes) return true
    val mode = BcEnum.decodeOData(apiMode).trim()
    return if (mode.isBlank()) flow == OutboundFlowMode.Multi else mode.equals(flow.apiValue, ignoreCase = true)
}
