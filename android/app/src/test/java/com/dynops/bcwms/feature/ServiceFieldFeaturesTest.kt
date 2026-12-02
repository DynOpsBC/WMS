package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** BC 1.14.0.16 / terminal 1.14.119: assignment, SLA, location hierarchy, van stock, position while working. */
class ServiceFieldFeaturesTest {
    private fun job(no: String, priority: String = "Medium", responseDate: String = "", sla: String? = null, mine: Boolean? = null) = JSONObject().apply {
        put("no", no); put("priority", priority); put("responseDate", responseDate)
        if (sla != null) put("slaState", sla)
        if (mine != null) put("assignedToMe", mine)
    }

    @Test fun `an older BC leaves every new switch off`() {
        listOf("{}", "bad", """{"value":[]}""", """{"value":[{"enabled":true,"recordLocation":true}]}""").forEach {
            val setup = parseServiceSetup(it)
            assertFalse(setup.useAssignment); assertFalse(setup.useSla); assertFalse(setup.trackLocation)
            assertFalse(setup.useVanStock); assertFalse(setup.useServiceLocations)
            assertEquals(0, setup.trackIntervalMinutes); assertEquals(0.0, setup.slaWarningHours, 0.0); assertEquals("", setup.myVanLocationCode)
        }
    }
    @Test fun `setup reads the new switches and survives odd values`() {
        val setup = parseServiceSetup("""{"value":[{"enabled":true,"useAssignment":true,"useSla":true,"slaWarningHours":2.5,"trackLocation":true,
            "trackIntervalMinutes":15,"useVanStock":true,"myVanLocationCode":" ARAC-01 ","useServiceLocations":true}]}""")
        assertTrue(setup.useAssignment); assertTrue(setup.useSla); assertTrue(setup.trackLocation); assertTrue(setup.useVanStock); assertTrue(setup.useServiceLocations)
        assertEquals(2.5, setup.slaWarningHours, 0.0); assertEquals(15, setup.trackIntervalMinutes); assertEquals("ARAC-01", setup.myVanLocationCode)
        val odd = parseServiceSetup("""{"trackIntervalMinutes":-5,"slaWarningHours":-1,"myVanLocationCode":null,"useVanStock":"x"}""")
        assertEquals(0, odd.trackIntervalMinutes); assertEquals(0.0, odd.slaWarningHours, 0.0); assertEquals("", odd.myVanLocationCode); assertFalse(odd.useVanStock)
    }

    @Test fun `assignment line names the technician and the planned day`() {
        assertEquals("Atanan: Ali Usta · 27.11.2026", serviceAssignmentText("TEK01", "Ali Usta", "2026-11-27"))
        assertEquals("Atanan: Ali Usta", serviceAssignmentText("TEK01", "Ali Usta", "0001-01-01"))
        assertEquals("Atanan: TEK01", serviceAssignmentText("TEK01", " ", ""))
        assertEquals("Atanmadı", serviceAssignmentText("", "", "2026-11-27"))
    }
    @Test fun `a job can be taken only when assignment is on, nobody is planned and nobody started`() {
        assertTrue(serviceCanTakeJob(true, "", false))
        assertFalse(serviceCanTakeJob(false, "", false))
        assertFalse(serviceCanTakeJob(true, "TEK01", false))
        assertFalse(serviceCanTakeJob(true, "", true))
    }
    @Test fun `my jobs keeps the rows BC marks as mine`() {
        val rows = listOf(job("SS1", mine = true), job("SS2", mine = false), job("SS3"))
        assertEquals(listOf("SS1"), serviceMyJobs(rows, true).map { it.optString("no") })
        assertEquals(listOf("SS1", "SS2", "SS3"), serviceMyJobs(rows, false).map { it.optString("no") })
    }

    @Test fun `durations read in days, hours and minutes`() {
        assertEquals("0 dk", serviceDurationText(0))
        assertEquals("45 dk", serviceDurationText(45))
        assertEquals("2 sa", serviceDurationText(120))
        assertEquals("3 sa 20 dk", serviceDurationText(200))
        assertEquals("2 sa", serviceDurationText(-120))
        assertEquals("1 gün 4 sa", serviceDurationText(1700))
        assertEquals("2 gün", serviceDurationText(2880))
        assertEquals("1491308 gün 2 sa", serviceDurationText(Int.MIN_VALUE))
    }
    @Test fun `sla pill text and colour follow the state`() {
        assertEquals("Süre: 3 sa 20 dk", serviceSlaText("OnTime", 200))
        assertEquals("Az kaldı: 45 dk", serviceSlaText("AtRisk", 45))
        assertEquals("Gecikti: 2 sa", serviceSlaText("Breached", -120))
        assertEquals("Az kaldı: 45 dk", serviceSlaText("At_x0020_Risk", 45))
        assertEquals("Gecikti", serviceSlaText("breached", null))
        assertEquals("", serviceSlaText("", 30))
        assertEquals("", serviceSlaText("Unknown", 30))
        assertEquals("neutral", serviceSlaColor("OnTime")); assertEquals("warning", serviceSlaColor("AtRisk"))
        assertEquals("danger", serviceSlaColor("Breached")); assertEquals("neutral", serviceSlaColor(""))
    }
    @Test fun `sla pill of an order row tolerates missing fields`() {
        assertEquals("Gecikti: 2 sa", serviceSlaText(JSONObject().put("slaState", "Breached").put("slaRemainingMinutes", -120)))
        assertEquals("Süre", serviceSlaText(JSONObject().put("slaState", "OnTime")))
        assertEquals("Süre", serviceSlaText(JSONObject().put("slaState", "OnTime").put("slaRemainingMinutes", JSONObject.NULL)))
        assertEquals("", serviceSlaText(JSONObject()))
        assertEquals("", serviceSlaText(JSONObject().put("slaState", JSONObject.NULL).put("slaRemainingMinutes", 10)))
    }
    @Test fun `the newest service order is on top whatever its priority or delay`() {
        val jobs = listOf(job("SS1", "High", "2026-11-20", "OnTime"), job("SS2", "Low", "2026-11-25", "Breached"),
            job("SS3", "Medium", "2026-11-22", "AtRisk"), job("SS4", "High", "2026-11-19", ""), job("SS5", "Low", "", "Breached"),
            job("SS6", "High", "2026-11-20"))
        assertEquals(listOf(0, 1, 2, 2), listOf("Breached", "AtRisk", "OnTime", "").map { serviceSlaRank(it) })
        assertEquals(listOf("SS6", "SS5", "SS4", "SS3", "SS2", "SS1"), serviceSortJobs(jobs, true).map { it.optString("no") })
        assertEquals(listOf("SS6", "SS5", "SS4", "SS3", "SS2", "SS1"), serviceSortJobs(jobs, false).map { it.optString("no") })
    }
    @Test fun `a number series that grew a digit still sorts by number`() {
        val jobs = listOf(job("SS9", "Low", ""), job("SS10", "Low", ""), job("SS100", "Low", ""), job("SS99", "Low", ""))
        assertEquals(listOf("SS100", "SS99", "SS10", "SS9"), serviceSortJobs(jobs, false).map { it.optString("no") })
    }

    @Test fun `location line prefers the equipment's own place`() {
        assertEquals("Tesis › Hat 2", serviceLocationLine(" Tesis › Hat 2 ", "Tesis › Hat 1"))
        assertEquals("Tesis › Hat 1", serviceLocationLine("", "Tesis › Hat 1"))
        assertEquals("", serviceLocationLine(" "))
    }
    @Test fun `text fields read JSON null and missing as blank`() {
        val o = JSONObject().put("a", JSONObject.NULL).put("b", " x ")
        assertEquals("", serviceText(o, "a")); assertEquals("x", serviceText(o, "b")); assertEquals("", serviceText(o, "c"))
    }

    @Test fun `a missing action is told apart from a refusal by BC`() {
        assertTrue(serviceActionMissing(404, ""))
        assertTrue(serviceActionMissing(405, "x"))
        assertTrue(serviceActionMissing(400, """{"error":{"code":"BadRequest_NotFound","message":"Bad Request - Error in query syntax."}}"""))
        assertFalse(serviceActionMissing(400, """{"error":{"code":"Application_DialogException","message":"Teknisyenin KAYNAK becerisi yok."}}"""))
        assertFalse(serviceActionMissing(400, "bad"))
        assertFalse(serviceActionMissing(500, ""))
        assertFalse(serviceActionMissing(-1, "Hata: timeout"))
    }
    @Test fun `action answers are unwrapped from the value text`() {
        assertEquals("""[{"a":1}]""", serviceActionValue("""{"value":"[{\"a\":1}]"}"""))
        assertEquals("""[{"a":1}]""", serviceActionValue("""{"value":[{"a":1}]}"""))
        assertEquals("""[{"a":1}]""", serviceActionValue(""" [{"a":1}] """))
        assertEquals("TEK01", serviceActionValue("""{"value":"TEK01"}"""))
        assertEquals("", serviceActionValue("""{"error":{"code":"x","message":"y"}}"""))
        assertEquals("", serviceActionValue("bad"))
        assertEquals("", serviceActionValue(""))
    }
    @Test fun `van stock rows are read from the action answer`() {
        val body = JSONObject().put("value", """[{"itemNo":"1000","description":"Rulo","quantity":4.0,"unit":"ADET"},
            {"itemNo":"1001","description":"Kayış","quantity":2.5,"unit":"MT"},{"itemNo":"1002","description":"Bitti","quantity":0,"unit":"ADET"},
            {"itemNo":"","quantity":3},"junk",null]""").toString()
        assertEquals(listOf(ServiceVanStockRow("1000", "Rulo", 4.0, "ADET"), ServiceVanStockRow("1001", "Kayış", 2.5, "MT")), serviceVanStockRows(body))
    }
    @Test fun `malformed van answers give empty lists and never throw`() {
        listOf("", "bad", "{}", """{"value":""}""", """{"value":"not json"}""", """{"value":"{\"itemNo\":\"1\"}"}""", """{"value":null}""",
            """{"error":{"code":"BadRequest_NotFound","message":"x"}}""", """{"value":"[1,2,\"x\"]"}""").forEach {
            assertEquals(it, emptyList<ServiceVanStockRow>(), serviceVanStockRows(it))
            assertEquals(it, emptyList<ServiceVanReplenishment>(), serviceVanReplenishmentRows(it))
            assertEquals(it, "", serviceReplenishmentDocumentNo(it).takeIf { _ -> !it.contains("itemNo") }.orEmpty())
        }
    }
    @Test fun `van quantity hint shows only a known item`() {
        val stock = listOf(ServiceVanStockRow("AB.0001", "Rulo", 4.0, "ADET"), ServiceVanStockRow("AB.0002", "Kayış", 2.5, "MT"))
        assertEquals("Araçta: 4 ADET", serviceVanQuantityText(stock, "ab.0001 "))
        assertEquals("Araçta: 2,5 MT", serviceVanQuantityText(stock, "AB.0002"))
        assertEquals("", serviceVanQuantityText(stock, "AB.0003"))
        assertEquals("", serviceVanQuantityText(stock, ""))
        assertEquals("", serviceVanQuantityText(emptyList(), "AB.0001"))
        assertEquals("Araçta: 3", serviceVanQuantityText(listOf(ServiceVanStockRow("X", "", 3.0, "")), "X"))
    }
    @Test fun `replenishment rows, grouping and what can be received`() {
        val body = JSONObject().put("value", """[
            {"documentNo":"TS0001","itemNo":"1000","description":"Rulo","quantity":10,"quantityShipped":10,"quantityReceived":0,"unit":"ADET","status":"Shipped"},
            {"documentNo":"TS0002","itemNo":"1001","description":"Kayış","quantity":5,"quantityShipped":0,"quantityReceived":0,"unit":"MT","status":"Requested"},
            {"documentNo":"TS0001","itemNo":"1002","description":"Vida","quantity":20,"quantityShipped":8,"quantityReceived":0,"unit":"ADET","status":"Shipped"},
            {"documentNo":"","itemNo":"1003","quantity":1,"status":"Shipped"}]""").toString()
        val rows = serviceVanReplenishmentRows(body)
        assertEquals(3, rows.size)
        assertEquals(ServiceVanReplenishment("TS0001", "1000", "Rulo", 10.0, 10.0, 0.0, "ADET", "Shipped"), rows[0])
        val groups = serviceReplenishmentGroups(rows)
        assertEquals(listOf("TS0001", "TS0002"), groups.map { it.first })
        assertEquals(listOf("1000", "1002"), groups[0].second.map { it.itemNo })
        assertTrue(groups[0].second.any { serviceCanReceiveReplenishment(it.status) })
        assertFalse(groups[1].second.any { serviceCanReceiveReplenishment(it.status) })
        assertEquals("10 ADET · Yolda", serviceReplenishmentLineText(rows[0]))
        assertEquals("5 MT · İstendi", serviceReplenishmentLineText(rows[1]))
        assertEquals("20 ADET · Yolda (8 sevk edildi)", serviceReplenishmentLineText(rows[2]))
    }
    @Test fun `replenishment status labels and receive rule`() {
        assertEquals("İstendi", serviceReplenishmentStatusLabel("Requested"))
        assertEquals("Yolda", serviceReplenishmentStatusLabel("shipped"))
        assertEquals("Teslim alındı", serviceReplenishmentStatusLabel("Received"))
        assertEquals("Partially Shipped", serviceReplenishmentStatusLabel("Partially_x0020_Shipped"))
        assertTrue(serviceCanReceiveReplenishment("Shipped")); assertTrue(serviceCanReceiveReplenishment("shipped"))
        assertFalse(serviceCanReceiveReplenishment("Requested")); assertFalse(serviceCanReceiveReplenishment("Received")); assertFalse(serviceCanReceiveReplenishment(""))
    }
    @Test fun `replenishment answers give the transfer number`() {
        assertEquals("TS0001", serviceReplenishmentDocumentNo("""{"value":"{\"documentNo\":\"TS0001\",\"lineNo\":10000}"}"""))
        assertEquals("TS0002", serviceReplenishmentDocumentNo("""{"value":"{\"documentNo\":\"TS0002\",\"received\":true}"}"""))
        assertEquals("TS0003", serviceReplenishmentDocumentNo("""{"documentNo":"TS0003"}"""))
        assertEquals("", serviceReplenishmentDocumentNo("""{"value":"ok"}"""))
    }

    @Test fun `tracking interval comes from BC, with its default and a ceiling`() {
        assertEquals(0, serviceTrackIntervalMinutes(false, 10))
        assertEquals(10, serviceTrackIntervalMinutes(true, 0))
        assertEquals(10, serviceTrackIntervalMinutes(true, -3))
        assertEquals(5, serviceTrackIntervalMinutes(true, 5))
        assertEquals(240, serviceTrackIntervalMinutes(true, 100000))
    }
    @Test fun `positions are sent only for an opened job that is started and not finished`() {
        assertTrue(serviceShouldTrack(10, jobOpen = true, started = true, finished = false))
        assertFalse(serviceShouldTrack(0, jobOpen = true, started = true, finished = false))
        assertFalse(serviceShouldTrack(10, jobOpen = false, started = true, finished = false))
        assertFalse(serviceShouldTrack(10, jobOpen = true, started = false, finished = false))
        assertFalse(serviceShouldTrack(10, jobOpen = true, started = true, finished = true))
    }
    @Test fun `next position waits out the rest of the interval`() {
        val interval = 10 * 60_000L
        assertEquals(interval, serviceTrackWaitMs(interval, 0, 1_000_000))
        assertEquals(interval - 60_000, serviceTrackWaitMs(interval, 1_000_000, 1_060_000))
        assertEquals(0, serviceTrackWaitMs(interval, 1_000_000, 1_000_000 + interval))
        assertEquals(0, serviceTrackWaitMs(interval, 1_000_000, 9_000_000))
        assertEquals(interval, serviceTrackWaitMs(interval, 2_000_000, 1_000_000))
        assertEquals(Long.MAX_VALUE, serviceTrackWaitMs(0, 1, 2))
    }
    @Test fun `a track point is sent with the same body as start and finish`() {
        val json = JSONObject(serviceLocationBody(10000, "track", servicePositionOf(41.0082004, 28.9783996, 12.4f)!!))
        assertEquals("track", json.getString("kind")); assertEquals(10000, json.getInt("serviceItemLineNo"))
        assertEquals(41.0082, json.getDouble("latitude"), 0.0); assertEquals(28.9784, json.getDouble("longitude"), 0.0)
        assertEquals(12.0, json.getDouble("accuracyMeters"), 0.0)
    }
    @Test fun `worksheet groups parts first then labor with a total for each`() {
        fun line(type: String, qty: Double, unit: String) = JSONObject().put("type", type).put("quantity", qty).put("unitOfMeasureCode", unit)
        val groups = serviceWorksheetGroups(listOf(line("Resource", 2.0, "SAAT"), line("Item", 2.5, "METRE"), line("Resource", 0.5, "SAAT"), line("Cost", 1.0, "")))
        assertEquals(listOf("Parça", "İşçilik", "Diğer"), groups.map { it.title })
        assertEquals(listOf("1 kalem", "2,5 SAAT", "1 satır"), groups.map { it.total })
        assertEquals(listOf(1, 2, 1), groups.map { it.lines.size })
        assertEquals("2 satır", serviceWorksheetGroups(listOf(line("Resource", 1.0, "SAAT"), line("Resource", 30.0, "DK"))).single().total)
        assertTrue(serviceWorksheetGroups(emptyList()).isEmpty())
    }
}
