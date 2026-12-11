package com.dynops.bcwms.feature

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.TenantFeature
import com.dynops.bcwms.hasFeature
import com.dynops.bcwms.scanner.BarcodeIntentResolver
import com.dynops.bcwms.scanner.BarcodeKind
import com.dynops.bcwms.scanner.ScanField
import com.dynops.bcwms.ui.*
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import org.json.JSONObject

internal fun resolvedActiveReceiptLp(
    serverLpNo: String,
    serverLpOpen: Boolean,
    successfulStartLp: String? = null,
): String? = serverLpNo.trim().takeIf { serverLpOpen && it.isNotBlank() }
    ?: successfulStartLp?.trim()?.takeIf { it.isNotBlank() }

/**
 * Bu oturumda miktarı girilmiş ama LP'ye bağlanmamış satırlar. Palet LP dağıtımı
 * olan satırlar kendi paletlerini taşır. BC'nin önceden doldurduğu, operatörün
 * dokunmadığı satırlar sayılmaz.
 */
internal fun receiptLinesAwaitingLp(lines: List<JSONObject>, touched: Set<Int>): List<Int> = lines
    .filter { it.optInt("lineNo") in touched }
    .filter { it.optDouble("qtyToReceive", 0.0) > 0.0 }
    .filter { it.optString("licensePlateNo").isBlank() && it.optInt("bulkLpCount", 0) == 0 }
    .map { it.optInt("lineNo") }

internal fun receiptAttachLinesBody(lpNo: String, lineNos: List<Int>): String =
    JSONObject().apply {
        put("lpNo", lpNo)
        put("lineNosJson", org.json.JSONArray(lineNos).toString())
    }.toString()

/**
 * Element4 (26 Kas 2026): bölüm kullanıcıları (Hırdavat Depo, Sac-Lazer…) ortak çalışır;
 * mal kabul listesi "Tümü" ile açılır, yoksa başkasına atanmış belge ve tedarikçisi görünmez.
 */
internal fun receiptListShowsAllByDefault(flavor: String): Boolean = flavor.equals("kitoko", ignoreCase = true)

/** Belge kartında tedarikçi ve sipariş: "Tedarikçi: ÖZ METAL · Sipariş: 106007". */
internal fun receiptVendorLine(vendorName: String, sourceNo: String): String {
    val vendor = vendorName.trim()
    val order = sourceNo.trim()
    return listOf(if (vendor.isNotEmpty()) "Tedarikçi: $vendor" else "", if (order.isNotEmpty()) "Sipariş: $order" else "")
        .filter { it.isNotEmpty() }.joinToString(" · ").ifEmpty { "Tedarikçi: -" }
}

/** "LP Kapat": etiket nakilden sonra basılır; taslak palette henüz ürün yoktur. */
internal fun receiptStopLpBody(lpNo: String): String =
    JSONObject().apply { put("lpNo", lpNo); put("printLabel", false) }.toString()

internal fun receiptLpClosedStatus(lpNo: String): String =
    "TAMAM: $lpNo paleti kapatıldı. Sonraki palet için Palet Başlat'a, bitince Kaydet'e basın."

internal fun restoredBulkReceiptLineNos(lines: List<JSONObject>): Set<Int> = lines
    .asSequence()
    .filter {
        it.optString("licensePlateNo").isNotBlank() || it.optInt("bulkLpCount", 0) > 0
    }
    .filter { it.optDouble("qtyToReceive", 0.0) > 0.0 }
    .map { it.optInt("lineNo") }
    .filter { it > 0 }
    .toSet()

internal fun bulkReceiptKeepsSingleLedgerEntrySupported(lines: List<JSONObject>): Boolean =
    lines.isNotEmpty() && lines.all { it.has("bulkLpCount") }

// ============================================================
// DKC mal kabulü (Element 4, 11 Ara 2026): hasFeature(TenantFeature.DkcReceiving)
// ============================================================

/**
 * Belge değiştirilebilir mi. DKC mal kabulünde sahiplik kilidi yoktur: belge yüklendiyse
 * herkes çalışır. Diğerlerinde (BADE) yalnız belgeye atanmış kullanıcı.
 */
internal fun canMutateReceipt(
    dkcReceiving: Boolean,
    headerLoaded: Boolean,
    linesComplete: Boolean,
    assignedUserId: String,
    localUserId: String,
): Boolean = headerLoaded && linesComplete &&
    (dkcReceiving || canMutateAssignedDocument(assignedUserId, localUserId))

/** Belge listesindeki kartlar için: belge no → ürünler ("KLC-8 · Kilit cıvatası"), ürün başına bir satır. */
internal fun receiptProductPreviews(lines: List<JSONObject>): Map<String, List<String>> = lines
    .asSequence()
    .filter { it.optString("no").isNotBlank() && it.optString("itemNo").isNotBlank() }
    .groupBy { it.optString("no") }
    .mapValues { (_, receiptLines) ->
        receiptLines.distinctBy { it.optString("itemNo") }.map { line ->
            val description = line.optString("description").trim()
            if (description.isBlank()) line.optString("itemNo")
            else "${line.optString("itemNo")} · $description"
        }
    }

/** Bu kayıtta LP var mı: ürün etiketlerinden sonra LP etiketleri ekranı açılsın mı. */
internal fun receiptPostInvolvesLp(postLines: List<JSONObject>, headerLpNo: String?, activeLp: String?): Boolean =
    !activeLp.isNullOrBlank() ||
        headerLpNo.orEmpty().trim().let { it.isNotEmpty() && it != "null" } ||
        postLines.any {
            it.optString("licensePlateNo").isNotBlank() || it.optInt("bulkLpCount", 0) > 0 || receiptLpPlan(it).isNotEmpty()
        }

/**
 * Kayıt isteğinin yanıtı kayboldu (zaman aşımı): BC'de kayıt olmuş mu. Kayıttan önceki ve
 * sonraki satırlar karşılaştırılır; herhangi bir satırın alınan miktarı arttıysa kayıt olmuştur.
 * (Tamamen kaydedilen belge silinir; o durum çağıranda 404 ile anlaşılır.)
 */
internal fun receiptQtyReceivedIncreased(before: List<JSONObject>, after: List<JSONObject>): Boolean {
    val beforeByLine = before.associateBy { it.optInt("lineNo") }
    return after.any { line ->
        val previous = beforeByLine[line.optInt("lineNo")] ?: return@any false
        line.optDouble("qtyReceived", 0.0) > previous.optDouble("qtyReceived", 0.0) + 0.00001
    }
}

/**
 * Kayıt isteğinin yanıtı gelmedi ve BC'de kayıt da (henüz) görünmüyor: BC hâlâ çalışıyor
 * olabilir. Operatör alınan miktarları görmeden tekrar kaydetmemeli.
 */
internal fun receiptPostUnverifiedStatus(): String =
    "UYARI: Business Central yanıt vermedi; mal kabulün kaydedildiği doğrulanamadı. " +
        "Birkaç dakika sonra belgeyi yenileyip alınan miktarları kontrol edin; kontrol etmeden tekrar kaydetmeyin."

/** Okutulan/yazılan LP numarası: boşluksuz, büyük harf; "00" + SSCC (20 hane) → SSCC. */
internal fun normalizedReceiptLpNo(raw: String): String {
    val value = raw.trim().uppercase(java.util.Locale.ROOT).filterNot { it.isWhitespace() }
    return if (value.length == 20 && value.startsWith("00") && value.all { it.isDigit() }) value.drop(2) else value
}

/** BC LP numarası Code[20]; filtre karakterleri (' * ? | & ..) kabul edilmez. Geçerliyse null. */
internal fun receiptLpNoError(lpNo: String): String? = when {
    lpNo.isEmpty() -> null
    lpNo.length > 20 -> "LP numarası en fazla 20 karakter olabilir."
    !lpNo.all { it in 'A'..'Z' || it in '0'..'9' || it in "-_./" } -> "LP numarası yalnız harf (A-Z), rakam ve - _ . / içerebilir."
    else -> null
}

internal fun receiptStartLpWithNoBody(lpNo: String, templateCode: String): String =
    JSONObject().apply { put("lpNo", lpNo); put("lpTemplateCode", templateCode) }.toString()

/** BC paketinde receipts.startLPWithNo yok (Element 4'te 1.14.4.15 ve öncesi). */
internal fun receiptStartLpWithNoMissing(httpCode: Int, body: String): Boolean =
    (httpCode == 404 || httpCode == 400 || httpCode == 405 || httpCode == 501) && listOf(
        "startLPWithNo", "BadRequest_MethodNotAllowed", "No HTTP resource",
        "Resource not found for the segment", "BadRequest_ResourceNotFound",
    ).any { body.contains(it, ignoreCase = true) }

/**
 * DKC mal kabul listesi kartı: belgenin ürünleri kartta görünür (operatör belgeyi açmadan tanır).
 * Element 4 kartındaki tedarikçi/sipariş satırı ve ilerleme çubuğu korunur; atanan kullanıcı yoktur.
 */
@Composable
private fun DkcReceiptCard(receipt: JSONObject, products: List<String>, previewLoaded: Boolean, onClick: () -> Unit) {
    Card(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
            Text(receipt.optString("no"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1)
            Spacer(Modifier.height(4.dp))
            Text(
                receiptVendorLine(receipt.optString("vendorSourceName"), receipt.optString("sourceNo")) +
                    "\nLokasyon: ${firstValue(receipt, "locationCode")}",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(6.dp))
            Text("Ürünler", fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
            when {
                products.isNotEmpty() -> {
                    products.take(3).forEach { Text(it, fontSize = 12.sp, maxLines = 1) }
                    if (products.size > 3) Text("+${products.size - 3} ürün daha", fontSize = 12.sp)
                }
                !previewLoaded -> Text("Yükleniyor...", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                else -> Text("Ürün önizlemesi yok", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            val percent = receipt.optInt("percentComplete")
            if (percent > 0) {
                Spacer(Modifier.height(9.dp))
                LinearProgressIndicator(
                    progress = { percent.coerceIn(0, 100) / 100f },
                    modifier = Modifier.fillMaxWidth().height(4.dp),
                )
            }
        }
    }
}

/**
 * "Palet Başlat" (DKC mal kabulü): hazır LP etiketi okutulur ya da numarası yazılır; bu numarada
 * LP yoksa BC o numarayla açar. Boş bırakılırsa numarayı BC verir (eski davranış). Raf sorulmaz.
 */
@Composable
private fun ReceiptLpStartDialog(initialLpNo: String, onDismiss: () -> Unit, onStart: (lpNo: String) -> Unit) {
    var input by remember { mutableStateOf(initialLpNo) }
    val lpNo = normalizedReceiptLpNo(input)
    val error = receiptLpNoError(lpNo)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Palet Başlat", fontWeight = FontWeight.Bold) },
        text = {
            Column {
                Text(
                    "Hazır LP etiketiniz varsa okutun ya da numarasını yazın. Bu numarada LP yoksa oluşturulur. " +
                        "Boş bırakırsanız sistem yeni numara verir.",
                    fontSize = 13.sp,
                )
                Spacer(Modifier.height(10.dp))
                ScanField(
                    "LP No. (isteğe bağlı)", input, { input = it },
                    modifier = Modifier.fillMaxWidth(),
                    autoFocus = true,
                    onScanned = { raw -> input = normalizedReceiptLpNo(BarcodeIntentResolver.resolve(raw).value.ifBlank { raw }) },
                    okButton = false,
                    onClear = { input = "" },
                )
                if (error != null) {
                    Spacer(Modifier.height(6.dp))
                    Text(error, fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                }
            }
        },
        confirmButton = {
            Button(onClick = { onStart(lpNo) }, enabled = error == null) {
                Text(if (lpNo.isEmpty()) "Yeni Numarayla Başlat" else "$lpNo ile Başlat", fontWeight = FontWeight.Bold, maxLines = 1)
            }
        },
        dismissButton = { OutlinedButton(onClick = onDismiss) { Text("Vazgeç") } },
    )
}

/**
 * Mal Kabul (Receiving).
 *
 * Tek bir ana ekran, 2 sekme:
 *  - "Whse Receipt": yönetilen lokasyon (BLUE/SILVER) için varolan Warehouse Receipt belgeleri
 *  - "Purchase Order": yönetilmeyen veya bypass senaryosunda Whse Receipt olmadan PO satırı doğrudan mal kabul
 *
 * Her ikisinde de qty/LP/bin set + post akışı tek dokunuşla biter.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReceivingModule() {
    var tab by remember { mutableStateOf(0) }
    val tabs = listOf(
        WmsGlyph.RECEIVING to "Ambar Mal Kabul",
        WmsGlyph.PICKING to "Satın Alma Siparişi",
    )

    Column(Modifier.fillMaxSize()) {
        TabRow(selectedTabIndex = tab) {
            tabs.forEachIndexed { i, item ->
                Tab(selected = tab == i, onClick = { tab = i }, text = { WmsTabLabel(item.first, item.second) })
            }
        }
        when (tab) {
            0 -> WhseReceiptTab()
            1 -> PurchaseOrderTab()
        }
    }
}

// ============================================================
// Tab 1: Warehouse Receipt (orijinal akış)
// ============================================================

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun WhseReceiptTab() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var selected by remember { mutableStateOf<String?>(null) }
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var search by remember { mutableStateOf("") }
    // DKC mal kabulü: liste hep tüm açık belgeler ("Bana atanan / Tümü" yok), kartta ürünler.
    val dkc = remember { hasFeature(TenantFeature.DkcReceiving) }
    var productPreviews by remember { mutableStateOf<Map<String, List<String>>>(emptyMap()) }
    var previewLoaded by remember { mutableStateOf(false) }
    var showAll by remember { mutableStateOf(dkc || receiptListShowsAllByDefault(com.dynops.bcwms.BuildConfig.FLAVOR)) }

    fun load() {
        scope.launch {
            loading = true; status = "Yükleniyor..."
            productPreviews = emptyMap()
            previewLoaded = false
            val allReceipts = dkc || showAll
            val myUser = if (allReceipts) "" else BcApi.currentUserId(context)
            if (!canLoadAssignedOnlyList(allReceipts, myUser)) {
                rows = emptyList(); loading = false
                status = "HATA: Depo kullanıcısı doğrulanamadı. Yeniden giriş yapın."
                return@launch
            }
            // Arama yalnız belge no'ya değil, SATIRLARDAKİ ürün no'ya da bakar:
            // "1002" yazınca 1002'yi içeren belgeler de listede kalır. Belgeler
            // aramasız çekilir, eşleşme istemcide birleştirilir.
            val filter = com.dynops.bcwms.ui.buildODataFilter(
                com.dynops.bcwms.ui.assignedToMeClause(myUser, enabled = !allReceipts),
            )
            val page = BcApi.getAllPagesWithStandardFallback(context, "receipts?\$top=100&\$orderby=no desc&\$select=no,locationCode,assignedUserId,assignedUserName,sourceNo,vendorSourceName,dueDate,percentComplete$filter")
            val all = if (page.complete) page.rows else emptyList()
            val q = search.trim()
            var itemHit = 0
            rows = if (q.isBlank()) all else {
                val itemDocsSet = com.dynops.bcwms.ui.docsContainingItem(context, "receiptLines", q)
                if (itemDocsSet == null) {
                    rows = emptyList(); loading = false
                    status = "HATA: Ürün-belge eşleşmelerinin tamamı alınamadı. Yenileyin."
                    return@launch
                }
                all.filter {
                    it.optString("no").contains(q, ignoreCase = true) ||
                        firstValue(it, "sourceNo").contains(q, ignoreCase = true) ||
                        it.optString("no") in itemDocsSet
                }.also { filtered -> itemHit = filtered.count { it.optString("no") in itemDocsSet } }
            }
            status = if (!page.complete) "HATA: Mal kabul listesinin tamamı alınamadı. Yenileyin."
                else if (rows.isEmpty()) (if (q.isNotBlank()) "BOŞ: '$q' ile eşleşen belge/ürün yok" else if (allReceipts) "BOŞ: Açık ambar mal kabul belgesi yok" else "BOŞ: Size atanmış mal kabul yok")
                else "TAMAM: ${rows.size} belge" + (if (itemHit > 0) " · 🔎 '$q' ürününü içerenler dahil" else "")
            if (dkc && rows.isNotEmpty()) {
                // Kartlardaki ürünler: yalnız eski paketlerde de bulunan alanlar istenir.
                val linePage = BcApi.getAllPages(
                    context,
                    "receiptLines?\$select=no,itemNo,description",
                    maxPages = 1000,
                )
                if (linePage.complete) {
                    val visibleNos = rows.mapTo(mutableSetOf()) { it.optString("no") }
                    productPreviews = receiptProductPreviews(linePage.rows.filter { it.optString("no") in visibleNos })
                } else {
                    status += " · ürün önizlemesi alınamadı"
                }
                previewLoaded = true
            }
            loading = false
        }
    }
    LaunchedEffect(showAll) { load() }

    var itemDocs by remember { mutableStateOf<Pair<String, Set<String>>?>(null) }
    val sel = selected
    if (sel != null) { ReceiveDocument(no = sel, onBack = { selected = null; load() }); return }

    // Belge listesinde ürün okut → o ürünü içeren belgeleri bul (girme-çıkma yok).
    DocListScanHandler(
        enabled = true,
        linesEndpoint = "receiptLines",
        documentsEndpoint = "receipts",
        acceptDocTypes = setOf("receipt"),
        onDocument = { selected = it },
        onError = { status = it },
    ) { item, docs ->
        when { docs.isEmpty() -> status = "⚠️ '$item' açık belgede yok"; docs.size == 1 -> selected = docs.first(); else -> { itemDocs = item to docs; status = "TAMAM: '$item' → ${docs.size} belge" } }
    }
    val shownRows = itemDocs?.let { f -> rows.filter { it.optString("no") in f.second } } ?: rows

    Column(Modifier.fillMaxSize().padding(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Button(onClick = { load() }, enabled = !loading) { WmsRefreshLabel(loading) }
            Spacer(Modifier.width(12.dp))
            if (!dkc) {
                FilterChip(selected = !showAll, onClick = { showAll = false }, label = { Text("Bana atanan") })
                Spacer(Modifier.width(6.dp))
                FilterChip(selected = showAll, onClick = { showAll = true }, label = { Text("Tümü") })
            }
        }
        Spacer(Modifier.height(8.dp))
        com.dynops.bcwms.ui.DocSearchBar(value = search, onValueChange = { search = it }, onSearch = { load() }, label = "Mal kabul no ile ara")
        Spacer(Modifier.height(4.dp))
        StatusText(status)
        if (itemDocs != null) { ScanFilterChip("${itemDocs!!.first} → ${itemDocs!!.second.size} belge") { itemDocs = null } }
        Spacer(Modifier.height(8.dp))
        LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items(shownRows) { d ->
                if (dkc) DkcReceiptCard(
                    receipt = d,
                    products = productPreviews[d.optString("no")].orEmpty(),
                    previewLoaded = previewLoaded,
                    onClick = { selected = d.optString("no") },
                ) else OperationDocumentCard(
                    title = d.optString("no"),
                    metadata = receiptVendorLine(d.optString("vendorSourceName"), d.optString("sourceNo")) +
                        "\nLokasyon: ${firstValue(d, "locationCode")}  ·  Atanan: ${rawValue(d, "assignedUserName", "assignedUserId").ifBlank { "Atanmamış" }}",
                    progressPercent = d.optInt("percentComplete"),
                    onClick = { selected = d.optString("no") },
                )
            }
            if (rows.isEmpty() && !loading) item { EmptyState(if (dkc || showAll) "Açık ambar mal kabul belgesi yok. PO'dan direkt mal kabul için sağdaki sekmeyi kullanın." else "Size atanmış mal kabul yok. Tümünü görmek için \"Tümü\" seçin.") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReceiveDocument(no: String, onBack: () -> Unit) {
    // Donanım Geri tuşu belge ekranından uygulamayı kapatmasın; listeye dönsün.
    androidx.activity.compose.BackHandler { onBack() }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var header by remember { mutableStateOf<JSONObject?>(null) }
    var lines by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var headerLoaded by remember { mutableStateOf(false) }
    var linesComplete by remember { mutableStateOf(false) }
    var myUserId by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var activeLp by remember { mutableStateOf<String?>(null) }
    var attachPrompt by remember { mutableStateOf<Pair<String, List<Int>>?>(null) }
    var bulkLpTarget by remember(no) { mutableStateOf<JSONObject?>(null) }
    var showBulkLinePicker by remember(no) { mutableStateOf(false) }
    // BADE (14 Eki 2026): karma palet — birden çok ürün aynı paletlerde, tek kayıt.
    var showMixedLinePicker by remember(no) { mutableStateOf(false) }
    var mixedLines by remember(no) { mutableStateOf<List<JSONObject>?>(null) }
    var printReceipt by remember(no) { mutableStateOf(false) }
    var skipPrinting by remember(no) { mutableStateOf(false) }
    var showReceiptMte by remember(no) { mutableStateOf(false) }
    var manualLabelPrint by remember(no) { mutableStateOf(false) }
    // Kitoko (22 Eki 2026): MTE yok; kayıttan sonra terminal LP etiketini basar.
    val terminalReceiptLabels = remember { terminalPrintsReceiptLabels() }
    var lotLabelsToo by remember(no) { mutableStateOf(false) }
    var receiptLabelSummary by remember(no) { mutableStateOf("") }
    // DKC mal kabulü (Element 4, 11 Ara 2026): sahiplik kilidi yok; kayıttan sonra ürün etiketi
    // (kaydedilen satırlar listelenir, operatör adetleri seçip basar); LP numarası okutulabilir.
    val dkc = remember { hasFeature(TenantFeature.DkcReceiving) }
    // BC paketinde ürün etiketi / numarayla LP başlatma var mı (Element 4 Production eski paket).
    var capabilities by remember { mutableStateOf(ReceivingCapabilities.UNKNOWN) }
    LaunchedEffect(dkc) { if (dkc) capabilities = ReceivingCapabilityCache.get(context) }
    val productLabelsOffered = dkc && capabilities.offersProductLabels
    var printReceiptLabels by remember(no) { mutableStateOf(dkc) }
    var receiptLabelRowsState by remember(no) { mutableStateOf<List<ReceiptLabelRow>>(emptyList()) }
    var showReceiptLabels by remember(no) { mutableStateOf(false) }
    var mteAfterLabels by remember(no) { mutableStateOf(false) }
    // null = kapalı; dolu = "Palet Başlat" penceresi (okutulan LP numarasıyla ön dolu olabilir).
    var lpStartPrefill by remember(no) { mutableStateOf<String?>(null) }
    val receiptLpLayout = rememberLabelLayoutChoice(LabelLayoutKind.LP)
    val receiptLotLayout = rememberLabelLayoutChoice(LabelLayoutKind.Lot)
    // TOPLU POST: satır onayı (PATCH receiptLines) belgeyi ASLA postlamaz —
    // yalnız "Qty. to Receive"/lot/seri/LP yazar. Post tek bir yerden, alttaki
    // butondan ve özet onayından sonra çalışır.
    var showPostConfirm by remember(no) { mutableStateOf(false) }
    // BADE gibi tenant'larda post, başlıkta plaka + sürücü ister. Sunucu
    // "vehicleInfoRequired" ile söyler; diğer müşterilerde kart hiç görünmez.
    var showVehicle by remember(no) { mutableStateOf(false) }
    // Operatörün bu oturumda onayladığı satırların Line No. kümesi. BC, belge
    // oluşturulurken "Qty. to Receive" alanını kalan miktarla ÖNCEDEN doldurduğu
    // için tek başına miktar alanı "bu satır işlendi" demek değildir; renk kodu
    // ve post aktifliği bu kümeye bakar.
    var touched by remember(no) { mutableStateOf(ReceiptTouchedStore.load(context, no)) }
    // Ekrandan çıkıp dönünce işlenmiş satırlar unutulmasın (cihazda saklanır).
    LaunchedEffect(touched) { ReceiptTouchedStore.save(context, no, touched) }

    var showScan by remember { mutableStateOf(false) }
    var showQty by remember { mutableStateOf(false) }
    var scannedItem by remember { mutableStateOf("") }
    var scannedLine by remember { mutableStateOf<JSONObject?>(null) }
    // "Paletten ekrana": donanım tarayıcı ile okutunca ilgili satırı bul/filtrele.
    var scanFilter by remember { mutableStateOf("") }
    var scanLot by remember { mutableStateOf("") }
    var scanSerial by remember { mutableStateOf("") }
    var scanSupplierLot by remember { mutableStateOf("") }
    var scanExpiryDate by remember { mutableStateOf("") }
    // İade birleştirme: aynı ürün+bin satırlarını tek grupta göster, tek okutmada dağıt.
    var merge by remember { mutableStateOf(false) }
    var groupTarget by remember { mutableStateOf<LineGroup?>(null) }
    // Konfigüre edilebilir kolonlar (WI "Choose Columns").
    var columns by remember { mutableStateOf(ColumnPrefs.get(context, "receipt.v2", GridColumns.receipt)) }
    var showColumns by remember { mutableStateOf(false) }

    fun reload(preserveActiveLp: String? = null) {
        scope.launch {
            busy = true
            header = null; lines = emptyList(); headerLoaded = false; linesComplete = false
            myUserId = BcApi.currentUserId(context).trim()
            val h = BcApi.get(context, "receipts('$no')")
            if (h.httpCode == 404) {
                // Tam kabul sonrası BC açık belgeyi siler; bu bir hata değil,
                // belge tamamlanmıştır. Listeye dön.
                busy = false
                status = "TAMAM: Mal kabul tamamlandı; belge BC'de kapandı."
                ReceiptTouchedStore.clear(context, no)
                onBack()
                return@launch
            }
            header = if (h.ok) runCatching { JSONObject(h.body) }.getOrNull() else null
            headerLoaded = header != null
            // Açık LP sunucudan gelir: uygulama yeniden açılınca/başka terminalde
            // devam edince "LP Başlat" ile ikinci bir LP oluşturulmasın.
            header?.takeIf { it.has("lpOpen") }?.let { hd ->
                activeLp = resolvedActiveReceiptLp(
                    serverLpNo = hd.optString("lpNo"),
                    serverLpOpen = hd.optBoolean("lpOpen"),
                    successfulStartLp = preserveActiveLp,
                )
            }
            val page = BcApi.getAllPages(context, "receiptLines?\$filter=no eq '$no'&\$top=100")
            lines = page.rows
            // Toplu LP dağıtımı belge satırını bölmeden LP kayıtlarını ayrı
            // saklar. Uygulama/terminal yeniden açılsa da sunucuda LP'leri
            // hazırlanmış olan kaynak satırı yeniden onaylanmış kabul et.
            touched = touched + restoredBulkReceiptLineNos(page.rows)
            linesComplete = page.complete
            if (!headerLoaded || !linesComplete) {
                status = "HATA: Belgenin tüm satırları yüklenemedi. Yenileyip tekrar deneyin."
            }
            busy = false
        }
    }
    LaunchedEffect(no) { reload() }

    fun action(name: String, body: String, okMsg: String, onResult: (BcApi.ApiResult) -> Unit = {}) {
        if (!dkc && !canMutateAssignedDocument(header?.optString("assignedUserId").orEmpty(), myUserId)) {
            status = documentOwnershipMessage(header?.optString("assignedUserId").orEmpty(), myUserId)
            return
        }
        scope.launch {
            busy = true; status = "$name..."
            val r = BcApi.boundAction(context, "receipts", no, name, body)
            busy = false
            status = if (r.ok) "TAMAM: $okMsg (HTTP ${r.httpCode})" else "HATA: ${BcApi.errorMessage(r.body)} (HTTP ${r.httpCode})"
            onResult(r)
            if (r.ok) reload()
        }
    }

    /** Hazırlanmış Palet LP / karma palet dağıtımını geri alır (BC cancelLPDistribution). */
    fun cancelDistribution(lineNo: Int) {
        scope.launch {
            busy = true
            status = "Palet dağıtımı geri alınıyor..."
            val r = BcApi.boundAction(
                context, "receipts", no, "cancelLPDistribution",
                JSONObject().apply { put("lineNo", lineNo) }.toString(),
            )
            busy = false
            if (r.ok) {
                val cancelledLines = cancelledDistributionLineNos(BcApi.scalarValue(r.body)).ifEmpty { setOf(lineNo) }
                touched = touched - cancelledLines
                status = "TAMAM: Dağıtım geri alındı; ${cancelledLines.size} ürünün kabul miktarı sıfırlandı. Paletlere Böl ya da Karma Palet ile yeniden hazırlayabilirsiniz."
                reload()
            } else status = QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
        }
    }

    /**
     * "Palet Başlat". [requestedLpNo] boşsa numarayı BC verir (startLP). Doluysa (DKC mal kabulü)
     * BC o numaralı LP'yi kullanır, yoksa o numarayla açar (startLPWithNo). Raf sorulmaz.
     */
    fun startLp(requestedLpNo: String = "") {
        scope.launch {
            busy = true
            status = "Uygun palet şablonu belirleniyor..."
            val template = resolveLpTemplate(context, LpPurpose.PALLET)
            if (template == null) {
                status = "HATA: Uygun palet şablonu belirlenemedi. BC'de PALLET-EUR şablonunu kontrol edin."
                busy = false
                return@launch
            }
            val r = if (requestedLpNo.isBlank()) BcApi.boundAction(
                context, "receipts", no, "startLP",
                JSONObject().apply { put("lpTemplateCode", template) }.toString(),
            ) else BcApi.boundAction(
                context, "receipts", no, "startLPWithNo",
                receiptStartLpWithNoBody(requestedLpNo, template),
            )
            val createdLp = if (r.ok) BcApi.scalarValue(r.body).trim() else ""
            status = when {
                !r.ok && requestedLpNo.isNotBlank() && receiptStartLpWithNoMissing(r.httpCode, r.body) -> {
                    capabilities = ReceivingCapabilityCache.markStartLpWithNoMissing(context)
                    "HATA: Bu ortamda LP numarası okutarak başlatma henüz yok (Business Central paketi güncellenmeli). " +
                        "Palet Başlat'a tekrar basın; numarayı sistem verir."
                }
                !r.ok -> QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                createdLp.isBlank() -> "HATA: LP oluşturuldu ancak numarası alınamadı. Belgeyi yenileyip kontrol edin."
                else -> "TAMAM: $createdLp başlatıldı"
            }
            if (createdLp.isNotBlank()) {
                activeLp = createdLp
                // LP'den önce miktarı girilmiş satırlar operatör onayıyla LP'ye bağlanır.
                val waiting = receiptLinesAwaitingLp(lines, touched)
                if (waiting.isNotEmpty()) attachPrompt = createdLp to waiting
            }
            busy = false
            // Başlık alanı API replikasında kısa süre gecikse
            // bile başarılı startLP yanıtını kaybetme.
            if (createdLp.isNotBlank()) reload(preserveActiveLp = createdLp)
        }
    }

    suspend fun assignReceiptLot(lineNo: Int): Result<String> {
        if (lineNo <= 0)
            return Result.failure(IllegalStateException("Mal kabul satırı belirlenemedi."))
        val safeNo = no.replace("'", "''")
        val result = BcApi.boundAction(
            context = context,
            entitySet = "receiptLines",
            key = "no='$safeNo',lineNo=$lineNo",
            action = "assignLotNo",
        )
        if (!result.ok)
            return Result.failure(
                IllegalStateException(
                    "${BcApi.errorMessage(result.body)} (HTTP ${result.httpCode})"
                )
            )
        val assigned = BcApi.scalarValue(result.body).trim()
        return if (assigned.isNotBlank()) Result.success(assigned)
        else Result.failure(IllegalStateException("BC lot numarası üretmedi."))
    }

    val h = header
    val assignedUserId = h?.optString("assignedUserId")?.trim().orEmpty()
    val canMutate = canMutateReceipt(dkc, headerLoaded, linesComplete, assignedUserId, myUserId)
    // Sahiplik kilidi olmayan (DKC) akışta işlem ancak belge yüklenmediyse engellenir.
    val notMutableMessage: () -> String = {
        if (dkc) "Belge satırları yüklenmedi. Yenileyin." else documentOwnershipMessage(assignedUserId, myUserId)
    }
    val vehicleInfoRequired = h?.optBoolean("vehicleInfoRequired") == true
    val vehiclePlate = h?.optString("vehiclePlateNo")?.trim().orEmpty()
    val driverCode = h?.optString("driverCode")?.trim().orEmpty()
    val driverName = h?.optString("driverName")?.trim().orEmpty()
    val vehicleInfoMissing = vehicleInfoRequired && (vehiclePlate.isBlank() || driverCode.isBlank())
    // Donanım tarayıcı: satırı okut → 1 eşleşme miktar ekranını açar, çok eşleşme
    // listeyi o ürüne filtreler, eşleşme yoksa uyarı. Dialog/sheet açıkken kapalı.
    DocumentScanHandler(
        enabled = canMutate && !busy && !showQty && !showScan && lpStartPrefill == null,
        lines = lines,
        onSingleMatch = { line, r ->
            scannedItem = line.optString("itemNo"); scannedLine = line
            // BC'de satıra zaten atanmış lot/seri varsa onu kullan; yoksa barkoddan (GS1 AI) gelen değere düş.
            scanLot = line.optString("lotNo").ifBlank { r.lotNo ?: "" }
            scanSerial = line.optString("serialNo").ifBlank { r.serialNo ?: "" }
            scanSupplierLot = line.optString("supplierLotNo")
            scanExpiryDate = bcDateOrBlank(line.optString("expiryDate"))
            scanFilter = ""
            showQty = true
        },
        onMultiMatch = { itemNo, _ -> scanFilter = itemNo; status = "TAMAM: '$itemNo' için birden fazla satır — birini seçin" },
        onNoMatch = { r ->
            // DKC mal kabulü: LP etiketi okutulunca "Palet Başlat" o numarayla açılır.
            if (dkc && r.kind == BarcodeKind.Lp && capabilities.offersLpNoEntry) {
                if (activeLp == null) lpStartPrefill = normalizedReceiptLpNo(r.value)
                else status = "⚠️ Açık palet var: $activeLp. Yeni LP için önce Palet Kapat'a basın."
            } else status = "⚠️ '${r.itemNo ?: r.value}' bu belgede yok"
        },
    )
    val displayLines = if (scanFilter.isBlank()) lines else lines.filter { matchLinesByBarcode(listOf(it), com.dynops.bcwms.scanner.BarcodeIntentResolver.resolve(scanFilter)).isNotEmpty() }

    // Satırın kalan (henüz alınmamış) miktarı. Renk kodu bunun ne kadarının
    // girildiğine bakar: tamamı → yeşil, bir kısmı → sarı.
    val outstandingOf: (JSONObject) -> Double = { l ->
        val q = l.optDouble("quantity", 0.0); val rec = l.optDouble("qtyReceived", 0.0)
        if (q > 0) (q - rec).coerceAtLeast(0.0) else 0.0
    }
    val rowDone: (JSONObject) -> Boolean = { l ->
        val out = outstandingOf(l); val t = l.optDouble("qtyToReceive", 0.0)
        l.optInt("lineNo") in touched && t > 0.0 && (out <= 0.0 || t >= out)
    }
    val rowPartial: (JSONObject) -> Boolean = { l ->
        val out = outstandingOf(l); val t = l.optDouble("qtyToReceive", 0.0)
        l.optInt("lineNo") in touched && t > 0.0 && out > 0.0 && t < out
    }
    // Özet/aktiflik sayıları: "hazır" = operatörün miktar girdiği satır.
    val readyCount = lines.count { rowDone(it) || rowPartial(it) }
    val postLines = lines.filter { it.optInt("lineNo") in touched && it.optDouble("qtyToReceive", 0.0) > 0.0 }
    val postQty = postLines.sumOf { it.optDouble("qtyToReceive", 0.0) }

    Column(Modifier.fillMaxSize()) {
        // Belge başlığı, LP bilgisi, özet ve satırlar tek kaydırma alanında.
        // Önceden yalnız LineGrid/LazyColumn kayıyor; küçük el terminalinde
        // başlıklar ekranı kapladığında alt satırlara ulaşmak zorlaşıyordu.
        Column(
            Modifier.weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(12.dp)
        ) {
            TextButton(onClick = onBack) { Text("‹ Belge Listesi") }
            DocHeaderCard(
                title = no,
                subtitle = receiptVendorLine(h?.optString("vendorSourceName").orEmpty(), h?.optString("sourceNo").orEmpty()) +
                    "\nLokasyon: ${h?.optString("locationCode") ?: ""}" +
                    (activeLp?.let { "\nAçık palet: $it" } ?: ""),
                badge = if (dkc) null else rawValue(h ?: JSONObject(), "assignedUserName", "assignedUserId").ifBlank { "Atanmadı" },
                percent = h?.optDouble("percentComplete")?.toInt() ?: 0
            )
            if (vehicleInfoRequired) {
                Spacer(Modifier.height(6.dp))
                VehicleInfoCard(
                    plate = vehiclePlate,
                    driverCode = driverCode,
                    driverName = driverName,
                    missing = vehicleInfoMissing,
                    enabled = canMutate && !busy,
                    onEdit = { showVehicle = true },
                )
            }
            Spacer(Modifier.height(6.dp))
            LineReadySummary(ready = readyCount, total = lines.size, stagedQty = postQty)
            Spacer(Modifier.height(6.dp))
            StatusText(status)
            if (!dkc && !canMutate && headerLoaded) {
                Text(
                    documentOwnershipMessage(assignedUserId, myUserId),
                    color = bcwmsStatus().danger,
                    fontSize = 13.sp,
                    modifier = Modifier.padding(vertical = 4.dp),
                )
            }
            Spacer(Modifier.height(4.dp))
            val capReceipt: (JSONObject) -> Double = { l ->
                val q = l.optDouble("quantity"); val rec = l.optDouble("qtyReceived")
                if (q > 0) (q - rec).coerceAtLeast(0.0) else (l.optDouble("qtyToReceive").takeIf { it > 0 } ?: 1.0)
            }
            val groups = if (merge) groupLines(displayLines, capReceipt) else emptyList()
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(if (merge) "Gruplar (${groups.size})" else "Satırlar (${displayLines.size}/${lines.size})", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                Spacer(Modifier.weight(1f))
                if (!merge) { TextButton(onClick = { showColumns = true }) { WmsActionLabel(WmsGlyph.FIELD_SETTINGS, "Kolonlar") } }
                FilterChip(selected = merge, onClick = { merge = !merge }, label = { Text("🔗 Birleştir", fontSize = 12.sp) })
            }
            if (scanFilter.isNotBlank()) { ScanFilterChip(scanFilter) { scanFilter = "" }; Spacer(Modifier.height(4.dp)) }
            if (merge) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    groups.forEach { g ->
                        val staged = g.lines.sumOf { it.optDouble("qtyToReceive") }
                        // Grup rengi de satır kuralıyla aynı: hepsi tamamsa yeşil,
                        // bir kısmı işlendiyse sarı, hiçbiri işlenmediyse nötr.
                        val done = g.lines.isNotEmpty() && g.lines.all { rowDone(it) }
                        val partial = !done && g.lines.any { rowDone(it) || rowPartial(it) }
                        val colors = when {
                            done -> doneCardColors(true)
                            partial -> CardDefaults.cardColors(containerColor = bcwmsStatus().warning.copy(alpha = 0.18f))
                            else -> CardDefaults.cardColors()
                        }
                        Card(
                            onClick = { groupTarget = g },
                            enabled = canMutate && !busy,
                            modifier = Modifier.fillMaxWidth(),
                            colors = colors,
                        ) {
                            Column(Modifier.padding(14.dp)) {
                                Text("${donePrefix(done)}${g.itemNo} — ${g.description}", fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                                Text("${g.count} satır · Toplam kalan: ${fmtNum(g.totalOutstanding)}" + if (staged > 0) " · Girilen: ${fmtNum(staged)}" else "", fontSize = 12.sp, color = Color.Gray)
                            }
                        }
                    }
                    if (groups.isEmpty() && !busy) EmptyState("Grup yok.")
                }
            } else {
                // WI-benzeri konfigüre edilebilir kolonlu grid.
                LineGrid(
                    defs = GridColumns.receipt,
                    columns = columns,
                    rows = displayLines,
                    modifier = Modifier.fillMaxWidth(),
                    isDone = rowDone,
                    isPartial = rowPartial,
                    showProgress = true,
                    expandRows = true,
                    onRowClick = { ln -> if (canMutate && !busy) {
                        scannedItem = ln.optString("itemNo"); scannedLine = ln
                        scanLot = ln.optString("lotNo"); scanSerial = ln.optString("serialNo")
                        scanSupplierLot = ln.optString("supplierLotNo")
                        scanExpiryDate = bcDateOrBlank(ln.optString("expiryDate"))
                        showQty = true
                    } },
                )
            }
        }

        // Alt aksiyonları tek yüzeyde ve iki satırda tut. Ayrı ayrı aksiyon
        // şeritleri özellikle telefon ekranında belge satırlarını gereksiz yere
        // daraltıyordu.
        val canPost = canMutate && readyCount > 0 && postQty > 0.0
        BottomActionBar {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier.weight(1f),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(checked = skipPrinting, onCheckedChange = { skipPrinting = it }, enabled = !busy)
                                Text("Yazdırmadan kaydet", fontSize = 13.sp)
                            }
                            if (!skipPrinting) Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(checked = printReceipt, onCheckedChange = { printReceipt = it }, enabled = !busy)
                                Text(if (dkc) "A4 belge" else "Belgeyi yazdır", fontSize = 13.sp, maxLines = 1)
                                // DKC mal kabulü: kayıttan sonra kaydedilen satırların ürün etiketi.
                                if (productLabelsOffered) {
                                    Checkbox(checked = printReceiptLabels, onCheckedChange = { printReceiptLabels = it }, enabled = !busy)
                                    Text("Etiket", fontSize = 13.sp, maxLines = 1)
                                }
                            }
                        }
                    }
                    if (activeLp == null) {
                        OutlinedButton(
                            onClick = {
                                if (!bulkReceiptKeepsSingleLedgerEntrySupported(lines)) {
                                    status = "HATA: Palet LP için Business Central güncellemesi gerekli. " +
                                        "BC paketi 1.14.1.18 yüklenmeden bu işlem yapılamaz."
                                    return@OutlinedButton
                                }
                                val candidates = lines.filter { line ->
                                    (line.optDouble("quantity") - line.optDouble("qtyReceived")).coerceAtLeast(0.0) > 0.0
                                }
                                when (candidates.size) {
                                    0 -> status = "HATA: Palet oluşturulacak açık mal kabul satırı yok."
                                    1 -> bulkLpTarget = candidates.first()
                                    else -> showBulkLinePicker = true
                                }
                            },
                            enabled = !busy && canMutate,
                            modifier = Modifier.height(42.dp),
                            contentPadding = PaddingValues(horizontal = 14.dp),
                        ) { Text("Paletlere Böl", maxLines = 1) }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (!dkc && !canMutate) {
                        Button(
                            onClick = {
                                scope.launch {
                                    busy = true; status = "Atanıyor..."
                                    val me = BcApi.currentUserId(context)
                                    val r = if (me.isBlank()) BcApi.ApiResult(false, 0, "Kullanıcı çözülemedi")
                                        else BcApi.boundAction(context, "receipts", no, "assignToUser", JSONObject().apply { put("userId", me) }.toString())
                                    busy = false
                                    status = if (r.ok) "TAMAM: Bana atandı (HTTP ${r.httpCode})" else "HATA: ${BcApi.errorMessage(r.body)} (HTTP ${r.httpCode})"
                                    if (r.ok) reload()
                                }
                            },
                            enabled = !busy && headerLoaded && linesComplete && myUserId.isNotBlank(),
                            modifier = Modifier.weight(1f).height(46.dp),
                        ) { Text("Bana Ata") }
                    } else {
                        Button(
                            onClick = { showScan = true },
                            // Sahiplik kilidi olan akışta bu dal yalnız canMutate iken çizilir.
                            enabled = !busy && canMutate,
                            modifier = Modifier.weight(0.9f).height(46.dp),
                            contentPadding = PaddingValues(horizontal = 10.dp),
                        ) { WmsActionLabel(WmsGlyph.SCAN, "Tara") }

                        if (activeLp == null) {
                            OutlinedButton(
                                onClick = {
                                    // DKC mal kabulü: önce LP numarası sorulur (okut / yaz / boş bırak).
                                    // Eski BC paketinde (numarayla başlatma yok) doğrudan başlatılır.
                                    if (dkc && capabilities.offersLpNoEntry) lpStartPrefill = "" else startLp()
                                },
                                enabled = !busy && canMutate,
                                modifier = Modifier.weight(1f).height(46.dp),
                                contentPadding = PaddingValues(horizontal = 8.dp),
                            ) { Text("Palet Başlat", maxLines = 1) }
                        } else {
                            // BADE (8 Eki 2026): paleti kapatmak ile belgeyi nakletmek
                            // ayrı adımlar. Kapanan taslak palet nakilde tek irsaliyeyle
                            // kaydedilir; sonraki fiziksel palet için yeni LP başlatılır.
                            OutlinedButton(
                                onClick = {
                                    val closingLp = activeLp ?: return@OutlinedButton
                                    scope.launch {
                                        busy = true
                                        status = "$closingLp kapatılıyor..."
                                        val r = BcApi.boundAction(
                                            context, "receipts", no, "stopLP",
                                            receiptStopLpBody(closingLp),
                                        )
                                        busy = false
                                        status = if (r.ok) receiptLpClosedStatus(closingLp)
                                            else QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                                        if (r.ok) {
                                            activeLp = null
                                            reload()
                                        }
                                    }
                                },
                                enabled = !busy && canMutate,
                                modifier = Modifier.weight(1f).height(46.dp),
                                contentPadding = PaddingValues(horizontal = 8.dp),
                            ) { Text("Palet Kapat", maxLines = 1) }
                        }

                        // TOPLU POST: operatör istediği kadar satırı okutur/girer,
                        // belge ancak özet onayından sonra postalanır.
                        Button(
                            onClick = { if (vehicleInfoMissing) showVehicle = true else showPostConfirm = true },
                            enabled = !busy && canPost,
                            modifier = Modifier.weight(1.25f).height(46.dp),
                            contentPadding = PaddingValues(horizontal = 8.dp),
                        ) {
                            Text(
                                when {
                                    !canPost -> "Önce miktar gir"
                                    vehicleInfoMissing -> "Araç → Kaydet"
                                    activeLp != null -> "Kapat ve Kaydet"
                                    else -> "Kaydet · $readyCount"
                                },
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
    }

    if (showPostConfirm) {
        PostConfirmDialog(
            title = if (activeLp != null) "Paleti kapat ve mal kabulü kaydet" else "Mal kabulü kaydet",
            readyCount = readyCount,
            postLineCount = postLines.size,
            totalLineCount = lines.size,
            totalQty = postQty,
            confirmLabel = if (activeLp != null) "Paleti Kapat ve Kaydet" else "Kaydet",
            extraContent = if (terminalReceiptLabels) {
                { ReceiptPostLabelOptions(skipPrinting, receiptLpLayout, receiptLotLayout, lotLabelsToo) { lotLabelsToo = it } }
            } else null,
            onDismiss = { showPostConfirm = false },
            onConfirm = {
                showPostConfirm = false
                scope.launch {
                    if (!dkc && !canMutateAssignedDocument(header?.optString("assignedUserId").orEmpty(), myUserId)) {
                        status = documentOwnershipMessage(header?.optString("assignedUserId").orEmpty(), myUserId)
                        return@launch
                    }
                    busy = true; status = "Mal kabul hazırlanıyor..."
                    // BC yeni belgelerde tüm satırları önceden doldurabilir. Bu
                    // oturumda okutulmayan satırları sıfırlamadan post etmek tüm
                    // belgeyi yanlışlıkla kaydeder; seri ve fail-closed ilerle.
                    var preflightOk = true
                    var resetCount = 0
                    var blockedLineNo: Int? = null
                    var blockedReason: String? = null
                    for (line in lines.filter {
                        it.optInt("lineNo") !in touched && it.optDouble("qtyToReceive", 0.0) > 0.0
                    }) {
                        val lineKey = "receiptLines(no='${no.replace("'", "''")}',lineNo=${line.optInt("lineNo")})"
                        // Once dogrulama zincirini tetiklemeyen aksiyonu dene: lot/seri
                        // isteyen satirlar PATCH ile sifirlanamiyor ve okutulan satir da
                        // kaydedilemiyordu. Aksiyon eski surumde yoksa PATCH'e dus.
                        var reset = BcApi.post(context, "$lineKey/Microsoft.NAV.excludeFromPost", "{}")
                        if (!reset.ok && shouldFallbackReceiptExcludeAction(reset.httpCode, reset.body)) {
                            reset = BcApi.patch(
                                context,
                                lineKey,
                                JSONObject().apply { put("qtyToReceive", 0) }.toString(),
                            )
                        }
                        if (!reset.ok) {
                            preflightOk = false
                            blockedLineNo = line.optInt("lineNo")
                            blockedReason = QcErrorParser.friendlyStatus(BcApi.errorMessage(reset.body), reset.httpCode)
                            break
                        }
                        resetCount++
                    }
                    if (!preflightOk) {
                        busy = false
                        status = receivingPreflightFailureStatus(resetCount, blockedLineNo, blockedReason)
                        reload()
                        return@launch
                    }
                    val postRequest = receiptPostRequestFor(com.dynops.bcwms.BuildConfig.FLAVOR, skipPrinting, printReceipt,
                        getDefaultPrinter(context, PRINTER_USAGE_DOCUMENT), getMtePrinter(context))
                    // Kitoko: kayıttan önce bu mal kabulün içerikli LP'leri; kayıttan sonra
                    // yeni dolanlar + bu kayda katılanlar etiketlenir (önceki kısmi kabuller değil).
                    val autoLabels = receiptAutoLpLabels(com.dynops.bcwms.BuildConfig.FLAVOR, skipPrinting)
                    val labelCandidates = receiptPostLpCandidates(postLines, header?.optString("lpNo"), activeLp)
                    val lpLinesBeforePost = if (autoLabels) fetchReceiptLpLines(context, no) else null
                    // DKC mal kabulü: ürün etiketi satırları kayıttan ÖNCE alınır (BC tamamen
                    // kaydedilen belgeyi siler). "Yazdırmadan kaydet" etiketi de kapatır.
                    val labelRows = if (productLabelsOffered && printReceiptLabels && !skipPrinting) receiptLabelRows(postLines) else emptyList()
                    val lpInvolved = receiptPostInvolvesLp(postLines, header?.optString("lpNo"), activeLp)
                    // Kayıttan sonra: önce ürün etiketleri, LP'li kabulde ardından LP etiketleri ekranı.
                    val showAfterPost: () -> Unit = {
                        if (labelRows.isNotEmpty()) {
                            receiptLabelRowsState = labelRows
                            mteAfterLabels = lpInvolved
                            showReceiptLabels = true
                        } else showReceiptMte = true
                    }
                    var r = if (dkc) {
                        // DKC (23 Kas 2026): çok LP'li palet kabulü uzun sürer; kısa istemci
                        // "timeout" deyip kaydı başarısız gösteriyordu.
                        BcApi.boundActionLongRunning(context, "receipts", no, postRequest.action, postRequest.body)
                    } else BcApi.boundAction(context, "receipts", no, postRequest.action, postRequest.body)
                    // Yanıt kaybolduysa (zaman aşımı) BC'de kaydın olup olmadığına bak: tamamen
                    // kaydedilen belge silinir, kısmi kayıtta alınan miktar artar.
                    var postVerifiedAfterError = false
                    val postAnswerLost = dkc && !r.ok && BcApi.isAmbiguousMutationFailure(r)
                    if (postAnswerLost) {
                        status = "BC yanıtı gecikti; kayıt kontrol ediliyor..."
                        val safeNo = no.replace("'", "''")
                        val head = BcApi.get(context, "receipts('$safeNo')")
                        if (head.httpCode == 404) postVerifiedAfterError = true
                        else if (head.ok) {
                            val after = BcApi.getAllPages(context, "receiptLines?\$filter=no eq '$safeNo'&\$top=100")
                            if (after.complete) postVerifiedAfterError = receiptQtyReceivedIncreased(lines, after.rows)
                        }
                        if (postVerifiedAfterError) r = BcApi.ApiResult(true, 200, "")
                    }
                    if (r.ok && terminalReceiptLabels) {
                        touched = emptySet()
                        receiptLabelSummary = ""
                        manualLabelPrint = true
                        if (autoLabels) {
                            status = "TAMAM: Mal kabul kaydedildi. LP etiketleri hazırlanıyor..."
                            val lpLinesAfterPost = fetchReceiptLpLines(context, no)
                            val result = when {
                                lpLinesBeforePost == null || lpLinesAfterPost == null -> ReceiptAutoLabelResult(
                                    emptyList(), emptyList(), emptyMap(),
                                    error = "Bu kayıtta kapanan LP'ler belirlenemedi (LP listesi okunamadı).",
                                )
                                else -> try {
                                    printReceiptLpLabels(
                                        context,
                                        receiptLpsClosedByPost(no, lpLinesBeforePost, lpLinesAfterPost, labelCandidates),
                                        lpLinesAfterPost,
                                        receiptLpLayout.awaitLayoutCode(context),
                                        if (lotLabelsToo) receiptLotLayout.awaitLayoutCode(context) else null,
                                    ) { status = it }
                                } catch (cancelled: kotlinx.coroutines.CancellationException) {
                                    throw cancelled
                                } catch (error: Exception) {
                                    // Kısmi gönderim olabilir: yeniden deneme yok, operatör kontrol eder.
                                    ReceiptAutoLabelResult(emptyList(), emptyList(), mapOf("Etiket" to error.message.orEmpty().ifBlank { "beklenmeyen hata" }))
                                }
                            }
                            // Hiç istek gitmediyse Etiketler ekranında tüm LP'ler seçili gelir.
                            manualLabelPrint = result.error.isNotBlank()
                            receiptLabelSummary = receiptAutoLabelStatus(result)
                            status = receiptLabelSummary
                        } else {
                            status = "TAMAM: Mal kabul kaydedildi. Etiket basılmadı; Etiketler ekranından basın."
                            receiptLabelSummary = status
                        }
                        busy = false
                        showAfterPost()
                        return@launch
                    }
                    // BADE (16 Eyl 2026): Kurulum "Manual Receipt Label Print" açıksa
                    // etiket basılmadı; kayıt sonrası ekranda Etiket Yazdır ile basılır.
                    if (r.ok) manualLabelPrint = skipPrinting || BcApi.manualReceiptLabelPrint(context)
                    busy = false
                    status = if (r.ok) {
                        if (manualLabelPrint) "TAMAM: Mal kabul kaydedildi. Etiketler basılmadı; Etiket Yazdır ile basın."
                        else if (postVerifiedAfterError) "TAMAM: Mal kabul kaydedildi (BC yanıtı geç geldi, kayıt doğrulandı)."
                        else "TAMAM: Mal kabul kaydedildi."
                    } else if (postAnswerLost) receiptPostUnverifiedStatus()
                    else missingReceiptPostBackendStatus(r.httpCode, r.body)
                        ?: receiptPostFailureStatus(BcApi.errorMessage(r.body), r.httpCode)
                    if (r.ok) {
                        touched = emptySet()
                        // Keep the successful receipt visible until labels have been checked.
                        // Reloading immediately navigates away when BC deletes a fully posted receipt.
                        showAfterPost()
                    }
                }
            },
        )
    }

    attachPrompt?.let { (lp, lineNos) ->
        val names = lines.filter { it.optInt("lineNo") in lineNos }
            .joinToString(", ") { it.optString("itemNo") }
        AlertDialog(
            onDismissRequest = { attachPrompt = null },
            title = { Text("Satırlar $lp’ye eklensin mi?", fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    "${lineNos.size} satırın miktarı LP başlatılmadan girildi: $names. " +
                        "Eklenmezse bu satırlar nakledilemez.",
                    fontSize = 14.sp,
                )
            },
            confirmButton = {
                Button(onClick = {
                    attachPrompt = null
                    scope.launch {
                        busy = true; status = "Satırlar $lp’ye ekleniyor..."
                        val r = BcApi.boundAction(context, "receipts", no, "attachLinesToLp", receiptAttachLinesBody(lp, lineNos))
                        busy = false
                        status = if (r.ok) "TAMAM: ${lineNos.size} satır $lp’ye eklendi."
                            else QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                        reload(preserveActiveLp = lp)
                    }
                }) { Text("LP’ye Ekle", fontWeight = FontWeight.Bold) }
            },
            dismissButton = { OutlinedButton(onClick = { attachPrompt = null }) { Text("Şimdi Değil") } },
        )
    }

    if (showReceiptMte) {
        ReceiptMteSheet(
            receiptNo = no, manualPrint = manualLabelPrint,
            printSummary = if (terminalReceiptLabels) receiptLabelSummary else "",
            onDismiss = { showReceiptMte = false; reload() },
        )
    }

    if (showReceiptLabels) {
        ReceiptLabelSheet(receiptNo = no, initialRows = receiptLabelRowsState, onDismiss = {
            showReceiptLabels = false
            // LP'li kabulde LP etiketleri ekranı ardından açılır.
            if (mteAfterLabels) showReceiptMte = true else reload()
        })
    }

    lpStartPrefill?.let { prefill ->
        ReceiptLpStartDialog(
            initialLpNo = prefill,
            onDismiss = { lpStartPrefill = null },
            onStart = { lpNo -> lpStartPrefill = null; startLp(lpNo) },
        )
    }

    if (showVehicle) {
        VehicleInfoDialog(
            initialPlate = vehiclePlate,
            initialDriverCode = driverCode,
            initialVendorShipmentNo = h?.optString("vendorShipmentNo")?.trim().orEmpty(),
            loadDrivers = {
                val r = BcApi.boundAction(context, "receipts", no, "listVehicleDrivers")
                if (r.ok) parseVehicleDrivers(BcApi.scalarValue(r.body)) else null
            },
            onDismiss = { showVehicle = false },
            onSave = { plate, driver, vendorNo ->
                showVehicle = false
                action(
                    "setVehicleInfo",
                    JSONObject().apply {
                        put("vehiclePlateNo", plate)
                        put("driverCode", driver)
                        put("vendorShipmentNo", vendorNo)
                    }.toString(),
                    "Araç bilgisi kaydedildi",
                )
            },
        )
    }
    if (showBulkLinePicker) {
        BulkReceiptLinePicker(
            lines = lines.filter { line ->
                (line.optDouble("quantity") - line.optDouble("qtyReceived")).coerceAtLeast(0.0) > 0.0
            },
            onDismiss = { showBulkLinePicker = false },
            onSelect = { selected ->
                showBulkLinePicker = false
                bulkLpTarget = selected
            },
            onMixed = if (header?.optBoolean("mixedPalletSupported") == true && mixedPalletCandidates(lines).size >= 2) {
                { showBulkLinePicker = false; showMixedLinePicker = true }
            } else null,
        )
    }
    if (showMixedLinePicker) {
        MixedReceiptLinePicker(
            lines = mixedPalletCandidates(lines),
            onDismiss = { showMixedLinePicker = false },
            onConfirm = { selected ->
                showMixedLinePicker = false
                mixedLines = selected
            },
        )
    }
    val mixedSelection = mixedLines
    if (mixedSelection != null) {
        MixedReceiptLpSheet(
            lines = mixedSelection,
            onDismiss = { mixedLines = null },
            onSubmit = { distributionJson, lineNos, palletCount ->
                mixedLines = null
                scope.launch {
                    busy = true
                    status = "Karma palet LP taslakları hazırlanıyor..."
                    val template = resolveLpTemplate(context, LpPurpose.PALLET)
                    if (template == null) {
                        busy = false
                        status = "HATA: Uygun palet şablonu belirlenemedi."
                        return@launch
                    }
                    val result = BcApi.boundActionLongRunning(
                        context, "receipts", no, "createMixedLPDistribution",
                        JSONObject().apply {
                            put("distributionJson", distributionJson)
                            put("lpTemplateCode", template)
                        }.toString(),
                    )
                    busy = false
                    status = if (result.ok)
                        "TAMAM: $palletCount karma palet LP'si hazırlandı. Ürünler ve lotlar Kaydet'e basınca paletlere yazılacak."
                    else if (BcApi.isAmbiguousMutationFailure(result))
                        "HATA: BC geç yanıt verdi; paletler hazırlanmış olabilir. Ekran yenilendi, satırlara dokunup kontrol edin."
                    else QcErrorParser.friendlyStatus(BcApi.errorMessage(result.body), result.httpCode)
                    if (result.ok) touched = touched + lineNos
                    reload()
                }
            },
        )
    }
    val bulkLine = bulkLpTarget
    if (bulkLine != null) {
        // DKC mal kabulü: fazla teslim toleransı varsa üst sınır BC'nin hesapladığı en çok miktar
        // (eski BC paketinde alan yok: kalan miktar). Diğerlerinde kalan miktar.
        val toleranceLimit = dkc && bulkLine.has("maxQtyToReceive")
        val outstanding = if (toleranceLimit) receiptMaxQty(bulkLine)
            else (bulkLine.optDouble("quantity") - bulkLine.optDouble("qtyReceived")).coerceAtLeast(0.0)
        // DKC mal kabulü: LP şablonu (palet/kutu…) seçilebilir; varsayılan otomatik bulunan palet şablonu.
        var bulkTemplates by remember(bulkLine) { mutableStateOf<List<Pair<String, String>>>(emptyList()) }
        var bulkTemplate by remember(bulkLine) { mutableStateOf("") }
        LaunchedEffect(bulkLine) {
            if (!dkc) return@LaunchedEffect
            val page = BcApi.getAllPages(context, "licensePlateTemplates?\$top=100&\$select=code,description")
            if (page.complete) {
                val all = page.rows.map { it.optString("code") to it.optString("description") }
                    .filter { it.first.isNotBlank() }.sortedBy { it.first }
                val default = chooseLpTemplate(all, LpPurpose.PALLET).orEmpty()
                // Seçilecek tek şablon varsa ya da varsayılan bulunamıyorsa da liste gösterilir.
                bulkTemplate = default
                bulkTemplates = all
            }
        }
        BulkReceiptLpSheet(
            templates = bulkTemplates,
            selectedTemplate = bulkTemplate,
            onTemplate = { bulkTemplate = it },
            toleranceLimit = toleranceLimit,
            itemNo = bulkLine.optString("itemNo"),
            uom = bulkLine.optString("unitOfMeasureCode"),
            maxExpectedQty = outstanding,
            initialLotNo = bulkLine.optString("lotNo"),
            initialSupplierLotNo = bulkLine.optString("supplierLotNo"),
            initialExpiryDate = bcDateOrBlank(bulkLine.optString("expiryDate")),
            lotRequired = bulkLine.optBoolean("lotRequired"),
            allowLotGroups = bulkLine.has("receiptLpAllocations"),
            expiryEnabled = bulkLine.optBoolean("expirationDateEnabled"),
            expiryRequired = bulkLine.optBoolean("expirationDateRequired"),
            onDismiss = { bulkLpTarget = null },
            onSubmit = { expectedQty, rows ->
                bulkLpTarget = null
                scope.launch {
                    busy = true
                    status = "Boş palet LP taslakları hazırlanıyor..."
                    val template = bulkTemplate.ifBlank { resolveLpTemplate(context, LpPurpose.PALLET).orEmpty() }.ifBlank { null }
                    if (template == null) {
                        busy = false
                        status = "HATA: Uygun palet şablonu belirlenemedi."
                        return@launch
                    }
                    val lineNo = bulkLine.optInt("lineNo")
                    val result = BcApi.boundAction(
                        context,
                        "receipts",
                        no,
                        "createBulkLPDistribution",
                        JSONObject().apply {
                            put("lineNo", lineNo)
                            put("expectedQty", expectedQty)
                            put("distributionJson", bulkLpRowsJson(rows))
                            put("lpTemplateCode", template)
                            put("printLabels", !skipPrinting)
                            put("printerId", getDefaultPrinter(context))
                        }.toString(),
                    )
                    busy = false
                    status = if (result.ok)
                        "TAMAM: ${rows.size} boş LP hazırlandı. Ürün, lot ve toplam ${fmtNum(expectedQty)} ${bulkLine.optString("unitOfMeasureCode")} miktar Kaydet'e basınca LP'lere yazılacak."
                    else QcErrorParser.friendlyStatus(BcApi.errorMessage(result.body), result.httpCode)
                    if (result.ok) {
                        touched = touched + lineNo
                        reload()
                    }
                }
            },
        )
    }
    if (showScan) {
        ScanItemSheet(title = "Ürün Tara", onDismiss = { showScan = false }, onItem = { item, line ->
            scannedItem = item; scannedLine = line
            scanLot = line?.optString("lotNo") ?: ""; scanSerial = line?.optString("serialNo") ?: ""
            scanSupplierLot = line?.optString("supplierLotNo") ?: ""
            scanExpiryDate = bcDateOrBlank(line?.optString("expiryDate") ?: "")
            showScan = false; showQty = true
        }, lines = lines, matchKey = "itemNo")
    }
    if (showQty) {
        val line = scannedLine
        val preparedPlan = receiptLpPlan(line)
        if (preparedPlan.isNotEmpty()) ReceiptLpPlanSheet(
            itemNo = scannedItem, uom = line?.optString("unitOfMeasureCode").orEmpty(),
            rows = preparedPlan, onDismiss = { showQty = false },
            onCancelDistribution = if (line != null && canMutate && header?.optBoolean("mixedPalletSupported") == true) {
                { showQty = false; cancelDistribution(line.optInt("lineNo")) }
            } else null,
        ) else QuantityDialogSheet(
            title = "Alınan Miktar",
            itemNo = scannedItem,
            itemDescription = line?.let { itemCellText(it).substringBefore('\n').takeIf { d -> d != scannedItem } }.orEmpty() +
                (line?.optString("description2")?.trim()?.takeIf { it.isNotEmpty() }?.let { " · $it" } ?: ""),
            initialQty = line?.optDouble("qtyToReceive")?.takeIf { it > 0 } ?: 1.0,
            initialUom = line?.optString("unitOfMeasureCode") ?: "",
            // DKC mal kabulü: tolerans (Over-Receipt Code) varsa kalanın üstü girilebilir; sınırı BC verir.
            // Eski BC paketinde alan yok: üst sınır konmaz, BC kendi doğrular (eski davranış).
            maximumQuantity = line?.takeIf { dkc && it.has("maxQtyToReceive") }?.let { receiptMaxQty(it) },
            // KG ile alınan, ana birimi ADET olan üründe adet karşılığı ve adetle giriş.
            conversionUnit = line?.takeIf { dkc && receiptBaseQuantity(it, 1.0) != null }?.optString("baseUnitOfMeasure").orEmpty(),
            conversionFactor = line?.takeIf { dkc }?.let { receiptBaseQuantity(it, 1.0) } ?: 0.0,
            initialLot = scanLot,
            initialSerial = scanSerial,
            initialSupplierLot = scanSupplierLot,
            initialExpiryDate = scanExpiryDate,
            showSupplierLot = line?.optBoolean("lotRequired") == true,
            supplierLotRequired = false,
            lotRequired = line?.optBoolean("lotRequired") == true,
            serialRequired = line?.optBoolean("serialRequired") == true,
            showExpiryDate = line?.optBoolean("expirationDateEnabled") == true,
            expiryDateRequired = line?.optBoolean("expirationDateRequired") == true,
            onAssignLotNo = if (line?.optBoolean("lotRequired") == true) {
                { assignReceiptLot(line.optInt("lineNo")) }
            } else null,
            onDismiss = {
                showQty = false
                scanLot = ""; scanSerial = ""; scanSupplierLot = ""; scanExpiryDate = ""
            },
            onConfirm = { res ->
                showQty = false
                scanLot = ""; scanSerial = ""; scanSupplierLot = ""; scanExpiryDate = ""
                val ln = scannedLine
                if (ln == null) { status = "HATA: Satır eşleşmedi — listeden seçin"; return@QuantityDialogSheet }
                if (!canMutate) { status = notMutableMessage(); return@QuantityDialogSheet }
                scope.launch {
                    busy = true; status = "Satır güncelleniyor..."
                    val body = JSONObject().apply {
                        put("qtyToReceive", res.quantity)
                        if (res.lotNo.isNotBlank()) put("lotNo", res.lotNo)
                        if (res.serialNo.isNotBlank()) put("serialNo", res.serialNo)
                        if (res.supplierLotNo.isNotBlank()) put("supplierLotNo", res.supplierLotNo)
                        if (res.expiryDate.isNotBlank()) put("expiryDate", res.expiryDate)
                        activeLp?.let { put("licensePlateNo", it) }
                    }.toString()
                    val lineNo = ln.optInt("lineNo")
                    val r = BcApi.patch(context, "receiptLines(no='$no',lineNo=$lineNo)", body)
                    busy = false
                    status = if (r.ok) "TAMAM: Satır güncellendi (HTTP ${r.httpCode})" else "HATA: ${BcApi.errorMessage(r.body)} (HTTP ${r.httpCode})"
                    // Satır işlendi olarak işaretlenir (post YOK) — grid'de yeşil/sarı
                    // olması ve toplu post'un açılması bu kayda bağlı.
                    if (r.ok) { touched = touched + lineNo; reload() }
                }
            }
        )
    }
    val gt = groupTarget
    val preparedGroupPlan = gt?.lines?.flatMap { receiptLpPlan(it) }.orEmpty()
    if (gt != null && preparedGroupPlan.isNotEmpty()) {
        ReceiptLpPlanSheet(gt.itemNo, gt.lines.first().optString("unitOfMeasureCode"), preparedGroupPlan, onDismiss = { groupTarget = null })
    } else if (gt != null) {
        val groupRequiresLot = gt.lines.any { it.optBoolean("lotRequired") }
        val groupRequiresSerial = gt.lines.any { it.optBoolean("serialRequired") }
        val groupUsesExpiryDate = gt.lines.any { it.optBoolean("expirationDateEnabled") }
        val groupRequiresExpiryDate = gt.lines.any { it.optBoolean("expirationDateRequired") }
        val firstGroupLine = gt.lines.first()
        val capReceipt: (JSONObject) -> Double = { l ->
            val q = l.optDouble("quantity"); val rec = l.optDouble("qtyReceived")
            if (q > 0) (if (dkc) receiptMaxQty(l) else (q - rec).coerceAtLeast(0.0))
            else (l.optDouble("qtyToReceive").takeIf { it > 0 } ?: 1.0)
        }
        QuantityDialogSheet(
            title = "İade Miktarı (${gt.count} satıra dağıtılır)",
            itemNo = gt.itemNo,
            initialQty = gt.totalOutstanding.takeIf { it > 0 } ?: 1.0,
            // DKC mal kabulü: grup sınırı da tolerans dahil en çok miktar.
            maximumQuantity = if (dkc) gt.lines.sumOf { capReceipt(it) } else gt.totalOutstanding,
            initialUom = gt.lines.first().optString("unitOfMeasureCode"),
            initialLot = gt.lines.first().optString("lotNo"),
            initialSerial = gt.lines.first().optString("serialNo"),
            initialSupplierLot = gt.lines.firstNotNullOfOrNull {
                it.optString("supplierLotNo").takeIf(String::isNotBlank)
            }.orEmpty(),
            initialExpiryDate = gt.lines.firstNotNullOfOrNull {
                it.optString("expiryDate").takeIf(String::isNotBlank)
            }.orEmpty(),
            showSupplierLot = groupRequiresLot,
            supplierLotRequired = false,
            lotRequired = groupRequiresLot,
            serialRequired = groupRequiresSerial,
            showExpiryDate = groupUsesExpiryDate,
            expiryDateRequired = groupRequiresExpiryDate,
            onAssignLotNo = if (groupRequiresLot) {
                { assignReceiptLot(firstGroupLine.optInt("lineNo")) }
            } else null,
            onDismiss = { groupTarget = null },
            onConfirm = { res ->
                groupTarget = null
                if (!canMutate) { status = notMutableMessage(); return@QuantityDialogSheet }
                scope.launch {
                    busy = true; status = "Grup dağıtılıyor..."
                    val plan = distributeQty(gt, res.quantity, capReceipt)
                    if (plan.isEmpty()) {
                        busy = false
                        status = "HATA: Miktar satırların kalanını aşıyor. Belgeyi yenileyin."
                        return@launch
                    }
                    var okCount = 0
                    val okLines = mutableSetOf<Int>()
                    var firstError = ""
                    for ((ln, q) in plan) {
                        val body = JSONObject().apply {
                            put("qtyToReceive", q)
                            if (res.lotNo.isNotBlank()) put("lotNo", res.lotNo)
                            if (res.serialNo.isNotBlank()) put("serialNo", res.serialNo)
                            if (res.supplierLotNo.isNotBlank()) put("supplierLotNo", res.supplierLotNo)
                            if (res.expiryDate.isNotBlank()) put("expiryDate", res.expiryDate)
                            activeLp?.let { put("licensePlateNo", it) }
                        }.toString()
                        val r = BcApi.patch(context, "receiptLines(no='$no',lineNo=${ln.optInt("lineNo")})", body)
                        if (r.ok) {
                            okCount++
                            okLines.add(ln.optInt("lineNo"))
                        } else {
                            firstError = QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                            break
                        }
                    }
                    touched = touched + okLines
                    busy = false
                    status = if (okCount == plan.size)
                        "TAMAM: $okCount/${plan.size} satıra dağıtıldı (toplam ${fmtNum(res.quantity)})"
                    else if (okCount > 0)
                        "UYARI: $okCount/${plan.size} satır yazıldı; kalan satırlar başarısız. $firstError"
                    else firstError.ifBlank { "HATA: Grup satırları güncellenemedi." }
                    reload()
                }
            }
        )
    }
    if (showColumns) {
        ChooseColumnsSheet(
            defs = GridColumns.receipt,
            initial = columns,
            onDismiss = { showColumns = false },
            onSave = { newCols -> columns = newCols; ColumnPrefs.save(context, "receipt.v2", newCols); showColumns = false },
        )
    }
}

private fun fmtNum(v: Double): String = if (v == v.toLong().toDouble()) v.toLong().toString() else v.toString()

/**
 * Belge üstü toplu-post özeti: kaç satır hazır ve kaydedilecek toplam miktar.
 * Operatör satırları tek tek girerken belgenin bütününde nerede olduğunu
 * görsün diye başlığın hemen altında durur.
 */
@Composable
private fun LineReadySummary(ready: Int, total: Int, stagedQty: Double) {
    val palette = bcwmsStatus()
    Surface(
        color = if (ready > 0) palette.success.copy(alpha = 0.14f) else MaterialTheme.colorScheme.surfaceVariant,
        shape = RoundedCornerShape(10.dp),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                "$ready/$total satır hazır",
                fontWeight = FontWeight.Bold,
                fontSize = 13.sp,
                color = if (ready > 0) palette.success else MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.weight(1f))
            Text("Kaydedilecek miktar: ${fmtNum(stagedQty)}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/**
 * Post öncesi özet onayı. Post geri alınamadığı için operatör ne kadarını
 * kaydettiğini rakamla görmeden ilerleyemesin. [postLineCount] BC'nin gerçekten
 * kaydedeceği satır sayısıdır — miktar alanı BC tarafından önceden doldurulmuş
 * (operatörün dokunmadığı) satırlar da buna dahildir, o fark ayrıca uyarılır.
 */
@Composable
private fun PostConfirmDialog(
    title: String,
    readyCount: Int,
    postLineCount: Int,
    totalLineCount: Int,
    totalQty: Double,
    confirmLabel: String,
    extraContent: (@Composable () -> Unit)? = null,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
) {
    val palette = bcwmsStatus()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, fontWeight = FontWeight.Bold) },
        text = {
            Column(if (extraContent != null) Modifier.verticalScroll(rememberScrollState()) else Modifier) {
                Text("İşlediğiniz satır: $readyCount/$totalLineCount", fontSize = 14.sp)
                Text("Kaydedilecek satır: $postLineCount", fontSize = 14.sp)
                Text("Toplam miktar: ${fmtNum(totalQty)}", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                val extra = postLineCount - readyCount
                if (extra > 0) {
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "Dikkat: $extra satırda miktar sizin girişiniz olmadan dolu (BC varsayılanı) ve bunlar da kaydedilecek.",
                        fontSize = 12.sp,
                        color = palette.warning,
                    )
                }
                Spacer(Modifier.height(8.dp))
                Text(
                    "Kayıt, belgeyi Business Central'da postalar ve geri alınamaz.",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                extraContent?.let {
                    Spacer(Modifier.height(8.dp))
                    it()
                }
            }
        },
        confirmButton = { Button(onClick = onConfirm) { Text(confirmLabel, fontWeight = FontWeight.Bold) } },
        dismissButton = { OutlinedButton(onClick = onDismiss) { Text("Vazgeç") } },
    )
}

// ============================================================
// Tab 2: Purchase Order direct receive
// ============================================================

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PurchaseOrderTab() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var selected by remember { mutableStateOf<String?>(null) }
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var releasedOnly by remember { mutableStateOf(true) }
    var search by remember { mutableStateOf("") }

    fun load() {
        scope.launch {
            loading = true; status = "Yükleniyor..."
            // PDF §3: belge no arama yoktu. Arama artık belge no + satıcı adı +
            // SATIRLARDAKİ ürün no'ya bakar ("1002" → 1002 içeren PO'lar).
            val q = search.trim()
            // Liste en yeni 100 siparişle sınırlı; aranan sipariş eski olabilir.
            // Arama terimi belge no gibi görünüyorsa sunucuda no/satıcı adıyla filtrele.
            // BC OData Query API'si farklı alanlarda 'or' kabul etmiyor (HTTP 501):
            // önce belge no, bulunamazsa satıcı adı ile AYRI sorgu yapılır.
            val sel = "&\$select=no,vendorNo,vendorName,locationCode,expectedReceiptDate,status,lineCount,outstandingQty,percentComplete,requiresWhseReceipt,directReceiveAllowed"
            val statusClause = if (releasedOnly) "status eq 'Released'" else ""
            fun filterOf(vararg extra: String): String {
                val cs = (listOf(statusClause) + extra).filter { it.isNotBlank() }
                return if (cs.isEmpty()) "" else "&\$filter=" + cs.joinToString(" and ")
            }
            val safeQ = q.replace("'", "''")
            var page = BcApi.getAllPages(
                context,
                "purchaseSources?\$top=100&\$orderby=no desc${if (q.isBlank()) filterOf() else filterOf("contains(no,'$safeQ')")}$sel"
            )
            if (q.isNotBlank() && page.complete && page.rows.isEmpty()) {
                page = BcApi.getAllPages(
                    context,
                    "purchaseSources?\$top=100&\$orderby=no desc${filterOf("contains(vendorName,'$safeQ')")}$sel"
                )
            }
            if (q.isNotBlank() && page.complete && page.rows.isEmpty()) {
                // Ürün no ile arama: sunucu filtresi belge/satıcı adında bulamadı; ürün eşleşmesi için listeyi al.
                page = BcApi.getAllPages(context, "purchaseSources?\$top=100&\$orderby=no desc${filterOf()}$sel")
            }
            val all = if (page.complete) page.rows else emptyList()
            var itemHit = 0
            rows = if (q.isBlank()) all else {
                val itemDocsSet = com.dynops.bcwms.ui.docsContainingItem(context, "purchaseSourceLines", q)
                if (itemDocsSet == null) {
                    rows = emptyList(); loading = false
                    status = "HATA: Ürün-sipariş eşleşmelerinin tamamı alınamadı. Yenileyin."
                    return@launch
                }
                all.filter {
                    it.optString("no").contains(q, ignoreCase = true) ||
                        firstValue(it, "vendorName").contains(q, ignoreCase = true) ||
                        firstValue(it, "vendorNo").contains(q, ignoreCase = true) ||
                        it.optString("no") in itemDocsSet
                }.also { filtered -> itemHit = filtered.count { it.optString("no") in itemDocsSet } }
            }
            loading = false
            status = if (!page.complete) "HATA: Satınalma siparişi listesinin tamamı alınamadı. Yenileyin."
                else if (rows.isEmpty()) (if (q.isNotBlank()) "BOŞ: '$q' ile eşleşen sipariş/ürün yok" else "BOŞ: ${if (releasedOnly) "serbest bırakılmış" else "açık"} satınalma siparişi yok")
                else "TAMAM: ${rows.size} satınalma siparişi" + (if (itemHit > 0) " · 🔎 '$q' ürününü içerenler dahil" else "")
        }
    }
    LaunchedEffect(releasedOnly) { load() }

    var itemDocs by remember { mutableStateOf<Pair<String, Set<String>>?>(null) }
    val sel = selected
    if (sel != null) { ReceivePurchaseOrder(no = sel, onBack = { selected = null; load() }); return }

    DocListScanHandler(
        enabled = true,
        linesEndpoint = "purchaseSourceLines",
        documentsEndpoint = "purchaseSources",
        acceptDocTypes = setOf("purchaseOrder"),
        onDocument = { selected = it },
        onError = { status = it },
    ) { item, docs ->
        when { docs.isEmpty() -> status = "⚠️ '$item' açık PO'da yok"; docs.size == 1 -> selected = docs.first(); else -> { itemDocs = item to docs; status = "TAMAM: '$item' → ${docs.size} PO" } }
    }
    val shownRows = itemDocs?.let { f -> rows.filter { it.optString("no") in f.second } } ?: rows

    Column(Modifier.fillMaxSize().padding(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Button(onClick = { load() }, enabled = !loading) { WmsRefreshLabel(loading) }
            Spacer(Modifier.width(12.dp))
            FilterChip(
                selected = releasedOnly,
                onClick = { releasedOnly = !releasedOnly },
                label = { Text(if (releasedOnly) "Sadece Serbest" else "Tüm Durumlar", fontSize = 12.sp) }
            )
        }
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = search,
            onValueChange = { search = it },
            singleLine = true,
            label = { Text("PO no ile ara (örn: 106040)") },
            trailingIcon = {
                TextButton(onClick = { load() }) {
                    WmsIcon(WmsGlyph.ITEM_SEARCH, MaterialTheme.colorScheme.primary, Modifier.size(21.dp))
                }
            },
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(4.dp))
        StatusText(status)
        if (itemDocs != null) { ScanFilterChip("${itemDocs!!.first} → ${itemDocs!!.second.size} PO") { itemDocs = null } }
        Spacer(Modifier.height(8.dp))
        LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items(shownRows) { d ->
                val requiresWhse = d.optBoolean("requiresWhseReceipt", false)
                Card(onClick = { selected = d.optString("no") }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp)) {
                    Column(Modifier.padding(12.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(d.optString("no"), fontWeight = FontWeight.Bold)
                            Row {
                                if (requiresWhse) Text("⚠ Ambar Girişi", fontSize = 11.sp, color = Color(0xFFD97706), modifier = Modifier.padding(end = 6.dp))
                                Text(firstValue(d, "status"), fontSize = 12.sp, color = Color.Gray)
                            }
                        }
                        Text("Tedarikçi: ${firstValue(d, "vendorName")} (${firstValue(d, "vendorNo")})", fontSize = 12.sp, color = Color.Gray)
                        Text("Lokasyon: ${firstValue(d, "locationCode")} · Satır: ${d.optInt("lineCount")} · Kalan: ${d.optDouble("outstandingQty")}", fontSize = 12.sp, color = Color.Gray)
                        val pct = d.optInt("percentComplete")
                        if (pct > 0) LinearProgressIndicator(progress = { pct / 100f }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
                    }
                }
            }
            if (rows.isEmpty() && !loading) item { EmptyState("Uygun satınalma siparişi yok.") }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReceivePurchaseOrder(no: String, onBack: () -> Unit) {
    // Donanım Geri tuşu belge ekranından uygulamayı kapatmasın; listeye dönsün.
    androidx.activity.compose.BackHandler { onBack() }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var header by remember { mutableStateOf<JSONObject?>(null) }
    var lines by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var headerLoaded by remember { mutableStateOf(false) }
    var linesComplete by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var invoiceToo by remember { mutableStateOf(false) }
    // DKC mal kabulü (Element 4, 11 Ara 2026): PO'dan doğrudan kabulde de kayıttan sonra ürün etiketi.
    val dkc = remember { hasFeature(TenantFeature.DkcReceiving) }
    var capabilities by remember { mutableStateOf(ReceivingCapabilities.UNKNOWN) }
    LaunchedEffect(dkc) { if (dkc) capabilities = ReceivingCapabilityCache.get(context) }
    val productLabelsOffered = dkc && capabilities.offersProductLabels
    var printReceiptLabels by remember(no) { mutableStateOf(dkc) }
    var receiptLabelRowsState by remember(no) { mutableStateOf<List<ReceiptLabelRow>>(emptyList()) }
    var qtyLine by remember { mutableStateOf<JSONObject?>(null) }
    var showScan by remember { mutableStateOf(false) }
    var scanFilter by remember { mutableStateOf("") }
    // TOPLU POST (bkz. Ambar Mal Kabul): satır PATCH'i belgeyi postlamaz, kayıt
    // yalnız alttaki butondan + özet onayından sonra çalışır.
    var showPostConfirm by remember(no) { mutableStateOf(false) }
    // Operatörün bu oturumda miktar girdiği PO satırları (Line No.).
    var touched by remember(no) { mutableStateOf(ReceiptTouchedStore.load(context, no)) }
    // Ekrandan çıkıp dönünce işlenmiş satırlar unutulmasın (cihazda saklanır).
    LaunchedEffect(touched) { ReceiptTouchedStore.save(context, no, touched) }
    // Ambar Mal Kabul'deki gibi konfigüre edilebilir kolonlar (kendi tercihi:
    // PO satırlarının alan adları farklı olduğu için ayrı kolon seti + ayrı anahtar).
    var columns by remember { mutableStateOf(ColumnPrefs.get(context, "purchaseOrder.v2", GridColumns.purchaseOrder)) }
    var showColumns by remember { mutableStateOf(false) }

    fun reload(statusAfterReload: String? = null) {
        scope.launch {
            busy = true
            header = null; lines = emptyList(); headerLoaded = false; linesComplete = false
            // Başlık ve satırlar bağımsız — paralel çek.
            coroutineScope {
                val hJob = async { BcApi.get(context, "purchaseSources('$no')") }
                val lJob = async { BcApi.getAllPages(context, "purchaseSourceLines?\$filter=no eq '$no' and type eq 'Item'&\$top=200&\$orderby=lineNo") }
                val h = hJob.await()
                header = if (h.ok) runCatching { JSONObject(h.body) }.getOrNull() else null
                headerLoaded = header != null
                val l = lJob.await()
                lines = l.rows
                linesComplete = l.complete
            }
            status = when {
                statusAfterReload != null && (!headerLoaded || !linesComplete) ->
                    "$statusAfterReload Ayrıca güncel siparişin tüm satırları yüklenemedi; tekrar yenileyin."
                statusAfterReload != null -> statusAfterReload
                !headerLoaded || !linesComplete ->
                    "HATA: Siparişin tüm satırları yüklenemedi. Yenileyip tekrar deneyin."
                else -> status
            }
            busy = false
        }
    }
    LaunchedEffect(no) { reload() }

    val h = header
    val trackingRequiresWarehouse = lines.any {
        it.optBoolean("lotRequired", false) || it.optBoolean("serialRequired", false)
    }
    val directAllowed = headerLoaded && linesComplete &&
        (h?.optBoolean("directReceiveAllowed", false) == true) &&
        !trackingRequiresWarehouse
    DocumentScanHandler(
        enabled = qtyLine == null && !showScan,
        lines = lines,
        onSingleMatch = { line, _ -> if (directAllowed) { scanFilter = ""; qtyLine = line } },
        onMultiMatch = { itemNo, _ -> scanFilter = itemNo; status = "TAMAM: '$itemNo' için birden fazla satır — birini seçin" },
        onNoMatch = { r -> status = "⚠️ '${r.itemNo ?: r.value}' bu PO'da yok" },
    )
    val displayLines = if (scanFilter.isBlank()) lines else lines.filter { matchLinesByBarcode(listOf(it), com.dynops.bcwms.scanner.BarcodeIntentResolver.resolve(scanFilter)).isNotEmpty() }

    // Satır durumu: PO satırında kalan miktar "outstandingQuantity" alanından
    // gelir; girilen miktar kalanın tamamını kapatıyorsa yeşil, bir kısmını
    // kapatıyorsa sarı, operatör dokunmadıysa nötr.
    val rowDone: (JSONObject) -> Boolean = { l ->
        val out = l.optDouble("outstandingQuantity", 0.0); val t = l.optDouble("qtyToReceive", 0.0)
        l.optInt("lineNo") in touched && t > 0.0 && (out <= 0.0 || t >= out)
    }
    val rowPartial: (JSONObject) -> Boolean = { l ->
        val out = l.optDouble("outstandingQuantity", 0.0); val t = l.optDouble("qtyToReceive", 0.0)
        l.optInt("lineNo") in touched && t > 0.0 && out > 0.0 && t < out
    }
    val readyCount = lines.count { rowDone(it) || rowPartial(it) }
    val postLines = lines.filter { it.optInt("lineNo") in touched && it.optDouble("qtyToReceive", 0.0) > 0.0 }
    val postQty = postLines.sumOf { it.optDouble("qtyToReceive", 0.0) }

    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier.weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(12.dp)
        ) {
            TextButton(onClick = onBack) { Text("‹ PO Listesi") }
            DocHeaderCard(
                title = no,
                subtitle = "Tedarikçi: ${firstValue(h ?: JSONObject(), "vendorName")} (${firstValue(h ?: JSONObject(), "vendorNo")})\n" +
                    "Lokasyon: ${firstValue(h ?: JSONObject(), "locationCode")} · Durum: ${firstValue(h ?: JSONObject(), "status")}",
                percent = h?.optDouble("percentComplete")?.toInt() ?: 0
            )
            if (h != null && !directAllowed) {
                Spacer(Modifier.height(8.dp))
                Card(
                    modifier = Modifier.fillMaxWidth(),
                    colors = CardDefaults.cardColors(containerColor = Color(0xFFFEF3C7)),
                ) {
                    Text(
                        if (trackingRequiresWarehouse)
                            "Bu siparişte lot/seri izlemeli ürün var. Lot ve seri kaydını korumak için Ambar Mal Kabul ekranındaki belgeyi kullanın."
                        else "Bu lokasyon (${firstValue(h, "locationCode")}) için Ambar Mal Kabul belgesi zorunlu. İlgili belgeyi Ambar Mal Kabul ekranından tamamlayın.",
                        modifier = Modifier.padding(10.dp),
                        fontSize = 12.sp,
                        color = Color(0xFF92400E),
                    )
                    // Belgeyi ofis BC'de açmadıysa operatör bekliyordu: PO'dan
                    // ambar mal kabul belgesini terminalden üret (Kaynak Belgeleri Al).
                    OutlinedButton(
                        onClick = {
                            scope.launch {
                                busy = true; status = "Ambar mal kabul belgesi oluşturuluyor..."
                                val r = BcApi.boundAction(context, "purchaseSources", no, "createWhseReceipt")
                                busy = false
                                val created = if (r.ok) BcApi.scalarValue(r.body).trim() else ""
                                status = when {
                                    r.ok && created.isNotBlank() -> "TAMAM: $created ambar mal kabul belgesi hazır — 'Ambar Mal Kabul' sekmesinden açıp okutmaya başlayın."
                                    r.ok -> "TAMAM: Belge oluşturuldu; 'Ambar Mal Kabul' sekmesini yenileyin."
                                    else -> QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                                }
                            }
                        },
                        enabled = !busy && headerLoaded,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                    ) { Text("📥 Ambar Kabulü Oluştur") }
                }
            }
            Spacer(Modifier.height(6.dp))
            LineReadySummary(ready = readyCount, total = lines.size, stagedQty = postQty)
            Spacer(Modifier.height(6.dp))
            StatusText(status)
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Satırlar (${displayLines.size}/${lines.size}) — qty/bin için dokunun", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                if (scanFilter.isNotBlank()) { Spacer(Modifier.width(8.dp)); ScanFilterChip(scanFilter) { scanFilter = "" } }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = { showColumns = true }) { Text("Kolonlar", fontSize = 12.sp) }
            }
            if (displayLines.isEmpty() && !busy) {
                EmptyState(if (scanFilter.isNotBlank()) "Filtreyle eşleşen satır yok." else "Bu PO'da satır yok (veya tümü tamamlandı).")
            } else {
                // Ambar Mal Kabul ile aynı konfigüre edilebilir kolonlu grid.
                LineGrid(
                    defs = GridColumns.purchaseOrder,
                    columns = columns,
                    rows = displayLines,
                    modifier = Modifier.fillMaxWidth(),
                    isDone = rowDone,
                    isPartial = rowPartial,
                    showProgress = true,
                    expandRows = true,
                    onRowClick = { ln -> if (directAllowed) qtyLine = ln },
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = invoiceToo, onCheckedChange = { invoiceToo = it })
                Text("Aynı zamanda faturalandır", fontSize = 13.sp)
                if (productLabelsOffered) {
                    Checkbox(checked = printReceiptLabels, onCheckedChange = { printReceiptLabels = it })
                    Text("Etiket", fontSize = 13.sp)
                }
            }
        }

        BottomActionBar {
            OutlinedButton(onClick = { showScan = true }, enabled = !busy && directAllowed, modifier = Modifier.weight(1f)) {
                WmsActionLabel(WmsGlyph.SCAN, "Ürün Tara")
            }
        }
        BottomActionBar {
            // TOPLU POST: en az bir satır işlenmeden kayıt açılmaz.
            val canPost = headerLoaded && linesComplete && directAllowed && readyCount > 0 && postQty > 0.0
            Button(
                onClick = { showPostConfirm = true },
                enabled = !busy && canPost,
                modifier = Modifier.fillMaxWidth().height(com.dynops.bcwms.ui.wmsPrimaryButtonHeight()),
            ) {
                Text(
                    when {
                        !directAllowed -> "Doğrudan mal kabul kapalı"
                        readyCount == 0 -> "Önce satırlara miktar girin"
                        invoiceToo -> "Kaydet ve Faturala — $readyCount satır"
                        else -> "Kaydet (post) — $readyCount satır"
                    },
                    fontWeight = FontWeight.Bold,
                )
            }
        }
    }

    if (showPostConfirm) {
        PostConfirmDialog(
            title = if (invoiceToo) "Mal kabul + fatura kaydı" else "PO mal kabulünü kaydet",
            readyCount = readyCount,
            postLineCount = postLines.size,
            totalLineCount = lines.size,
            totalQty = postQty,
            confirmLabel = if (invoiceToo) "Kaydet ve Faturala" else "Kaydet",
            onDismiss = { showPostConfirm = false },
            onConfirm = {
                showPostConfirm = false
                scope.launch {
                    busy = true; status = "Mal kabul hazırlanıyor..."
                    var preflightOk = true
                    var resetCount = 0
                    for (line in lines.filter {
                        it.optInt("lineNo") !in touched && it.optDouble("qtyToReceive", 0.0) > 0.0
                    }) {
                        val reset = BcApi.patch(
                            context,
                            "purchaseSourceLines(documentType='Order',no='${no.replace("'", "''")}',lineNo=${line.optInt("lineNo")})",
                            JSONObject().apply { put("qtyToReceive", 0) }.toString(),
                        )
                        if (!reset.ok) { preflightOk = false; break }
                        resetCount++
                    }
                    if (!preflightOk) {
                        val failureStatus = receivingPreflightFailureStatus(resetCount)
                        status = failureStatus
                        reload(statusAfterReload = failureStatus)
                        return@launch
                    }
                    status = "Mal kabul kaydı..."
                    // Etiket satırları kayıttan önce alınır: kayıt satırdaki miktarı sıfırlar.
                    val labelRows = if (productLabelsOffered && printReceiptLabels) receiptLabelRows(postLines) else emptyList()
                    val body = JSONObject().apply { put("invoice", invoiceToo) }.toString()
                    val r = BcApi.boundAction(context, "purchaseSources", no, "receive", body)
                    busy = false
                    status = if (r.ok) "TAMAM: Satınalma mal kabulü kaydedildi."
                        else QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                    if (r.ok) {
                        touched = emptySet()
                        if (labelRows.isNotEmpty()) receiptLabelRowsState = labelRows else reload()
                    }
                }
            },
        )
    }

    if (receiptLabelRowsState.isNotEmpty()) {
        ReceiptLabelSheet(receiptNo = no, initialRows = receiptLabelRowsState, onDismiss = {
            receiptLabelRowsState = emptyList()
            reload()
        })
    }

    val ql = qtyLine
    if (ql != null) {
        QuantityDialogSheet(
            title = "Alınacak Miktar",
            itemNo = ql.optString("itemNo"),
            itemDescription = ql.optString("description").trim(),
            initialQty = ql.optDouble("qtyToReceive").takeIf { it > 0 }
                ?: ql.optDouble("outstandingQuantity").takeIf { it > 0 } ?: 1.0,
            initialUom = ql.optString("unitOfMeasureCode"),
            // Doğrudan satınalma satırı Reservation Entry lot/seri takibini
            // taşımaz. Takipli satırlar yukarıdaki directAllowed kapısıyla
            // Ambar Mal Kabul akışına yönlendirilir; burada kaybolacak alanı gösterme.
            showLotSerial = false,
            onDismiss = { qtyLine = null },
            onConfirm = { res ->
                qtyLine = null
                scope.launch {
                    busy = true; status = "Satır güncelleniyor..."
                    val lineNo = ql.optInt("lineNo")
                    val body = JSONObject().apply {
                        put("qtyToReceive", res.quantity)
                    }.toString()
                    val r = BcApi.patch(
                        context,
                        "purchaseSourceLines(documentType='Order',no='$no',lineNo=$lineNo)",
                        body
                    )
                    busy = false
                    status = if (r.ok) "TAMAM: Satır miktarı güncellendi."
                        else QcErrorParser.friendlyStatus(BcApi.errorMessage(r.body), r.httpCode)
                    // Satır işlendi (post YOK) — renk kodu ve toplu post aktifliği buna bağlı.
                    if (r.ok) { touched = touched + lineNo; reload() }
                }
            }
        )
    }

    if (showScan) {
        ScanItemSheet(title = "Ürün Tara (PO)", onDismiss = { showScan = false }, onItem = { _, line ->
            showScan = false
            qtyLine = line
        }, lines = lines, matchKey = "itemNo")
    }
    if (showColumns) {
        ChooseColumnsSheet(
            defs = GridColumns.purchaseOrder,
            initial = columns,
            onDismiss = { showColumns = false },
            onSave = { newCols -> columns = newCols; ColumnPrefs.save(context, "purchaseOrder.v2", newCols); showColumns = false },
        )
    }
}

/** Generic scan sheet that tries to match the scanned item against existing lines. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ScanItemSheet(
    title: String,
    onDismiss: () -> Unit,
    onItem: (item: String, line: JSONObject?) -> Unit,
    lines: List<JSONObject> = emptyList(),
    matchKey: String = "itemNo",
) {
    var item by remember { mutableStateOf("") }
    var hint by remember { mutableStateOf("") }
    com.dynops.bcwms.ui.SheetScaffold(onDismiss = onDismiss, contentPadding = androidx.compose.foundation.layout.PaddingValues(20.dp)) {
        Text(title, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Spacer(Modifier.height(12.dp))
        ScanField("Ürün No.", item, { item = it }, modifier = Modifier.fillMaxWidth(), onScanned = { raw ->
            val resolved = BarcodeIntentResolver.resolve(raw)
            item = resolved.itemNo ?: raw
            hint = "Okutuldu: ${resolved.value}"
        })
        if (hint.isNotBlank()) { Spacer(Modifier.height(6.dp)); Text(hint, fontSize = 12.sp, color = Color.Gray) }
        Spacer(Modifier.height(16.dp))
        Button(enabled = item.isNotBlank(), modifier = Modifier.fillMaxWidth(), onClick = {
            val match = lines.firstOrNull { it.optString(matchKey).equals(item.trim(), ignoreCase = true) }
            onItem(item.trim(), match)
        }) { Text("Devam") }
        Spacer(Modifier.height(24.dp))
    }
}

/** BC `listVehicleDrivers` çıktısı: [{code,name}] → (code, name). Bozuk gövdede boş liste. */
fun parseVehicleDrivers(json: String): List<Pair<String, String>> =
    runCatching {
        val arr = org.json.JSONArray(json)
        (0 until arr.length()).mapNotNull { i ->
            val o = arr.optJSONObject(i) ?: return@mapNotNull null
            val code = o.optString("code").trim()
            if (code.isBlank()) null else code to o.optString("name").trim()
        }
    }.getOrDefault(emptyList())

@Composable
private fun VehicleInfoCard(
    plate: String,
    driverCode: String,
    driverName: String,
    missing: Boolean,
    enabled: Boolean,
    onEdit: () -> Unit,
) {
    val palette = bcwmsStatus()
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        colors = CardDefaults.cardColors(
            containerColor = if (missing) palette.warning.copy(alpha = 0.18f) else MaterialTheme.colorScheme.surface,
        ),
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {
        Row(Modifier.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Araç / Sürücü", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                Text(
                    if (missing) "Plaka ve sürücü zorunlu — kayıttan önce girin"
                    else "Plaka: $plate · Sürücü: ${driverName.ifBlank { driverCode }}",
                    fontSize = 12.sp,
                    color = if (missing) palette.danger else Color.Gray,
                )
            }
            TextButton(onClick = onEdit, enabled = enabled) { Text(if (missing) "Gir" else "Düzenle") }
        }
    }
}

@Composable
private fun VehicleInfoDialog(
    initialPlate: String,
    initialDriverCode: String,
    initialVendorShipmentNo: String,
    loadDrivers: suspend () -> List<Pair<String, String>>?,
    onDismiss: () -> Unit,
    onSave: (plate: String, driverCode: String, vendorShipmentNo: String) -> Unit,
) {
    var plate by remember { mutableStateOf(initialPlate) }
    var vendorNo by remember { mutableStateOf(initialVendorShipmentNo) }
    var driver by remember { mutableStateOf(initialDriverCode) }
    var query by remember { mutableStateOf("") }
    var drivers by remember { mutableStateOf<List<Pair<String, String>>?>(null) }
    var loadError by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        val d = loadDrivers()
        loadError = d == null
        drivers = d ?: emptyList()
    }
    val shown = (drivers ?: emptyList()).filter {
        query.isBlank() || it.first.contains(query, ignoreCase = true) || it.second.contains(query, ignoreCase = true)
    }
    val valid = plate.trim().isNotBlank() && driver.isNotBlank()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Araç Bilgisi") },
        text = {
            Column(Modifier.fillMaxWidth()) {
                OutlinedTextField(
                    value = plate,
                    onValueChange = { plate = it.uppercase() },
                    label = { Text("Araç Plaka No *") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(
                    value = vendorNo,
                    onValueChange = { vendorNo = it },
                    label = { Text("Tedarikçi İrsaliye No") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(10.dp))
                Text(
                    "Sürücü *" + (if (driver.isNotBlank()) ": $driver" else ""),
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 13.sp,
                )
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    label = { Text("Sürücü ara") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(4.dp))
                when {
                    drivers == null -> Text("Sürücüler yükleniyor...", fontSize = 12.sp, color = Color.Gray)
                    loadError -> Text(
                        "HATA: Sürücü listesi alınamadı. Yenileyip tekrar deneyin.",
                        fontSize = 12.sp,
                        color = bcwmsStatus().danger,
                    )
                    shown.isEmpty() -> Text(
                        "Eşleşen sürücü yok. BC'de Araç Sürücüleri listesini kontrol edin.",
                        fontSize = 12.sp,
                        color = Color.Gray,
                    )
                    else -> LazyColumn(Modifier.fillMaxWidth().heightIn(max = 220.dp)) {
                        items(shown) { (code, name) ->
                            Row(
                                Modifier.fillMaxWidth().clickable { driver = code }.padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                RadioButton(selected = driver == code, onClick = { driver = code })
                                Column {
                                    Text(name.ifBlank { code }, fontSize = 14.sp)
                                    if (name.isNotBlank()) Text(code, fontSize = 11.sp, color = Color.Gray)
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(onClick = { onSave(plate.trim(), driver, vendorNo.trim()) }, enabled = valid) { Text("Kaydet") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Vazgeç") } },
    )
}

/** BC boş tarihi OData'da '0001-01-01' olarak döner; formda boş sayılmalı. */
internal fun bcDateOrBlank(value: String): String =
    value.trim().takeIf { it.isNotBlank() && !it.startsWith("0001-") && !it.startsWith("1753-") }.orEmpty()

/** Belgeye özel "işlenmiş satır" kümesi — cihazda saklanır, belge kapanınca silinir. */
internal object ReceiptTouchedStore {
    private const val PREFS = "bcwms_receipt_touched"
    fun load(context: android.content.Context, no: String): Set<Int> =
        runCatching {
            context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE)
                .getString("receipt:$no", "").orEmpty()
                .split(',').mapNotNull { it.trim().toIntOrNull() }.toSet()
        }.getOrDefault(emptySet())
    fun save(context: android.content.Context, no: String, touched: Set<Int>) {
        runCatching {
            context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE).edit()
                .putString("receipt:$no", touched.joinToString(",")).apply()
        }
    }
    fun clear(context: android.content.Context, no: String) {
        runCatching { context.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE).edit().remove("receipt:$no").apply() }
    }
}
