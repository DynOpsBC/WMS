package com.dynops.bcwms.feature

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.ui.SheetScaffold
import com.dynops.bcwms.ui.StatusText
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Üretim çıktısı kutularını palete koyma (DKC 24 Kas 2026). BC tarafı:
 * productionOrderLines.listOutputBoxes / palletizeOutputBoxes.
 *
 * "Kutuları Palete Koy" (OutputPalletSheet) yalnız TenantFeature.OutputBoxPallet
 * açıkken kullanılır. Element 4'te KAPALI (kutu/palet kararı verilmedi): bu pencereyi
 * açan düğme gösterilmez; açmadan önce palet etiketi baskısı Element 4 kurallarıyla
 * gözden geçirilmelidir.
 *
 * "Palet Yerleştir" (PalletPutAwaySheet, dosyanın sonunda) ayrı bir bayrağa bağlıdır:
 * TenantFeature.DkcPutAway + sunucu desteği (palletPutAwaySupported).
 */
internal fun outputLinePath(orderNo: String, lineNo: Int, action: String): String =
    "productionOrderLines(status='Released',prodOrderNo='${orderNo.replace("'", "''")}',lineNo=$lineNo)/Microsoft.NAV.$action"

internal fun palletizeBoxesBody(templateCode: String, palletLpNo: String, boxes: Collection<String>): String =
    JSONObject().put("templateCode", templateCode.trim()).put("palletLpNo", palletLpNo.trim())
        .put("boxLpNos", boxes.joinToString(",")).toString()

/** Palete konabilecek kutu: LP no, raf, miktar, birim, lot. */
internal data class OutputBox(val lpNo: String, val binCode: String, val quantity: Double, val unit: String, val lotNo: String)

/** BC listOutputBoxes sonucu: {"value":"[...]"} ya da doğrudan dizi. */
internal fun parseOutputBoxes(body: String): List<OutputBox>? = runCatching {
    val text = body.trim()
    val raw = if (text.startsWith("[")) text else JSONObject(text).optString("value")
    val arr = org.json.JSONArray(raw)
    (0 until arr.length()).map { i -> arr.getJSONObject(i).let {
        OutputBox(it.optString("lpNo"), it.optString("binCode"), it.optDouble("quantity", 0.0), it.optString("unit"), it.optString("lotNo"))
    } }.filter { it.lpNo.isNotBlank() }
}.getOrNull()

internal fun outputBoxQtyText(q: Double): String =
    if (q == Math.floor(q)) q.toLong().toString() else q.toString().replace('.', ',')

/** Palet şablonu varsayılanı: kodunda/açıklamasında PALET/PALLET geçen ilk şablon. */
internal fun defaultPalletTemplate(templates: List<JSONObject>): String =
    templates.firstOrNull { t ->
        listOf(t.optString("code"), t.optString("description")).any { it.contains("PALET", true) || it.contains("PALLET", true) }
    }?.optString("code") ?: templates.firstOrNull()?.optString("code").orEmpty()

internal data class PalletizeResult(val palletLpNo: String, val boxCount: Int, val totalBoxCount: Int, val binCode: String)

/** BC eylem sonucu: {"value":"{...json...}"} ya da doğrudan JSON metni. */
internal fun parsePalletizeResult(body: String): PalletizeResult? = runCatching {
    val outer = JSONObject(body)
    val inner = outer.optString("value").takeIf { it.trim().startsWith("{") }?.let(::JSONObject) ?: outer
    val no = inner.optString("palletLpNo").trim()
    if (no.isEmpty()) null
    else PalletizeResult(no, inner.optInt("boxCount"), inner.optInt("totalBoxCount", inner.optInt("boxCount")), inner.optString("binCode"))
}.getOrNull()

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun OutputPalletSheet(
    orderNo: String,
    lineNo: Int,
    /** "Tüm LP'leri Palete Koy": kutuların hepsi seçili gelir, operatör çıkarabilir. */
    selectAll: Boolean = false,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var templates by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var templateCode by remember { mutableStateOf("") }
    var existingMode by remember { mutableStateOf(false) }
    var palletScan by remember { mutableStateOf("") }
    var printLabel by remember { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var boxes by remember { mutableStateOf<List<OutputBox>>(emptyList()) }
    var selected by remember { mutableStateOf<Set<String>>(emptySet()) }
    var boxesLoaded by remember { mutableStateOf(false) }

    suspend fun loadBoxes() {
        val r = BcApi.post(context, outputLinePath(orderNo, lineNo, "listOutputBoxes"), "{}")
        val list = if (r.ok) parseOutputBoxes(r.body) else null
        if (list == null) {
            status = if (!r.ok && productionBackendMissing(r.httpCode, r.body)) "HATA: Palete koyma bu ortamda henüz kullanılamıyor. Sistem yöneticinize bildirin."
                else "HATA: Kutular okunamadı. ${if (r.ok) "" else BcApi.errorMessage(r.body)}".trim()
            return
        }
        // En son oluşturulan kutu en üstte.
        boxes = list.sortedByDescending { it.lpNo }
        selected = if (selectAll) list.map { it.lpNo }.toSet() else emptySet()
        boxesLoaded = true
        if (list.isEmpty()) status = "Palete konacak kutu yok. Önce çıktıyı LP'ye koyup kutuları oluşturun."
    }

    LaunchedEffect(Unit) {
        loadBoxes()
        val page = BcApi.getAllPages(context, "licensePlateTemplates?\$top=100&\$select=code,description")
        if (page.complete) {
            val sorted = page.rows.sortedBy { it.optString("code") }
            templateCode = defaultPalletTemplate(sorted)
            // Seçili palet şablonu kaydırmadan görünsün.
            templates = sorted.sortedBy { if (it.optString("code") == templateCode) 0 else 1 }
        }
    }

    fun run() {
        if (busy || done) return
        val pallet = if (existingMode) scannedCode(palletScan) else ""
        if (existingMode && pallet.isEmpty()) { status = "HATA: Palet LP etiketini okutun."; return }
        if (!existingMode && templateCode.isBlank()) { status = "HATA: BC'de LP şablonu tanımlı değil."; return }
        if (selected.isEmpty()) { status = "HATA: Palete konacak en az bir kutu seçin."; return }
        val chosen = boxes.map { it.lpNo }.filter { it in selected }
        busy = true
        scope.launch {
            try {
                status = "${chosen.size} kutu palete konuyor..."
                val r = BcApi.post(context, outputLinePath(orderNo, lineNo, "palletizeOutputBoxes"), palletizeBoxesBody(templateCode, pallet, chosen))
                val result = if (r.ok) parsePalletizeResult(r.body) else null
                if (result == null) {
                    status = "HATA: ${if (r.ok) "BC sonucu okunamadı" else BcApi.errorMessage(r.body)}"
                    return@launch
                }
                var printed = true
                if (printLabel) {
                    status = "Palet etiketi basılıyor..."
                    // copies = 0: BC şablondaki etiket adedini kullanır.
                    printed = BcApi.boundAction(context, "licensePlates", result.palletLpNo, "printLabel",
                        JSONObject().put("printerId", getMtePrinter(context)).put("copies", 0).toString()).ok
                }
                done = true
                status = "TAMAM: ${result.boxCount} kutu ${result.palletLpNo} paletine kondu" +
                    (if (result.totalBoxCount != result.boxCount) " (palette toplam ${result.totalBoxCount} kutu)" else "") + "." +
                    when { !printLabel -> ""; printed -> " Palet etiketi basıldı."; else -> " Palet etiketi gönderilemedi; LP ekranından yazdırın." }
            } finally {
                busy = false
            }
        }
    }

    SheetScaffold(onDismiss = { if (!busy) onDismiss() }, contentPadding = PaddingValues(20.dp)) {
        Text("Kutuları Palete Koy", fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("$orderNo emri için oluşturduğunuz kutu LP'leri. Palete koyacaklarınızı işaretleyin.",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(8.dp))
        if (boxes.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Kutular · ${selected.size}/${boxes.size} seçili", fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                TextButton(onClick = { selected = if (selected.size == boxes.size) emptySet() else boxes.map { it.lpNo }.toSet() },
                    enabled = !busy && !done) { Text(if (selected.size == boxes.size) "Hiçbiri" else "Tümü") }
            }
            Column(Modifier.heightIn(max = 280.dp).verticalScroll(rememberScrollState())) {
                boxes.forEach { b ->
                    val on = b.lpNo in selected
                    Row(Modifier.fillMaxWidth().clickable(enabled = !busy && !done) {
                            selected = if (on) selected - b.lpNo else selected + b.lpNo
                        }.padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = on, onCheckedChange = { selected = if (it) selected + b.lpNo else selected - b.lpNo }, enabled = !busy && !done)
                        Column(Modifier.weight(1f)) {
                            Text(b.lpNo, fontWeight = FontWeight.Bold)
                            Text(listOf("${outputBoxQtyText(b.quantity)} ${b.unit}".trim(), b.lotNo.takeIf { it.isNotBlank() }?.let { "Lot $it" }, b.binCode)
                                .filterNotNull().filter { it.isNotBlank() }.joinToString(" · "), fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
        } else if (!boxesLoaded && status.isBlank()) {
            Text("Kutular yükleniyor...", fontSize = 12.sp)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(selected = !existingMode, onClick = { existingMode = false }, enabled = !busy && !done, label = { Text("Yeni palet") })
            FilterChip(selected = existingMode, onClick = { existingMode = true }, enabled = !busy && !done, label = { Text("Mevcut palete ekle") })
        }
        Spacer(Modifier.height(8.dp))
        if (existingMode) {
            com.dynops.bcwms.scanner.ScanField("Palet LP etiketini okutun", palletScan, { palletScan = it.take(80) },
                onScanned = { palletScan = scannedCode(it) }, enabled = !busy && !done, modifier = Modifier.fillMaxWidth())
        } else if (templates.size > 1) {
            Text("Palet şablonu", fontSize = 12.sp)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                templates.forEach { t ->
                    val code = t.optString("code")
                    FilterChip(selected = code == templateCode, onClick = { templateCode = code }, enabled = !busy && !done,
                        label = { Text(t.optString("description").ifBlank { code }) })
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = printLabel, onCheckedChange = { printLabel = it }, enabled = !busy && !done)
            Text("Palet etiketi bas")
        }
        StatusText(status)
        Spacer(Modifier.height(8.dp))
        if (!done) Button(onClick = { run() }, enabled = !busy && selected.isNotEmpty(), modifier = Modifier.fillMaxWidth().height(48.dp)) {
            Text((if (existingMode) "Palete Ekle" else "Palete Koy") + if (selected.isNotEmpty()) " · ${selected.size} kutu" else "")
        }
        TextButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(if (done) "Kapat" else "Vazgeç") }
    }
}

/**
 * "Palet Yerleştir" sunucu desteği (Element 4, 11 Ara 2026).
 *
 * licensePlates.moveToBin eski BC paketlerinde de vardır ama içinde kutu LP'leri olan
 * paletin yalnız başlığını taşır; kutular ve yerleştirmeleri yerinde kalır. Kutuların
 * yerleştirmelerini kaydeden paket bunu appUserProfiles.resolveCurrent sonucunda
 * "palletPutAway": true ile bildirir. Alan yoksa (eski paket) ya da sunucuya
 * ulaşılamazsa false döner: düğme gösterilmez ve palet taşıması hiç gönderilmez.
 */
internal fun parsePalletPutAwaySupported(profileJson: String): Boolean =
    runCatching { JSONObject(profileJson).optBoolean("palletPutAway", false) }.getOrDefault(false)

internal suspend fun palletPutAwaySupported(context: android.content.Context): Boolean {
    val r = BcApi.boundAction(context, "appUserProfiles", "DEFAULT", "resolveCurrent")
    return r.ok && parsePalletPutAwaySupported(BcApi.scalarValue(r.body))
}

/** Palet başlığı: etikette LP no yerine SSCC (18 hane) okunduysa SSCC ile aranır. */
internal fun palletHeaderLookupPath(code: String): String {
    val value = code.trim()
    val field = if (value.length == 18 && value.all(Char::isDigit)) "sscc" else "no"
    return "licensePlates?\$filter=$field eq '${value.replace("'", "''")}'&\$select=no&\$top=1"
}

/** Paletin üzerindeki kutu LP'leri (parentLpNo = palet). */
internal fun palletBoxesPath(palletNo: String): String =
    "licensePlates?\$filter=parentLpNo eq '${palletNo.trim().replace("'", "''")}'&\$select=no,binCode,status"

/** İlk kutunun yerleştirme satırındaki "Koy" rafı önerilen hedef raftır. */
internal fun palletSuggestedBinPath(boxLpNo: String): String =
    "putAwayLines?\$filter=lpNo eq '${boxLpNo.trim().replace("'", "''")}' and actionType eq 'Place'&\$select=binCode&\$top=1"

internal fun palletMoveBody(targetBin: String, userId: String): String =
    JSONObject().put("targetBinCode", targetBin.trim()).put("userId", userId.trim()).toString()

/**
 * Paleti yerleştir (DKC'den, 24 Kas 2026): palet LP'si ve hedef raf okutulur; BC
 * kutuların tüm açık yerleştirmelerini o rafa kaydeder. Önerilen raf ilk kutunun
 * yerleştirme satırındaki "Koy" rafıdır.
 *
 * Çağıran taraf pencereyi yalnız palletPutAwaySupported() true iken açar.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PalletPutAwaySheet(initialPallet: String = "", initialBin: String = "", onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var palletScan by remember { mutableStateOf(initialPallet) }
    val palletFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    val binFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    var pallet by remember { mutableStateOf("") }
    var boxCount by remember { mutableStateOf(0) }
    var suggestedBin by remember { mutableStateOf("") }
    var binScan by remember { mutableStateOf(initialBin) }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }

    fun checkPallet() {
        val no = scannedCode(palletScan)
        if (no.isEmpty() || busy) return
        busy = true
        scope.launch {
            try {
                status = "Palet kontrol ediliyor..."
                val kids = BcApi.getAllPages(context, palletBoxesPath(no))
                if (!kids.complete) { status = "HATA: Palet okunamadı. Yeniden deneyin."; return@launch }
                if (kids.rows.isEmpty()) {
                    pallet = ""
                    status = "HATA: $no LP'sinde kutu yok; palet olarak yerleştirilemez." +
                        if (com.dynops.bcwms.hasFeature(com.dynops.bcwms.TenantFeature.OutputBoxPallet))
                            " Önce Üretim Çıktısı > Palete Koy ile kutuları bağlayın."
                        else " Tek LP'yi yerleştirme belgesinin içinden yerleştirin."
                    return@launch
                }
                pallet = no
                boxCount = kids.rows.size
                val pl = BcApi.get(context, palletSuggestedBinPath(kids.rows.first().optString("no")))
                suggestedBin = if (pl.ok) BcApi.parseValueArray(pl.body).firstOrNull()?.optString("binCode").orEmpty() else ""
                if (binScan.isBlank() && suggestedBin.isNotBlank()) binScan = suggestedBin
                status = "$no paletinde $boxCount kutu var." + if (suggestedBin.isNotBlank()) " Önerilen raf: $suggestedBin" else ""
            } finally {
                busy = false
            }
        }
    }

    fun run() {
        if (busy || done) return
        val bin = scannedCode(binScan)
        if (pallet.isEmpty()) { status = "HATA: Önce palet LP etiketini okutun."; return }
        if (bin.isEmpty()) { status = "HATA: Hedef rafı okutun."; return }
        busy = true
        scope.launch {
            try {
                // Kitoko/BADE ailesinde kullanıcı terminal PIN oturumundan gelir; oturum yoksa boş döner.
                val userId = BcApi.currentUserId(context).trim()
                if (userId.isBlank()) { status = "HATA: Kullanıcı kimliği doğrulanamadı. Yeniden giriş yapın."; return@launch }
                status = "$boxCount kutu $bin rafına yerleştiriliyor..."
                // Stok kaydı: belirsiz yanıttan sonra otomatik yeniden deneme yok.
                val r = BcApi.boundActionLongRunning(context, "licensePlates", pallet, "moveToBin", palletMoveBody(bin, userId))
                if (r.ok) { done = true; status = "TAMAM: $pallet paleti ve $boxCount kutu $bin rafına yerleştirildi." }
                else status = QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
            } finally {
                busy = false
            }
        }
    }

    LaunchedEffect(Unit) { if (initialPallet.isNotBlank()) checkPallet() }

    SheetScaffold(onDismiss = { if (!busy) onDismiss() }, contentPadding = PaddingValues(20.dp)) {
        Text("Palet Yerleştir", fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("Paletin üzerindeki tüm kutuların yerleştirmeleri tek seferde kaydedilir.",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(10.dp))
        // ScanField: cihazın tetiğiyle okutulan barkod yalnız bu alanlara düşer.
        com.dynops.bcwms.scanner.ScanField("Palet LP etiketini okutun", palletScan,
            { palletScan = it.take(80); if (pallet.isNotEmpty() && scannedCode(it) != pallet) pallet = "" },
            onScanned = { palletScan = it.take(80); pallet = ""; checkPallet() },
            enabled = !busy && !done, focusRequester = palletFocus, autoFocus = initialPallet.isBlank(),
            modifier = Modifier.fillMaxWidth())
        if (pallet.isEmpty()) TextButton(onClick = { checkPallet() }, enabled = !busy && palletScan.isNotBlank()) { Text("Paleti Kontrol Et") }
        if (pallet.isNotEmpty()) {
            com.dynops.bcwms.scanner.ScanField("Hedef rafı okutun", binScan, { binScan = it.take(80) },
                onScanned = { binScan = scannedCode(it) },
                enabled = !busy && !done, focusRequester = binFocus, autoFocus = true, modifier = Modifier.fillMaxWidth())
        }
        StatusText(status)
        Spacer(Modifier.height(8.dp))
        if (!done && pallet.isNotEmpty()) Button(onClick = { run() }, enabled = !busy, modifier = Modifier.fillMaxWidth().height(48.dp)) {
            Text("Paleti Yerleştir")
        }
        TextButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(if (done) "Kapat" else "Vazgeç") }
    }
}
