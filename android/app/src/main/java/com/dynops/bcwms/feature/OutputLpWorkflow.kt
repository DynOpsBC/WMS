package com.dynops.bcwms.feature

import com.dynops.bcwms.scanner.BarcodeIntentResolver
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.floor

/**
 * Üretim çıktısını LP'ye koyma (DKC 23 Kas 2026). Çıktı kaydedildikten sonra operatör
 * çıkan miktarı yeni LP'lere (eşit bölerek) ya da mevcut bir LP'ye koyar. Satır BC'de
 * addLineFromBin ile eklenir: lot madde hareketinden doğrulanır, LP başka raftaysa
 * stok o rafa taşınır.
 */
internal fun splitOutputQuantity(total: Double, count: Int): List<Double> {
    if (count <= 0 || !total.isFinite() || total <= 0.0) return emptyList()
    if (count == 1) return listOf(total)
    val whole = abs(total - Math.round(total)) < 0.00001
    val per = if (whole) floor(total / count) else Math.round(total / count * 100000.0) / 100000.0
    if (per <= 0.0) return emptyList()
    val parts = MutableList(count - 1) { per }
    val last = Math.round((total - per * (count - 1)) * 100000.0) / 100000.0
    if (last <= 0.0) return emptyList()
    parts += last
    return parts
}

/** Miktar alanının ilk değeri: binlik ayırıcısız, ondalık virgüllü (ör. 10000,5). */
internal fun outputQtyInput(value: Double): String =
    java.math.BigDecimal.valueOf(value.coerceAtLeast(0.0)).setScale(3, java.math.RoundingMode.DOWN)
        .stripTrailingZeros().toPlainString().replace('.', ',')

/** Şablonun taşıyıcı adı: kod/açıklamada KUTU → "Kutu", KASA → "Kasa", KOLİ → "Koli", PALET → "Palet", ÇUVAL → "Çuval"; yoksa "LP". */
internal fun lpKindWord(code: String, description: String): String {
    val t = "$code $description".uppercase(java.util.Locale.ROOT)
    return when {
        "KUTU" in t || "BOX" in t -> "Kutu"
        "KASA" in t -> "Kasa"
        "KOLİ" in t || "KOLI" in t -> "Koli"
        "ÇUVAL" in t || "CUVAL" in t -> "Çuval"
        "PALET" in t || "PALLET" in t -> "Palet"
        else -> "LP"
    }
}

/** Mesajlarda taşıyıcı: "LP" ya da "kutu LP'si", "palet LP'si". */
internal fun outputLpNoun(kind: String): String =
    if (kind == "LP") "LP" else "${kind.lowercase(java.util.Locale.ROOT)} LP'si"

/** Kutu/palet akışında taşıyıcı sırası: önce Kutu, sonra Kasa, sonra diğerleri (kod sırasıyla). */
internal fun outputTemplateOrder(templates: List<JSONObject>): List<JSONObject> =
    templates.sortedWith(compareBy({
        when (lpKindWord(it.optString("code"), it.optString("description"))) { "Kutu" -> 0; "Kasa" -> 1; else -> 2 }
    }, { it.optString("code") }))

/**
 * Çıktı LP'sinin varsayılan şablonu. [boxFirst] (kutu → palet akışı açık): önce kutu
 * şablonu. Kapalıyken (Element 4) uygulamanın genel palet şablonu kuralı; o da
 * belirsizse kod sırasındaki ilk şablon.
 */
internal fun outputLpDefaultTemplate(templates: List<JSONObject>, boxFirst: Boolean): String {
    val sorted = templates.filter { it.optString("code").isNotBlank() }.sortedBy { it.optString("code") }
    val preferred = if (boxFirst) sorted.firstOrNull { lpKindWord(it.optString("code"), it.optString("description")) == "Kutu" }?.optString("code")
        else chooseLpTemplate(sorted.map { it.optString("code") to it.optString("description") }, LpPurpose.PALLET)
    return preferred ?: sorted.firstOrNull()?.optString("code").orEmpty()
}

/** Şablon seçenekleri: kutu akışında Kutu/Kasa önde; değilse varsayılan önde, kalanı kod sırasıyla. */
internal fun outputLpTemplateChoices(templates: List<JSONObject>, boxFirst: Boolean, defaultCode: String): List<JSONObject> {
    val valid = templates.filter { it.optString("code").isNotBlank() }
    return if (boxFirst) outputTemplateOrder(valid)
    else valid.sortedWith(compareBy({ if (it.optString("code") == defaultCode) 0 else 1 }, { it.optString("code") }))
}

/** Şablondaki etiket adedi (1–10); tanımlı değilse 1. */
internal fun templateLabelCopies(template: JSONObject): String =
    template.optInt("labelCopies", 1).coerceIn(1, LABEL_COPIES_PER_JOB).toString()

internal fun outputLpLineBody(itemNo: String, unit: String, quantity: Double, lotNo: String, sourceBin: String, userId: String): String =
    JSONObject()
        .put("itemNo", itemNo)
        .put("unitOfMeasure", unit)
        .put("quantity", quantity)
        .put("lotNo", lotNo)
        .put("serialNo", "")
        .put("sourceBinCode", sourceBin)
        .put("userId", userId)
        .toString()

/** Mevcut LP'ye eklenebilir mi: aktif olmalı ve çıktıyla aynı lokasyonda durmalı. */
internal fun outputTargetLpProblem(lp: JSONObject?, scanned: String, locationCode: String): String? {
    if (lp == null) return "$scanned LP'si bulunamadı. LP etiketini yeniden okutun."
    val status = BcEnum.decodeOData(lp.optString("status")).lowercase()
    if (status !in setOf("open", "built", "assigned")) return "${lp.optString("no")} LP'si kullanılmış/çözülmüş; içine ürün konamaz."
    val loc = lp.optString("locationCode").trim()
    if (locationCode.isNotBlank() && !loc.equals(locationCode.trim(), ignoreCase = true))
        return "${lp.optString("no")} LP'si $loc lokasyonunda; çıktı $locationCode lokasyonunda. Lokasyonlar arası eklenemez."
    return null
}

/** Mevcut LP sorgusu: 18 haneli okutma SSCC'dir, diğerleri LP No. */
internal fun outputTargetLpPath(scanned: String): String {
    val field = if (scanned.length == 18 && scanned.all(Char::isDigit)) "sscc" else "no"
    return "licensePlates?\$filter=$field eq '${scanned.replace("'", "''")}'&\$select=no,locationCode,binCode,status&\$top=1"
}

/** Okutulan değer LP/raf barkodu olabilir; GS1/ön ekli biçimler sade koda indirgenir. */
internal fun scannedCode(raw: String): String =
    BarcodeIntentResolver.resolve(raw).value.trim().ifBlank { raw.trim() }.uppercase()

/** LP etiketi baskısının durum eki ([requested] LP'den kaçı basıldı). */
internal fun outputLpLabelNote(outcome: LpLabelPrintOutcome, requested: Int, copies: Int): String = when {
    outcome.error.isNotBlank() -> " LP etiketi basılmadı: ${outcome.error} LP ekranından yazdırın."
    outcome.failures.isEmpty() -> if (requested == 1) " $copies LP etiketi yazıcıya gönderildi." else " Her LP için $copies etiket yazıcıya gönderildi."
    else -> " Etiketi gönderilemeyen LP: ${outcome.failures.keys.joinToString()} — LP ekranından yazdırın."
}
