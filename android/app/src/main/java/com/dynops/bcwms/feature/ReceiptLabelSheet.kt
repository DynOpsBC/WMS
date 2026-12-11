package com.dynops.bcwms.feature

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.ui.StatusText
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.DateTimeFormatter

/** Eski BC paketinde ürün etiketi aksiyonu yoksa operatöre gösterilen metin; kayıt etkilenmez. */
internal const val RECEIPT_LABEL_BACKEND_MISSING =
    "Mal kabul ürün etiketi bu ortamda henüz kullanılamıyor (Business Central paketi güncellenmeli). Mal kabul kaydı etkilenmedi."

/**
 * DKC'den (18 Kas 2026) taşındı; Element 4, 11 Ara 2026. Terminalde mal kabul kaydından sonra
 * (A4 belgenin yanında) ürün etiketleri: kaydedilen satırlar birer etiketle listelenir, operatör
 * adetleri değiştirip basar. Otomatik tekrar yoktur: yanıtı kaybolan istek basılmış olabilir.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ReceiptLabelSheet(receiptNo: String, initialRows: List<ReceiptLabelRow>, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var rows by remember(receiptNo) { mutableStateOf(initialRows) }
    var busy by remember { mutableStateOf(false) }
    var printed by remember(receiptNo) { mutableStateOf(false) }
    // Aksiyon bu BC paketinde yok: yazdırma düğmesi kapanır, operatör devam eder.
    var unavailable by remember(receiptNo) { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    val total = rows.sumOf { it.copies }
    val printer = getDefaultPrinter(context)

    ModalBottomSheet(
        onDismissRequest = { if (!busy) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden || !busy }),
    ) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Mal kabul etiketleri", style = MaterialTheme.typography.titleLarge)
            Text(
                "Belge: $receiptNo · Etiket yazıcısı: ${printer.ifBlank { "seçilmedi" }}",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text("Her satır için kaç etiket basılacağını seçin. 0 olan satıra etiket basılmaz.", fontSize = 13.sp)
            StatusText(status)
            LazyColumn(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                itemsIndexed(rows) { index, row ->
                    Card(Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(row.itemNo, fontWeight = FontWeight.Bold)
                                if (row.description.isNotBlank() && row.description != row.itemNo) Text(row.description, fontSize = 13.sp, maxLines = 2)
                                Text(
                                    listOf(
                                        receiptLabelQuantityText(row),
                                        row.lotNo.takeIf { it.isNotBlank() }?.let { "Lot: $it" },
                                    ).filterNotNull().joinToString(" · "),
                                    fontSize = 12.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            OutlinedButton(
                                onClick = { rows = rows.toMutableList().also { it[index] = row.copy(copies = (row.copies - 1).coerceAtLeast(0)) } },
                                enabled = !busy && row.copies > 0,
                                modifier = Modifier.size(44.dp),
                                contentPadding = PaddingValues(0.dp),
                            ) { Text("−", fontSize = 20.sp) }
                            Text("${row.copies}", fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.width(40.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                            OutlinedButton(
                                onClick = { rows = rows.toMutableList().also { it[index] = row.copy(copies = (row.copies + 1).coerceAtMost(RECEIPT_LABEL_COPIES_MAX)) } },
                                enabled = !busy && row.copies < RECEIPT_LABEL_COPIES_MAX,
                                modifier = Modifier.size(44.dp),
                                contentPadding = PaddingValues(0.dp),
                            ) { Text("+", fontSize = 20.sp) }
                        }
                    }
                }
            }
            Button(
                enabled = !busy && !unavailable && total > 0,
                modifier = Modifier.fillMaxWidth().height(52.dp),
                onClick = {
                    if (printer.isBlank()) {
                        status = "HATA: Etiket yazıcısı seçilmedi. Yazıcılar ekranından etiket yazıcısını seçin."
                        return@Button
                    }
                    scope.launch {
                        busy = true
                        try {
                            val date = LocalDate.now().format(DateTimeFormatter.ofPattern("dd.MM.yyyy"))
                            val batches = receiptLabelBatches(rows)
                            var sent = 0
                            var failure = ""
                            var missing = false
                            for ((i, batch) in batches.withIndex()) {
                                status = "Etiketler gönderiliyor: ${i + 1}/${batches.size}"
                                val body = JSONObject()
                                    .put("rowsJson", receiptLabelRowsJson(batch, receiptNo, date))
                                    .put("printerId", printer)
                                    .toString()
                                val r = BcApi.boundAction(context, "items", batch.first().itemNo, "printReceiptLabels", body)
                                if (!r.ok) {
                                    missing = sent == 0 && receiptLabelMissingBackend(r.httpCode, r.body)
                                    failure = if (missing) RECEIPT_LABEL_BACKEND_MISSING
                                        else QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode).removePrefix("HATA: ")
                                    break
                                }
                                sent += batch.sumOf { it.copies }
                            }
                            status = when {
                                failure.isEmpty() -> "TAMAM: $sent etiket $printer yazıcısına gönderildi."
                                missing -> "HATA: $failure"
                                sent > 0 -> "UYARI: $total etiketin $sent adedi gönderildi, kalanı gönderilemedi: $failure Çıktıları kontrol etmeden tekrar basmayın."
                                else -> "HATA: Etiket gönderilemedi: $failure"
                            }
                            if (failure.isEmpty()) printed = true
                            if (missing) {
                                unavailable = true
                                ReceivingCapabilityCache.markProductLabelsMissing(context)
                            }
                        } finally {
                            busy = false
                        }
                    }
                },
            ) { Text(if (printed) "Tekrar Yazdır ($total)" else "Etiketleri Yazdır ($total)", fontWeight = FontWeight.Bold) }
            TextButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(if (printed) "Devam Et" else "Etiketsiz Devam Et") }
        }
    }
}
