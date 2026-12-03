package com.dynops.bcwms.feature

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.TenantFeature
import com.dynops.bcwms.hasFeature
import com.dynops.bcwms.ui.*
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.DateTimeFormatter

private fun outQty(value: Double, unit: String): String = receiptLabelQtyText(value, unit)

/**
 * "Üretim Çıktısı" ekranı (DKC'den; Element 4'e 3 Ara 2026'da eklendi): açık üretim
 * emirleri, ne üretilecekti / ne kadarı çıktı. Emre dokununca çıktı bildirilir, çıkan
 * lotlar listelenir, üretim etiketi basılır ve çıktı LP'ye konur.
 *
 * Oturum Element 4'ün PIN'li terminal oturumudur (TerminalSession); terminal kodu BC'ye
 * "Terminale Gönder" süzgeci olarak gider.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ProductionOutputModule() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var search by remember { mutableStateOf("") }
    var finished by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<JSONObject?>(null) }

    fun load() {
        if (loading) return
        loading = true
        scope.launch {
            try {
                status = "Üretim emirleri yükleniyor..."
                val state = if (finished) "Finished" else "Released"
                val base = "productionOrderLines?\$orderby=prodOrderNo desc,lineNo&\$filter=status eq '$state'"
                // Terminal kodu BC'ye bildirilir; BC emirleri yalnız üretim terminallerine verir.
                // Süzgeç alanını tanımayan eski BC 400 döner, o zaman süzgeçsiz sorguya dönülür.
                val terminal = TerminalSession.code(context)
                val filtered = productionOrderLinesPath(base, terminal, finished)
                var page = BcApi.getAllPages(context, filtered)
                if (filtered != base && page.error?.httpCode == 400 && page.rows.isEmpty()) page = BcApi.getAllPages(context, base)
                var notProductionTerminal = false
                if (!finished && page.complete && page.rows.isEmpty() && terminal.isNotBlank()) {
                    val t = BcApi.get(context, "wmsTerminals?\$filter=code eq '${terminal.replace("'", "''")}'")
                    if (t.ok) notProductionTerminal = productionTerminalBlocked(BcApi.parseValueArray(t.body).firstOrNull())
                }
                rows = page.rows
                status = productionOutputListStatus(rows, page.complete, page.error?.httpCode, page.error?.body.orEmpty(), finished, notProductionTerminal)
            } finally {
                loading = false
            }
        }
    }
    LaunchedEffect(finished) { load() }

    val sel = selected
    if (sel != null) {
        ProductionOutputDetail(line = sel, onBack = { selected = null; load() })
        return
    }

    val visible = rows.filter(::sentToTerminal)
    val shown = visible.filter { productionOutputMatches(it, search) }
    // Aranan numara var ama emir gönderilmemiş: "bulunamadı" demek yanıltır.
    val notSent = shown.isEmpty() && search.isNotBlank() && rows.any { !sentToTerminal(it) && productionOutputMatches(it, search) }
    val allRows by rememberUpdatedState(rows)
    LaunchedEffect(Unit) {
        com.dynops.bcwms.scanner.ScanBus.events.collect { event ->
            val r = com.dynops.bcwms.scanner.BarcodeIntentResolver.resolve(event.raw)
            val hits = scannedProductionLines(allRows, listOfNotNull(event.raw, r.value, r.itemNo))
            val open = hits.filter(::sentToTerminal)
            when {
                open.size == 1 -> selected = open.first()
                open.isNotEmpty() -> search = (r.itemNo ?: r.value).trim()
                hits.isNotEmpty() -> status = "HATA: $NOT_SENT_TO_TERMINAL ${hits.first().optString("prodOrderNo")}"
                else -> status = "HATA: Okutulan numaraya ait üretim emri bulunamadı: ${event.raw.trim()}"
            }
        }
    }
    ScrollAwayColumn(Modifier.fillMaxSize().padding(12.dp)) { fullScreenList ->
        Row(verticalAlignment = Alignment.CenterVertically) {
            FilterChip(enabled = !loading, selected = !finished, onClick = { finished = false }, label = { Text("Açık emirler", fontSize = 12.sp) })
            Spacer(Modifier.width(6.dp))
            FilterChip(enabled = !loading, selected = finished, onClick = { finished = true }, label = { Text("Bitenler", fontSize = 12.sp) })
            Spacer(Modifier.weight(1f))
            TextButton(onClick = { load() }, enabled = !loading) { Text(if (loading) "…" else "Yenile") }
        }
        OutlinedTextField(
            value = search,
            onValueChange = { search = it },
            label = { Text("Emir no ya da ürün ara") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(4.dp))
        StatusText(status)
        Spacer(Modifier.height(6.dp))
        LazyColumn(fullScreenList, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(shown, key = { "${it.optString("prodOrderNo")}:${it.optInt("lineNo")}" }) { line ->
                ProductionOutputCard(line) { selected = line }
            }
            if (shown.isEmpty() && !loading && rows.isNotEmpty()) item {
                EmptyState(
                    if (notSent) NOT_SENT_TO_TERMINAL
                    else if (visible.isEmpty()) "Terminale gönderilmiş üretim emri yok."
                    else "Aramaya uyan üretim emri yok."
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ProductionOutputCard(line: JSONObject, onOpen: (() -> Unit)?) {
    val unit = line.optString("unitOfMeasureCode")
    val planned = line.optDouble("quantity", 0.0)
    val done = line.optDouble("finishedQuantity", 0.0)
    val left = line.optDouble("remainingQuantity", 0.0)
    val pct = productionOutputPercent(planned, done)
    val palette = bcwmsStatus()
    val content: @Composable ColumnScope.() -> Unit = {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(line.optString("prodOrderNo"), fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                Text("%$pct", fontWeight = FontWeight.Bold, fontSize = 15.sp, color = if (pct >= 100) palette.success else MaterialTheme.colorScheme.primary)
            }
            Text(line.optString("itemNo"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            val desc = line.optString("description")
            if (desc.isNotBlank() && desc != line.optString("itemNo")) Text(desc, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
            Spacer(Modifier.height(8.dp))
            LinearProgressIndicator(
                progress = { (pct.coerceIn(0, 100)) / 100f },
                modifier = Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)),
                color = if (pct >= 100) palette.success else MaterialTheme.colorScheme.primary,
            )
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxWidth()) {
                ProductionFigure("Üretilecek", outQty(planned, unit), Modifier.weight(1f))
                ProductionFigure("Çıkan", outQty(done, unit), Modifier.weight(1f), strong = true)
                ProductionFigure("Kalan", outQty(left.coerceAtLeast(0.0), unit), Modifier.weight(1f))
            }
        }
    }
    if (onOpen != null) Card(onClick = onOpen, modifier = Modifier.fillMaxWidth(), content = content)
    else Card(modifier = Modifier.fillMaxWidth(), content = content)
}

@Composable
private fun ProductionFigure(label: String, value: String, modifier: Modifier, strong: Boolean = false) {
    Column(modifier) {
        Text(label, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontSize = if (strong) 16.sp else 14.sp, fontWeight = if (strong) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
    }
}

/** Bir üretim emri satırı: çıktı bildirimi, çıkan lotlar, etiket ve LP. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ProductionOutputDetail(line: JSONObject, onBack: () -> Unit) {
    androidx.activity.compose.BackHandler { onBack() }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val orderNo = line.optString("prodOrderNo")
    val lineNo = line.optInt("lineNo")
    var current by remember(orderNo, lineNo) { mutableStateOf(line) }
    var lots by remember(orderNo, lineNo) { mutableStateOf<List<OutputLot>>(emptyList()) }
    var status by remember(orderNo, lineNo) { mutableStateOf("") }
    var loading by remember(orderNo, lineNo) { mutableStateOf(false) }
    var labelFor by remember(orderNo, lineNo) { mutableStateOf<OutputLot?>(null) }
    var lpFor by remember(orderNo, lineNo) { mutableStateOf<OutputLot?>(null) }
    var palletOpen by remember(orderNo, lineNo) { mutableStateOf(false) }
    // Çıktı onaylanınca etiket açılır; etiket kapanınca yeni çıktı penceresi.
    var continueOutput by remember(orderNo, lineNo) { mutableStateOf(false) }
    var showReport by remember(orderNo, lineNo) { mutableStateOf(false) }
    // Kutu → palet Element 4'te kapalı (karar verilmedi); DKC'de açık.
    val boxPallet = remember { hasFeature(TenantFeature.OutputBoxPallet) }

    // Element 4: emrin kalanı bittiyse etiket/LP kapanınca yeni çıktı penceresi yeniden açılmaz.
    fun moreToReport(): Boolean = current.optDouble("remainingQuantity", 0.0) > 0.00001

    // Açık etiket penceresine dokunmaz: çıktı kaydı bu yenilemeyi ve etiketi aynı anda başlatır.
    fun load() {
        if (loading) return
        loading = true
        scope.launch {
            try {
                status = "Çıktılar yükleniyor..."
                lots = emptyList()
                val safe = orderNo.replace("'", "''")
                val fresh = BcApi.get(context, "productionOrderLines?\$filter=prodOrderNo eq '$safe' and lineNo eq $lineNo&\$top=1")
                if (fresh.ok) BcApi.parseValueArray(fresh.body).firstOrNull()?.let { current = it }
                val page = BcApi.getAllPages(
                    context,
                    productionOutputEntriesPath(orderNo, lineNo, current.optString("itemNo")),
                )
                lots = if (page.complete) productionOutputBatches(page.rows) else emptyList()
                status = productionOutputEntriesStatus(lots.size, page.complete, page.error?.httpCode, page.error?.body.orEmpty())
            } finally {
                loading = false
            }
        }
    }
    LaunchedEffect(orderNo, lineNo) { load() }

    val released = current.optString("status").equals("Released", true)
    // Emir açıkken BC'den geri alınmışsa yeni çıktı başlamaz; yarım bildirim yine sonuçlandırılabilir.
    val blockedReason: String? = if (sentToTerminal(current)) null else NOT_SENT_TO_TERMINAL
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(12.dp)) {
            TextButton(onClick = onBack) { Text("‹ Üretim Emirleri") }
            ProductionOutputCard(current, onOpen = null)
            Spacer(Modifier.height(6.dp))
            StatusText(status)
            Spacer(Modifier.height(6.dp))
            if (boxPallet && lots.isNotEmpty() && released) {
                // Bu emrin bütün kutu LP'leri tek dokunuşla palete.
                FilledTonalButton(onClick = { palletOpen = true }, enabled = !loading, modifier = Modifier.fillMaxWidth().height(48.dp)) {
                    Text("Tüm LP'leri Palete Koy", fontWeight = FontWeight.Bold)
                }
                Spacer(Modifier.height(8.dp))
            }
            if (lots.isNotEmpty()) Text("Çıktılar", fontWeight = FontWeight.Bold, fontSize = 14.sp)
            Spacer(Modifier.height(4.dp))
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                lots.forEach { lot ->
                    Card(onClick = { if (!loading && lot.unit.isNotBlank()) labelFor = lot }, modifier = Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(lot.lotNo.ifBlank { "Lotsuz" }, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                Text(
                                    listOf(outQty(lot.quantity, lot.unit), productionDateText(lot.lastDate))
                                        .filter { it.isNotBlank() }.joinToString(" · "),
                                    fontSize = 13.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            OutlinedButton(onClick = { lpFor = lot }, enabled = !loading && lot.unit.isNotBlank() && lot.quantity > 0.0) { Text("LP") }
                            Spacer(Modifier.width(6.dp))
                            FilledTonalButton(onClick = { labelFor = lot }, enabled = !loading && lot.unit.isNotBlank()) { WmsActionLabel(WmsGlyph.LABEL, "Etiket") }
                        }
                    }
                }
            }
        }
        BottomActionBar {
            OutlinedButton(onClick = { load() }, enabled = !loading, modifier = Modifier.weight(1f).height(46.dp)) {
                WmsActionLabel(WmsGlyph.ENTRIES, "Yenile")
            }
            Button(onClick = { showReport = true }, enabled = !loading, modifier = Modifier.weight(1.6f).height(46.dp)) {
                Text(if (released) "Çıktı Bildir" else "Bildirim Sonucu")
            }
        }
    }

    if (showReport) ProductionPostingSheet(
        line = current,
        onDismiss = { showReport = false; load() },
        onPosted = { load() },
        onPrint = { lot -> showReport = false; continueOutput = true; labelFor = lot },
        onLp = { lot -> showReport = false; lpFor = lot },
        knownLot = lots.maxByOrNull { it.lastDate }?.lotNo.orEmpty(),
        newOutputBlockedReason = blockedReason,
    )

    lpFor?.let { lot ->
        OutputLpSheet(
            itemNo = current.optString("itemNo"),
            lotNo = lot.lotNo,
            quantity = lot.quantity,
            unit = lot.unit,
            locationCode = current.optString("locationCode"),
            outputBin = current.optString("binCode"),
            onDismiss = { lpFor = null; load(); if (continueOutput) { continueOutput = false; showReport = moreToReport() } },
        )
    }

    if (palletOpen) OutputPalletSheet(orderNo = orderNo, lineNo = lineNo, selectAll = true, onDismiss = { palletOpen = false; load() })

    labelFor?.let { lot ->
        ProductionLabelSheet(
            orderNo = orderNo,
            itemNo = current.optString("itemNo"),
            description = current.optString("description"),
            lot = lot,
            onDismiss = { labelFor = null; if (continueOutput) { continueOutput = false; showReport = moreToReport() } },
            onLp = { labelFor = null; lpFor = lot },
            autoClose = continueOutput,
            moreToReport = moreToReport(),
        )
    }
}

/**
 * Üretim etiketi: etiketteki miktar ve adet operatörden. Varsayılan miktar çıktının
 * net miktarıdır; ürün palet/bobin başına etiketlenecekse operatör düşürür.
 * Hiçbir şey kendiliğinden yeniden gönderilmez: yanıtı kaybolan iş basılmış olabilir.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ProductionLabelSheet(
    orderNo: String,
    itemNo: String,
    description: String,
    lot: OutputLot,
    onDismiss: () -> Unit,
    /** Çıktıyı LP'ye koyup o LP'nin etiketini bas. */
    onLp: (() -> Unit)? = null,
    /** Çıktı akışında: etiket başarıyla gidince pencere kendiliğinden kapanır. */
    autoClose: Boolean = false,
    /** Emirde bildirilecek miktar kaldı mı; kalmadıysa "yeni çıktı" önerilmez. */
    moreToReport: Boolean = true,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val unit = lot.unit
    val lotNo = lot.lotNo
    var qtyText by remember(lot) {
        mutableStateOf(if (lot.quantity > 0.0) java.math.BigDecimal.valueOf(lot.quantity).stripTrailingZeros().toPlainString() else "")
    }
    var copies by remember(lot) { mutableIntStateOf(1) }
    var busy by remember { mutableStateOf(false) }
    var attempted by remember(lot) { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    val printer = getDefaultPrinter(context)
    val qty = qtyText.toDoubleOrNull()?.takeIf { it.isFinite() } ?: 0.0

    SheetScaffold(onDismiss = { if (!busy) onDismiss() }, contentPadding = PaddingValues(20.dp)) {
        Text("Üretim etiketi", style = MaterialTheme.typography.titleLarge)
        Text(
            "$orderNo · $itemNo" + if (description.isNotBlank() && description != itemNo) "\n$description" else "",
            fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text("Etiket yazıcısı: ${printer.ifBlank { "seçilmedi" }}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(10.dp))
        StatusText(status)
        OutlinedTextField(
            value = lotNo,
            onValueChange = {},
            readOnly = true,
            label = { Text("Lot No") },
            singleLine = true,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = qtyText,
            onValueChange = { qtyText = normalizeQtyInput(it) },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
            label = { Text("Etiketteki miktar${if (unit.isNotBlank()) " ($unit)" else ""}") },
            singleLine = true,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(10.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Etiket adedi", modifier = Modifier.weight(1f), fontSize = 15.sp)
            OutlinedButton(
                onClick = { copies = (copies - 1).coerceAtLeast(1) },
                enabled = !busy && copies > 1,
                modifier = Modifier.size(46.dp),
                contentPadding = PaddingValues(0.dp),
            ) { Text("−", fontSize = 20.sp) }
            Text("$copies", fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.width(48.dp), textAlign = TextAlign.Center)
            OutlinedButton(
                onClick = { copies = (copies + 1).coerceAtMost(RECEIPT_LABEL_COPIES_MAX) },
                enabled = !busy && copies < RECEIPT_LABEL_COPIES_MAX,
                modifier = Modifier.size(46.dp),
                contentPadding = PaddingValues(0.dp),
            ) { Text("+", fontSize = 20.sp) }
        }
        Spacer(Modifier.height(14.dp))
        Button(
            enabled = !busy && !attempted && qty > 0.0 && itemNo.isNotBlank() && unit.isNotBlank(),
            modifier = Modifier.fillMaxWidth().height(52.dp),
            onClick = {
                if (printer.isBlank()) {
                    status = "HATA: Etiket yazıcısı seçilmedi. Yazıcılar ekranından etiket yazıcısını seçin."
                    return@Button
                }
                busy = true
                attempted = true
                scope.launch {
                    try {
                        val date = LocalDate.now().format(DateTimeFormatter.ofPattern("dd.MM.yyyy"))
                        val batches = receiptLabelBatches(productionLabelRows(itemNo, description, lotNo, qty, unit, copies))
                        var sent = 0
                        var failure = ""
                        var notAvailable = false
                        for ((i, batch) in batches.withIndex()) {
                            status = "Etiketler gönderiliyor: ${i + 1}/${batches.size}"
                            val body = JSONObject()
                                .put("rowsJson", withOutputEntry(receiptLabelRowsJson(batch, orderNo, date), lot.entryNo))
                                .put("printerId", printer)
                                .toString()
                            val r = BcApi.boundAction(context, "items", itemNo, "printProductionLabels", body)
                            if (!r.ok) {
                                notAvailable = sent == 0 && productionBackendMissing(r.httpCode, r.body)
                                failure = QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                                break
                            }
                            sent += batch.sumOf { it.copies }
                        }
                        status = when {
                            failure.isEmpty() -> "TAMAM: $sent etiket $printer yazıcısına gönderildi."
                            // Eski BC'de üretim etiketi yok: hiçbir şey basılmadı.
                            notAvailable -> "HATA: Üretim etiketi bu ortamda henüz kullanılamıyor. Sistem yöneticinize bildirin."
                            sent > 0 -> "UYARI: $copies etiketin $sent adedi gönderildi, kalanı gönderilemedi: $failure Çıktıları kontrol etmeden tekrar basmayın."
                            else -> "HATA: Yazdırma sonucu doğrulanamadı: $failure Tekrar göndermeden önce yazıcıyı kontrol edin."
                        }
                        if (failure.isEmpty() && autoClose) {
                            busy = false
                            kotlinx.coroutines.delay(900)
                            onDismiss()
                        }
                    } finally {
                        busy = false
                    }
                }
            },
        ) { Text(if (attempted) "Yazdırma isteği tamamlandı" else "Etiketi Yazdır ($copies)", fontWeight = FontWeight.Bold) }
        if (attempted && !busy && !autoClose) Text("Yeniden etiket basmak için bu pencereyi kapatıp çıktıyı tekrar seçin.", fontSize = 12.sp)
        if (onLp != null) OutlinedButton(onClick = onLp, enabled = !busy, modifier = Modifier.fillMaxWidth().height(48.dp)) {
            Text("LP'ye koy ve LP etiketi bas")
        }
        TextButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
            Text(if (autoClose && moreToReport) "Etiketsiz devam — yeni çıktı" else if (autoClose) "Etiketsiz devam" else "Kapat")
        }
        Spacer(Modifier.height(12.dp))
    }
}
