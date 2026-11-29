package com.dynops.bcwms

import android.content.Context
import android.util.Log
import com.dynops.bcwms.feature.WmsTerminalSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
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
 * hata olursa sessizce geçilir. BC'de günlük yoksa (eski paket, 404) uygulama
 * kapanana kadar bir daha denenmez.
 */
internal object ActivityLog {
    const val ENTITY = "activityLogs"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    @Volatile private var unavailable = false

    /** Okuma amaçlı POST eylemleri ve kimlik/oturum uçları günlüğe yazılmaz. */
    private val readOnlyActionPrefixes = listOf(
        "get", "resolve", "suggest", "preview", "list", "find", "check", "validate", "search",
        "lookup", "calc", "test", "heartbeat", "ping", "verify", "describe", "prepare", "read", "export",
    )
    private val skippedEntities = setOf(ENTITY, "localUsers", "devices", "appUserProfiles", "wmsTerminals", "printerAgents")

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
        val key = Regex("""\(([^)]*)\)""").find(clean)?.groupValues?.get(1).orEmpty()
            .split(',').map { it.substringAfter('=').trim().trim('\'') }.lastOrNull { it.isNotBlank() && !looksLikeGuid(it) }
            .orEmpty()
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
                val r = post(payload.toString())
                if (r.httpCode == 404) unavailable = true
            }.onFailure { Log.w("BCWMS.ActivityLog", "kayıt yazılamadı: ${it.message}") }
        }
    }

    private fun isoNow(): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
        .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
}
