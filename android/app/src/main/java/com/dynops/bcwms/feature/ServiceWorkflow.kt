package com.dynops.bcwms.feature

import org.json.JSONObject
import java.time.LocalDateTime
import java.time.Duration
import java.time.format.DateTimeFormatter
import java.util.Base64
import kotlin.math.ceil

data class ServiceSetup(
    val enabled: Boolean = false, val hideWarehouseModules: Boolean = false,
    val allowTerminalPosting: Boolean = false, val requireSignature: Boolean = false,
    val laborRoundingHours: Double = 0.25, val defaultWorkTypeCode: String = "",
    val isDispatcher: Boolean = false, val id: String = "", val isTechnician: Boolean = false,
    val myResourceNo: String = "", val recordLocation: Boolean = false,
    // BC 1.14.0.16+; an older BC sends none of these and every one stays off.
    val useAssignment: Boolean = false, val useSla: Boolean = false, val slaWarningHours: Double = 0.0,
    val trackLocation: Boolean = false, val trackIntervalMinutes: Int = 0,
    val useVanStock: Boolean = false, val myVanLocationCode: String = "", val useServiceLocations: Boolean = false,
)
fun parseServiceSetup(json: String): ServiceSetup = runCatching {
    val root = JSONObject(json)
    val o = if (root.has("value")) root.getJSONArray("value").optJSONObject(0) ?: JSONObject() else root
    ServiceSetup(o.optBoolean("enabled"), o.optBoolean("hideWarehouseModules"),
        o.optBoolean("allowTerminalPosting"), o.optBoolean("requireSignature"),
        o.optDouble("laborRoundingHours", 0.25).takeIf { it.isFinite() && it > 0 } ?: 0.25,
        o.optString("defaultWorkTypeCode", ""), o.optBoolean("isDispatcher"), o.optString("id", ""), o.optBoolean("isTechnician"),
        o.optString("myResourceNo", ""), o.optBoolean("recordLocation"),
        o.optBoolean("useAssignment"), o.optBoolean("useSla"),
        o.optDouble("slaWarningHours", 0.0).takeIf { it.isFinite() && it > 0 } ?: 0.0,
        o.optBoolean("trackLocation"), o.optInt("trackIntervalMinutes", 0).coerceAtLeast(0),
        o.optBoolean("useVanStock"), serviceText(o, "myVanLocationCode"), o.optBoolean("useServiceLocations"))
}.getOrDefault(ServiceSetup())
/** A text field of a BC row; a missing field or JSON null reads as blank (never the word "null"). */
fun serviceText(o: JSONObject, key: String): String = if (o.isNull(key)) "" else o.optString(key, "").trim()
/** BC API returns option/enum names with spaces encoded as _x0020_ ("In_x0020_Process"). */
fun serviceEnumName(value: String): String = value.replace("_x0020_", " ").trim()
fun serviceStatusLabel(value: String): String = when(serviceEnumName(value)) {
    "Pending" -> "Bekliyor"; "In Process" -> "İşlemde"; "Finished" -> "Tamamlandı"; "On Hold" -> "Beklemede"
    "Active" -> "Aktif"; "Nonactive" -> "Pasif"; "Canceled" -> "İptal"; "Reallocation Needed" -> "Yeniden atanmalı"
    else -> serviceEnumName(value)
}
fun serviceCommentTypeLabel(value: String): String = when(serviceEnumName(value)) {
    "General" -> "Genel"; "Fault" -> "Arıza"; "Resolution" -> "Çözüm"; "Internal" -> "Dahili"; "Accessory" -> "Aksesuar"
    else -> serviceEnumName(value)
}
fun serviceLineTypeLabel(value: String): String = when(serviceEnumName(value)) {
    "Item" -> "Parça"; "Resource" -> "İşçilik"; "Cost" -> "Masraf"; "G/L Account" -> "Hesap"; else -> serviceEnumName(value)
}
/** One block of the job's worksheet (parts, labor or the rest) with the short total of its header. */
data class ServiceLineGroup(val title: String, val total: String, val lines: List<JSONObject>)

/**
 * Worksheet lines in the order the office reads them: parts, labor, then anything else.
 * Parts are counted ("2 kalem"); labor is summed when every line uses the same unit ("2,5 SAAT").
 */
fun serviceWorksheetGroups(lines: List<JSONObject>): List<ServiceLineGroup> {
    fun type(line: JSONObject) = serviceEnumName(line.optString("type"))
    val parts = lines.filter { type(it) == "Item" }
    val labor = lines.filter { type(it) == "Resource" }
    val other = lines.filter { type(it) != "Item" && type(it) != "Resource" }
    val laborUnits = labor.map { it.optString("unitOfMeasureCode").trim() }.distinct()
    val laborTotal = if (laborUnits.size == 1) "${serviceQtyText(labor.sumOf { it.optDouble("quantity", 0.0) })} ${laborUnits[0]}".trim()
        else "${labor.size} satır"
    return listOfNotNull(
        if (parts.isEmpty()) null else ServiceLineGroup("Parça", "${parts.size} kalem", parts),
        if (labor.isEmpty()) null else ServiceLineGroup("İşçilik", laborTotal, labor),
        if (other.isEmpty()) null else ServiceLineGroup("Diğer", "${other.size} satır", other),
    )
}
/** "0001-01-01" is BC's blank date. */
fun serviceDateText(value: String): String =
    if (value.isBlank() || value.startsWith("0001-01-01")) "" else runCatching {
        java.time.LocalDate.parse(value.take(10)).format(DateTimeFormatter.ofPattern("dd.MM.yyyy"))
    }.getOrDefault(value)
/** Sort key for the job list: jobs without a promised date come after the dated ones. */
fun serviceDateSortKey(value: String): String =
    if (value.isBlank() || value.startsWith("0001-01-01")) "9999-12-31" else value.take(10)
fun serviceTimeText(value: String): String = value.removeSuffix("Z").take(5).takeIf { it.length == 5 && it != "00:00" }.orEmpty()
fun serviceQtyText(value: Double): String =
    if (value == Math.floor(value)) value.toLong().toString() else java.math.BigDecimal(value).setScale(2, java.math.RoundingMode.HALF_UP).stripTrailingZeros().toPlainString().replace('.', ',')
fun servicePriorityLabel(value: String): String = when(serviceEnumName(value)) {
    "High" -> "Yüksek"; "Medium" -> "Orta"; "Low" -> "Düşük"; else -> value
}
/** High first, then Medium, then Low; unknown last. */
fun servicePriorityRank(value: String): Int = when(serviceEnumName(value)) { "High" -> 0; "Medium" -> 1; "Low" -> 2; else -> 3 }
fun servicePriorityColor(value: String): String = when(serviceEnumName(value)) { "High" -> "danger"; "Medium" -> "warning"; "Low" -> "success"; else -> "neutral" }
fun serviceStatusColor(value: String): String = when(serviceEnumName(value)) { "Finished" -> "success"; "On Hold" -> "warning"; "In Process" -> "primary"; else -> "neutral" }
fun serviceElapsedHours(start: LocalDateTime?, now: LocalDateTime, rounding: Double): Double {
    if (start == null) return 0.0
    val stepMinutes = Math.round((rounding.takeIf { it.isFinite() && it > 0 } ?: 0.25) * 60).coerceAtLeast(1)
    val seconds = Duration.between(start, now).seconds.coerceAtLeast(0)
    val stepSeconds = stepMinutes * 60
    // Integer arithmetic: no 3.0000000000000004 style values reach BC.
    val roundedMinutes = ((seconds + stepSeconds - 1) / stepSeconds) * stepMinutes
    return java.math.BigDecimal(roundedMinutes).divide(java.math.BigDecimal(60), 2, java.math.RoundingMode.HALF_UP).toDouble()
}
fun serviceODataText(value: String): String = value.replace("'", "''")
/** Turkish-insensitive search key: "Tüpraş", "TUPRAS" and "tupras" all match. */
fun serviceSearchKey(value: String): String = value.lowercase(java.util.Locale.forLanguageTag("tr-TR"))
    .replace('ç', 'c').replace('ğ', 'g').replace('ı', 'i').replace('ö', 'o').replace('ş', 's').replace('ü', 'u')
    .replace("i̇", "i").trim()
/** Every word of the query must appear in one of the fields (customer name, no, city). */
fun serviceSearchMatches(query: String, vararg fields: String): Boolean {
    val words = serviceSearchKey(query).split(Regex("\\s+")).filter { it.isNotEmpty() }
    if (words.isEmpty()) return false
    val haystack = fields.joinToString(" ") { serviceSearchKey(it) }
    return words.all { haystack.contains(it) }
}
fun serviceCategories(enabled: Boolean, hideWarehouseModules: Boolean): List<String> =
    (if(enabled) listOf("Servis") else emptyList()) +
        (if(enabled && hideWarehouseModules) emptyList() else listOf("Gelen", "Giden", "İç Operasyon", "Üretim", "Kalite", "Sorgu")) + "Destek ve Ayarlar"
fun serviceFileName(orderNo: String, signature: Boolean, now: LocalDateTime): String =
    "${if(signature) "IMZA" else "FOTO"}-$orderNo-${now.format(DateTimeFormatter.ofPattern("yyyyMMddHHmmss"))}.${if(signature) "png" else "jpg"}"
fun serviceActionBody(vararg fields: Pair<String, Any>): String = JSONObject().apply { fields.forEach { put(it.first, it.second) } }.toString()
fun serviceBase64(bytes: ByteArray): String = Base64.getEncoder().encodeToString(bytes)
fun serviceBitmapSize(width: Int, height: Int, maxSide: Int = 1600): Pair<Int, Int> {
    require(width > 0 && height > 0 && maxSide > 0)
    val scale = minOf(1.0, maxSide.toDouble() / maxOf(width, height))
    return maxOf(1, (width * scale).toInt()) to maxOf(1, (height * scale).toInt())
}
fun serviceSignatureSize(points: List<Pair<Float, Float>>): Pair<Int, Int> =
    maxOf(1, ceil((points.maxOfOrNull { it.first } ?: 0f).toDouble()).toInt() + 1) to
        maxOf(1, ceil((points.maxOfOrNull { it.second } ?: 0f).toDouble()).toInt() + 1)
/** Chips show the plain name; the code is only a fallback when BC has no description. */
fun serviceChoiceLabel(code: String, description: String): String = description.trim().ifBlank { code }
/** "Bant · Isınma → Ayar": where, what, and what was done, skipping blanks. */
fun serviceFinishSummary(faultArea: String, symptom: String, resolution: String): String {
    val problem = listOf(faultArea, symptom).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" · ")
    val done = resolution.trim()
    return when {
        problem.isEmpty() -> done
        done.isEmpty() -> problem
        else -> "$problem → $done"
    }
}
/** − / + next to the labor hours: one rounding step at a time, never below zero, Turkish decimal comma. */
fun serviceStepHours(current: String, direction: Int, step: Double): String {
    val size = step.takeIf { it.isFinite() && it > 0 } ?: 0.25
    val now = current.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 } ?: 0.0
    val steps = Math.round(now / size) + direction
    return serviceQtyText((steps.coerceAtLeast(0) * size))
}
fun serviceLogTypeLabel(value: String): String = when(serviceEnumName(value)) {
    "Note" -> "Not"; "Fault Note" -> "Arıza notu"; "Resolution Note" -> "Çözüm notu"; "Internal Note" -> "Dahili not"
    "Order Description" -> "Sipariş açıklaması"; "Created" -> "Servis açıldı"; "Assigned" -> "Teknisyen atandı"; "Started" -> "İşe başlandı"
    "On Hold" -> "Bekletildi"; "Labor" -> "İşçilik"; "Part" -> "Parça"; "Finished" -> "İş bitirildi"; "Posted" -> "Servis kaydedildi"
    "Attachment" -> "Ek"; "Line Deleted" -> "Satır silindi"; "Checklist" -> "Kontrol listesi"
    "Location" -> "Konum"; "Alert" -> "Cihaz uyarısı"; "Notification" -> "Müşteri bildirimi"; else -> serviceEnumName(value)
}
/** Typed texts (notes, descriptions) stand out in the history; job steps stay in the background. */
fun serviceLogIsNote(value: String): Boolean = serviceEnumName(value) in setOf("Note", "Fault Note", "Resolution Note", "Internal Note", "Order Description", "Created", "Checklist", "Alert")
/** BC stores log times in UTC ("2026-11-17T09:24:13.063Z"); the technician reads his own clock. */
fun serviceLogTimeText(value: String, zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): String = runCatching {
    java.time.Instant.parse(value).atZone(zone).format(DateTimeFormatter.ofPattern("dd.MM HH:mm"))
}.getOrDefault("")
fun serviceSalesOrderLabel(no: String, orderDate: String, yourReference: String, externalDocumentNo: String): String =
    listOf(no, serviceDateText(orderDate), yourReference.ifBlank { externalDocumentNo }.let { if(it.isBlank()) "" else "Ref: $it" })
        .filter { it.isNotBlank() }.joinToString(" · ")
/** Hours still to enter when finishing: elapsed time minus the labor already on the item, never negative. */
fun serviceRemainingHours(elapsed: Double, alreadyEntered: Double): Double =
    java.math.BigDecimal(elapsed).subtract(java.math.BigDecimal(alreadyEntered)).setScale(2, java.math.RoundingMode.HALF_UP).toDouble().coerceAtLeast(0.0)
/**
 * Notes that the service history does not show: comments typed before the log existed, or by an
 * office user whose entry was not logged. BC stores a note in 80-character lines; a line counts as
 * shown when a logged text contains it.
 */
fun serviceUnloggedComments(comments: List<String>, loggedTexts: List<String>): List<Int> =
    comments.indices.filter { i ->
        val line = comments[i].trim()
        line.isNotEmpty() && loggedTexts.none { it.contains(line) }
    }
/** Where a job stands on the detail screen: 0 = to start, 1 = working, 2 = finished (waiting to be posted). */
fun serviceStep(started: Boolean, finished: Boolean): Int = when {
    finished -> 2
    started -> 1
    else -> 0
}
/** One line under the steps: "Başladı 13:23 · Bitti 13:25 · Rulo · Ses → Değişim", or why the job is on hold. */
fun serviceProgressText(startTime: String, finishTime: String, result: String, holdReason: String): String =
    listOf(if(holdReason.isBlank()) "" else "Bekletiliyor: $holdReason",
        if(startTime.isBlank()) "" else "Başladı $startTime", if(finishTime.isBlank()) "" else "Bitti $finishTime", result)
        .filter { it.isNotBlank() }.joinToString(" · ")
/** One address line; a post code or city already written inside the address lines is not repeated. */
fun serviceAddressText(address: String, address2: String, postCode: String, city: String): String {
    val parts = mutableListOf<String>()
    listOf(address, address2, postCode, city).map { it.trim().replace(Regex("\\s+"), " ") }.filter { it.isNotEmpty() }.forEach { part ->
        val key = serviceSearchKey(part)
        if (parts.none { serviceSearchKey(it).contains(key) }) parts.add(part)
    }
    return parts.joinToString(" ")
}

/** One checklist question asked in "İşi Bitir" (BC 1.14.0.10+, serviceChecklistQuestions). */
data class ServiceCheckQuestion(val group: String, val lineNo: Int, val question: String, val answerType: String, val required: Boolean) {
    val key: String get() = "chk|$group|$lineNo"
}
/** The general questions (blank group) first, then the questions of the service item's group. */
fun serviceChecklistFor(rows: List<JSONObject>, itemGroup: String): List<ServiceCheckQuestion> = rows
    .map { ServiceCheckQuestion(it.optString("serviceItemGroupCode"), it.optInt("lineNo"), it.optString("question"),
        serviceEnumName(it.optString("answerType", "YesNo")), it.optBoolean("required")) }
    .filter { it.question.isNotBlank() && (it.group.isBlank() || it.group.equals(itemGroup, true)) }
    .sortedWith(compareBy<ServiceCheckQuestion>({ it.group.isNotBlank() }, { it.lineNo }))
private val SERVICE_PLAIN_NUMBER = Regex("^-?\\d+([.,]\\d+)?$")
/** First required question left unanswered, or a number answer that is not a number. */
fun serviceChecklistProblem(questions: List<ServiceCheckQuestion>, values: Map<String, String>): String? {
    for (q in questions) {
        val answer = values[q.key].orEmpty().trim()
        if (answer.isEmpty()) { if (q.required) return "Kontrol listesindeki \"${q.question}\" sorusunu cevaplayın."; continue }
        if (q.answerType == "Number" && !SERVICE_PLAIN_NUMBER.matches(answer)) return "\"${q.question}\" sorusu için sayı girin."
    }
    return null
}
fun serviceChecklistAnswersJson(questions: List<ServiceCheckQuestion>, values: Map<String, String>): String {
    val array = org.json.JSONArray()
    questions.forEach { q ->
        val answer = values[q.key].orEmpty().trim()
        if (answer.isNotEmpty()) array.put(JSONObject().put("group", q.group).put("lineNo", q.lineNo)
            .put("answer", if (q.answerType == "Number") answer.replace(',', '.') else answer))
    }
    return array.toString()
}

/**
 * Ayıkband (26 Kas 2026): what is still missing in "İşi Bitir"; null when the job can be finished.
 * Every question that has choices in BC must be answered, and the job needs labor time so the
 * service can be posted from the terminal (an order without labor or parts cannot be shipped).
 */
fun serviceFinishProblem(
    hasFaultAreas: Boolean, faultArea: String,
    hasSymptoms: Boolean, symptom: String,
    hasResolutions: Boolean, resolution: String, note: String,
    hours: Double?, laborAlready: Double,
): String? = when {
    hasFaultAreas && faultArea.isBlank() -> "1. soruyu cevaplayın: Arıza neredeydi?"
    hasSymptoms && symptom.isBlank() -> "2. soruyu cevaplayın: Sorun neydi?"
    hasResolutions && resolution.isBlank() -> "3. soruyu cevaplayın: Ne yapıldı?"
    resolution.isBlank() && note.isBlank() -> "Yapılan işi açıklamaya yazın."
    hours == null || !hours.isFinite() || hours < 0 -> "Geçerli saat girin."
    hours <= 0 && laborAlready <= 0 -> "İşçilik süresini girin. İşçilik olmadan servis kaydedilemez."
    else -> null
}

private fun serviceHasDate(value: String): Boolean = value.isNotBlank() && value != "0001-01-01"

/** Service items of the order not finished yet ("İşi Bitir" not done). */
fun serviceUnfinishedItems(itemLines: List<JSONObject>): List<JSONObject> =
    itemLines.filter { !serviceHasDate(it.optString("finishingDate")) }

/**
 * The next step right after "İşi Bitir", so the job is closed in one go:
 * "next" = another equipment of the order is still open, "sign" = customer signature,
 * "post" = confirm and post the service, "office" = the office posts it.
 */
fun serviceAfterFinish(openItems: Int, allowTerminalPosting: Boolean, signed: Boolean): String = when {
    openItems > 0 -> "next"
    !allowTerminalPosting -> "office"
    !signed -> "sign"
    else -> "post"
}

/** What "Servisi Kaydet" will record: each equipment with its result, parts and labor, and the signature. */
fun serviceClosingSummary(itemLines: List<JSONObject>, lines: List<JSONObject>, signed: Boolean, price: ServicePriceInfo? = null): String {
    val out = StringBuilder()
    itemLines.forEach { item ->
        val name = item.optString("description").ifBlank { item.optString("serviceItemNo") }
        val result = serviceFinishSummary(
            item.optString("faultAreaText").ifBlank { item.optString("faultAreaCode") },
            item.optString("symptomText").ifBlank { item.optString("symptomCode") },
            item.optString("resolutionText").ifBlank { item.optString("resolutionCode") })
        out.append("✓ ").append(name)
        if (result.isNotBlank()) out.append(" — ").append(result)
        out.append('\n')
    }
    val posted = lines.filter { serviceEnumName(it.optString("type")).let { t -> t == "Item" || t == "Resource" } }
    if (posted.isNotEmpty()) {
        out.append('\n')
        posted.forEach { line ->
            out.append("• ").append(line.optString("description")).append(": ")
                .append(serviceQtyText(line.optDouble("quantity", 0.0))).append(' ').append(line.optString("unitOfMeasureCode"))
            if (price?.show == true) out.append(" — ").append(serviceMoneyText(line.optDouble("lineAmount", 0.0)))
            out.append('\n')
        }
    }
    // Ayıkband (7 Ara 2026): the customer is shown the total only when the order is set to show prices.
    if (price != null) {
        out.append('\n')
        if (price.show) out.append("Toplam: ").append(serviceMoneyText(price.gross, price.currency)).append(" (KDV dahil)\n")
        else out.append("Fiyat müşteriye gösterilmiyor; fatura sonra gelir.\n")
    }
    out.append('\n').append(if (signed) "Müşteri imzası: alındı" else "Müşteri imzası: yok").append('\n')
    out.append("\nParçalar stoktan düşer, işçilik kaydedilir, iş listeden çıkar. Fatura ofiste kesilir.")
    return out.toString()
}

// ---- BC 1.14.0.16: assignment, SLA, location hierarchy, van stock, position while working.

/** "Atanan: Ali Usta · 27.11.2026", or "Atanmadı" when nobody is planned on the job. */
fun serviceAssignmentText(resourceNo: String, resourceName: String, assignedDate: String): String {
    val who = resourceName.trim().ifBlank { resourceNo.trim() }
    if (who.isEmpty()) return "Atanmadı"
    return listOf("Atanan: $who", serviceDateText(assignedDate)).filter { it.isNotBlank() }.joinToString(" · ")
}
/** "İşi Üstlen" is offered only on a job nobody is planned on and nobody has started. */
fun serviceCanTakeJob(useAssignment: Boolean, assignedResourceNo: String, started: Boolean): Boolean =
    useAssignment && assignedResourceNo.isBlank() && !started
/** "Benim işlerim": the jobs BC marks as assigned to the technician who is signed in. */
fun serviceMyJobs(rows: List<JSONObject>, mineOnly: Boolean): List<JSONObject> =
    if (mineOnly) rows.filter { it.optBoolean("assignedToMe") } else rows

/** BC sends OnTime / AtRisk / Breached; spacing, case and the _x0020_ encoding do not matter. */
private fun serviceSlaKey(state: String): String = serviceEnumName(state).replace(" ", "").lowercase(java.util.Locale.ROOT)
/** "3 sa 20 dk", "45 dk", "2 sa", "1 gün 4 sa"; the sign is dropped (the label says late or left). */
fun serviceDurationText(minutes: Int): String {
    val total = kotlin.math.abs(minutes.toLong())
    val days = total / 1440
    val hours = (total % 1440) / 60
    val mins = total % 60
    return when {
        days > 0 -> if (hours > 0) "$days gün $hours sa" else "$days gün"
        hours > 0 -> if (mins > 0) "$hours sa $mins dk" else "$hours sa"
        else -> "$mins dk"
    }
}
/** SLA pill: "Süre: 3 sa 20 dk", "Az kaldı: 45 dk", "Gecikti: 2 sa"; blank when BC sends no SLA state. */
fun serviceSlaText(state: String, remainingMinutes: Int?): String {
    val label = when (serviceSlaKey(state)) { "ontime" -> "Süre"; "atrisk" -> "Az kaldı"; "breached" -> "Gecikti"; else -> return "" }
    return if (remainingMinutes == null) label else "$label: ${serviceDurationText(remainingMinutes)}"
}
/** The pill of one order row; a BC row without the minutes shows the label alone. */
fun serviceSlaText(row: JSONObject): String =
    serviceSlaText(serviceText(row, "slaState"), if (row.has("slaRemainingMinutes") && !row.isNull("slaRemainingMinutes")) row.optInt("slaRemainingMinutes") else null)
fun serviceSlaColor(state: String): String = when (serviceSlaKey(state)) { "atrisk" -> "warning"; "breached" -> "danger"; else -> "neutral" }
/** Late jobs first, then the ones running out of time, then everything else. */
fun serviceSlaRank(state: String): Int = when (serviceSlaKey(state)) { "breached" -> 0; "atrisk" -> 1; else -> 2 }
/**
 * Job list order: the newest service order first (highest number on top).
 * Ayıkband, 2 Dec 2026: the list used to put late and urgent jobs first; the office reads the
 * list by order number, so the order no. alone decides. Late and urgent jobs keep their labels.
 */
@Suppress("UNUSED_PARAMETER")
fun serviceSortJobs(orders: List<JSONObject>, useSla: Boolean): List<JSONObject> = orders.sortedWith(
    // Longer numbers are newer when a series grows a digit; equal lengths compare as text.
    compareByDescending<JSONObject> { it.optString("no").trim().length }.thenByDescending { it.optString("no").trim() })

/** "Tesis › Hat" of the equipment; the order's path stands in when the line has none. */
fun serviceLocationLine(linePath: String, orderPath: String = ""): String = linePath.trim().ifBlank { orderPath.trim() }

/**
 * An action this BC does not have (older than 1.14.0.16): the feature is hidden without a message.
 * A refusal by BC's own rules (wrong skill, no stock…) is a 400 with an application error and is shown.
 */
fun serviceActionMissing(httpCode: Int, body: String): Boolean {
    if (httpCode == 404 || httpCode == 405) return true
    if (httpCode != 400) return false
    val code = runCatching { JSONObject(body).getJSONObject("error").optString("code") }.getOrDefault("")
    return code.startsWith("BadRequest", true) && code.contains("NotFound", true)
}

/** Text carried in an action answer {"value":"<json text>"}; tolerant of a bare or already parsed value. */
fun serviceActionValue(body: String): String = runCatching {
    val text = body.trim()
    if (text.startsWith("[")) return@runCatching text
    val root = JSONObject(text)
    if (!root.has("value") || root.isNull("value")) return@runCatching if (root.has("error")) "" else text
    root.get("value").toString()
}.getOrDefault("")
private fun serviceActionRows(body: String): List<JSONObject> = runCatching {
    val array = org.json.JSONArray(serviceActionValue(body))
    (0 until array.length()).mapNotNull { array.optJSONObject(it) }
}.getOrDefault(emptyList())
private fun serviceNumber(o: JSONObject, key: String): Double = o.optDouble(key, 0.0).takeIf { it.isFinite() } ?: 0.0

data class ServiceVanStockRow(val itemNo: String, val description: String, val quantity: Double, val unit: String)
/** vanStock(): what is in the technician's van. Malformed answers give an empty list. */
fun serviceVanStockRows(body: String): List<ServiceVanStockRow> = serviceActionRows(body)
    .map { ServiceVanStockRow(serviceText(it, "itemNo"), serviceText(it, "description"), serviceNumber(it, "quantity"), serviceText(it, "unit")) }
    .filter { it.itemNo.isNotBlank() && it.quantity > 0 }
/** "Araçta: 4 ADET" for the item being added as a part; blank when the van stock is not known or the item is not in it. */
fun serviceVanQuantityText(stock: List<ServiceVanStockRow>, itemNo: String): String {
    val key = itemNo.trim()
    if (key.isEmpty()) return ""
    val rows = stock.filter { it.itemNo.equals(key, true) }
    if (rows.isEmpty()) return ""
    return "Araçta: ${serviceQtyText(rows.sumOf { it.quantity })} ${rows.first().unit}".trim()
}

data class ServiceVanReplenishment(
    val documentNo: String, val itemNo: String, val description: String, val quantity: Double,
    val quantityShipped: Double, val quantityReceived: Double, val unit: String, val status: String,
)
/** vanReplenishments(): open transfer lines to the van. Malformed answers give an empty list. */
fun serviceVanReplenishmentRows(body: String): List<ServiceVanReplenishment> = serviceActionRows(body)
    .map { ServiceVanReplenishment(serviceText(it, "documentNo"), serviceText(it, "itemNo"), serviceText(it, "description"), serviceNumber(it, "quantity"),
        serviceNumber(it, "quantityShipped"), serviceNumber(it, "quantityReceived"), serviceText(it, "unit"), serviceEnumName(serviceText(it, "status"))) }
    .filter { it.documentNo.isNotBlank() && it.itemNo.isNotBlank() }
fun serviceReplenishmentStatusLabel(status: String): String = when (serviceEnumName(status).lowercase(java.util.Locale.ROOT)) {
    "requested" -> "İstendi"; "shipped" -> "Yolda"; "received" -> "Teslim alındı"; else -> serviceEnumName(status)
}
/** "Teslim Aldım" takes over what the main warehouse has shipped; a line only asked for cannot be received yet. */
fun serviceCanReceiveReplenishment(status: String): Boolean = serviceEnumName(status).equals("Shipped", true)
/** BC receives a whole transfer at once, so the lines are shown under their document, in BC's order. */
fun serviceReplenishmentGroups(rows: List<ServiceVanReplenishment>): List<Pair<String, List<ServiceVanReplenishment>>> =
    rows.groupBy { it.documentNo }.map { it.key to it.value }
/** "10 ADET · Yolda"; a partly shipped line also says how much is on its way. */
fun serviceReplenishmentLineText(row: ServiceVanReplenishment): String {
    val onTheWay = row.quantityShipped - row.quantityReceived
    val partial = if (serviceCanReceiveReplenishment(row.status) && onTheWay > 0 && onTheWay < row.quantity) " (${serviceQtyText(onTheWay)} sevk edildi)" else ""
    return listOf("${serviceQtyText(row.quantity)} ${row.unit}".trim(), serviceReplenishmentStatusLabel(row.status) + partial)
        .filter { it.isNotBlank() }.joinToString(" · ")
}
/** requestVanReplenishment() / receiveVanReplenishment() answer: the transfer order number, blank when unreadable. */
fun serviceReplenishmentDocumentNo(body: String): String = runCatching {
    serviceText(JSONObject(serviceActionValue(body)), "documentNo")
}.getOrDefault("")

/** Minutes between two positions while a job is worked on; 0 = tracking is off. BC's default is 10. */
fun serviceTrackIntervalMinutes(trackLocation: Boolean, minutes: Int): Int = when {
    !trackLocation -> 0
    minutes <= 0 -> 10
    else -> minutes.coerceAtMost(240)
}
/** A position is sent only for the opened equipment that is started and not finished. */
fun serviceShouldTrack(intervalMinutes: Int, jobOpen: Boolean, started: Boolean, finished: Boolean): Boolean =
    intervalMinutes > 0 && jobOpen && started && !finished
/**
 * How long to wait for the next position. The clock runs from the last point (or from when the job
 * card was first seen working), so closing and reopening the card neither repeats nor postpones a point.
 */
fun serviceTrackWaitMs(intervalMs: Long, lastAtMs: Long, nowMs: Long): Long =
    if (intervalMs <= 0) Long.MAX_VALUE else if (lastAtMs <= 0 || lastAtMs > nowMs) intervalMs else (lastAtMs + intervalMs - nowMs).coerceIn(0, intervalMs)

// ---- BC 1.14.0.21: price shown to the customer or not, per service order.

/** What the order says about prices: [show] false = the customer sees none and the service is invoiced later. */
data class ServicePriceInfo(val show: Boolean, val net: Double = 0.0, val vat: Double = 0.0, val gross: Double = 0.0, val currency: String = "")

/** Null on a BC without the option (older than 1.14.0.21): nothing about prices is shown then. */
fun servicePriceInfo(order: JSONObject?): ServicePriceInfo? {
    if (order == null || !order.has("showPrice") || order.isNull("showPrice")) return null
    val show = order.optBoolean("showPrice")
    if (!show) return ServicePriceInfo(false)
    return ServicePriceInfo(true, order.optDouble("priceNet", 0.0), order.optDouble("priceVat", 0.0), order.optDouble("priceGross", 0.0),
        serviceText(order, "priceCurrency"))
}

/** "4.500,00 TL": Turkish grouping, two decimals. */
fun serviceMoneyText(value: Double, currency: String = ""): String {
    val symbols = java.text.DecimalFormatSymbols(java.util.Locale.forLanguageTag("tr-TR"))
    val number = java.text.DecimalFormat("#,##0.00", symbols).format(if (value.isFinite()) value else 0.0)
    return if (currency.isBlank()) number else "$number $currency"
}

/** "1.500,00 × 2 = 3.000,00"; blank when the line has no price (a part that was never priced). */
fun serviceLinePriceText(line: JSONObject): String {
    val unit = line.optDouble("unitPrice", 0.0)
    if (!unit.isFinite() || unit == 0.0) return ""
    val discount = line.optDouble("lineDiscountPercent", 0.0)
    val base = "${serviceMoneyText(unit)} × ${serviceQtyText(line.optDouble("quantity", 0.0))}"
    val off = if (discount > 0.0) " −%${serviceQtyText(discount)}" else ""
    return "$base$off = ${serviceMoneyText(line.optDouble("lineAmount", 0.0))}"
}

/**
 * Worksheet lines of the equipment being worked on. With one service item line the order has
 * nothing to tell apart and every line shows; a line without a service item line belongs to the order.
 */
fun serviceLinesForItem(lines: List<JSONObject>, itemLineCount: Int, selectedLine: Int): List<JSONObject> =
    if (itemLineCount <= 1) lines else lines.filter { it.optInt("serviceItemLineNo") == selectedLine || it.optInt("serviceItemLineNo") == 0 }
