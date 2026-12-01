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
 * WMS İşlem Günlüğü: terminalde BAŞARIYLA biten her BC yazma isteğinden sonra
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
    private val skippedEntities = setOf(ENTITY, "devices", "appUserProfiles", "printerAgents")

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
    fun record(context: Context, method: String, path: String, body: String?, post: suspend (String) -> BcApi.ApiResult) {
        if (unavailable) return
        val entry = runCatching { describe(method, path, body) }.getOrNull() ?: return
        val app = context.applicationContext
        scope.launch {
            runCatching {
                val payload = JSONObject()
                    .put("clientId", java.util.UUID.randomUUID().toString())
                    .put("operator", BcApi.getLocalUser(app).take(20))
                    .put("operatorName", BcApi.getOperatorDisplayName(app).take(100))
                    .put("terminalCode", WmsTerminalSession.code(app).take(20))
                    .put("actionName", entry.action)
                    .put("screen", entry.screen)
                    .put("documentNo", entry.documentNo)
                    .put("itemNo", entry.itemNo)
                    .put("lotNo", entry.lotNo)
                    .put("fromBin", entry.fromBin)
                    .put("toBin", entry.toBin)
                    .put("unitOfMeasure", entry.unit)
                    .put("lpNo", entry.lpNo)
                    .put("details", entry.details)
                    .put("appVersion", BuildConfig.VERSION_NAME.take(30))
                    .put("deviceTime", isoNow())
                entry.quantity?.let { payload.put("quantity", it) }
                queueLock.withLock { saveQueue(app, loadQueue(app) + payload) }
                flush(app, post)
            }.onFailure { Log.w("BCWMS.ActivityLog", "kayıt yazılamadı: ${it.message}") }
        }
    }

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
    private suspend fun flush(context: Context, post: suspend (String) -> BcApi.ApiResult) = flushLock.withLock {
        val startScope = WmsTerminalSession.scope(context)
        while (!unavailable && WmsTerminalSession.scope(context) == startScope) {
            val row = queueLock.withLock { loadQueue(context).firstOrNull() } ?: break
            var r = post(row.toString())
            var result = delivery(r.httpCode, r.ok, r.body, row.has("clientId"))
            if (result == Delivery.WITHOUT_ID) {
                r = post(JSONObject(row.toString()).apply { remove("clientId") }.toString())
                result = delivery(r.httpCode, r.ok, r.body, false)
            }
            when (result) {
                Delivery.DONE -> queueLock.withLock { saveQueue(context, loadQueue(context).filterNot { it.optString("clientId") == row.optString("clientId") }) }
                Delivery.UNSUPPORTED -> unavailable = true
                else -> break
            }
        }
    }

    private fun isoNow(): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
        .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
}
