package com.dynops.bcwms.feature

import org.json.JSONObject

/**
 * DKÇ "Üretim Çıktısı" (18 Kas 2026): üretim emri başına ne üretilecekti, ne
 * kadarı çıktı; parçalı bildirim ProductionPostingSheet üzerinden BC'ye
 * kaydedilir. Etiket yalnız doğrulanmış çıktı hareketinden hazırlanır.
 */
internal const val PRODUCTION_OUTPUT_BC_VERSION = "1.14.2.32"

/** Bir üretim emrinden bir lotta çıkan net miktar (geri alma kayıtları düşülmüş). */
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
 * DKC (26 Kas 2026): "ne ürettiysem o gelsin" — her çıktı bildirimi ayrı satır.
 * Aynı lota 100 + 100 bildirilince iki ayrı 100'lük satır görünür; LP ve etiket o
 * satırın miktarıyla açılır. Geri alınan çıktı (eksi hareket) aynı lotun en son
 * çıktılarından düşülür. En son çıktı en üstte.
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

/**
 * Çıktı madde hareketlerini lota göre toplar. Geri alınan çıktı eksi miktarla
 * gelir; neti sıfır ya da eksi olan lot etiketlenecek bir şey bırakmadığı için
 * listelenmez. En son çıkan lot en üstte.
 */
internal fun productionOutputLots(entries: List<JSONObject>): List<OutputLot> =
    entries.groupBy { it.optString("lotNo").trim() }
        .map { (lot, rows) ->
            OutputLot(
                lotNo = lot,
                quantity = rows.sumOf { it.optDouble("quantity", 0.0) },
                unit = rows.firstNotNullOfOrNull { it.optString("baseUnitOfMeasure").trim().takeIf(String::isNotBlank) }.orEmpty(),
                lastDate = rows.filter { it.optDouble("quantity", 0.0) > 0.0 }.maxOfOrNull { it.optString("postingDate") }.orEmpty(),
            )
        }
        .filter { it.quantity > 0.000001 }
        .sortedWith(compareByDescending<OutputLot> { it.lastDate }.thenBy { it.lotNo })

/** Planlanana göre çıkan yüzde; plan yoksa 0, fazla üretimde 100'ü aşabilir. */
internal fun productionOutputPercent(planned: Double, finished: Double): Int =
    if (planned > 0.0 && finished > 0.0) (finished * 100.0 / planned).toInt() else 0

/** BC tarihini (yyyy-MM-dd) ekranda gg.aa.yyyy gösterir; tanınmayan değer olduğu gibi kalır. */
internal fun productionDateText(isoDate: String): String {
    val p = isoDate.trim().take(10).split('-')
    return if (p.size == 3 && p[0].length == 4 && p[0] != "0001") "${p[2]}.${p[1]}.${p[0]}" else ""
}

internal const val NOT_SENT_TO_TERMINAL = "Bu emir terminale gönderilmedi."
internal const val NOT_PRODUCTION_TERMINAL = "Bu terminalde üretim emirleri gösterilmez. Üretim terminalinden çalışın."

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

/** Okutulan emir ya da ürün numarasının satırları. Emir numarası ürün numarasından önce gelir. */
internal fun scannedProductionLines(rows: List<JSONObject>, values: List<String>): List<JSONObject> {
    fun match(key: String) = rows.filter { r -> values.any { it.isNotBlank() && it.trim().equals(r.optString(key).trim(), true) } }
    return match("prodOrderNo").ifEmpty { match("itemNo") }
}

/** Üretim emri no / ürün no / açıklama içinde arama (büyük-küçük harf ayrımı yok). */
internal fun productionOutputMatches(line: JSONObject, query: String): Boolean {
    val q = query.trim()
    if (q.isEmpty()) return true
    return listOf("prodOrderNo", "itemNo", "description", "customerName").any { line.optString(it).contains(q, ignoreCase = true) }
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

/** Quantities in item ledger entries are in the base unit, never the order unit. */
internal fun productionOutputEntriesPath(orderNo: String, lineNo: Int, itemNo: String): String {
    fun escaped(value: String) = value.replace("'", "''")
    return "itemLedgerEntries?\$filter=orderNo eq '${escaped(orderNo)}' and orderLineNo eq $lineNo" +
        " and itemNo eq '${escaped(itemNo)}' and entryType eq 'Output'" +
        "&\$select=entryNo,postingDate,quantity,lotNo,baseUnitOfMeasure"
}

/** Bir bileşenin, emrin şu ana kadarki çıktısına göre sarfiyat durumu. */
internal data class ComponentConsumption(
    /** Çıkan miktar için gereken toplam (çıkan × birim başına). */
    val neededForOutput: Double,
    /** Bugüne kadar tüketilen. */
    val consumed: Double,
    /** Şimdi tüketilebilecek: gereken − tüketilen; emirde kalanı ve üretim gözüne çekileni aşmaz. */
    val consumableNow: Double,
)

/**
 * "Önce üret, sonra tüket": çıktı kaydedildikten sonra bileşenden ne kadar
 * tüketilebileceği. [qtyPer] bir birim ürün için bileşen miktarı,
 * [remainingOnOrder] emrin tamamı için hâlâ tüketilmemiş miktardır.
 */
internal fun componentConsumption(
    finished: Double,
    qtyPer: Double,
    consumed: Double,
    remainingOnOrder: Double,
    /** Üretim gözüne toplanmış (çekilmiş) stok; null = okunamadı, sınır uygulanmaz. */
    pickedInBin: Double? = null,
): ComponentConsumption {
    val needed = (finished.coerceAtLeast(0.0) * qtyPer.coerceAtLeast(0.0))
    val used = consumed.coerceAtLeast(0.0)
    // DKÇ: yalnız çekilen (üretim gözüne toplanan) kadar tüketilebilir.
    val now = minOf(needed - used, remainingOnOrder.coerceAtLeast(0.0), pickedInBin?.coerceAtLeast(0.0) ?: Double.MAX_VALUE).coerceAtLeast(0.0)
    // 5 hane: BC miktar hassasiyeti; 115.50000000000001 gibi kayan nokta artığı gösterilmesin.
    fun r(v: Double) = java.math.BigDecimal.valueOf(v).setScale(5, java.math.RoundingMode.HALF_UP).toDouble()
    return ComponentConsumption(r(needed), r(used), r(now))
}

/** Sarfiyat madde hareketlerinden ürün başına tüketilen miktar (hareketler eksi gelir, geri almalar artı). */
internal fun consumedByItem(entries: List<JSONObject>): Map<String, Double> =
    entries.groupBy { it.optString("itemNo").trim() }
        .filterKeys { it.isNotBlank() }
        .mapValues { (_, rows) -> (-rows.sumOf { it.optDouble("quantity", 0.0) }).coerceAtLeast(0.0) }

internal fun productionConsumptionEntriesPath(orderNo: String, lineNo: Int): String =
    "itemLedgerEntries?\$top=1000&\$filter=orderNo eq '${orderNo.replace("'", "''")}' and orderLineNo eq $lineNo" +
        " and entryType eq 'Consumption'&\$select=entryNo,itemNo,quantity"

/** Bir bileşenin üretim kuralı için gereken bilgisi. */
internal data class ComponentStock(
    val itemNo: String,
    /** Bir birim ürün için bileşen miktarı. */
    val qtyPer: Double,
    /** Bugüne kadar tüketilen. */
    val consumed: Double,
    /** Emrin tamamı için hâlâ tüketilmemiş miktar. */
    val remainingOnOrder: Double,
    /** Üretim gözüne çekilmiş stok; null = okunamadı. */
    val pickedInBin: Double?,
)

/**
 * "Tüketmeden üretme yok": çıkan miktarın sarfiyatı tamamlanmamış bileşenler.
 * Liste boş değilse yeni çıktı bildirilemez; önce bu bileşenler tüketilir.
 */
internal fun pendingConsumption(finished: Double, components: List<ComponentStock>): List<String> =
    components.filter { componentConsumption(finished, it.qtyPer, it.consumed, it.remainingOnOrder).consumableNow > PICK_QTY_EPSILON }
        .map { it.itemNo }

/**
 * Çekilen malzemeyle en çok ne kadar üretilebilir: bileşen başına gözdeki
 * stok ÷ birim başına miktar, en küçüğü. Hiçbir bileşenin stoğu okunamadıysa null (sınır yok).
 */
internal fun maxOutputByPicked(components: List<ComponentStock>): Double? {
    val limits = components.filter { it.qtyPer > 0.0 && it.pickedInBin != null }
        .map { (it.pickedInBin!!.coerceAtLeast(0.0) / it.qtyPer) }
    if (limits.isEmpty()) return null
    return java.math.BigDecimal.valueOf(limits.min()).setScale(5, java.math.RoundingMode.DOWN).toDouble()
}
