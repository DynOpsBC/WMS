package com.dynops.bcwms.feature

import org.json.JSONArray
import org.json.JSONObject
import java.math.BigDecimal
import java.math.RoundingMode

// DKC'nin ürün etiketi satırı ve BC'ye giden rowsJson biçimi (DKC ReceiptLabelSheet.kt'nin
// ekransız yardımcıları). Element 4'te yalnız Üretim Çıktısı etiketi kullanır; mal kabul
// ürün etiketi ekranı taşınmadı. O ekran taşınırsa bu dosya onunla birleştirilir.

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
