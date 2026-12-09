package com.dynops.bcwms.feature

import android.net.Uri
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.scanner.ScanField
import com.dynops.bcwms.scanner.BarcodeIntentResolver
import com.dynops.bcwms.ui.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import android.graphics.BitmapFactory
import android.graphics.Matrix
import java.time.LocalDateTime

@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ServiceModule() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var setup by remember { mutableStateOf(ServiceSetup()) }
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var order by remember { mutableStateOf<JSONObject?>(null) }
    var itemLines by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var lines by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var comments by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var attachments by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var selectedLine by remember { mutableIntStateOf(0) }
    var finished by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var detailReady by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var dialog by remember { mutableStateOf("") }
    var deleteLine by remember { mutableStateOf<JSONObject?>(null) }
    var catalog by remember { mutableStateOf<Map<String, List<JSONObject>>>(emptyMap()) }
    var values by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var laborSaved by remember { mutableStateOf(false) }
    var confirmLeaveFinish by remember { mutableStateOf(false) }
    var customers by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var customerItems by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var customerSalesOrders by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var logEntries by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var historyOpen by remember { mutableStateOf(false) }
    var checklist by remember { mutableStateOf<List<ServiceCheckQuestion>>(emptyList()) }
    var checklistLoaded by remember { mutableStateOf(false) }
    // Ayıkband (26 Kas 2026): after "İşi Bitir" the terminal walks on to signature and posting,
    // so a finished job is not left half closed.
    var closingFlow by remember { mutableStateOf(false) }
    // BC 1.14.0.16 switches (assignment, van stock, position while working). Each stays hidden on an
    // older BC; a switch whose action turns out to be missing is hidden for the rest of the visit.
    var mineOnly by remember { mutableStateOf(true) }
    var assignHidden by remember { mutableStateOf(false) }
    var vanOpen by remember { mutableStateOf(false) }
    var vanHidden by remember { mutableStateOf(false) }
    var vanStock by remember { mutableStateOf<List<ServiceVanStockRow>?>(null) }
    var trackOff by remember { mutableStateOf(false) }
    fun value(key: String) = values[key].orEmpty()
    suspend fun fetch(path: String): List<JSONObject> {
        val r = BcApi.getAllPages(context, path)
        check(r.complete) { BcApi.errorMessage(r.error?.body.orEmpty()) }
        return r.rows
    }
    suspend fun reload() {
        val current = order
        if (current == null) {
            // Every open service order is loaded; with assignment on, "Benim işlerim" narrows the list on screen.
            // "Kayıt bekleyen" = finished on site and still to be posted (Servisi Kaydet).
            val orders = fetch("serviceOrders?\$filter=" + Uri.encode(if(finished) "status eq 'Finished'" else "status ne 'Finished'"))
                .filter { !finished || it.optBoolean("awaitingPost", true) }
            // Urgent work first, then the earliest promised date, then the newest order (late SLA jobs before all, when SLA is on).
            rows = serviceSortJobs(orders, setup.useSla)
        } else {
            detailReady = false
            val r = BcApi.get(context, "serviceOrders(${current.optString("id")})")
            check(r.ok) { BcApi.errorMessage(r.body) }
            order = JSONObject(r.body)
            val filter = "?\$filter=" + Uri.encode("documentNo eq '${serviceODataText(current.optString("no"))}'")
            itemLines = fetch("serviceItemLines$filter")
            lines = fetch("serviceLines$filter")
            comments = fetch("serviceComments?\$filter=" + Uri.encode("no eq '${serviceODataText(current.optString("no"))}'"))
            attachments = fetch("serviceAttachments?\$filter=" + Uri.encode("no eq '${serviceODataText(current.optString("no"))}'"))
            // Service history (BC 1.14.0.8+); an older BC has no log and the notes list is shown instead.
            logEntries = runCatching {
                fetch("serviceLogEntries?\$orderby=entryNo&\$filter=" + Uri.encode("serviceOrderNo eq '${serviceODataText(current.optString("no"))}'"))
            }.getOrDefault(emptyList())
            if(itemLines.none { it.optInt("lineNo") == selectedLine }) selectedLine = itemLines.firstOrNull()?.optInt("lineNo") ?: 0
            detailReady = true
        }
    }
    suspend fun refreshAfterAction() {
        // A refresh failure must not replace an action failure or erase entered values.
        try { reload() } catch (e: Exception) {
            message += "\nYenileme başarısız: ${e.message.orEmpty()}"
        }
    }
    fun dismissForm() {
        if (busy) return
        if (laborSaved) confirmLeaveFinish = true else dialog = ""
    }
    fun runJob(job: suspend () -> Unit) {
        if(busy) return
        busy = true
        scope.launch {
            try { job() } catch(e: Exception) { message = e.message ?: "İşlem başarısız" }
            finally { busy = false }
        }
    }
    suspend fun action(name: String, vararg fields: Pair<String, Any>): String {
        val r = BcApi.post(context, "serviceOrders(${order!!.optString("id")})/Microsoft.NAV.$name", serviceActionBody(*fields))
        check(r.ok) { BcApi.errorMessage(r.body) }
        return r.body
    }
    // Position at "İşe Başla" and "İşi Bitir" (only when BC asks for it): sent on its own after the
    // step is saved, so a slow or missing fix never delays or fails the job.
    fun reportLocation(kind: String, orderId: String, line: Int) {
        if (!setup.recordLocation) return
        if (orderId.isBlank()) return
        scope.launch {
            runCatching {
                val position = serviceCurrentPosition(context) ?: return@launch
                BcApi.post(context, "serviceOrders($orderId)/Microsoft.NAV.recordLocation", serviceLocationBody(line, kind, position))
            }
        }
    }
    var locationAsked by remember { mutableStateOf(false) }
    val locationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { }
    LaunchedEffect(order?.optString("id"), setup.recordLocation, setup.trackLocation) {
        if (order != null && (setup.recordLocation || setup.trackLocation) && !locationAsked && !serviceHasLocationPermission(context)) {
            locationAsked = true
            runCatching { locationPermission.launch(SERVICE_LOCATION_PERMISSIONS) }
        }
    }
    // Position while working (BC switch "trackLocation"): one point every N minutes for the opened
    // equipment while it is started and not finished, and only while this screen is on show. No
    // background service; a missing fix or a failed request is skipped without a word.
    val lifecycleOwner = LocalLifecycleOwner.current
    val trackOrderId = order?.optString("id").orEmpty()
    val trackLine = itemLines.firstOrNull { it.optInt("lineNo") == selectedLine }
    fun lineHasDate(line: JSONObject?, key: String) = line?.optString(key).let { !it.isNullOrBlank() && it != "0001-01-01" }
    val trackMinutes = if (trackOff) 0 else serviceTrackIntervalMinutes(setup.trackLocation, setup.trackIntervalMinutes)
    val tracking = serviceShouldTrack(trackMinutes, trackOrderId.isNotBlank() && trackLine != null,
        lineHasDate(trackLine, "startingDate"), lineHasDate(trackLine, "finishingDate"))
    val trackClock = remember { mutableMapOf<String, Long>() }
    LaunchedEffect(trackOrderId, selectedLine, tracking, trackMinutes) {
        if (!tracking) return@LaunchedEffect
        val key = "$trackOrderId|$selectedLine"
        val line = selectedLine
        val intervalMs = trackMinutes * 60_000L
        lifecycleOwner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val last = trackClock.getOrPut(key) { System.currentTimeMillis() }
                delay(serviceTrackWaitMs(intervalMs, last, System.currentTimeMillis()))
                trackClock[key] = System.currentTimeMillis()
                runCatching {
                    val position = serviceCurrentPosition(context) ?: return@runCatching
                    val r = BcApi.post(context, "serviceOrders($trackOrderId)/Microsoft.NAV.recordLocation", serviceLocationBody(line, "track", position))
                    // A BC that does not take "track" points is not asked again.
                    if (!r.ok && (r.httpCode == 400 || r.httpCode == 404 || r.httpCode == 405)) trackOff = true
                }
            }
        }
    }
    val vanOn = setup.useVanStock && setup.myVanLocationCode.isNotBlank() && setup.id.isNotBlank() && !vanHidden
    // "İşi Üstlen": BC decides (skills, switch); its refusal is shown as it is.
    fun takeJob() = runJob {
        val r = BcApi.post(context, "serviceOrders(${order!!.optString("id")})/Microsoft.NAV.assignToMe", serviceActionBody("serviceItemLineNo" to selectedLine))
        if (!r.ok && serviceActionMissing(r.httpCode, r.body)) { assignHidden = true; return@runJob }
        try {
            check(r.ok) { BcApi.errorMessage(r.body) }
            message = "İş size atandı."
        } finally { refreshAfterAction() }
    }
    fun execute(name: String, vararg fields: Pair<String, Any>) = runJob {
        // The order and line the step belongs to, taken before the request runs.
        val stepOrderId = order?.optString("id").orEmpty()
        val stepLine = selectedLine
        try {
            action(name, *fields); dialog = ""; message = "İşlem tamamlandı."
            if (name == "startWork") reportLocation("start", stepOrderId, stepLine)
        } finally { refreshAfterAction() }
    }
    fun isSigned() = attachments.any { it.optString("fileName").startsWith("IMZA-") }
    fun continueClosing() {
        val open = serviceUnfinishedItems(itemLines)
        when(serviceAfterFinish(open.size, setup.allowTerminalPosting, isSigned())) {
            "next" -> {
                closingFlow = false
                selectedLine = open.first().optInt("lineNo")
                message = "Ekipman bitirildi. Sıradaki ekipman: " + open.first().optString("description").ifBlank { open.first().optString("serviceItemNo") }
            }
            "sign" -> { closingFlow = true; message = ""; dialog = "Müşteri İmzası" }
            "post" -> { closingFlow = false; dialog = "Servisi Kaydet" }
            else -> { closingFlow = false; message = "İş bitirildi. Servis kaydını ofis yapacak." }
        }
    }
    fun attach(bitmap: Bitmap, signature: Boolean) {
        if (busy) { message = "Önceki işlem sürüyor; birkaç saniye sonra tekrar deneyin."; return }
        runJob {
            val bytes = withContext(Dispatchers.Default) {
                val size = serviceBitmapSize(bitmap.width, bitmap.height)
                val scaled = Bitmap.createScaledBitmap(bitmap, size.first, size.second, true)
                ByteArrayOutputStream().use { output ->
                    scaled.compress(if(signature) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 80, output)
                    output.toByteArray()
                }
            }
            try {
                action("addAttachment", "fileName" to serviceFileName(order!!.optString("no"), signature, LocalDateTime.now()),
                    "base64Content" to serviceBase64(bytes), "kind" to if(signature) "signature" else "photo")
                dialog = ""; message = if(signature) "Müşteri imzası kaydedildi." else "Ek kaydedildi."
            } finally { refreshAfterAction() }
            if(signature && closingFlow) continueClosing()
        }
    }
    // Full-resolution photo through a FileProvider file (TakePicturePreview only returns a thumbnail).
    var pendingPhoto by remember { mutableStateOf<java.io.File?>(null) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        val file = pendingPhoto
        pendingPhoto = null
        if (ok && file != null && file.length() > 0) {
            scope.launch {
                val bitmap = withContext(Dispatchers.IO) { runCatching { serviceDecodePhoto(file.absolutePath) }.getOrNull() }
                file.delete()
                if (bitmap == null) message = "Fotoğraf okunamadı." else attach(bitmap, false)
            }
        } else file?.delete()
    }
    fun launchCamera() {
        runCatching {
            val dir = java.io.File(context.cacheDir, "service_photos").apply { mkdirs() }
            val file = java.io.File(dir, "foto-${System.currentTimeMillis()}.jpg")
            val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".fileprovider", file)
            pendingPhoto = file
            camera.launch(uri)
        }.onFailure { pendingPhoto = null; message = "Kamera açılamadı." }
    }
    // The existing barcode scanner declares CAMERA. Android requires its grant
    // even for an external camera intent when that permission is declared.
    val cameraPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) launchCamera() else message = "Fotoğraf için kamera izni verilmedi."
    }
    LaunchedEffect(Unit) {
        runJob {
            val r = BcApi.get(context, "serviceSetups")
            check(r.ok) { BcApi.errorMessage(r.body) }
            setup = parseServiceSetup(r.body)
            reload()
        }
    }
    LaunchedEffect(finished) { if(setup.enabled) runJob { reload() } }
    androidx.activity.compose.BackHandler(order != null && !busy) { dialog = ""; laborSaved = false; message = ""; order = null; runJob { reload() } }
    fun open(name: String) {
        values = mapOf("commentType" to "General", "hours" to "1", "quantity" to "1", "workTypeCode" to setup.defaultWorkTypeCode)
        laborSaved = false
        message = ""
        if(name == "İşi Bitir") {
            val line = itemLines.firstOrNull { it.optInt("lineNo") == selectedLine }
            val start = runCatching {
                val date = line?.optString("startingDate").orEmpty()
                if (date.isBlank() || date == "0001-01-01") null
                else LocalDateTime.parse("${date}T${line?.optString("startingTime")?.removeSuffix("Z")}")
            }.getOrNull()
            // Labor already entered for this item (an earlier attempt, or "İşçilik Ekle") is not asked for again.
            // Only the technician's own lines: a colleague's hours on the same item are not his.
            val already = lines.filter { serviceEnumName(it.optString("type")) == "Resource" && it.optInt("serviceItemLineNo") == selectedLine &&
                setup.myResourceNo.isNotBlank() && it.optString("no") == setup.myResourceNo }
                .sumOf { it.optDouble("quantity", 0.0) }
            val elapsed = serviceElapsedHours(start, LocalDateTime.now(), setup.laborRoundingHours)
            values = values + ("hours" to serviceQtyText(serviceRemainingHours(elapsed, already))) + ("laborAlready" to if(already > 0) serviceQtyText(already) else "")
            // The elapsed time is replaced by a zero suggestion only when labor was really entered before.
        }
        catalog = emptyMap()
        checklist = emptyList()
        checklistLoaded = false
        dialog = name
        // "Araçta: …" hint; read on its own so a slow or failed answer never holds up adding the part.
        if(name == "Parça Ekle" && vanOn && vanStock == null) scope.launch { serviceLoadVanStock(context, setup.id)?.let { vanStock = it } }
        runJob {
            val names = when(name) {
                "Beklet" -> listOf("serviceRepairStatuses")
                "İşi Bitir" -> listOf("serviceFaultAreas", "serviceSymptomCodes", "serviceFaultCodes", "serviceResolutionCodes", "serviceWorkTypes")
                "İşçilik Ekle" -> listOf("serviceWorkTypes")
                else -> emptyList()
            }
            catalog = names.associateWith { fetch(it) }
            if(name == "İşi Bitir") {
                // Checklist of the service item (BC 1.14.0.10+); an older BC has none and finishes as before.
                val group = itemLines.firstOrNull { it.optInt("lineNo") == selectedLine }?.optString("serviceItemGroupCode").orEmpty()
                // Only a BC without the endpoint (404) counts as "no checklist"; any other failure blocks
                // finishing, so a required question is never skipped by a network error.
                val r = BcApi.getAllPages(context, "serviceChecklistQuestions")
                check(r.complete || r.error?.httpCode == 404) { "Kontrol listesi yüklenemedi: " + BcApi.errorMessage(r.error?.body.orEmpty()) }
                checklist = serviceChecklistFor(if(r.complete) r.rows else emptyList(), group)
                checklistLoaded = true
            }
        }
    }
    fun openNewService() {
        values = mapOf("priority" to "Medium")
        customerItems = emptyList()
        customerSalesOrders = emptyList()
        message = ""
        dialog = "Yeni Servis"
        if (customers.isEmpty()) runJob {
            customers = fetch("serviceCustomers?\$select=no,name,city,blocked")
                .filter { serviceEnumName(it.optString("blocked")) != "All" }
        }
    }
    fun selectCustomer(c: JSONObject) {
        values = values + ("customerNo" to c.optString("no")) + ("customerName" to c.optString("name")) +
            ("customerCity" to c.optString("city")) + ("serviceItemNo" to "") + ("salesOrderNo" to "")
        customerItems = emptyList()
        customerSalesOrders = emptyList()
        runJob {
            val filter = "\$filter=" + Uri.encode("customerNo eq '${serviceODataText(c.optString("no"))}'")
            customerItems = fetch("serviceItems?$filter")
            // Optional: the customer's open sales orders (BC 1.14.0.8+).
            customerSalesOrders = runCatching { fetch("serviceSalesOrders?\$orderby=orderDate%20desc&$filter") }.getOrDefault(emptyList())
        }
    }
    val status = bcwmsStatus()
    @Composable fun priorityColor(value: String): Color = when(servicePriorityColor(value)) {
        "danger" -> status.danger; "warning" -> status.warning; "success" -> status.success; else -> MaterialTheme.colorScheme.outline
    }
    @Composable fun statusPill(value: String) {
        val c = when(serviceStatusColor(value)) {
            "success" -> status.success; "warning" -> status.warning; "primary" -> MaterialTheme.colorScheme.primary; else -> MaterialTheme.colorScheme.onSurfaceVariant
        }
        InfoPill(serviceStatusLabel(value), c.copy(alpha = 0.12f), c)
    }
    // SLA (BC switch "useSla"): time left to the promised response, or how late the job is.
    @Composable fun slaPill(row: JSONObject) {
        val text = if(setup.useSla) serviceSlaText(row) else ""
        if(text.isBlank()) return
        val c = when(serviceSlaColor(row.optString("slaState"))) {
            "danger" -> status.danger; "warning" -> status.warning; else -> MaterialTheme.colorScheme.onSurfaceVariant
        }
        InfoPill(text, c.copy(alpha = 0.12f), c)
    }
    @Composable fun sectionTitle(text: String) {
        Text(text, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.padding(top = 6.dp))
    }
    // The list and the job detail share this column: opening a job far down the list, or coming
    // back from one, must start at the top instead of keeping the other screen's scroll position.
    val scroll = rememberScrollState()
    LaunchedEffect(order?.optString("no")) { scroll.scrollTo(0) }
    Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if(busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        StatusText(message)
        if(order == null) {
            if(!vanOn) {
                if(setup.isTechnician) Button({ openNewService() }, enabled = !busy, modifier = Modifier.fillMaxWidth().height(52.dp)) {
                    Text("+ Yeni Servis", fontWeight = FontWeight.Bold)
                }
            } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if(setup.isTechnician) Button({ openNewService() }, enabled = !busy, modifier = Modifier.weight(1f).height(52.dp)) {
                    Text("+ Yeni Servis", fontWeight = FontWeight.Bold)
                }
                OutlinedButton({ message = ""; vanOpen = true }, enabled = !busy, modifier = (if(setup.isTechnician) Modifier else Modifier.weight(1f)).height(52.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp)) { Text("Araç Stoğum", maxLines = 1, softWrap = false) }
            }
            val assignOn = setup.useAssignment
            // "Benim işlerim" needs a technician to be "me"; an office user keeps the plain list.
            val myListOn = assignOn && setup.isTechnician
            val mine = myListOn && mineOnly && !finished
            if(myListOn) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(mine, { mineOnly = true; if(finished) { rows = emptyList(); finished = false } }, label = { Text("Benim işlerim") }, enabled = !busy)
                FilterChip(!finished && !mineOnly, { mineOnly = false; if(finished) { rows = emptyList(); finished = false } }, label = { Text("Tüm işler") }, enabled = !busy)
                FilterChip(finished, { if(!finished) { rows = emptyList(); finished = true } }, label = { Text("Kayıt bekleyen") }, enabled = !busy)
            } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                FilterChip(!finished, { if(finished) { rows = emptyList(); finished = false } }, label = { Text("Açık işler") }, enabled = !busy)
                FilterChip(finished, { if(!finished) { rows = emptyList(); finished = true } }, label = { Text("Kayıt bekleyen") }, enabled = !busy)
            }
            OutlinedButton({ runJob { reload() } }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { WmsRefreshLabel(busy) }
            val shownRows = serviceMyJobs(rows, mine)
            if(shownRows.isNotEmpty()) Text(
                "${shownRows.size} " + if(finished) "kayıt bekleyen iş" else if(mine) "size atanmış iş" else "açık iş",
                style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if(shownRows.isEmpty() && !busy) EmptyState(when {
                finished -> "Kaydedilmeyi bekleyen bitmiş iş yok."
                mine && rows.isNotEmpty() -> "Size atanmış açık iş yok. Diğer işler için \"Tüm işler\"e dokunun."
                mine -> "Size atanmış açık iş yok."
                else -> "Açık servis işi yok."
            })
            shownRows.forEach { row ->
                val priority = row.optString("priority")
                Card(onClick = {
                    detailReady = false
                    order = row
                    selectedLine = 0; runJob { reload() }
                }, enabled = !busy, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                    Row(Modifier.height(IntrinsicSize.Min)) {
                        Box(Modifier.width(6.dp).fillMaxHeight().background(priorityColor(priority)))
                        Column(Modifier.padding(12.dp).weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(row.optString("no"), style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                                InfoPill(servicePriorityLabel(priority), priorityColor(priority).copy(alpha = 0.14f), priorityColor(priority))
                            }
                            Text(row.optString("name"), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold,
                                maxLines = 2, overflow = TextOverflow.Ellipsis)
                            row.optString("description").takeIf { it.isNotBlank() }?.let {
                                Text(it, style = MaterialTheme.typography.bodyMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                            // Where the equipment stands at the customer ("Tesis › Hat"), when BC knows it.
                            serviceLocationLine(serviceText(row, "locationPath")).takeIf { it.isNotBlank() }?.let {
                                Text(it, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            // City, promised date and who is already on the job, in one quiet line.
                            val facts = listOf(row.optString("city"),
                                serviceDateText(row.optString("responseDate")).let { if(it.isBlank()) "" else "Yanıt: $it" },
                                row.optString("technicianNames").takeUnless { assignOn && it == serviceText(row, "assignedResourceName") }.orEmpty()).filter { it.isNotBlank() }
                            if(facts.isNotEmpty()) Text(facts.joinToString(" · "), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2, overflow = TextOverflow.Ellipsis)
                            if(assignOn) Text(serviceAssignmentText(serviceText(row, "assignedResourceNo"), serviceText(row, "assignedResourceName"), serviceText(row, "assignedDate")),
                                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                statusPill(row.optString("status"))
                                slaPill(row)
                                if(row.optString("salesOrderNo").isNotBlank()) InfoPill(row.optString("salesOrderNo"), MaterialTheme.colorScheme.primary.copy(alpha = 0.10f), MaterialTheme.colorScheme.primary)
                            }
                        }
                    }
                }
            }
        } else {
            val o = order!!
            val selected = itemLines.firstOrNull { it.optInt("lineNo") == selectedLine }
            val ready = !busy && detailReady && selected != null
            fun hasDate(key: String) = selected?.optString(key).let { !it.isNullOrBlank() && it != "0001-01-01" }
            // 0 = to start, 1 = working, 2 = finished and waiting to be posted.
            val step = serviceStep(hasDate("startingDate"), hasDate("finishingDate"))
            val onHold = serviceEnumName(o.optString("status")) == "On Hold"
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton({ dialog = ""; laborSaved = false; message = ""; order = null; runJob { reload() } }, enabled = !busy) { Text("‹ İşler") }
                Spacer(Modifier.weight(1f))
                TextButton({ runJob { reload() } }, enabled = !busy) { Text("Yenile") }
            }

            // ---- 1. What is the job: one card, read top to bottom.
            Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(o.optString("no"), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            slaPill(o)
                            o.optString("priority").takeIf { it.isNotBlank() }?.let { InfoPill(servicePriorityLabel(it), priorityColor(it).copy(alpha = 0.14f), priorityColor(it)) }
                        }
                    }
                    Text(o.optString("description").ifBlank { o.optString("name") }, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Text(listOf(o.optString("name").takeIf { o.optString("description").isNotBlank() }.orEmpty(), o.optString("city")).filter { it.isNotBlank() }.joinToString(" · "),
                        style = MaterialTheme.typography.bodyLarge)
                    // "Tesis › Hat" above the equipment; with several equipments each one shows its own place below.
                    if(itemLines.size <= 1) serviceLocationLine(itemLines.firstOrNull()?.let { serviceText(it, "locationPath") }.orEmpty(), serviceText(o, "locationPath"))
                        .takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.bodyMedium) }
                    // The equipment belongs to the job description when there is only one.
                    if(itemLines.size == 1) itemLines[0].let { line ->
                        val equipment = listOf(line.optString("description").takeIf { it != o.optString("description") }.orEmpty(), line.optString("serviceItemNo"),
                            line.optString("serialNo").let { if(it.isBlank()) "" else "Seri $it" }).filter { it.isNotBlank() }.joinToString(" · ")
                        if(equipment.isNotBlank()) Text(equipment, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    val facts = listOf(
                        serviceDateText(o.optString("responseDate")).let { if(it.isBlank()) "" else "Yanıt: $it ${serviceTimeText(o.optString("responseTime"))}".trim() },
                        o.optString("salesOrderNo").let { if(it.isBlank()) "" else "Satış siparişi: $it" },
                        o.optString("technicianNames").let { if(it.isBlank() || (setup.useAssignment && it == serviceText(o, "assignedResourceName"))) "" else "Teknisyen: $it" },
                        o.optString("contactName").let { if(it.isBlank()) "" else "İlgili: $it" }).filter { it.isNotBlank() }
                    facts.forEach { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    // Assignment (BC switch "useAssignment"): who is planned on the job; a free job can be taken.
                    if(setup.useAssignment) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(serviceAssignmentText(serviceText(o, "assignedResourceNo"), serviceText(o, "assignedResourceName"), serviceText(o, "assignedDate")),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                        if(!assignHidden && setup.isTechnician && detailReady && serviceCanTakeJob(true, serviceText(o, "assignedResourceNo"),
                                itemLines.any { lineHasDate(it, "startingDate") }))
                            OutlinedButton({ takeJob() }, enabled = ready, modifier = Modifier.height(36.dp), shape = RoundedCornerShape(12.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp)) { Text("İşi Üstlen", style = MaterialTheme.typography.labelLarge, maxLines = 1, softWrap = false) }
                    }
                    val address = serviceAddressText(o.optString("address"), o.optString("address2"), o.optString("postCode"), o.optString("city"))
                    val phone = listOf("phoneNo", "phoneNo2").map { o.optString(it).trim() }.firstOrNull { it.isNotBlank() }.orEmpty()
                    if(address.isNotBlank() || phone.isNotBlank()) {
                        HorizontalDivider(Modifier.padding(vertical = 4.dp))
                        if(address.isNotBlank()) Text(address, style = MaterialTheme.typography.bodyMedium)
                        if(phone.isNotBlank()) Text("Tel: $phone", style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }

            // Several service item lines (faults) on one order: pick the one being worked on.
            if(itemLines.size > 1) {
                sectionTitle("Servis satırları")
                itemLines.forEach { line ->
                    val isSel = selectedLine == line.optInt("lineNo")
                    Card(onClick = { if(!busy) selectedLine = line.optInt("lineNo") }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp),
                        colors = CardDefaults.cardColors(containerColor = if(isSel) MaterialTheme.colorScheme.primary.copy(alpha = 0.08f) else MaterialTheme.colorScheme.surface),
                        border = androidx.compose.foundation.BorderStroke(if(isSel) 2.dp else 1.dp, if(isSel) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant)) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(line.optString("description"), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                            Text(listOf(serviceText(line, "locationPath"), line.optString("serviceItemNo"), line.optString("serialNo").let { if(it.isBlank()) "" else "Seri $it" }).filter { it.isNotBlank() }.joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }

            // A further fault found on site gets its own line, with its own parts and labor.
            // Needs BC 1.14.0.21 (the same version that brings the price option).
            if(detailReady && o.has("showPrice") && serviceEnumName(o.optString("status")) != "Finished" && setup.isTechnician) {
                TextButton({ if(!busy) { message = ""; values = values + ("itemLineText" to ""); dialog = "Arıza Satırı" } }, enabled = !busy,
                    modifier = Modifier.fillMaxWidth()) { Text("+ Arıza satırı ekle") }
            }

            // ---- 2. Where the job stands and the one thing to do next.
            Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        listOf("Başla", "Bitir", "Kaydet").forEachIndexed { index, label ->
                            val done = index < step
                            val current = index == step
                            if(index > 0) HorizontalDivider(Modifier.weight(1f).padding(horizontal = 6.dp),
                                color = if(index <= step) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, thickness = 2.dp)
                            Box(Modifier.size(26.dp).background(if(done || current) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant,
                                androidx.compose.foundation.shape.CircleShape), contentAlignment = Alignment.Center) {
                                Text(if(done) "✓" else "${index + 1}", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                    color = if(done || current) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface)
                            }
                            Text(label, modifier = Modifier.padding(start = 6.dp), style = MaterialTheme.typography.labelLarge,
                                fontWeight = if(current) FontWeight.Bold else FontWeight.Normal,
                                color = if(done || current) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    val progress = serviceProgressText(serviceTimeText(selected?.optString("startingTime").orEmpty()).takeIf { hasDate("startingDate") }.orEmpty(),
                        serviceTimeText(selected?.optString("finishingTime").orEmpty()).takeIf { hasDate("finishingDate") }.orEmpty(),
                        "", // arıza ve yapılan iş aşağıdaki "Çalışma sayfası" kartında
                        if(onHold) selected?.optString("repairStatusText").orEmpty() else "")
                    if(progress.isNotBlank()) Text(progress, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    when(step) {
                        0 -> Button({ execute("startWork", "serviceItemLineNo" to selectedLine) }, enabled = ready,
                            modifier = Modifier.fillMaxWidth().height(wmsPrimaryButtonHeight())) { Text("İşe Başla", fontWeight = FontWeight.Bold) }
                        1 -> Button({ open("İşi Bitir") }, enabled = ready,
                            modifier = Modifier.fillMaxWidth().height(wmsPrimaryButtonHeight())) { Text("İşi Bitir", fontWeight = FontWeight.Bold) }
                        else -> {
                            val signed = isSigned()
                            val openItems = serviceUnfinishedItems(itemLines)
                            if(openItems.isNotEmpty()) {
                                Button({ selectedLine = openItems.first().optInt("lineNo") }, enabled = !busy,
                                    modifier = Modifier.fillMaxWidth().height(wmsPrimaryButtonHeight())) { Text("Sıradaki Ekipmana Geç", fontWeight = FontWeight.Bold) }
                                Text("Bu ekipman bitti. Servisi kaydetmek için şunları da bitirin: " +
                                    openItems.joinToString(", ") { it.optString("description").ifBlank { it.optString("serviceItemNo") } },
                                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else if(setup.allowTerminalPosting) {
                                Button({ message = ""; if(signed) { closingFlow = false; dialog = "Servisi Kaydet" } else { closingFlow = true; dialog = "Müşteri İmzası" } },
                                    enabled = !busy && detailReady && lines.isNotEmpty(),
                                    modifier = Modifier.fillMaxWidth().height(wmsPrimaryButtonHeight()), colors = ButtonDefaults.buttonColors(containerColor = status.success)) {
                                    Text("Servisi Kaydet", fontWeight = FontWeight.Bold)
                                }
                                Text(when {
                                    lines.isEmpty() -> "Parça veya işçilik satırı olmadığı için kayıt ofiste yapılır."
                                    setup.requireSignature && !signed -> "Önce müşteri imzası alınır, sonra servis kaydedilir."
                                    signed -> "Müşteri imzası alındı. Servisi kaydedebilirsiniz."
                                    else -> "Önce müşteri imzası istenir (müşteri yoksa imzasız devam edilebilir), sonra servis kaydedilir."
                                }, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            } else Text("İş bitirildi. Servis kaydını ofis yapacak.", style = MaterialTheme.typography.bodyMedium, color = status.success, fontWeight = FontWeight.SemiBold)
                        }
                    }
                    // Everything else is optional and small.
                    val tiles = buildList {
                        // Ayıkband (20 Kas 2026): işçilik süresi en son, yalnız İşi Bitir'de girilir;
                        // ara işçilik girişi Bitir'deki süreyle birlikte iki kez sayılabiliyordu.
                        if(step < 2) add("Parça" to "Parça Ekle")
                        add("Not" to "Not Ekle"); add("Fotoğraf" to "Fotoğraf"); add("İmza" to "Müşteri İmzası")
                        if(step < 2) add("Beklet" to "Beklet")
                    }
                    tiles.chunked(4).forEach { rowTiles ->
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            rowTiles.forEach { (label, name) ->
                                OutlinedButton({
                                    when(name) {
                                        "Fotoğraf" -> if (androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.CAMERA) == android.content.pm.PackageManager.PERMISSION_GRANTED) launchCamera()
                                            else cameraPermission.launch(android.Manifest.permission.CAMERA)
                                        "Müşteri İmzası" -> { message = ""; dialog = "Müşteri İmzası" }
                                        else -> open(name)
                                    }
                                }, enabled = if(name == "Fotoğraf" || name == "Müşteri İmzası") !busy && detailReady else ready,
                                    modifier = Modifier.weight(1f).height(44.dp), shape = RoundedCornerShape(12.dp), contentPadding = PaddingValues(horizontal = 2.dp)) {
                                    Text(label, style = MaterialTheme.typography.labelLarge, maxLines = 1, softWrap = false)
                                }
                            }
                            repeat(4 - rowTiles.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }

            // ---- 3. The worksheet of the job: what was found, what was done, parts and labor.
            // Ayıkband (2 Ara 2026): "Parça ve işçilik" listesi yerine BC'deki çalışma sayfasının karşılığı tek kart.
            val faultArea = selected?.optString("faultAreaText").orEmpty().ifBlank { selected?.optString("faultAreaCode").orEmpty() }
            val symptom = selected?.optString("symptomText").orEmpty().ifBlank { selected?.optString("symptomCode").orEmpty() }
            val resolution = selected?.optString("resolutionText").orEmpty().ifBlank { selected?.optString("resolutionCode").orEmpty() }
            val hasFault = listOf(faultArea, symptom, resolution).any { it.isNotBlank() }
            // With several service item lines the worksheet shows the selected one's parts and labor.
            val shownLines = serviceLinesForItem(lines, itemLines.size, selectedLine)
            val priceInfo = servicePriceInfo(o)
            // The card is there from the moment the job opens (2 Ara 2026: "başlanmadan neden gözükmüyor"):
            // an empty worksheet says so instead of hiding where parts and labor will appear.
            if(detailReady || lines.isNotEmpty() || hasFault) {
                Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                    Column(Modifier.padding(top = 14.dp)) {
                        Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("Çalışma sayfası", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                            val repair = selected?.optString("repairStatusText").orEmpty()
                            val repairColor = when { step >= 2 -> status.success; onHold -> status.warning; else -> MaterialTheme.colorScheme.primary }
                            if(repair.isNotBlank()) InfoPill(repair, repairColor.copy(alpha = 0.12f), repairColor)
                        }
                        @Composable fun fact(label: String, value: String, modifier: Modifier) {
                            Column(modifier) {
                                Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Text(value.ifBlank { "—" }, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                            }
                        }
                        if(hasFault) {
                            Row(Modifier.padding(start = 14.dp, end = 14.dp, top = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                fact("Arıza yeri", faultArea, Modifier.weight(1f))
                                fact("Sorun", symptom, Modifier.weight(1f))
                            }
                            if(resolution.isNotBlank()) fact("Yapılan iş", resolution, Modifier.padding(start = 14.dp, end = 14.dp, top = 10.dp))
                        }
                        if(shownLines.isEmpty()) Text(
                            if(hasFault) "Parça ya da işçilik eklenmedi." else "Henüz parça ya da işçilik eklenmedi. Arıza ve yapılan iş, iş bitirilirken yazılır.",
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 8.dp))
                        Spacer(Modifier.height(14.dp))
                        serviceWorksheetGroups(shownLines).forEach { group ->
                            Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f)).padding(horizontal = 14.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                Text(group.title.uppercase(java.util.Locale("tr")), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                Text(group.total, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            group.lines.forEachIndexed { index, line ->
                                val shipped = line.optDouble("quantityShipped", 0.0)
                                if(index > 0) HorizontalDivider(Modifier.padding(horizontal = 14.dp))
                                Row(Modifier.fillMaxWidth().combinedClickable(onClick = {}, onLongClick = {
                                    if(!busy && detailReady && shipped == 0.0 && line.optDouble("quantityConsumed", 0.0) == 0.0) deleteLine = line
                                }).padding(horizontal = 14.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    Column(Modifier.weight(1f)) {
                                        Text(line.optString("description"), style = MaterialTheme.typography.bodyMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                        if(shipped > 0) Text("kaydedildi", style = MaterialTheme.typography.labelSmall, color = status.success)
                                        if(priceInfo?.show == true) {
                                            val priceText = serviceLinePriceText(line)
                                            if(priceText.isNotBlank()) Text(priceText, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            if(line.optBoolean("warrantyApplied")) Text("Garanti kapsamında", style = MaterialTheme.typography.labelSmall, color = status.success)
                                        }
                                    }
                                    Text("${serviceQtyText(line.optDouble("quantity", 0.0))} ${line.optString("unitOfMeasureCode")}",
                                        style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Bold, maxLines = 1, softWrap = false)
                                }
                            }
                        }
                        // Ayıkband (7 Ara 2026): some services are shown to the customer with prices, others are invoiced later.
                        if(priceInfo != null) {
                            HorizontalDivider()
                            Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text("Müşteriye fiyat gösterilsin", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                                    Text(if(priceInfo.show) "Fiyatlar müşteriye gösterilir." else "Fiyat gösterilmez; fatura sonra gelir.",
                                        style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                Switch(priceInfo.show, { execute("setShowPrice", "showPrice" to it) }, enabled = !busy && detailReady)
                            }
                            if(priceInfo.show) {
                                Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f)).padding(horizontal = 14.dp, vertical = 10.dp),
                                    verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    @Composable fun totalRow(label: String, amount: Double, bold: Boolean) = Row(Modifier.fillMaxWidth()) {
                                        Text(label, style = if(bold) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodyMedium,
                                            fontWeight = if(bold) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
                                        Text(serviceMoneyText(amount, priceInfo.currency), style = if(bold) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodyMedium,
                                            fontWeight = if(bold) FontWeight.Bold else FontWeight.Normal)
                                    }
                                    totalRow("Ara toplam", priceInfo.net, false)
                                    totalRow("KDV", priceInfo.vat, false)
                                    totalRow("Genel toplam", priceInfo.gross, true)
                                }
                            }
                        }
                    }
                }
                if(shownLines.any { it.optDouble("quantityShipped", 0.0) == 0.0 }) Text("Yanlış satırı silmek için üzerine uzun basın.",
                    style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            // Notes the history does not cover (typed before the log existed, or not logged) are never hidden.
            val unlogged = serviceUnloggedComments(comments.map { it.optString("comment") }, logEntries.map { it.optString("entryText") }).map { comments[it] }
            if(unlogged.isNotEmpty()) {
                sectionTitle("Notlar")
                unlogged.forEach {
                    Text("${serviceCommentTypeLabel(it.optString("type"))} · ${serviceDateText(it.optString("date"))}  ${it.optString("comment")}", style = MaterialTheme.typography.bodyMedium)
                }
            }
            if(logEntries.isNotEmpty()) {
                // Typed notes are always shown; the steps of the job open on request.
                val notes = logEntries.filter { serviceLogIsNote(it.optString("entryType")) }
                val shown = if(historyOpen) logEntries else notes
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(if(historyOpen) "Servis geçmişi" else "Notlar", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    TextButton({ historyOpen = !historyOpen }) { Text(if(historyOpen) "Yalnız notlar" else "Tüm geçmiş (${logEntries.size})") }
                }
                if(shown.isNotEmpty()) Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        shown.forEach { entry ->
                            val type = entry.optString("entryType")
                            val note = serviceLogIsNote(type)
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                                Box(Modifier.padding(top = 5.dp).size(9.dp).background(
                                    if(note) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, androidx.compose.foundation.shape.CircleShape))
                                Column(Modifier.weight(1f)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(serviceLogTypeLabel(type), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                                        Text(serviceLogTimeText(entry.optString("loggedAt")), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                    val text = entry.optString("entryText")
                                    if(text.isNotBlank()) Text(text, style = if(note) MaterialTheme.typography.bodyMedium else MaterialTheme.typography.bodySmall,
                                        color = if(note) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
                                    entry.optString("technicianName").ifBlank { entry.optString("userName") }.takeIf { it.isNotBlank() }?.let {
                                        Text(it, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if(attachments.isNotEmpty()) {
                sectionTitle("Ekler (${attachments.size})")
                attachments.forEach { Text("• " + it.optString("fileName") + it.optString("fileExtension").let { e -> if(e.isBlank() || it.optString("fileName").endsWith(".$e")) "" else ".$e" },
                    style = MaterialTheme.typography.bodySmall) }
            }
        }
    }
    deleteLine?.let { line -> AlertDialog(onDismissRequest = { if(!busy) deleteLine = null }, title = { Text("Satır silinsin mi?") },
        text = { Text(line.optString("description")) }, confirmButton = { Button({ deleteLine = null; execute("deleteLine", "lineNo" to line.optInt("lineNo")) }, enabled = !busy) { Text("Sil") } },
        dismissButton = { TextButton({ deleteLine = null }, enabled = !busy) { Text("Vazgeç") } }) }
    if(dialog == "Servisi Kaydet") AlertDialog(onDismissRequest = { if(!busy) dialog = "" }, title = { Text("Servisi kaydet") },
        text = { Text(serviceClosingSummary(itemLines, lines, isSigned(), servicePriceInfo(order))) },
        confirmButton = { Button({ runJob {
            try {
                val response = action("postShipment", "consume" to false)
                message = "Servis sevkiyatı kaydedildi: ${runCatching { JSONObject(response).optString("value", response) }.getOrDefault(response)}"
                dialog = ""; order = null
                vanStock = null // posted parts leave the van; the hint is read again next time
            } finally { refreshAfterAction() }
        } }, enabled = !busy) { Text("Kaydet") } }, dismissButton = { TextButton({ dialog = "" }, enabled = !busy) { Text("Vazgeç") } })
    if(dialog == "Müşteri İmzası") SheetScaffold(onDismiss = { if(!busy) { dialog = ""; closingFlow = false } }) {
        if(closingFlow) Text("Son adım: müşteriye imzalatın, ardından servis kaydedilir.", style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        StatusText(message)
        servicePriceInfo(order)?.let { price ->
            if(price.show) Text("Toplam: ${serviceMoneyText(price.gross, price.currency)} (KDV dahil)", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            else Text("Fiyat müşteriye gösterilmiyor; fatura sonra gelir.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        ServiceSignature(busy, onSave = { attach(it, true) })
        if(closingFlow && !setup.requireSignature) TextButton({ closingFlow = false; message = ""; dialog = "Servisi Kaydet" }, enabled = !busy,
            modifier = Modifier.fillMaxWidth()) { Text("Müşteri yok — imzasız devam et") }
    }
    if(vanOpen && vanOn) ServiceVanStockSheet(setup, onStock = { vanStock = it }, onUnavailable = { vanOpen = false; vanHidden = true }, onDismiss = { vanOpen = false })
    if(dialog == "Yeni Servis") SheetScaffold(onDismiss = { if(!busy) dialog = "" }) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Yeni Servis", style = MaterialTheme.typography.titleLarge)
            StatusText(message)
            if(value("customerNo").isBlank()) {
                OutlinedTextField(value("customerQuery"), { values = values + ("customerQuery" to it) }, label = { Text("Müşteri ara (ad, no veya şehir)") },
                    singleLine = true, enabled = !busy, modifier = Modifier.fillMaxWidth())
                val query = value("customerQuery")
                val matches = if(query.trim().length < 2) emptyList() else customers.filter {
                    serviceSearchMatches(query, it.optString("name"), it.optString("no"), it.optString("city"))
                }.take(25)
                if(query.trim().length < 2) Text("En az 2 harf yazın.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                else if(matches.isEmpty() && !busy) Text("Müşteri bulunamadı.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                matches.forEach { c ->
                    OutlinedCard(onClick = { selectCustomer(c) }, enabled = !busy, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp)) {
                        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                            Text(c.optString("name"), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(listOf(c.optString("no"), c.optString("city")).filter { it.isNotBlank() }.joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            } else {
                Card(Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer)) {
                    Row(Modifier.padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(value("customerName"), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(listOf(value("customerNo"), value("customerCity")).filter { it.isNotBlank() }.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                        }
                        TextButton({ values = values - "customerNo" - "customerName" - "customerCity" - "serviceItemNo" - "salesOrderNo"; customerItems = emptyList(); customerSalesOrders = emptyList() }, enabled = !busy) { Text("Değiştir") }
                    }
                }
                var itemsOpen by remember { mutableStateOf(false) }
                val selectedItem = customerItems.firstOrNull { it.optString("no") == value("serviceItemNo") }
                Text("Servis maddesi (ekipman)", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Box(Modifier.fillMaxWidth()) {
                    OutlinedButton({ itemsOpen = true }, enabled = !busy, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp)) {
                        Text(selectedItem?.let { "${it.optString("no")} · ${it.optString("description")}" }
                            ?: if(customerItems.isEmpty()) "Bu müşterinin servis maddesi yok" else "Servis maddesi seçmeden devam",
                            modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text("▾")
                    }
                    DropdownMenu(itemsOpen, { itemsOpen = false }) {
                        DropdownMenuItem(text = { Text("Servis maddesi seçmeden devam") }, onClick = { values = values + ("serviceItemNo" to ""); itemsOpen = false })
                        customerItems.forEach { item -> DropdownMenuItem(text = { Text("${item.optString("no")} · ${item.optString("description")}") },
                            onClick = { values = values + ("serviceItemNo" to item.optString("no")); itemsOpen = false }) }
                    }
                }
                if(customerSalesOrders.isNotEmpty()) {
                    var ordersOpen by remember { mutableStateOf(false) }
                    val selectedOrder = customerSalesOrders.firstOrNull { it.optString("no") == value("salesOrderNo") }
                    Text("Satış siparişi (isteğe bağlı)", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Box(Modifier.fillMaxWidth()) {
                        OutlinedButton({ ordersOpen = true }, enabled = !busy, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp)) {
                            Text(selectedOrder?.let { serviceSalesOrderLabel(it.optString("no"), it.optString("orderDate"), it.optString("yourReference"), it.optString("externalDocumentNo")) }
                                ?: "Satış siparişine bağlamadan devam", modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("▾")
                        }
                        DropdownMenu(ordersOpen, { ordersOpen = false }) {
                            DropdownMenuItem(text = { Text("Satış siparişine bağlamadan devam") }, onClick = { values = values + ("salesOrderNo" to ""); ordersOpen = false })
                            customerSalesOrders.take(40).forEach { so -> DropdownMenuItem(
                                text = { Text(serviceSalesOrderLabel(so.optString("no"), so.optString("orderDate"), so.optString("yourReference"), so.optString("externalDocumentNo"))) },
                                onClick = { values = values + ("salesOrderNo" to so.optString("no")); ordersOpen = false }) }
                        }
                    }
                }
                OutlinedTextField(value("description"), { values = values + ("description" to it.take(100)) }, label = { Text("Arıza / iş açıklaması") },
                    minLines = 2, enabled = !busy, modifier = Modifier.fillMaxWidth())
                Text("Öncelik", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("Low" to "Düşük", "Medium" to "Orta", "High" to "Yüksek").forEach { (code, label) ->
                        FilterChip(value("priority") == code, { values = values + ("priority" to code) }, label = { Text(label) }, enabled = !busy)
                    }
                }
                Button({
                    runJob {
                        require(value("description").isNotBlank()) { "Arıza açıklaması girin." }
                        val fields = arrayOf<Pair<String, Any>>(
                            "customerNo" to value("customerNo"), "serviceItemNo" to value("serviceItemNo"),
                            "description" to value("description").trim(), "priority" to value("priority").ifBlank { "Medium" },
                            // Nobody is assigned: the new job shows up in every technician's list.
                            "assignToMe" to setup.useAssignment)
                        // The plain action also works on a BC without the sales order link.
                        val r = if(value("salesOrderNo").isBlank()) BcApi.post(context, "serviceSetups(${setup.id})/Microsoft.NAV.createServiceOrder", serviceActionBody(*fields))
                            else BcApi.post(context, "serviceSetups(${setup.id})/Microsoft.NAV.createServiceOrderForSalesOrder",
                                serviceActionBody(*fields, "salesOrderNo" to value("salesOrderNo")))
                        check(r.ok) { BcApi.errorMessage(r.body) }
                        val no = JSONObject(r.body).optString("value")
                        val created = fetch("serviceOrders?\$filter=" + Uri.encode("no eq '${serviceODataText(no)}'")).firstOrNull()
                        dialog = ""
                        message = "$no servis siparişi oluşturuldu."
                        if(created != null) {
                            detailReady = false
                            order = JSONObject().put("id", created.optString("id")).put("no", no)
                            selectedLine = 0
                        }
                        refreshAfterAction()
                    }
                }, enabled = !busy && setup.id.isNotBlank(), modifier = Modifier.fillMaxWidth().height(52.dp)) {
                    Text("Servisi Oluştur", fontWeight = FontWeight.Bold)
                }
            }
            TextButton({ if(!busy) dialog = "" }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text("Vazgeç") }
        }
    }
    if(dialog == "Arıza Satırı") AlertDialog(onDismissRequest = { if(!busy) dialog = "" }, title = { Text("Arıza satırı ekle") },
        text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            StatusText(message)
            OutlinedTextField(value("itemLineText"), { values = values + ("itemLineText" to it.take(100)) }, label = { Text("Arıza / yapılacak iş") },
                minLines = 2, enabled = !busy, modifier = Modifier.fillMaxWidth())
        } },
        confirmButton = { Button({ runJob {
            val text = value("itemLineText").trim()
            require(text.isNotBlank()) { "Arıza açıklaması girin." }
            val before = itemLines.map { it.optInt("lineNo") }.toSet()
            try {
                action("addItemLine", "serviceItemNo" to "", "description" to text)
                dialog = ""; message = "Arıza satırı eklendi."
            } finally {
                refreshAfterAction()
                // The new line is the one worked on next.
                itemLines.map { it.optInt("lineNo") }.firstOrNull { it !in before }?.let { selectedLine = it }
            }
        } }, enabled = !busy) { Text("Ekle") } },
        dismissButton = { TextButton({ dialog = "" }, enabled = !busy) { Text("Vazgeç") } })
    if(dialog.isNotBlank() && dialog !in listOf("Servisi Kaydet", "Müşteri İmzası", "Yeni Servis", "Arıza Satırı")) SheetScaffold(onDismiss = { dismissForm() }) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(dialog, style = MaterialTheme.typography.titleLarge)
            StatusText(message)
            @Composable fun field(key: String, label: String) {
                val numeric = key == "hours" || key == "quantity"
                OutlinedTextField(value(key), { values = values + (key to it) }, label = { Text(label) }, enabled = !busy && !(laborSaved && key == "hours"),
                    singleLine = key != "text" && key != "resolutionNote",
                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = if(numeric) androidx.compose.ui.text.input.KeyboardType.Decimal else androidx.compose.ui.text.input.KeyboardType.Text),
                    modifier = Modifier.fillMaxWidth())
            }
            @Composable fun choose(key: String, label: String, options: List<JSONObject>, codeKey: String = "code", showCode: Boolean = true) {
                var expanded by remember { mutableStateOf(false) }
                fun describe(o: JSONObject): String {
                    val d = o.optString("description", o.optString("resourceName"))
                    return if (showCode && d.isNotBlank()) "${o.optString(codeKey)} · $d" else if (showCode) o.optString(codeKey) else d
                }
                val current = options.firstOrNull { it.optString(codeKey) == value(key) }?.let { describe(it) } ?: value(key)
                Column(Modifier.fillMaxWidth()) {
                    Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Box(Modifier.fillMaxWidth()) {
                        OutlinedButton({ expanded = true }, enabled = !busy && !(laborSaved && key == "workTypeCode"), modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(10.dp)) {
                            Text(current.ifBlank { "Seçin" }, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("▾")
                        }
                        DropdownMenu(expanded, { expanded = false }) {
                            DropdownMenuItem(text = { Text("—") }, onClick = { values = values + (key to ""); expanded = false })
                            options.forEach { option -> DropdownMenuItem(text = { Text(describe(option)) }, onClick = {
                                values = values + (key to option.optString(codeKey))
                                expanded = false
                            }) }
                        }
                    }
                }
            }
            // One tap per answer: the options are shown as chips with their plain names, never as codes.
            @Composable fun chips(key: String, title: String, options: List<JSONObject>, step: String = "", locked: Boolean = false) {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if(step.isNotBlank()) Box(Modifier.size(22.dp).background(
                            if(value(key).isBlank()) MaterialTheme.colorScheme.outlineVariant else MaterialTheme.colorScheme.primary, androidx.compose.foundation.shape.CircleShape),
                            contentAlignment = Alignment.Center) {
                            Text(if(value(key).isBlank()) step else "✓", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                color = if(value(key).isBlank()) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onPrimary)
                        }
                        Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                    }
                    if(options.isEmpty()) Text(if(busy) "Yükleniyor…" else "Tanımlı seçenek yok.", style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        options.forEach { option ->
                            val code = option.optString("code")
                            FilterChip(value(key) == code, { values = values + (key to if(value(key) == code) "" else code) },
                                label = { Text(serviceChoiceLabel(code, option.optString("description")), style = MaterialTheme.typography.bodyLarge) },
                                enabled = !busy && !locked, modifier = Modifier.heightIn(min = 40.dp))
                        }
                    }
                }
            }
            when(dialog) {
                "Beklet" -> chips("repairStatusCode", "Neden bekletiliyor?", catalog["serviceRepairStatuses"].orEmpty().filter { it.optBoolean("waitingForCustomer") || it.optBoolean("sparePartOrdered") })
                "İşi Bitir" -> {
                    Text("Üç soruyu dokunarak cevaplayın. Kod yazmanız gerekmez.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    chips("faultAreaCode", "Arıza neredeydi?", catalog["serviceFaultAreas"].orEmpty(), "1")
                    chips("symptomCode", "Sorun neydi?", catalog["serviceSymptomCodes"].orEmpty(), "2")
                    chips("resolutionCode", "Ne yapıldı?", catalog["serviceResolutionCodes"].orEmpty(), "3")
                    OutlinedTextField(value("resolutionNote"), { values = values + ("resolutionNote" to it) }, label = { Text("Açıklama (yapılan işi kısaca yazın)") },
                        minLines = 3, enabled = !busy, modifier = Modifier.fillMaxWidth())
                    if(checklist.isNotEmpty()) {
                        HorizontalDivider()
                        Text("Kontrol listesi", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                        checklist.forEach { q ->
                            val title = q.question + if(q.required) " *" else ""
                            when(q.answerType) {
                                "YesNo" -> Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(title, style = MaterialTheme.typography.bodyMedium)
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        listOf("Yes" to "Evet", "No" to "Hayır").forEach { (code, label) ->
                                            FilterChip(value(q.key) == code, { values = values + (q.key to if(value(q.key) == code) "" else code) },
                                                label = { Text(label, style = MaterialTheme.typography.bodyLarge) }, enabled = !busy, modifier = Modifier.heightIn(min = 40.dp))
                                        }
                                    }
                                }
                                else -> OutlinedTextField(value(q.key), { values = values + (q.key to it) }, label = { Text(title) }, enabled = !busy,
                                    singleLine = q.answerType == "Number",
                                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = if(q.answerType == "Number")
                                        androidx.compose.ui.text.input.KeyboardType.Decimal else androidx.compose.ui.text.input.KeyboardType.Text),
                                    modifier = Modifier.fillMaxWidth())
                            }
                        }
                    }
                    HorizontalDivider()
                    Text("İşçilik", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton({ values = values + ("hours" to serviceStepHours(value("hours"), -1, setup.laborRoundingHours)) }, enabled = !busy && !laborSaved,
                            modifier = Modifier.size(52.dp), contentPadding = PaddingValues(0.dp), shape = RoundedCornerShape(12.dp)) { Text("−", style = MaterialTheme.typography.titleLarge) }
                        OutlinedTextField(value("hours"), { values = values + ("hours" to it) }, label = { Text("Saat") }, enabled = !busy && !laborSaved, singleLine = true,
                            keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = androidx.compose.ui.text.input.KeyboardType.Decimal),
                            modifier = Modifier.weight(1f))
                        OutlinedButton({ values = values + ("hours" to serviceStepHours(value("hours"), 1, setup.laborRoundingHours)) }, enabled = !busy && !laborSaved,
                            modifier = Modifier.size(52.dp), contentPadding = PaddingValues(0.dp), shape = RoundedCornerShape(12.dp)) { Text("+", style = MaterialTheme.typography.titleLarge) }
                    }
                    if(laborSaved) Text("İşçilik kaydedildi; yalnız işi bitirme adımı tekrarlanacak.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    else if(value("laborAlready").isNotBlank()) Text("Bu iş için daha önce ${value("laborAlready")} saat işçilik girdiniz. Buraya yalnız eklenecek süreyi yazın.",
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    // One work type that is already the default needs no question.
                    val workTypes = catalog["serviceWorkTypes"].orEmpty()
                    if(workTypes.size > 1 || (workTypes.size == 1 && value("workTypeCode") != workTypes[0].optString("code")))
                        chips("workTypeCode", "İş türü", workTypes, locked = laborSaved)
                }
                "Parça Ekle" -> {
                    ScanField(label = "Madde no / barkod", value = value("itemNo"), onValueChange = { values = values + ("itemNo" to it) }, onScanned = { values = values + ("itemNo" to it) }, enabled = !busy)
                    if(vanOn) vanStock?.let { serviceVanQuantityText(it, serviceScannedItemNo(value("itemNo"))) }?.takeIf { it.isNotBlank() }?.let {
                        Text(it, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    field("quantity", "Miktar")
                }
                "Not Ekle" -> {
                    chips("commentType", "Not türü", listOf("General" to "Genel", "Fault" to "Arıza", "Resolution" to "Çözüm", "Internal" to "Dahili").map { JSONObject().put("code", it.first).put("description", it.second) })
                    OutlinedTextField(value("text"), { values = values + ("text" to it) }, label = { Text("Not") }, minLines = 3, enabled = !busy, modifier = Modifier.fillMaxWidth())
                }
            }
            if(dialog == "İşçilik Ekle") field("hours", "İşçilik saati")
            if(dialog == "İşçilik Ekle") choose("workTypeCode", "İş türü", catalog["serviceWorkTypes"].orEmpty())
            if(dialog == "İşçilik Ekle") field("description", "Açıklama")
            // The finish form is long; repeat the message next to the button so a missing answer is seen.
            if(dialog == "İşi Bitir") StatusText(message)
            Button({
                runJob {
                    var finishedNow = false
                    try {
                        val line = "serviceItemLineNo" to selectedLine
                        val stepOrderId = order?.optString("id").orEmpty()
                        val stepLine = selectedLine
                        val hours = value("hours").replace(',', '.').toDoubleOrNull()
                        when(dialog) {
                            "Beklet" -> { require(value("repairStatusCode").isNotBlank()) { "Bekletme nedenini seçin." }; action("setRepairStatus", line, "repairStatusCode" to value("repairStatusCode")) }
                            "İşi Bitir" -> {
                                serviceFinishProblem(
                                    catalog["serviceFaultAreas"].orEmpty().isNotEmpty(), value("faultAreaCode"),
                                    catalog["serviceSymptomCodes"].orEmpty().isNotEmpty(), value("symptomCode"),
                                    catalog["serviceResolutionCodes"].orEmpty().isNotEmpty(), value("resolutionCode"), value("resolutionNote").trim(),
                                    hours, if(laborSaved) 1.0 else value("laborAlready").replace(',', '.').toDoubleOrNull() ?: 0.0,
                                )?.let { problem -> throw IllegalArgumentException(problem) }
                                hours!!
                                check(checklistLoaded) { "Kontrol listesi yüklenemedi. Pencereyi kapatıp yeniden açın." }
                                serviceChecklistProblem(checklist, values)?.let { problem -> throw IllegalArgumentException(problem) }
                                // Save labor before finishWork: a finished order rejects new lines.
                                // Retain this flag on failure so retry never repeats saved labor.
                                if(!laborSaved && hours > 0) {
                                    action("addLabor", line, "hours" to hours, "workTypeCode" to value("workTypeCode"), "description" to "")
                                    laborSaved = true
                                }
                                // BC picks the fault code from the fault area and the problem; the terminal never asks for it.
                                val finishFields = arrayOf<Pair<String, Any>>(line, "faultAreaCode" to value("faultAreaCode"), "symptomCode" to value("symptomCode"), "faultCode" to "",
                                    "resolutionCode" to value("resolutionCode"), "resolutionNote" to value("resolutionNote").trim())
                                if(checklist.isEmpty()) action("finishWork", *finishFields)
                                else action("finishWorkWithChecklist", *finishFields, "checklistAnswers" to serviceChecklistAnswersJson(checklist, values))
                                reportLocation("finish", stepOrderId, stepLine)
                                finishedNow = true
                            }
                            "İşçilik Ekle" -> {
                                require(hours != null && hours.isFinite() && hours > 0) { "Sıfırdan büyük saat girin." }
                                action("addLabor", line, "hours" to hours, "workTypeCode" to value("workTypeCode"), "description" to value("description"))
                            }
                            "Parça Ekle" -> {
                                val quantity = value("quantity").replace(',', '.').toDoubleOrNull()
                                require(quantity != null && quantity.isFinite() && quantity > 0) { "Geçerli miktar girin." }
                                val scanned = BarcodeIntentResolver.resolve(value("itemNo"))
                                val item = scanned.itemNo ?: scanned.value
                                require(item.isNotBlank()) { "Madde no girin." }
                                // Scanner labels are resolved locally, then checked against the BC item number
                                // (BCWMS items entity: no/description/baseUnitOfMeasure).
                                val r = BcApi.get(context, "items?\$filter=" + Uri.encode("no eq '${serviceODataText(item)}'") + "&\$select=no,description,baseUnitOfMeasure")
                                check(r.ok) { BcApi.errorMessage(r.body) }
                                val verified = BcApi.parseValueArray(r.body).firstOrNull { it.optString("no").equals(item, true) }
                                require(verified != null) { "Madde bulunamadı: $item" }
                                action("addPart", line, "itemNo" to verified.optString("no"), "quantity" to quantity, "locationCode" to "")
                            }
                            "Not Ekle" -> {
                                require(value("text").isNotBlank()) { "Not girin." }
                                action("addComment", line, "commentType" to value("commentType").ifBlank { "General" }, "text" to value("text"))
                            }
                        }
                        dialog = ""; laborSaved = false; message = "İşlem tamamlandı."
                    } finally { refreshAfterAction() }
                    if(finishedNow) continueClosing()
                }
            }, enabled = !busy && (detailReady || laborSaved), modifier = Modifier.fillMaxWidth().height(52.dp)) {
                Text(if(laborSaved) "İşi Bitirmeyi Tekrar Dene" else if(dialog == "İşi Bitir") "İşi Bitir" else "Kaydet", fontWeight = FontWeight.Bold)
            }
            TextButton({ dismissForm() }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text("Vazgeç") }
        }
    }
    if (confirmLeaveFinish) AlertDialog(
        onDismissRequest = { confirmLeaveFinish = false },
        title = { Text("İş henüz bitirilmedi") },
        text = { Text("İşçilik kaydedildi, ancak işi bitirme işlemi tamamlanmadı. Girilen arıza ve çözüm bilgileriyle yeniden deneyebilirsiniz. Çıkılsın mı?") },
        confirmButton = { TextButton({ confirmLeaveFinish = false; laborSaved = false; dialog = "" }) { Text("Çık") } },
        dismissButton = { TextButton({ confirmLeaveFinish = false }) { Text("Geri Dön") } },
    )
}

@Composable
private fun ServiceSignature(busy: Boolean, onSave: (Bitmap) -> Unit) {
    val strokes = remember { mutableStateListOf<List<Offset>>() }
    var width by remember { mutableIntStateOf(1) }
    var height by remember { mutableIntStateOf(1) }
    Text("Müşteri İmzası")
    Canvas(Modifier.fillMaxWidth().height(240.dp).background(Color.White).onSizeChanged { width = it.width; height = it.height }
        .pointerInput(busy) {
            if(!busy) detectDragGestures(onDragStart = { strokes.add(listOf(it)) }, onDrag = { change, _ ->
                change.consume(); if(strokes.isNotEmpty()) strokes[strokes.lastIndex] = strokes.last() + change.position
            })
        }) {
        strokes.forEach { stroke -> stroke.zipWithNext().forEach { (a, b) -> drawLine(Color.Black, a, b, 4f) } }
    }
    TextButton({ strokes.clear() }, enabled = !busy) { Text("Temizle") }
    Button({
        val bounds = serviceSignatureSize(strokes.flatten().map { it.x to it.y })
        val bitmap = Bitmap.createBitmap(minOf(width, bounds.first + 4).coerceAtLeast(1), minOf(height, bounds.second + 4).coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        canvas.drawColor(android.graphics.Color.WHITE)
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.BLACK; strokeWidth = 4f; strokeCap = android.graphics.Paint.Cap.ROUND }
        strokes.forEach { it.zipWithNext().forEach { (a,b) -> canvas.drawLine(a.x,a.y,b.x,b.y,paint) } }
        onSave(bitmap)
    }, enabled = !busy && strokes.any { it.size > 1 }) { Text("Kaydet") }
}

/** Decodes a camera JPEG at most ~2x the upload size and applies its EXIF rotation. */
internal fun serviceDecodePhoto(path: String, maxSide: Int = 1600): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(path, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
    var sample = 1
    while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
    val bitmap = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
    val degrees = when (android.media.ExifInterface(path).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL)) {
        android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
        android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
        android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
        else -> 0f
    }
    if (degrees == 0f) return bitmap
    return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, Matrix().apply { postRotate(degrees) }, true)
}
