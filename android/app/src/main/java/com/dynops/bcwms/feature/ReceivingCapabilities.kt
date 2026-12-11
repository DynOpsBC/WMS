package com.dynops.bcwms.feature

import android.content.Context
import com.dynops.bcwms.BcApi

/**
 * Element 4 (11 Ara 2026): DKC'den taşınan mal kabul uçları yayındaki BC paketinde var mı.
 * Element 4 Production eski paketle çalışır; yeni APK olmayan bir aksiyonu çağırıp operatöre
 * anlamsız 4xx göstermesin diye seçenek, ucun olmadığı kesin bilinince gizlenir. null =
 * bilinmiyor (metadata okunamadı): seçenek sunulur, uç yoksa açık Türkçe mesaj gösterilir.
 */
internal data class ReceivingCapabilities(
    /** items.printReceiptLabels: kayıttan sonra ürün etiketi. */
    val productLabels: Boolean?,
    /** receipts.startLPWithNo: okutulan/yazılan numarayla LP başlatma. */
    val startLpWithNo: Boolean?,
) {
    val offersProductLabels: Boolean get() = productLabels != false
    val offersLpNoEntry: Boolean get() = startLpWithNo != false

    companion object {
        val UNKNOWN = ReceivingCapabilities(productLabels = null, startLpWithNo = null)
    }
}

private fun metadataHasAction(metadata: String, action: String): Boolean =
    Regex("""<(?:(?:\w+):)?Action\b[^>]*\bName\s*=\s*["']$action["']""").containsMatchIn(metadata)

internal fun parseReceivingCapabilities(metadata: String): ReceivingCapabilities = ReceivingCapabilities(
    productLabels = metadataHasAction(metadata, "printReceiptLabels"),
    startLpWithNo = metadataHasAction(metadata, "startLPWithNo"),
)

/** Aynı ortam/şirket için metadata 10 dakikada bir okunur; okunamayan sonuç saklanmaz. */
internal object ReceivingCapabilityCache {
    private const val TTL_MS = 10 * 60 * 1000L
    private var key = ""
    private var loadedAt = 0L
    private var value: ReceivingCapabilities? = null

    private fun keyOf(context: Context) =
        BcApi.getTenant(context) + "|" + BcApi.getEnvironment(context) + "|" + BcApi.getCompanyId(context)

    private fun cached(k: String, now: Long): ReceivingCapabilities? =
        value?.takeIf { key == k && now - loadedAt in 0 until TTL_MS }

    suspend fun get(context: Context): ReceivingCapabilities {
        val k = keyOf(context)
        synchronized(this) { cached(k, System.currentTimeMillis()) }?.let { return it }
        val result = BcApi.getCustomApiMetadata(context)
        if (!result.ok) return ReceivingCapabilities.UNKNOWN
        val parsed = parseReceivingCapabilities(result.body)
        synchronized(this) { key = k; loadedAt = System.currentTimeMillis(); value = parsed }
        return parsed
    }

    /** Aksiyon çağrısı "yok" yanıtı verdi: seçenek süre dolana kadar yeniden sunulmaz. */
    fun markProductLabelsMissing(context: Context): ReceivingCapabilities = mark(context) { it.copy(productLabels = false) }

    fun markStartLpWithNoMissing(context: Context): ReceivingCapabilities = mark(context) { it.copy(startLpWithNo = false) }

    private fun mark(context: Context, change: (ReceivingCapabilities) -> ReceivingCapabilities): ReceivingCapabilities =
        synchronized(this) {
            val k = keyOf(context)
            val now = System.currentTimeMillis()
            val updated = change(cached(k, now) ?: ReceivingCapabilities.UNKNOWN)
            key = k; loadedAt = now; value = updated
            updated
        }
}
