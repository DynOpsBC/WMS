package com.dynops.bcwms.feature

import org.json.JSONObject
import java.time.LocalDate
import java.util.UUID

// Üretim çıktısı bildirimi (DKC'den): hazırla (BC lot atar) → kaydet. Her adım aynı
// requestId ile yinelenebilir; yanıtı kaybolan bildirim cihazda saklanır ve yeni
// bildirim açılmadan önce sonucu BC'den doğrulanır.

internal fun productionReportQuantityError(quantity: Double?, remaining: Double): String? = when {
    quantity == null || !quantity.isFinite() || quantity <= 0.0 -> "Bildirilen miktar sıfırdan büyük olmalı."
    !remaining.isFinite() || quantity > remaining -> "Bildirilen miktar kalan miktarı aşıyor. Emir bilgilerini yenileyin."
    else -> null
}

internal fun productionIsoDate(text: String, optional: Boolean = false): String? =
    if (text.isBlank() && optional) "0001-01-01"
    else runCatching { LocalDate.parse(text.trim()).takeIf { it.year in 1900..9999 }?.toString() }.getOrNull()

/** Her yazma çağrısından önce cihaza kaydedilir; şirket ve emir satırı kapsamındadır. */
internal data class ProductionOutputDraft(
    val requestId: String,
    val orderNo: String,
    val lineNo: Int,
    val itemNo: String,
    val body: String,
    val phase: String = "prepare",
    val result: String = "",
) {
    fun toJson(): String = JSONObject().put("requestId", requestId).put("orderNo", orderNo)
        .put("lineNo", lineNo).put("itemNo", itemNo).put("body", body).put("phase", phase).put("result", result).toString()
}

internal fun productionOutputDraftFromJson(text: String): ProductionOutputDraft? = runCatching {
    val json = JSONObject(text)
    val draft = ProductionOutputDraft(json.getString("requestId"), json.getString("orderNo"), json.getInt("lineNo"),
        json.getString("itemNo"), json.getString("body"), json.getString("phase"), json.optString("result"))
    require(UUID.fromString(draft.requestId).toString() == draft.requestId)
    require(draft.orderNo.isNotBlank() && draft.lineNo > 0 && draft.itemNo.isNotBlank())
    require(draft.phase in setOf("prepare", "prepared", "posting", "posted", "cancel", "cancel_prepare"))
    val body = JSONObject(draft.body)
    require(body.getString("requestId") == draft.requestId)
    require(body.getDouble("quantity").let { it.isFinite() && it > 0.0 })
    require(productionIsoDate(body.getString("postingDate")) != null)
    require(body.getString("binCode").length <= 20)
    require(body.getString("expirationDate") == "0001-01-01" || productionIsoDate(body.getString("expirationDate")) != null)
    if (draft.phase in setOf("prepared", "posted")) {
        val result = validatedProductionOutputResult(draft, draft.result)
        require(result != null && !result.optBoolean("cancelled"))
        require(result.getBoolean("completed") == (draft.phase == "posted"))
    }
    draft
}.getOrNull()

internal fun productionPreparePath(draft: ProductionOutputDraft): String {
    // Parçalı üretimde aynı lot sürer; lot istenmişse BC'nin lotlu eylemi. Saatler girildiyse saatli eylem.
    val times = runCatching { JSONObject(draft.body).has("startTime") }.getOrDefault(false)
    val action = if (times) "prepareOutputWithTimes" else if (productionRequestedLot(draft).isNotBlank()) "prepareOutputWithLot" else "prepareOutput"
    return "productionOrderLines(status='Released',prodOrderNo='${draft.orderNo.replace("'", "''")}',lineNo=${draft.lineNo})/Microsoft.NAV.$action"
}

/** "0830", "8:30" veya "08.30" → "08:30"; geçersizse null. Boş asla doldurulmaz. */
internal fun productionClock(text: String): String? {
    val t = text.trim()
    val m = Regex("""^(\d{1,2})[:.](\d{2})$""").find(t) ?: Regex("""^(\d{2})(\d{2})$""").find(t) ?: return null
    val (h, min) = m.destructured
    return if (h.toInt() in 0..23 && min.toInt() in 0..59) "%02d:%02d".format(h.toInt(), min.toInt()) else null
}

internal fun productionTimesError(start: String, end: String, minutes: String): String? = when {
    productionClock(start) == null -> "Başlangıç saatini girin (ör. 08:30)."
    productionClock(end) == null -> "Bitiş saatini girin (ör. 10:15)."
    productionClock(start) == productionClock(end) -> "Başlangıç ve bitiş saati aynı olamaz."
    (minutes.toDoubleOrNull() ?: 0.0).let { !it.isFinite() || it <= 0.0 } -> "Çalışma süresini dakika olarak girin."
    else -> null
}

internal fun productionRequestedLot(draft: ProductionOutputDraft): String =
    runCatching { JSONObject(draft.body).optString("lotNo").trim() }.getOrDefault("")

/** Son çıktının lotu cihazda emir satırı başına saklanır; "Lot Ata" ile yenisi istenir. */
internal object ProductionLotMemory {
    private const val PREFS = "production_output_last_lot_v1"
    private fun key(context: android.content.Context, orderNo: String, lineNo: Int) =
        listOf(com.dynops.bcwms.BcApi.getEnvironment(context).lowercase(), com.dynops.bcwms.BcApi.getCompanyId(context).lowercase(), orderNo, lineNo.toString()).joinToString("|")
    fun load(context: android.content.Context, orderNo: String, lineNo: Int): String =
        runCatching { context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE).getString(key(context, orderNo, lineNo), "").orEmpty() }.getOrDefault("")
    fun save(context: android.content.Context, orderNo: String, lineNo: Int, lotNo: String) {
        runCatching {
            val e = context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE).edit()
            if (lotNo.isBlank()) e.remove(key(context, orderNo, lineNo)) else e.putString(key(context, orderNo, lineNo), lotNo)
            e.apply()
        }
    }
}

internal fun productionRequestPath(draft: ProductionOutputDraft, action: String): String {
    require(action in setOf("postOutput", "cancelOutput"))
    return "productionOutputRequests(${UUID.fromString(draft.requestId)})/Microsoft.NAV.$action"
}

internal fun validatedProductionOutputResult(draft: ProductionOutputDraft, text: String): JSONObject? = runCatching {
    val result = JSONObject(text)
    require(UUID.fromString(result.getString("requestId").trim('{', '}')).toString() == draft.requestId)
    require(result.getString("prodOrderNo") == draft.orderNo && result.getInt("lineNo") == draft.lineNo)
    require(result.getString("itemNo") == draft.itemNo)
    require(result.getDouble("quantity") == JSONObject(draft.body).getDouble("quantity"))
    val completed = result.getBoolean("completed")
    val cancelled = result.getBoolean("cancelled")
    require(!(completed && cancelled))
    val requestedLot = productionRequestedLot(draft)
    require(requestedLot.isBlank() || result.getString("lotNo").equals(requestedLot, ignoreCase = true))
    result.getString("postingDate")
    if (completed) {
        require(result.getInt("entryNo") > 0)
        require(result.getDouble("quantityBase").let { it.isFinite() && it > 0.0 })
        require(result.getString("baseUnitOfMeasure").isNotBlank())
        require(result.getString("documentNo").isNotBlank())
    }
    result
}.getOrNull()

internal fun productionDraftMatchesLine(draft: ProductionOutputDraft, line: JSONObject): Boolean =
    draft.orderNo == line.optString("prodOrderNo") && draft.lineNo == line.optInt("lineNo") && draft.itemNo == line.optString("itemNo")

/**
 * Kayıt sonrası mesaj. Bileşen tüketimi BC ayarına bağlıdır (Element 4'te varsayılan
 * kapalı); terminal bunu yalnız BC yanıtı açıkça bildirirse söyler ([componentsConsumed]).
 */
internal fun productionPostedStatus(quantityText: String, componentsConsumed: Boolean): String =
    "TAMAM: $quantityText çıktı kaydedildi." +
        (if (componentsConsumed) " Bileşenler bu çıktı kadar tüketildi." else "") + " Etiketi basabilirsiniz."
