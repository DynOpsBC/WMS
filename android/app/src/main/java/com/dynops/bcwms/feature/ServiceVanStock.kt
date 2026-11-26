package com.dynops.bcwms.feature

import android.content.Context
import android.net.Uri
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.scanner.BarcodeIntentResolver
import com.dynops.bcwms.scanner.ScanField
import com.dynops.bcwms.ui.*
import kotlinx.coroutines.launch

/** Van stock actions hang on the service setup record (BC 1.14.0.16+). */
internal suspend fun serviceSetupAction(context: Context, setupId: String, name: String, vararg fields: Pair<String, Any>): BcApi.ApiResult =
    BcApi.post(context, "serviceSetups($setupId)/Microsoft.NAV.$name", serviceActionBody(*fields))

/** Van stock for the "Araçta: …" hint in "Parça Ekle"; null when it cannot be read (nothing is shown then). */
internal suspend fun serviceLoadVanStock(context: Context, setupId: String): List<ServiceVanStockRow>? = runCatching {
    val r = serviceSetupAction(context, setupId, "vanStock")
    if (r.ok) serviceVanStockRows(r.body) else null
}.getOrNull()

/** The item number a typed or scanned text stands for (scanner labels are resolved locally). */
internal fun serviceScannedItemNo(text: String): String = runCatching {
    BarcodeIntentResolver.resolve(text).let { it.itemNo ?: it.value }.trim()
}.getOrDefault(text.trim())

/**
 * "Araç Stoğum": what is in the technician's van, the replenishments on their way and a request
 * for more. [onUnavailable] is called when this BC does not have the van stock actions.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ServiceVanStockSheet(
    setup: ServiceSetup,
    onStock: (List<ServiceVanStockRow>) -> Unit,
    onUnavailable: () -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var loaded by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var stock by remember { mutableStateOf<List<ServiceVanStockRow>>(emptyList()) }
    var replenishments by remember { mutableStateOf<List<ServiceVanReplenishment>>(emptyList()) }
    var search by remember { mutableStateOf("") }
    var itemText by remember { mutableStateOf("") }
    var quantityText by remember { mutableStateOf("1") }
    var confirmReceive by remember { mutableStateOf("") }
    fun runJob(job: suspend () -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            try { job() } catch (e: Exception) { message = e.message ?: "İşlem başarısız" }
            finally { busy = false }
        }
    }
    /** False when BC has no such action: the caller hides the feature. Other failures become the message. */
    suspend fun call(name: String, vararg fields: Pair<String, Any>): String? {
        val r = serviceSetupAction(context, setup.id, name, *fields)
        if (r.ok) return r.body
        if (serviceActionMissing(r.httpCode, r.body)) { onUnavailable(); return null }
        error(BcApi.errorMessage(r.body))
    }
    suspend fun load() {
        val stockBody = call("vanStock") ?: return
        stock = serviceVanStockRows(stockBody)
        onStock(stock)
        loaded = true
        // The stock is the main thing; a replenishment list that cannot be read just stays empty.
        replenishments = runCatching {
            val r = serviceSetupAction(context, setup.id, "vanReplenishments")
            if (r.ok) serviceVanReplenishmentRows(r.body) else emptyList()
        }.getOrDefault(emptyList())
    }
    LaunchedEffect(Unit) { runJob { load() } }

    SheetScaffold(onDismiss = { if (!busy) onDismiss() }) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Araç Stoğum", style = MaterialTheme.typography.titleLarge)
                    Text("Araç lokasyonu: ${setup.myVanLocationCode}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                TextButton({ message = ""; runJob { load() } }, enabled = !busy) { Text("Yenile") }
            }
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            StatusText(message)

            Text("Araçtaki stok", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
            if (stock.size > 8) OutlinedTextField(search, { search = it }, label = { Text("Stokta ara (ad veya madde no)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            val shownStock = if (search.isBlank()) stock else stock.filter { serviceSearchMatches(search, it.description, it.itemNo) }
            if (shownStock.isEmpty() && !busy) Text(
                if (!loaded) "Araç stoğu okunamadı." else if (stock.isEmpty()) "Araçta stok yok." else "Aramaya uyan madde yok.",
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (shownStock.isNotEmpty()) Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                Column {
                    shownStock.forEachIndexed { index, row ->
                        if (index > 0) HorizontalDivider()
                        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Column(Modifier.weight(1f)) {
                                Text(row.description.ifBlank { row.itemNo }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold,
                                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                                if (row.description.isNotBlank()) Text(row.itemNo, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            Text("${serviceQtyText(row.quantity)} ${row.unit}".trim(), fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }

            val groups = serviceReplenishmentGroups(replenishments)
            if (groups.isNotEmpty()) {
                Text("Bekleyen ikmaller", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 6.dp))
                groups.forEach { (documentNo, rows) ->
                    Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(documentNo, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            rows.forEach { row ->
                                Text(row.description.ifBlank { row.itemNo }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold,
                                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Text(serviceReplenishmentLineText(row), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (rows.any { serviceCanReceiveReplenishment(it.status) }) Button({ message = ""; confirmReceive = documentNo }, enabled = !busy,
                                modifier = Modifier.fillMaxWidth().height(44.dp)) { Text("Teslim Aldım", fontWeight = FontWeight.Bold) }
                        }
                    }
                }
            }

            HorizontalDivider(Modifier.padding(top = 6.dp))
            Text("İkmal İste", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
            ScanField(label = "Madde no / barkod", value = itemText, onValueChange = { itemText = it }, onScanned = { itemText = it }, enabled = !busy)
            serviceVanQuantityText(stock, serviceScannedItemNo(itemText)).takeIf { it.isNotBlank() }?.let {
                Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            OutlinedTextField(quantityText, { quantityText = it }, label = { Text("Miktar") }, singleLine = true, enabled = !busy,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.fillMaxWidth())
            OutlinedButton({
                message = ""
                runJob {
                    val quantity = quantityText.replace(',', '.').toDoubleOrNull()
                    require(quantity != null && quantity.isFinite() && quantity > 0) { "Geçerli miktar girin." }
                    val item = serviceScannedItemNo(itemText)
                    require(item.isNotBlank()) { "Madde no girin." }
                    // Same check as "Parça Ekle": the number must be a BC item before a transfer is asked for.
                    val r = BcApi.get(context, "items?\$filter=" + Uri.encode("no eq '${serviceODataText(item)}'") + "&\$select=no,description,baseUnitOfMeasure")
                    check(r.ok) { BcApi.errorMessage(r.body) }
                    val verified = BcApi.parseValueArray(r.body).firstOrNull { it.optString("no").equals(item, true) }
                    require(verified != null) { "Madde bulunamadı: $item" }
                    val body = call("requestVanReplenishment", "itemNo" to verified.optString("no"), "quantity" to quantity) ?: return@runJob
                    val documentNo = serviceReplenishmentDocumentNo(body)
                    itemText = ""; quantityText = "1"
                    runCatching { load() }
                    message = if (documentNo.isBlank()) "İkmal istendi." else "İkmal istendi: $documentNo"
                }
            }, enabled = !busy && loaded, modifier = Modifier.fillMaxWidth().height(48.dp)) { Text("İkmal İste", fontWeight = FontWeight.Bold) }
            TextButton({ if (!busy) onDismiss() }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text("Kapat") }
        }
    }
    if (confirmReceive.isNotBlank()) AlertDialog(onDismissRequest = { if (!busy) confirmReceive = "" },
        title = { Text("Teslim alınsın mı?") },
        text = { Text("$confirmReceive ikmalinde sevk edilen parçalar araç stoğunuza alınır.") },
        confirmButton = { Button({
            val documentNo = confirmReceive
            confirmReceive = ""
            runJob {
                call("receiveVanReplenishment", "documentNo" to documentNo) ?: return@runJob
                runCatching { load() }
                message = "$documentNo teslim alındı."
            }
        }, enabled = !busy) { Text("Teslim Aldım") } },
        dismissButton = { TextButton({ confirmReceive = "" }, enabled = !busy) { Text("Vazgeç") } })
}
