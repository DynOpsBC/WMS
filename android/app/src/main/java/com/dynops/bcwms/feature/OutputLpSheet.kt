package com.dynops.bcwms.feature

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.TenantFeature
import com.dynops.bcwms.hasFeature
import com.dynops.bcwms.isBadeFamily
import com.dynops.bcwms.scanner.ScanField
import com.dynops.bcwms.ui.SheetScaffold
import com.dynops.bcwms.ui.StatusText
import com.dynops.bcwms.ui.normalizeQtyInput
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Üretim çıktısını LP'ye koy: yeni LP (çıktı rafında, istenirse eşit bölünmüş birden
 * çok LP) ya da mevcut bir LP (okutulan). Hiçbir adım kendiliğinden tekrarlanmaz;
 * yarıda kalırsa oluşan LP'ler mesajda yazılır. LP etiketi uygulamanın ortak LP
 * etiketi yoluyla (etiket yazıcısı + seçili LP etiket tasarımı) basılır.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun OutputLpSheet(
    itemNo: String,
    lotNo: String,
    quantity: Double,
    unit: String,
    locationCode: String,
    outputBin: String,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // Kutu → palet akışı açıkken (DKC) çıktı önce kutuya konur; Element 4'te palet şablonu varsayılır.
    val boxFirst = remember { hasFeature(TenantFeature.OutputBoxPallet) }
    val lpLayout = rememberLabelLayoutChoice(LabelLayoutKind.LP)
    var existingMode by remember { mutableStateOf(false) }
    var qtyText by remember { mutableStateOf(outputQtyInput(quantity)) }
    var countText by remember { mutableStateOf("1") }
    var targetLp by remember { mutableStateOf("") }
    var templates by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var templateCode by remember { mutableStateOf("") }
    var templateError by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var printLabel by remember { mutableStateOf(true) }
    // Her LP'nin etiketinden kaç kopya çıkacağı; şablondaki adet hazır gelir.
    var copiesText by remember { mutableStateOf("1") }

    LaunchedEffect(Unit) {
        var page = BcApi.getAllPages(context, "licensePlateTemplates?\$top=100&\$select=code,description,labelCopies")
        // Eski BC'de şablonda etiket adedi alanı yok: alan olmadan yeniden sorulur (kopya 1 kalır).
        if (!page.complete && page.error?.httpCode == 400)
            page = BcApi.getAllPages(context, "licensePlateTemplates?\$top=100&\$select=code,description")
        if (page.complete) {
            templateCode = outputLpDefaultTemplate(page.rows, boxFirst)
            templates = outputLpTemplateChoices(page.rows, boxFirst, templateCode)
            templates.firstOrNull { it.optString("code") == templateCode }?.let { copiesText = templateLabelCopies(it) }
            if (templateCode.isBlank()) templateError = "BC'de LP şablonu tanımlı değil."
        } else templateError = "LP şablonları alınamadı. Pencereyi kapatıp yeniden açın."
    }

    // Etiket ve mesajlarda taşıyıcının adı: seçili şablon kutuysa "Kutu", paletse "Palet".
    val kind = if (existingMode) "LP" else templates.firstOrNull { it.optString("code") == templateCode }
        ?.let { lpKindWord(it.optString("code"), it.optString("description")) } ?: "LP"

    suspend fun labelNote(lpNos: List<String>, copies: Int): String {
        if (!printLabel) return " Etiket için LP ekranından yazdırın."
        status = "LP etiketi yazıcıya gönderiliyor..."
        return outputLpLabelNote(printLpLabelsToLabelPrinter(context, lpNos, copies, lpLayout.awaitLayoutCode(context)), lpNos.size, copies)
    }

    fun run() {
        if (busy || done) return
        val qty = qtyText.replace(',', '.').toDoubleOrNull()
        if (qty == null || qty <= 0.0) { status = "HATA: Miktarı girin."; return }
        val copies = parseLabelCopies(copiesText)
        if (printLabel && copies == null) { status = "HATA: Kopya sayısı 1–$LABEL_COPIES_MAX arası olmalı."; return }
        // PIN'li terminalde yazıcısız baskı isteği gönderilmez; LP açılmadan önce söylenir.
        if (printLabel && isBadeFamily() && getMtePrinter(context).isBlank()) {
            status = "HATA: Etiket yazıcısı seçilmedi. Yazıcılar ekranından seçin ya da etiket işaretini kaldırın."
            return
        }
        if (qty > quantity + 0.00001) { status = "HATA: Çıkan miktardan (${receiptLabelQtyText(quantity, unit)}) fazlası konamaz."; return }
        if (outputBin.isBlank()) { status = "HATA: Çıktı rafı tanımlı değil; LP'ye konamaz."; return }
        busy = true
        scope.launch {
            try {
                val userId = BcApi.currentUserId(context).trim()
                if (existingMode) {
                    val scanned = scannedCode(targetLp)
                    if (scanned.isEmpty()) { status = "HATA: LP etiketini okutun."; return@launch }
                    status = "LP kontrol ediliyor..."
                    val r = BcApi.get(context, outputTargetLpPath(scanned))
                    if (!r.ok) { status = "HATA: LP okunamadı. Yeniden deneyin."; return@launch }
                    val lp = BcApi.parseValueArray(r.body).firstOrNull()
                    outputTargetLpProblem(lp, scanned, locationCode)?.let { status = "HATA: $it"; return@launch }
                    val lpNo = lp!!.optString("no")
                    status = "Ürün LP'ye ekleniyor..."
                    val add = BcApi.boundAction(context, "licensePlates", lpNo, "addLineFromBin",
                        outputLpLineBody(itemNo, unit, qty, lotNo, outputBin, userId))
                    if (!add.ok) { status = QcErrorParser.friendlyStatus(BcApi.errorMessage(add.body), add.httpCode); return@launch }
                    done = true
                    val moved = lp.optString("binCode").takeIf { it.isNotBlank() && !it.equals(outputBin, true) }
                        ?.let { " ve stok $it rafına taşındı" }.orEmpty()
                    val note = labelNote(listOf(lpNo), copies ?: 1)
                    status = "TAMAM: ${receiptLabelQtyText(qty, unit)} $lpNo LP'sine kondu$moved.$note"
                    return@launch
                }
                val count = countText.toIntOrNull() ?: 0
                val parts = splitOutputQuantity(qty, count)
                if (count !in 1..50 || parts.isEmpty()) { status = "HATA: LP sayısı 1–50 arası olmalı ve miktar bölünebilmeli."; return@launch }
                if (templateCode.isBlank()) { status = "HATA: ${templateError.ifBlank { "LP şablonları yükleniyor; biraz sonra yeniden deneyin." }}"; return@launch }
                val created = mutableListOf<String>()
                for ((index, part) in parts.withIndex()) {
                    status = "LP ${index + 1}/${parts.size} oluşturuluyor..."
                    val r = BcApi.post(context, "licensePlates", emptyLpCreatePayload(templateCode, locationCode, outputBin))
                    val no = if (r.ok) runCatching { JSONObject(r.body).optString("no").trim() }.getOrDefault("") else ""
                    if (no.isBlank()) {
                        status = "HATA: LP oluşturulamadı: ${if (r.ok) "numara okunamadı" else BcApi.errorMessage(r.body)}." +
                            if (created.isNotEmpty()) " Oluşanlar: ${created.joinToString()}. Yeniden denemeden LP listesini kontrol edin." else ""
                        return@launch
                    }
                    val add = BcApi.boundAction(context, "licensePlates", no, "addLineFromBin",
                        outputLpLineBody(itemNo, unit, part, lotNo, outputBin, userId))
                    if (!add.ok) {
                        status = "HATA: $no LP'sine ürün eklenemedi: ${BcApi.errorMessage(add.body)}." +
                            " Oluşanlar: ${(created + no).joinToString()} ($no boş). Yeniden denemeden LP listesini kontrol edin."
                        return@launch
                    }
                    created += no
                }
                done = true
                val note = labelNote(created, copies ?: 1)
                status = "TAMAM: ${created.size} ${outputLpNoun(kind)} oluşturuldu: ${created.joinToString()}.$note"
            } finally {
                busy = false
            }
        }
    }

    SheetScaffold(onDismiss = { if (!busy) onDismiss() }, contentPadding = PaddingValues(20.dp)) {
        Text("Çıktıyı LP'ye Koy", fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("$itemNo · Lot ${lotNo.ifBlank { "yok" }} · Çıkan ${receiptLabelQtyText(quantity, unit)} · Raf $outputBin",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(selected = !existingMode, onClick = { existingMode = false }, enabled = !busy && !done, label = { Text("Yeni LP") })
            FilterChip(selected = existingMode, onClick = { existingMode = true }, enabled = !busy && !done, label = { Text("Mevcut LP'ye koy") })
        }
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(qtyText, { qtyText = normalizeQtyInput(it) }, label = { Text("Konacak miktar ($unit)") },
            enabled = !busy && !done, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.fillMaxWidth())
        if (existingMode) {
            ScanField("LP etiketini okutun", targetLp, { targetLp = it.trim().take(80) },
                onScanned = { targetLp = scannedCode(it) }, enabled = !busy && !done, modifier = Modifier.fillMaxWidth())
            Text("LP başka bir raftaysa ürün o rafa taşınır.", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            OutlinedTextField(countText, { countText = it.filter(Char::isDigit).take(2) }, label = { Text("Kaç LP'ye bölünsün") },
                enabled = !busy && !done, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
            val preview = splitOutputQuantity(qtyText.replace(',', '.').toDoubleOrNull() ?: 0.0, countText.toIntOrNull() ?: 0)
            if (preview.size > 1) Text("LP başına: ${receiptLabelQtyText(preview.first(), unit)}" +
                if (preview.last() != preview.first()) " (sonuncu ${receiptLabelQtyText(preview.last(), unit)})" else "",
                fontSize = 12.sp)
            if (templates.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                templates.forEach { t ->
                    val code = t.optString("code")
                    FilterChip(selected = code == templateCode, onClick = { templateCode = code; copiesText = templateLabelCopies(t) }, enabled = !busy && !done,
                        label = { Text(t.optString("description").ifBlank { code }) })
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = printLabel, onCheckedChange = { printLabel = it }, enabled = !busy && !done)
            Text("$kind etiketi bas")
        }
        if (printLabel) {
            LabelLayoutSelector(lpLayout, enabled = !busy && !done)
            LabelCopiesField(copiesText, { copiesText = it }, enabled = !busy && !done,
                label = if (existingMode) "Kopya sayısı" else "Her LP için kopya sayısı")
        }
        StatusText(status)
        Spacer(Modifier.height(8.dp))
        if (!done) Button(onClick = { run() }, enabled = !busy, modifier = Modifier.fillMaxWidth().height(48.dp)) {
            Text(if (existingMode) "LP'ye Ekle" else if (kind == "LP") "LP Oluştur" else "$kind LP'si Oluştur")
        }
        TextButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(if (done) "Kapat" else "Vazgeç") }
    }
}
