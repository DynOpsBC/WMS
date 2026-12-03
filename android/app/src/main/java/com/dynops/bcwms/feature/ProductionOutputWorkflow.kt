package com.dynops.bcwms.feature

import org.json.JSONObject

/**
 * "Üretim Çıktısı" (DKC 18 Kas 2026; Element 4'e 3 Ara 2026'da eklendi): üretim emri
 * satırı başına ne üretilecekti, ne kadarı çıktı. Parçalı bildirim ProductionPostingSheet
 * üzerinden BC'ye kaydedilir; etiket yalnız doğrulanmış çıktı hareketinden hazırlanır.
 * Bu dosya ekransız kuralları tutar (birim testli).
 */

/** Bir çıktı bildiriminin (ya da lot toplamının) net miktarı; geri alma kayıtları düşülmüş. */
internal data class OutputLot(
    val lotNo: String,
    val quantity: Double,
    val unit: String,
    /** En son çıktı tarihi (yyyy-MM-dd). */
    val lastDate: String,
    /** Tek bir çıktı bildiriminin madde hareketi (0 = lot toplamı). */
    val entryNo: Int = 0,
)

/**
 * Her çıktı bildirimi ayrı satır: aynı lota 100 + 100 bildirilince iki ayrı 100'lük
 * satır görünür; LP ve etiket o satırın miktarıyla açılır. Geri alınan çıktı (eksi
 * hareket) aynı lotun en son çıktılarından düşülür. En son çıktı en üstte.
 */
internal fun productionOutputBatches(entries: List<JSONObject>): List<OutputLot> {
    val unit = entries.firstNotNullOfOrNull { it.optString("baseUnitOfMeasure").trim().takeIf(String::isNotBlank) }.orEmpty()
    val positives = entries.filter { it.optDouble("quantity", 0.0) > 0.0 }
        .sortedByDescending { it.optInt("entryNo") }
        .map { e -> doubleArrayOf(e.optDouble("quantity", 0.0)) to e }
    entries.filter { it.optDouble("quantity", 0.0) < 0.0 }.forEach { neg ->
        var left = -neg.optDouble("quantity", 0.0)
        val lot = neg.optString("lotNo").trim()
        for ((qty, e) in positives) {
            if (left <= 0.000001) break
            if (e.optString("lotNo").trim() != lot || qty[0] <= 0.0) continue
            val take = minOf(qty[0], left)
            qty[0] -= take
            left -= take
        }
    }
    return positives.filter { it.first[0] > 0.000001 }.map { (qty, e) ->
        OutputLot(
            lotNo = e.optString("lotNo").trim(),
            quantity = java.math.BigDecimal.valueOf(qty[0]).setScale(5, java.math.RoundingMode.HALF_UP).toDouble(),
            unit = e.optString("baseUnitOfMeasure").trim().ifBlank { unit },
            lastDate = e.optString("postingDate"),
            entryNo = e.optInt("entryNo"),
        )
    }
}

/** Planlanana göre çıkan yüzde; plan yoksa 0, fazla üretimde 100'ü aşabilir. */
internal fun productionOutputPercent(planned: Double, finished: Double): Int =
    if (planned > 0.0 && finished > 0.0) (finished * 100.0 / planned).toInt() else 0

/** BC tarihini (yyyy-MM-dd) ekranda gg.aa.yyyy gösterir; boş/tanınmayan değer boş döner. */
internal fun productionDateText(isoDate: String): String {
    val p = isoDate.trim().take(10).split('-')
    return if (p.size == 3 && p[0].length == 4 && p[0] != "0001") "${p[2]}.${p[1]}.${p[0]}" else ""
}

internal const val NOT_SENT_TO_TERMINAL = "Bu emir terminale gönderilmedi."
internal const val NOT_PRODUCTION_TERMINAL = "Bu terminalde üretim emirleri gösterilmez. Üretim terminalinden çalışın."
internal const val PRODUCTION_OUTPUT_NOT_AVAILABLE =
    "HATA: Üretim Çıktısı bu ortamda henüz kullanılamıyor. Sistem yöneticinize bildirin."

/**
 * İstek BC'nin tanımadığı bir uca, eyleme ya da alana gitti: bu ortamın BC sürümü
 * Üretim Çıktısı'nı (henüz) taşımıyor. BC'nin iş kuralı hataları da 400 döner ama
 * kendi koduyla (Application_…) gelir; onlar buraya girmez ve olduğu gibi gösterilir.
 */
internal fun productionBackendMissing(httpCode: Int, body: String): Boolean {
    if (httpCode == 404) return true
    if (httpCode != 400) return false
    return listOf(
        "Could not find a property named", "Resource not found for the segment", "No HTTP resource",
        "BadRequest_ResourceNotFound", "BadRequest_NotFound", "BadRequest_MethodNotAllowed",
    ).any { body.contains(it, ignoreCase = true) }
}

/** Açık emir listesinde terminal adı BC'ye süzgeç olarak gider; biten emirler ve adsız terminal süzgeçsizdir. */
internal fun productionOrderLinesPath(base: String, terminalCode: String, finished: Boolean): String =
    if (finished || terminalCode.isBlank()) base
    else base + " and terminalFilter eq '" + terminalCode.trim().replace("'", "''") + "'"

/** Üretim terminalleri tanımlıyken bu terminal onlardan biri değilse liste boş gelir. */
internal fun productionTerminalBlocked(terminal: JSONObject?): Boolean =
    terminal != null && terminal.optBoolean("productionTerminalsInUse") && !terminal.optBoolean("showsProductionOrders")

/** BC ayarı açıksa yalnız gönderilen emir çalışılır; eski BC (alan yok) bütün emirleri verir. */
internal fun sentToTerminal(line: JSONObject): Boolean =
    !line.optBoolean("terminalSendRequired") || line.optBoolean("sentToTerminal") ||
        line.optString("status").equals("Finished", true)

/** Emir listesinin durum satırı. [errorHttpCode] yalnız liste okunamadıysa doludur. */
internal fun productionOutputListStatus(
    rows: List<JSONObject>,
    complete: Boolean,
    errorHttpCode: Int?,
    errorBody: String,
    finished: Boolean,
    notProductionTerminal: Boolean,
): String = when {
    rows.isEmpty() && errorHttpCode != null && productionBackendMissing(errorHttpCode, errorBody) -> PRODUCTION_OUTPUT_NOT_AVAILABLE
    !complete && rows.isEmpty() -> "HATA: Üretim emirleri alınamadı. Yenileyin."
    notProductionTerminal -> NOT_PRODUCTION_TERMINAL
    rows.isNotEmpty() && rows.none(::sentToTerminal) -> "Terminale gönderilmiş üretim emri yok."
    rows.isEmpty() -> if (finished) "Biten üretim emri yok." else "Açık üretim emri yok."
    else -> "${rows.count(::sentToTerminal)} üretim emri satırı" + if (!complete) " (ilk kayıtlar)" else ""
}

/** Emir ekranındaki çıktı listesinin durum satırı. */
internal fun productionOutputEntriesStatus(count: Int, complete: Boolean, errorHttpCode: Int?, errorBody: String): String = when {
    !complete && errorHttpCode != null && productionBackendMissing(errorHttpCode, errorBody) ->
        "HATA: Çıktı kayıtları bu ortamda listelenemiyor. Sistem yöneticinize bildirin."
    !complete -> "HATA: Çıktı kayıtlarının tamamı alınamadı. Yenileyin."
    count == 0 -> "Bu üretim emrinden henüz çıktı kaydı yok."
    else -> "$count çıktı var. Etiket veya LP için çıktıya dokunun."
}

/** Okutulan emir ya da ürün numarasının satırları. Emir numarası ürün numarasından önce gelir. */
internal fun scannedProductionLines(rows: List<JSONObject>, values: List<String>): List<JSONObject> {
    fun match(key: String) = rows.filter { r -> values.any { it.isNotBlank() && it.trim().equals(r.optString(key).trim(), true) } }
    return match("prodOrderNo").ifEmpty { match("itemNo") }
}

/** Üretim emri no / ürün no / açıklama içinde arama (büyük-küçük harf ayrımı yok). */
internal fun productionOutputMatches(line: JSONObject, query: String): Boolean {
    val q = query.trim()
    if (q.isEmpty()) return true
    return listOf("prodOrderNo", "itemNo", "description").any { line.optString(it).contains(q, ignoreCase = true) }
}

/** Hangi çıktının etiketi: BC bildirim tarih ve saatini bu hareketten alır. Eski BC alanı yok sayar. */
internal fun withOutputEntry(rowsJson: String, entryNo: Int): String {
    if (entryNo <= 0) return rowsJson
    val rows = org.json.JSONArray(rowsJson)
    for (i in 0 until rows.length()) rows.getJSONObject(i).put("entryNo", entryNo)
    return rows.toString()
}

/** Tek ürün için etiket satırı: [copies] adet, her etikette [qtyPerLabel]. */
internal fun productionLabelRows(
    itemNo: String,
    description: String,
    lotNo: String,
    qtyPerLabel: Double,
    unit: String,
    copies: Int,
): List<ReceiptLabelRow> =
    if (itemNo.isBlank() || !qtyPerLabel.isFinite() || qtyPerLabel <= 0.0 || unit.isBlank() || copies <= 0) emptyList()
    else listOf(
        ReceiptLabelRow(
            itemNo = itemNo.trim(),
            description = description.trim(),
            lotNo = lotNo.trim(),
            supplierLotNo = "",
            quantity = qtyPerLabel,
            unit = unit.trim(),
            copies = copies.coerceAtMost(RECEIPT_LABEL_COPIES_MAX),
        ),
    )

/** Madde hareketlerindeki miktar her zaman ana birimdedir, emir birimi değil. */
internal fun productionOutputEntriesPath(orderNo: String, lineNo: Int, itemNo: String): String {
    fun escaped(value: String) = value.replace("'", "''")
    return "itemLedgerEntries?\$filter=orderNo eq '${escaped(orderNo)}' and orderLineNo eq $lineNo" +
        " and itemNo eq '${escaped(itemNo)}' and entryType eq 'Output'" +
        "&\$select=entryNo,postingDate,quantity,lotNo,baseUnitOfMeasure"
}
