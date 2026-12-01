package com.dynops.bcwms

import android.content.Context
import android.util.Log
import com.dynops.bcwms.feature.WmsTerminalSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * WMS İşlem Günlüğü: terminalde her BC yazma isteğinden sonra
 * BC'deki activityLogs tablosuna "kim, hangi terminalde, ne yaptı" satırı yazar.
 *
 * Tek noktadan çalışır (BcApi.request), böylece yeni ekranlar da kendiliğinden
 * kayda girer. Kayıt arka planda gider ve işlemi asla bekletmez ya da bozmaz:
 * gidemeyen satır cihazda bekler, sonraki işlemde gönderilir. BC'de günlük yoksa (eski paket, 404) uygulama
 * kapanana kadar bir daha denenmez.
 */
internal object ActivityLog {
    const val ENTITY = "activityLogs"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    @Volatile private var unavailable = false

    /** Okuma amaçlı POST eylemleri ve kimlik/oturum uçları günlüğe yazılmaz. */
    private val readOnlyActionPrefixes = listOf(
        "get", "resolve", "suggest", "preview", "list", "find", "check", "validate", "search",
        "lookup", "calc", "heartbeat", "ping", "describe", "read", "export",
    )
    private val skippedEntities = setOf(ENTITY, "activityLogBatches", "devices", "appUserProfiles", "printerAgents")

    internal data class Entry(
        val screen: String,
        val action: String,
        val documentNo: String,
        val itemNo: String,
        val lotNo: String,
        val fromBin: String,
        val toBin: String,
        val quantity: Double?,
        val unit: String,
        val lpNo: String,
        val details: String,
    )

    /** Saf ayrıştırma: istek yolu ve gövdesinden günlük satırını çıkarır; yazılmayacaksa null. */
    internal fun describe(method: String, path: String, body: String?): Entry? {
        if (method != "POST" && method != "PATCH" && method != "DELETE") return null
        val clean = path.substringBefore('?').trim('/')
        val entity = clean.substringBefore('(').substringBefore('/')
        if (entity.isBlank() || entity in skippedEntities) return null
        val action = clean.substringAfter("Microsoft.NAV.", "")
        if (action.isNotBlank() && readOnlyActionPrefixes.any { action.startsWith(it, ignoreCase = true) }) return null
        // Belge anahtarı; satır no, etkinlik türü ve durum belge numarası değildir.
        val key = Regex("""\(([^)]*)\)""").find(clean)?.groupValues?.get(1).orEmpty()
            .split(',').map { it.substringBefore('=', "").trim() to it.substringAfter('=').trim().trim('\'') }
            .filter { (name, value) -> name !in NON_DOCUMENT_KEYS && value.isNotBlank() && !looksLikeGuid(value) }
            .firstOrNull()?.second.orEmpty()
        val json = runCatching { if (body.isNullOrBlank()) JSONObject() else JSONObject(body) }.getOrDefault(JSONObject())
        fun pick(vararg names: String): String = names.firstNotNullOfOrNull { n ->
            json.optString(n).takeIf { it.isNotBlank() && it != "null" }
        }.orEmpty()
        val qty = listOf("quantity", "qty", "qtyToHandle", "qtyToReceive", "qtyToShip", "outputQuantity", "consumptionQuantity", "countedQuantity", "baseQty")
            .firstNotNullOfOrNull { n -> if (json.has(n)) json.optDouble(n).takeIf { !it.isNaN() } else null }
        val verb = when {
            action.isNotBlank() -> action
            method == "POST" -> "create"
            method == "PATCH" -> "update"
            else -> "delete"
        }
        val detailKeys = json.keys().asSequence()
            .filterNot { k -> k.startsWith("@") || SENSITIVE.any { k.contains(it, ignoreCase = true) } }
            .filterNot { it in SHOWN }
            .map { k -> "$k=${json.opt(k).toString().take(40)}" }
            .joinToString(", ")
        return Entry(
            screen = entity.take(50),
            action = "$entity.$verb".take(80),
            documentNo = pick("documentNo", "pickNo", "receiptNo", "shipmentNo", "orderNo", "prodOrderNo", "sourceNo").ifBlank { key }.take(40),
            itemNo = pick("itemNo").take(20),
            lotNo = pick("lotNo").take(50),
            fromBin = pick("fromBin", "fromBinCode", "sourceBin", "sourceBinCode", "binCode").take(20),
            toBin = pick("toBin", "toBinCode", "targetBin", "targetBinCode", "placeBinCode").take(20),
            quantity = qty,
            unit = pick("unitOfMeasure", "unitOfMeasureCode", "uom").take(10),
            lpNo = pick("lpNo", "licensePlateNo", "sourceLpNo", "targetLpNo").take(20),
            details = detailKeys.take(250),
        )
    }

    private val NON_DOCUMENT_KEYS = setOf("lineNo", "activityType", "status", "documentType", "type", "entryNo", "routingLineNo", "systemId")
    private val SENSITIVE = listOf("password", "pin", "token", "secret", "zpl", "base64", "signature", "image", "photo")
    private val SHOWN = setOf("documentNo", "itemNo", "lotNo", "fromBin", "fromBinCode", "sourceBin", "sourceBinCode", "binCode",
        "toBin", "toBinCode", "targetBin", "targetBinCode", "quantity", "qty", "qtyToHandle", "unitOfMeasure", "unitOfMeasureCode",
        "lpNo", "licensePlateNo", "sourceLpNo", "userId", "requestingUserId")

    private fun looksLikeGuid(s: String) = Regex("^[0-9a-fA-F-]{32,36}$").matches(s)

    /** BcApi.request başarılı bir yazma isteğinden sonra çağırır. */
    fun record(context: Context, method: String, path: String, body: String?, result: BcApi.ApiResult, post: suspend (String, String) -> BcApi.ApiResult) {
        if (unavailable) return
        val entry = runCatching { describe(method, path, body) }.getOrNull() ?: return
        val app = context.applicationContext
        val row = baseRow(app, "action")
            .put("actionName", entry.action)
            .put("actionText", actionText(entry.action))
            .put("screen", entry.screen)
            .put("documentNo", entry.documentNo)
            .put("itemNo", entry.itemNo)
            .put("lotNo", entry.lotNo)
            .put("fromBin", entry.fromBin)
            .put("toBin", entry.toBin)
            .put("unitOfMeasure", entry.unit)
            .put("lpNo", entry.lpNo)
            .put("details", entry.details)
            .put("result", if (result.ok) "TAMAM" else "HATA")
        if (!result.ok) row.put("errorText", BcApi.errorMessage(result.body).ifBlank { "HTTP ${result.httpCode}" }.take(250))
        entry.quantity?.let { row.put("quantity", it) }
        scope.launch {
            runCatching {
                queueLock.withLock { saveQueue(app, loadQueue(app) + row) }
                flush(app, post)
            }.onFailure { Log.w("BCWMS.ActivityLog", "kayıt yazılamadı: ${it.message}") }
        }
    }

    /** Operatörün o an bulunduğu ekran; AppRoot her ekran değişiminde yazar. */
    @Volatile var screenTitle: String = ""

    private fun baseRow(app: Context, kind: String) = JSONObject()
        .put("kind", kind)
        .put("clientId", java.util.UUID.randomUUID().toString())
        .put("operator", BcApi.getLocalUser(app).take(20))
        .put("operatorName", BcApi.getOperatorDisplayName(app).take(100))
        .put("terminalCode", WmsTerminalSession.code(app).take(20))
        .put("screenTitle", screenTitle.take(50))
        .put("appVersion", BuildConfig.VERSION_NAME.take(30))
        .put("deviceTime", isoNow())

    /** Basılan tuş. Yalnız tuşun üzerindeki yazı tutulur; alana yazılan değer (şifre dahil) hiç okunmaz. */
    fun button(context: Context, label: String, enabled: Boolean) {
        if (unavailable || label.isBlank()) return
        val app = context.applicationContext
        val row = baseRow(app, "button").put("actionName", "Tuş").put("result", "")
            .put("actionText", ("Bastı: " + label + if (enabled) "" else " (kapalı tuş)").take(150))
        scope.launch {
            runCatching {
                queueLock.withLock { saveQueue(app, loadQueue(app) + row) }
                if (!flushScheduled) {
                    flushScheduled = true
                    kotlinx.coroutines.delay(10_000)
                    flushScheduled = false
                    flush(app) { path, payload -> BcApi.postActivityLog(app, path, payload) }
                }
            }.onFailure { flushScheduled = false }
        }
    }
    @Volatile private var flushScheduled = false
    @Volatile private var batchUnsupported = false

    /** BC işlem adının operatörün anlayacağı karşılığı; listede yoksa teknik ad kalır. */
    internal fun actionText(action: String): String = ACTION_TEXT[action]
        ?: ACTION_TEXT[action.substringAfter('.')] ?: when (action.substringAfter('.')) {
            "create" -> "Yeni kayıt açtı (${action.substringBefore('.')})"
            "update" -> "Satırı güncelledi (${action.substringBefore('.')})"
            "delete" -> "Kaydı sildi (${action.substringBefore('.')})"
            else -> action
        }
    private val ACTION_TEXT = mapOf(
        "localUsers.verify" to "Terminale giriş yaptı", "wmsTerminals.selectPrinter" to "Terminalin yazıcısını değiştirdi",
        "receiptLines.update" to "Mal kabul miktarı/lotu girdi", "receipts.startLP" to "Mal kabulde LP başlattı",
        "postToPrinter" to "Belgeyi kaydetti", "postAndCloseLP" to "LP'yi kapatıp mal kabulü kaydetti",
        "createBulkLPDistribution" to "Mal kabulde palet LP'lerini hazırladı", "stopLPToPrinter" to "LP'yi kapattı",
        "putAwayLines.update" to "Yerleştirme satırını hazırladı", "setPlacement" to "Yerleştirme rafını girdi",
        "setPlacementFromLp" to "LP okutup yerleştirme rafını girdi", "putAways.registerFor" to "Yerleştirmeyi kaydetti",
        "assignTo" to "Belgeyi üzerine aldı", "assignToMe" to "Belgeyi üzerine aldı", "claim" to "Belgeyi üzerine aldı",
        "confirmLine" to "Toplama satırını girdi", "confirmLineFor" to "Toplama satırını girdi",
        "picks.registerFor" to "Toplamayı kaydetti", "registerScannedFor" to "Toplamayı kaydetti", "cancelFor" to "Toplamayı iptal etti",
        "shipmentLines.update" to "Sevkiyat satırını güncelledi", "movements.registerFor" to "Hareketi kaydetti",
        "licensePlates.create" to "LP açtı", "addLineFromBin" to "LP'ye ürün koydu", "moveToBin" to "LP/paleti rafa taşıdı",
        "stopToPrinter" to "LP'yi tamamladı", "nest" to "LP'yi palete bağladı", "unnest" to "LP'yi paletten ayırdı",
        "unbuild" to "LP'yi bozdu", "transfer" to "LP'den LP'ye aktardı", "usePartial" to "LP'yi kısmi kullandı",
        "prepareOutput" to "Üretim çıktısı hazırladı", "prepareOutputWithLot" to "Üretim çıktısı hazırladı",
        "prepareOutputWithTimes" to "Üretim çıktısı hazırladı (saatli)", "postOutput" to "Üretim çıktısını kaydetti",
        "cancelOutput" to "Üretim çıktısını iptal etti", "palletizeOutputBoxes" to "Kutuları palete koydu",
        "countSheets.create" to "Sayım açtı", "recordCount" to "Sayım miktarı girdi", "scanV2Label" to "Sayımda etiket okuttu",
        "scanV2Lp" to "Sayımda LP okuttu", "undoV2Scan" to "Sayım okutmasını geri aldı", "undoV2Lp" to "Sayımda LP'yi geri aldı",
        "prepareV2" to "Sayımı hazırladı", "prepareV2Bin" to "Sayım rafını açtı", "completeV2Bin" to "Sayım rafını kapattı",
        "completeCounter" to "Sayım turunu kaydetti", "postSheet" to "Sayımı stoğa işledi",
        "printLabel" to "Etiket bastı", "printLabels" to "Toplu etiket bastı", "printLabelRows" to "Excel etiketi bastı",
        "printReceiptLabels" to "Mal kabul etiketi bastı", "printProductionLabels" to "Üretim etiketi bastı",
        "printStockLabels" to "Lot/stok etiketi bastı", "printPalletLabels" to "Palet ürün etiketi bastı",
        "printDocument" to "Belge yazdırdı", "printPackingList" to "Paketleme listesi yazdırdı",
        "printNameLabel" to "Yazıcı ad etiketi bastı", "testPrint" to "Yazıcı testi yaptı", "printEDocument" to "e-Belge yazdırdı",
    )

    internal enum class Delivery { DONE, RETRY, WITHOUT_ID, UNSUPPORTED }

    /** Yanıta göre satır silinsin mi, beklesin mi: kopuk bağlantı ve sunucu hatasında bekler. */
    internal fun delivery(code: Int, ok: Boolean, body: String, hasId: Boolean): Delivery = when {
        ok -> Delivery.DONE
        code == 404 -> Delivery.UNSUPPORTED
        code == 400 && hasId && body.contains("clientId", ignoreCase = true) -> Delivery.WITHOUT_ID   // 1.14.2.77 ve öncesi BC
        code == 400 -> Delivery.DONE   // zaten kayıtlı ya da satır geçersiz: yeniden göndermek sonucu değiştirmez
        else -> Delivery.RETRY
    }

    private val queueLock = kotlinx.coroutines.sync.Mutex()
    private val flushLock = kotlinx.coroutines.sync.Mutex()
    private const val QUEUE_MAX = 5000

    /** Kuyruk ortam ve şirkete bağlıdır: Sandbox satırı canlıya gönderilmez. */
    private fun queueFile(context: Context): java.io.File {
        val scopeKey = WmsTerminalSession.scope(context)
        val name = java.util.UUID.nameUUIDFromBytes(scopeKey.toByteArray()).toString()
        return java.io.File(context.filesDir, "activity-log-$name.jsonl")
    }
    private fun loadQueue(context: Context): List<JSONObject> = queueFile(context).takeIf { it.exists() }
        ?.readLines()?.mapNotNull { runCatching { JSONObject(it) }.getOrNull() }.orEmpty()
    private fun saveQueue(context: Context, rows: List<JSONObject>) {
        val file = queueFile(context)
        val temp = java.io.File(file.path + ".tmp")
        temp.writeText(rows.takeLast(QUEUE_MAX).joinToString("") { it.toString() + "\n" })
        if (!temp.renameTo(file)) { file.writeText(temp.readText()); temp.delete() }
    }

    /** Bekleyen satırları sırayla gönderir; ilk bağlantı hatasında durur, sonraki işlemde sürer. */
    private suspend fun flush(context: Context, post: suspend (String, String) -> BcApi.ApiResult) = flushLock.withLock {
        val startScope = WmsTerminalSession.scope(context)
        while (!unavailable && WmsTerminalSession.scope(context) == startScope) {
            val rows = queueLock.withLock { loadQueue(context).take(BATCH) }
            if (rows.isEmpty()) break
            if (!batchUnsupported) {
                val payload = JSONObject().put("rowsJson", org.json.JSONArray(rows).toString()).toString()
                val r = post("activityLogBatches('')/Microsoft.NAV.append", payload)
                if (r.ok) { remove(context, rows); continue }
                if (r.httpCode == 404) batchUnsupported = true
                else if (r.httpCode != 400) break   // bağlantı/sunucu: kuyrukta bekler
            }
            // Toplu yazma yoksa (BC 1.14.2.79 ve öncesi) ya da paket reddedildiyse satır satır.
            val row = rows.first()
            if (row.optString("kind") == "button" && batchUnsupported) { remove(context, listOf(row)); continue }
            val legacy = JSONObject(row.toString()).apply {
                listOf("kind", "actionText", "screenTitle", "result", "errorText").forEach { remove(it) }
            }
            if (batchUnsupported && row.optString("result") == "HATA") { remove(context, listOf(row)); continue }
            var r = post(ENTITY, legacy.toString())
            var result = delivery(r.httpCode, r.ok, r.body, true)
            if (result == Delivery.WITHOUT_ID) {
                legacy.remove("clientId")
                r = post(ENTITY, legacy.toString())
                result = delivery(r.httpCode, r.ok, r.body, false)
            }
            when (result) {
                Delivery.DONE -> remove(context, listOf(row))
                Delivery.UNSUPPORTED -> unavailable = true
                else -> break
            }
        }
    }
    private const val BATCH = 50
    private suspend fun remove(context: Context, sent: List<JSONObject>) {
        val ids = sent.map { it.optString("clientId") }.toSet()
        queueLock.withLock { saveQueue(context, loadQueue(context).filterNot { it.optString("clientId") in ids }) }
    }

    private fun isoNow(): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
        .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
}
