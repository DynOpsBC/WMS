package com.dynops.bcwms.feature

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.scanner.BarcodeIntentResolver
import com.dynops.bcwms.scanner.ScanField
import com.dynops.bcwms.ui.EmptyState
import com.dynops.bcwms.ui.StatusText
import com.dynops.bcwms.ui.WmsRefreshLabel
import com.dynops.bcwms.ui.normalizeQtyInput
import com.dynops.bcwms.ui.toFiniteDoubleOrNull
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/**
 * Transfer Teslim Al (Agrozan): sevk edilmiş, yolda (transit) olan transfer emrini hedef
 * lokasyonda ambar mal kabulü olmadan teslim alır. BC: transferOrders('{no}')/Microsoft.NAV.receive.
 */
internal data class TransferReceiveOrder(
    val no: String,
    val fromCode: String,
    val toCode: String,
    val toName: String,
    val qtyInTransit: Double,
    val lineCount: Int,
    val requiresWhseReceipt: Boolean,
)

internal data class TransferReceiveLine(
    val lineNo: Int,
    val itemNo: String,
    val description: String,
    val unitOfMeasureCode: String,
    val qtyInTransit: Double,
    val toBinCode: String,
    val gtin: String,
)

private fun JSONObject.dbl(name: String): Double = optDouble(name, 0.0).let { if (it.isNaN()) 0.0 else it }

internal fun parseTransferReceiveOrders(rows: List<JSONObject>): List<TransferReceiveOrder> = rows.map { row ->
    TransferReceiveOrder(
        no = row.optString("no"),
        fromCode = row.optString("transferFromCode"),
        toCode = row.optString("transferToCode"),
        toName = row.optString("transferToName"),
        qtyInTransit = row.dbl("qtyInTransit"),
        lineCount = row.optInt("lineCount"),
        requiresWhseReceipt = row.optBoolean("requiresWhseReceipt"),
    )
}.filter { it.no.isNotBlank() && it.qtyInTransit > 0.0 }

internal fun parseTransferReceiveLines(rows: List<JSONObject>): List<TransferReceiveLine> = rows.map { row ->
    TransferReceiveLine(
        lineNo = row.optInt("lineNo"),
        itemNo = row.optString("itemNo"),
        description = row.optString("description"),
        unitOfMeasureCode = row.optString("unitOfMeasureCode"),
        qtyInTransit = row.dbl("qtyInTransit"),
        toBinCode = row.optString("transferToBinCode"),
        gtin = row.optString("gtin"),
    )
}.filter { it.itemNo.isNotBlank() && it.qtyInTransit > 0.0 }

@Composable
internal fun TransferReceiveTab() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var orders by remember { mutableStateOf<List<TransferReceiveOrder>>(emptyList()) }
    var selected by remember { mutableStateOf<TransferReceiveOrder?>(null) }
    var search by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }

    fun load(openBarcode: String? = null) {
        scope.launch {
            loading = true
            status = "Yoldaki transferler yükleniyor..."
            val result = BcApi.getAllPages(
                context,
                "transferOrders?\$top=500&\$select=no,transferFromCode,transferToCode,transferToName,qtyInTransit,lineCount,requiresWhseReceipt",
            )
            loading = false
            if (!result.complete) {
                status = "HATA: Transfer listesinin tamamı alınamadı. Yenileyin."
                orders = emptyList()
                return@launch
            }
            orders = parseTransferReceiveOrders(result.rows)
            status = if (orders.isEmpty()) "BOŞ: Teslim alınacak (yolda) transfer yok." else "TAMAM: ${orders.size} transfer yolda"
            openBarcode?.trim()?.takeIf { it.isNotBlank() }?.let { raw ->
                val value = BarcodeIntentResolver.resolve(raw).value.trim()
                orders.firstOrNull { it.no.equals(value, true) || it.no.equals(raw.trim(), true) }
                    ?.let { selected = it }
                    ?: run { status = "HATA: '$value' teslim bekleyen transfer değil." }
            }
        }
    }

    LaunchedEffect(Unit) { load() }

    selected?.let { order ->
        TransferReceiveDetail(order = order, onBack = { selected = null; load() })
        return
    }

    val query = search.trim()
    val shown = orders.filter {
        query.isBlank() || listOf(it.no, it.fromCode, it.toCode, it.toName).any { v -> v.contains(query, true) }
    }
    Column(Modifier.fillMaxSize().padding(12.dp)) {
        ScanField(
            label = "Transfer emri / barkod",
            value = search,
            onValueChange = { search = it },
            modifier = Modifier.fillMaxWidth(),
            enabled = !loading,
            onScanned = { load(it) },
        )
        Spacer(Modifier.height(8.dp))
        Button(onClick = { load() }, enabled = !loading) { WmsRefreshLabel(loading) }
        StatusText(status)
        LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(shown, key = { it.no }) { order ->
                Card(onClick = { selected = order }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp)) {
                    Column(Modifier.padding(14.dp)) {
                        Text(order.no, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                        Text("${order.fromCode} → ${order.toCode} · ${order.toName}")
                        Text("${order.lineCount} satır · yolda ${fmtQty(order.qtyInTransit)}", fontSize = 12.sp, color = Color.Gray)
                        if (order.requiresWhseReceipt)
                            Text("Hedef lokasyon ambar mal kabulü istiyor", fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                    }
                }
            }
            if (shown.isEmpty() && !loading) item { EmptyState("Aramaya uyan transfer yok.") }
        }
    }
}

@Composable
private fun TransferReceiveDetail(order: TransferReceiveOrder, onBack: () -> Unit) {
    androidx.activity.compose.BackHandler { onBack() }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var lines by remember { mutableStateOf<List<TransferReceiveLine>>(emptyList()) }
    val quantities = remember { mutableStateMapOf<Int, String>() }
    val bins = remember { mutableStateMapOf<Int, String>() }
    var scan by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var showConfirm by remember { mutableStateOf(false) }

    fun loadLines() {
        scope.launch {
            busy = true
            val safeNo = order.no.replace("'", "''")
            val result = BcApi.getAllPages(context, "transferOrderLines?\$top=500&\$filter=documentNo eq '$safeNo'")
            busy = false
            if (!result.complete) {
                status = "HATA: Transfer satırlarının tamamı alınamadı."
                return@launch
            }
            lines = parseTransferReceiveLines(result.rows)
            quantities.clear()
            lines.forEach { line ->
                quantities[line.lineNo] = fmtQty(line.qtyInTransit)
                if (bins[line.lineNo] == null) bins[line.lineNo] = line.toBinCode
            }
            status = if (lines.isEmpty()) "BOŞ: Bu transferde yolda mal kalmadı."
            else "TAMAM: ${lines.size} satır. Gelen miktarı kontrol edin, gerekirse ürünü okutun."
        }
    }

    LaunchedEffect(order.no) { loadLines() }

    fun qtyOf(lineNo: Int): Double = quantities[lineNo]?.replace(',', '.')?.toFiniteDoubleOrNull() ?: 0.0

    fun validate(): String? {
        val positive = lines.filter { qtyOf(it.lineNo) > 0.0 }
        if (positive.isEmpty()) return "En az bir satıra teslim miktarı girin."
        positive.forEach { line ->
            if (qtyOf(line.lineNo) > line.qtyInTransit + 0.000001)
                return "${line.itemNo}: ${fmtQty(qtyOf(line.lineNo))} girildi, yolda ${fmtQty(line.qtyInTransit)} var."
        }
        return null
    }

    fun receive() {
        showConfirm = false
        scope.launch {
            busy = true
            status = "Transfer teslim alınıyor..."
            val rows = JSONArray()
            lines.forEach { line ->
                val qty = qtyOf(line.lineNo)
                if (qty > 0.0) rows.put(
                    JSONObject().put("lineNo", line.lineNo).put("quantity", qty)
                        .put("binCode", bins[line.lineNo].orEmpty().trim().uppercase()),
                )
            }
            val body = JSONObject()
                .put("linesJson", rows.toString())
                .put("userId", BcApi.currentUserId(context).trim())
            val api = BcApi.postLongRunning(context, "transferOrders('${order.no.replace("'", "''")}')/Microsoft.NAV.receive", body.toString())
            busy = false
            if (!api.ok) {
                status = if (BcApi.isAmbiguousMutationFailure(api))
                    "HATA: Bağlantı kesildi; teslimin geçip geçmediği bilinmiyor. Listeyi yenileyip yolda kalan miktara bakın."
                else "HATA: ${BcApi.errorMessage(api.body)} (HTTP ${api.httpCode})"
                if (BcApi.isAmbiguousMutationFailure(api)) loadLines()
                return@launch
            }
            val receiptNo = runCatching {
                val raw = JSONObject(api.body).optString("value")
                JSONObject(raw).optString("postedReceiptNo")
            }.getOrDefault("")
            status = "TAMAM: ${order.no} teslim alındı${if (receiptNo.isNotBlank()) " ($receiptNo)" else ""}."
            done = true
            loadLines()
        }
    }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(12.dp)) {
        TextButton(onClick = onBack, enabled = !busy) { Text("‹ Yoldaki Transferler") }
        Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp)) {
            Column(Modifier.padding(14.dp)) {
                Text(order.no, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                Text("${order.fromCode} → ${order.toCode} · ${order.toName}")
            }
        }
        if (order.requiresWhseReceipt) {
            Text(
                "Bu lokasyon ambar mal kabulü gerektiriyor; transfer buradan teslim alınamaz.",
                color = MaterialTheme.colorScheme.error,
            )
            return@Column
        }
        Spacer(Modifier.height(8.dp))
        ScanField(
            label = "Ürün / GTIN okut",
            value = scan,
            onValueChange = { scan = it },
            modifier = Modifier.fillMaxWidth(),
            enabled = !busy && lines.isNotEmpty(),
            onScanned = { raw ->
                val value = BarcodeIntentResolver.resolve(raw).value.trim()
                val line = lines.firstOrNull { it.itemNo.equals(value, true) || (it.gtin.isNotBlank() && it.gtin == value) }
                if (line == null) status = "HATA: '$value' bu transferde yok."
                else status = "TAMAM: ${line.itemNo} · yolda ${fmtQty(line.qtyInTransit)} ${line.unitOfMeasureCode}"
                scan = ""
            },
        )
        StatusText(status)
        lines.forEach { line ->
            Card(Modifier.fillMaxWidth().padding(vertical = 4.dp), shape = RoundedCornerShape(12.dp)) {
                Column(Modifier.padding(12.dp)) {
                    Text("${line.itemNo} · ${line.description}", fontWeight = FontWeight.SemiBold)
                    Text("Yolda ${fmtQty(line.qtyInTransit)} ${line.unitOfMeasureCode}", fontSize = 12.sp, color = Color.Gray)
                    OutlinedTextField(
                        quantities[line.lineNo].orEmpty(),
                        { quantities[line.lineNo] = normalizeQtyInput(it) },
                        label = { Text("Teslim miktarı") },
                        singleLine = true,
                        enabled = !busy,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        bins[line.lineNo].orEmpty(),
                        { bins[line.lineNo] = it.uppercase() },
                        label = { Text("Hedef raf (raf zorunluysa)") },
                        singleLine = true,
                        enabled = !busy,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
        Spacer(Modifier.height(10.dp))
        Button(
            onClick = { val issue = validate(); if (issue != null) status = "HATA: $issue" else showConfirm = true },
            enabled = !busy && lines.isNotEmpty(),
            modifier = Modifier.fillMaxWidth(),
        ) { Text("Teslim Al") }
        if (done && lines.isEmpty()) {
            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = onBack, modifier = Modifier.fillMaxWidth()) { Text("Listeye dön") }
        }
    }

    if (showConfirm) AlertDialog(
        onDismissRequest = { showConfirm = false },
        title = { Text("${order.no} teslim alınsın mı?") },
        text = {
            val total = lines.sumOf { qtyOf(it.lineNo) }
            Text("${lines.count { qtyOf(it.lineNo) > 0.0 }} satır · ${fmtQty(total)} birim\nStok ${order.toCode} lokasyonuna girer.")
        },
        confirmButton = { Button(onClick = { receive() }) { Text("Teslim Al") } },
        dismissButton = { TextButton(onClick = { showConfirm = false }) { Text("Vazgeç") } },
    )
}
