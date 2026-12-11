package com.dynops.bcwms.feature

import org.json.JSONArray
import org.json.JSONObject
import java.math.BigDecimal
import java.math.RoundingMode

// DKC'nin ürün etiketi satırı ve BC'ye giden rowsJson biçimi (DKC ReceiptLabelSheet.kt'nin
// ekransız yardımcıları). Üretim Çıktısı etiketi ve (11 Ara 2026'dan beri) mal kabul ürün
// etiketi ekranı (ReceiptLabelSheet.kt) kullanır.

/** Etiket satırı: [copies] adet, her etikette [quantity] [unit]. */
internal data class ReceiptLabelRow(
    val itemNo: String,
    val description: String,
    val lotNo: String,
    val supplierLotNo: String,
    val quantity: Double,
    val unit: String,
    val copies: Int = 1,
    /** Ana birim karşılığı; birimler aynıysa boş. */
    val baseQuantity: Double = 0.0,
    val baseUnit: String = "",
)

internal const val RECEIPT_LABEL_COPIES_MAX = 50
internal const val RECEIPT_LABELS_PER_JOB = 10

/** Tam sayıya 0,01'den yakın adet karşılığı tam sayı gösterilir (BC 5 ondalık yuvarlaması). */
internal fun displayBaseQty(value: Double): Double {
    val whole = Math.rint(value)
    return if (Math.abs(value - whole) < 0.01) whole else value
}

/** Etiket miktarı: ana birim önde, satır birimi parantezde; 30 karakteri aşarsa yalnız ana birim. */
internal fun receiptLabelQuantityText(row: ReceiptLabelRow): String {
    if (row.baseUnit.isBlank()) return receiptLabelQtyText(row.quantity, row.unit)
    val base = receiptLabelQtyText(displayBaseQty(row.baseQuantity), row.baseUnit)
    val both = "$base (${receiptLabelQtyText(row.quantity, row.unit)})"
    return if (both.length <= 30) both else base.take(30)
}

/** Türkçe miktar metni: 25.060 KG, 12,5 KG, 1.234,567 ADET. */
internal fun receiptLabelQtyText(quantity: Double, unit: String): String {
    val scaled = BigDecimal.valueOf(quantity).setScale(3, RoundingMode.HALF_UP).stripTrailingZeros()
    val plain = scaled.toPlainString()
    val intPart = plain.substringBefore('.')
    val fraction = plain.substringAfter('.', "")
    val negative = intPart.startsWith("-")
    val digits = intPart.removePrefix("-")
    val grouped = digits.reversed().chunked(3).joinToString(".").reversed()
    val number = (if (negative) "-" else "") + grouped + if (fraction.isNotEmpty()) ",$fraction" else ""
    return listOf(number, unit.trim()).filter { it.isNotEmpty() }.joinToString(" ")
}

/**
 * İstenen etiketleri en çok [perJob] etiketlik baskı işlerine böler; satır sırası korunur.
 * Bir işe sığmayan satır sonraki işte sürer.
 */
internal fun receiptLabelBatches(rows: List<ReceiptLabelRow>, perJob: Int = RECEIPT_LABELS_PER_JOB): List<List<ReceiptLabelRow>> {
    val batches = mutableListOf<List<ReceiptLabelRow>>()
    var current = mutableListOf<ReceiptLabelRow>()
    var room = perJob
    for (row in rows) {
        var left = row.copies.coerceIn(0, RECEIPT_LABEL_COPIES_MAX)
        while (left > 0) {
            val take = minOf(left, room)
            current.add(row.copy(copies = take))
            left -= take
            room -= take
            if (room == 0) {
                batches.add(current)
                current = mutableListOf()
                room = perJob
            }
        }
    }
    if (current.isNotEmpty()) batches.add(current)
    return batches
}

internal fun receiptLabelRowsJson(batch: List<ReceiptLabelRow>, receiptNo: String, dateText: String): String =
    JSONArray().apply {
        batch.forEach { row ->
            put(JSONObject().apply {
                put("itemNo", row.itemNo)
                put("lotNo", row.lotNo)
                put("supplierLotNo", row.supplierLotNo)
                put("quantityText", receiptLabelQuantityText(row))
                put("receiptNo", receiptNo)
                put("dateText", dateText)
                put("copies", row.copies)
            })
        }
    }.toString()

/** Kaydedilecek mal kabul satırları (receiptLines / purchaseSourceLines), satır başına bir etiket satırı, varsayılan 1 adet. */
internal fun receiptLabelRows(postLines: List<JSONObject>): List<ReceiptLabelRow> = postLines
    .filter { it.optString("itemNo").isNotBlank() && it.optDouble("qtyToReceive", 0.0) > 0.0 }
    .map {
        ReceiptLabelRow(
            itemNo = it.optString("itemNo").trim(),
            description = it.optString("description").trim(),
            lotNo = it.optString("lotNo").trim(),
            supplierLotNo = it.optString("supplierLotNo").trim(),
            quantity = it.optDouble("qtyToReceive", 0.0),
            unit = it.optString("unitOfMeasureCode").trim(),
            baseQuantity = receiptBaseQuantity(it, it.optDouble("qtyToReceive", 0.0)) ?: 0.0,
            baseUnit = if (receiptBaseQuantity(it, 1.0) != null) it.optString("baseUnitOfMeasure").trim() else "",
        )
    }

/**
 * DKC (20 Kas 2026): satır birimi ana birimden farklıysa (KG ile alınan, ana
 * birimi ADET olan ürün) miktarın ana birim karşılığı; aynıysa ya da çevrim
 * bilinmiyorsa (eski BC paketi alanı göndermez) null.
 */
internal fun receiptBaseQuantity(line: JSONObject, quantity: Double): Double? {
    val unit = line.optString("unitOfMeasureCode").trim()
    val base = line.optString("baseUnitOfMeasure").trim()
    val factor = line.optDouble("qtyPerUnitOfMeasure", 0.0)
    if (base.isEmpty() || base == "null" || unit.equals(base, ignoreCase = true)) return null
    if (!factor.isFinite() || factor <= 0.0 || factor == 1.0 && unit.isEmpty()) return null
    return quantity * factor
}

/** Grid hücresi: "70.500 ADET"; çevrim yoksa boş. */
internal fun receiptBaseQtyText(line: JSONObject, quantity: Double): String =
    receiptBaseQuantity(line, quantity)?.let { receiptLabelQtyText(displayBaseQty(it), line.optString("baseUnitOfMeasure")) }.orEmpty()

/**
 * DKC (20 Kas 2026): satırdan alınabilecek en çok miktar. BC fazla teslim alma
 * toleransını (Over-Receipt Code) hesaba katıp maxQtyToReceive gönderir; eski BC'de
 * alan yoksa kalan miktar (sipariş − alınan).
 */
internal fun receiptMaxQty(line: JSONObject): Double =
    if (line.has("maxQtyToReceive")) line.optDouble("maxQtyToReceive", 0.0).coerceAtLeast(0.0)
    else (line.optDouble("quantity", 0.0) - line.optDouble("qtyReceived", 0.0)).coerceAtLeast(0.0)

/**
 * BC paketinde items.printReceiptLabels yok (Element 4'te 1.14.4.15 ve öncesi). Aksiyon
 * bir ürüne bağlı çağrıldığı için düz 404 "ürün yok" da olabilir; gövdede aksiyon adı ya
 * da OData'nın "kaynak/aksiyon bulunamadı" ifadesi aranır.
 */
internal fun receiptLabelMissingBackend(httpCode: Int, body: String): Boolean =
    (httpCode == 404 || httpCode == 400) && listOf(
        "printReceiptLabels", "BadRequest_MethodNotAllowed", "No HTTP resource",
        "Resource not found for the segment", "BadRequest_ResourceNotFound",
    ).any { body.contains(it, ignoreCase = true) }
