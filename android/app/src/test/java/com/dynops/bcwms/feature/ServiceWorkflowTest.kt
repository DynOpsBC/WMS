package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDateTime

class ServiceWorkflowTest {
    private val now = LocalDateTime.of(2026, 11, 16, 12, 34, 56)
    @Test fun `status labels and colors cover standard statuses and preserve unknown labels`() {
        val labels = mapOf("Pending" to "Bekliyor", "In Process" to "İşlemde", "Finished" to "Tamamlandı", "On Hold" to "Beklemede")
        labels.forEach { (key, label) -> assertEquals(label, serviceStatusLabel(key)) }
        assertEquals("Yeni", serviceStatusLabel("Yeni"))
        assertEquals("success", serviceStatusColor("Finished"))
        assertEquals("warning", serviceStatusColor("On Hold"))
        assertEquals("primary", serviceStatusColor("In Process"))
        assertEquals("neutral", serviceStatusColor("Pending"))
    }
    @Test fun `priority labels and semantic colors`() {
        listOf(Triple("High", "Yüksek", "danger"), Triple("Medium", "Orta", "warning"), Triple("Low", "Düşük", "success"), Triple("Other", "Other", "neutral")).forEach {
            assertEquals(it.second, servicePriorityLabel(it.first))
            assertEquals(it.third, servicePriorityColor(it.first))
        }
    }
    @Test fun `hours round upward across dates using fallback for invalid rounding`() {
        assertEquals(0.0, serviceElapsedHours(null, now, .25), 0.0)
        assertEquals(0.0, serviceElapsedHours(now.plusSeconds(1), now, .25), 0.0)
        assertEquals(.25, serviceElapsedHours(now.minusSeconds(1), now, 0.0), 0.0)
        assertEquals(.25, serviceElapsedHours(now.minusMinutes(15), now, -1.0), 0.0)
        assertEquals(.5, serviceElapsedHours(now.minusMinutes(16), now, .25), 0.0)
        assertEquals(24.25, serviceElapsedHours(now.minusDays(1).minusSeconds(1), now, .25), 0.0)
        assertEquals(.25, serviceElapsedHours(now.minusSeconds(1), now, Double.NaN), 0.0)
        assertEquals(3.0, serviceElapsedHours(now.minusMinutes(180), now, .1), 0.0)
        assertEquals(.3, serviceElapsedHours(now.minusMinutes(17), now, .1), 0.0)
    }
    @Test fun `odata quotes are doubled without changing other characters`() {
        assertEquals("O''Brien & A", serviceODataText("O'Brien & A"))
        assertEquals("", serviceODataText(""))
    }
    @Test fun `menu preserves warehouse categories when disabled and supports all setup combinations`() {
        val warehouse = listOf("Gelen", "Giden", "İç Operasyon", "Üretim", "Kalite", "Sorgu", "Destek ve Ayarlar")
        assertEquals(warehouse, serviceCategories(false, false))
        assertEquals(listOf("Servis") + warehouse, serviceCategories(true, false))
        assertEquals(listOf("Servis", "Destek ve Ayarlar"), serviceCategories(true, true))
        assertEquals(warehouse, serviceCategories(false, true))
    }
    @Test fun `setup missing malformed and empty collection are safe`() {
        listOf("{}", "bad", "{\"value\":[]}").forEach { assertEquals(ServiceSetup(), parseServiceSetup(it)) }
        val setup = parseServiceSetup("""{"value":[{"enabled":true,"hideWarehouseModules":true,"allowTerminalPosting":true,"requireSignature":true,"isDispatcher":true,"laborRoundingHours":0.5,"defaultWorkTypeCode":"TAMIR"}]}""")
        assertEquals(ServiceSetup(true, true, true, true, .5, "TAMIR", true), setup)
        assertEquals(.25, parseServiceSetup("""{"laborRoundingHours":0}""").laborRoundingHours, 0.0)
        assertFalse(parseServiceSetup("""{"enabled":true}""").allowTerminalPosting)
    }
    @Test fun `file names use precise timestamp and attachment type`() {
        assertEquals("FOTO-SRV-1-20261116123456.jpg", serviceFileName("SRV-1", false, now))
        assertEquals("IMZA-SRV-1-20261116123456.png", serviceFileName("SRV-1", true, now))
    }
    @Test fun `action body preserves numeric boolean date and escaped text types`() {
        val json = JSONObject(serviceActionBody("serviceItemLineNo" to 10000, "hours" to 1.25, "consume" to false, "allocationDate" to "2026-11-16", "text" to "a\"\nğ"))
        assertEquals(10000, json.getInt("serviceItemLineNo"))
        assertTrue(json.get("hours") is Number)
        assertEquals(1.25, json.getDouble("hours"), 0.0)
        assertFalse(json.getBoolean("consume"))
        assertEquals("2026-11-16", json.getString("allocationDate"))
        assertEquals("a\"\nğ", json.getString("text"))
        assertEquals(0, JSONObject(serviceActionBody()).length())
    }
    @Test fun `bitmap scaling keeps aspect ratio and never upscales`() {
        assertEquals(1600 to 800, serviceBitmapSize(3200,1600))
        assertEquals(800 to 1600, serviceBitmapSize(1600,3200))
        assertEquals(300 to 200, serviceBitmapSize(300,200))
        assertEquals(1 to 1600, serviceBitmapSize(1,3200))
    }
    @Test(expected = IllegalArgumentException::class) fun `zero bitmap size is rejected`() { serviceBitmapSize(0, 1) }
    @Test fun `signature dimensions contain all points including fractional coordinates`() {
        assertEquals(1 to 1, serviceSignatureSize(emptyList()))
        assertEquals(12 to 22, serviceSignatureSize(listOf(10.1f to 20.5f, 2f to 3f)))
    }
    @Test fun `base64 is standard without line wrapping and handles empty input`() {
        assertEquals("", serviceBase64(byteArrayOf()))
        assertEquals("AAECA//+", serviceBase64(byteArrayOf(0,1,2,3,-1,-2)))
        assertFalse(serviceBase64(ByteArray(4000)).contains('\n'))
    }

    @org.junit.Test
    fun bcEncodedEnumNamesAreLabelled() {
        assertEquals("İşlemde", serviceStatusLabel("In_x0020_Process"))
        assertEquals("Beklemede", serviceStatusLabel("On_x0020_Hold"))
        assertEquals("Parça", serviceLineTypeLabel("Item"))
        assertEquals("İşçilik", serviceLineTypeLabel("Resource"))
        assertEquals("Çözüm", serviceCommentTypeLabel("Resolution"))
        assertEquals("", serviceDateText("0001-01-01"))
        assertEquals("16.11.2026", serviceDateText("2026-11-16"))
        assertEquals("14:05", serviceTimeText("14:05:33.12Z"))
        assertEquals("1,5", serviceQtyText(1.5))
        assertEquals("2", serviceQtyText(2.0))
        assertEquals(listOf("High", "Medium", "Low", "?"), listOf("Low", "?", "High", "Medium").sortedBy { servicePriorityRank(it) })
    }
    @Test fun `customer search ignores Turkish letters and case`() {
        assertTrue(serviceSearchMatches("tupras", "TÜPRAŞ İZMİT RAFİNERİ", "120.01.00004", "KÖRFEZ"))
        assertTrue(serviceSearchMatches("İzmit", "TÜPRAŞ İZMİT RAFİNERİ", "120.01.00004", ""))
        assertTrue(serviceSearchMatches("akçansa ataşehir", "AKÇANSA ÇİMENTO", "120.01.00008", "ATAŞEHİR/İSTANBUL"))
        assertTrue(serviceSearchMatches("00008", "AKÇANSA ÇİMENTO", "120.01.00008", ""))
        assertFalse(serviceSearchMatches("aksa", "AKÇANSA ÇİMENTO", "120.01.00008", ""))
        assertFalse(serviceSearchMatches("  ", "AKÇANSA", "1", ""))
    }

    @Test fun `setup parses id and technician flag for Yeni Servis`() {
        val s = parseServiceSetup("""{"value":[{"id":"abc","enabled":true,"isTechnician":true,"isDispatcher":false}]}""")
        assertEquals("abc", s.id)
        assertTrue(s.isTechnician)
        assertFalse(s.isDispatcher)
        assertEquals("", parseServiceSetup("{}").id)
    }

    @Test fun `finish chips show the plain name and fall back to the code`() {
        assertEquals("Isınma", serviceChoiceLabel("ISINMA", "Isınma"))
        assertEquals("ISINMA", serviceChoiceLabel("ISINMA", "  "))
    }

    @Test fun `finish summary reads where, what and what was done`() {
        assertEquals("Bant · Isınma → Ayar", serviceFinishSummary("Bant", "Isınma", "Ayar"))
        assertEquals("Bant", serviceFinishSummary("Bant", "", ""))
        assertEquals("Ayar", serviceFinishSummary("", " ", "Ayar"))
        assertEquals("", serviceFinishSummary("", "", ""))
    }

    @Test fun `labor stepper moves one rounding step and never goes below zero`() {
        assertEquals("1,75", serviceStepHours("1,5", 1, 0.25))
        assertEquals("1,25", serviceStepHours("1.5", -1, 0.25))
        assertEquals("0", serviceStepHours("0", -1, 0.25))
        assertEquals("0,5", serviceStepHours("", 1, 0.5))
        assertEquals("0,25", serviceStepHours("abc", 1, 0.0))
        // An off-step value snaps to the grid before stepping.
        assertEquals("1,5", serviceStepHours("1,3", 1, 0.25))
    }

    @Test fun `log entries are labelled in Turkish and notes are told apart from steps`() {
        assertEquals("Çözüm notu", serviceLogTypeLabel("Resolution_x0020_Note"))
        assertEquals("İş bitirildi", serviceLogTypeLabel("Finished"))
        assertEquals("Satır silindi", serviceLogTypeLabel("Line Deleted"))
        assertTrue(serviceLogIsNote("Fault_x0020_Note"))
        assertTrue(serviceLogIsNote("Created"))
        assertFalse(serviceLogIsNote("Labor"))
    }

    @Test fun `log time is shown in the technician's own time zone`() {
        val istanbul = java.time.ZoneId.of("Europe/Istanbul")
        assertEquals("17.11 12:24", serviceLogTimeText("2026-11-17T09:24:13.063Z", istanbul))
        assertEquals("", serviceLogTimeText("", istanbul))
        assertEquals("", serviceLogTimeText("0001-01-01T00:00:00Z".replace("0001", "x"), istanbul))
    }

    @Test fun `sales order label shows number, date and the customer's reference`() {
        assertEquals("STS0003460 · 12.11.2026 · Ref: 1005379047", serviceSalesOrderLabel("STS0003460", "2026-11-12", "1005379047", ""))
        assertEquals("STS0003460 · Ref: PO-7", serviceSalesOrderLabel("STS0003460", "0001-01-01", "", "PO-7"))
        assertEquals("STS0003460", serviceSalesOrderLabel("STS0003460", "", "", ""))
    }

    @Test fun `finishing asks only for labor that is not entered yet`() {
        assertEquals(0.5, serviceRemainingHours(1.5, 1.0), 0.0)
        assertEquals(0.0, serviceRemainingHours(0.75, 1.0), 0.0)
        assertEquals(1.25, serviceRemainingHours(1.25, 0.0), 0.0)
    }

    @Test fun `notes missing from the history stay visible`() {
        val logged = listOf("Gergi ayarı yapıldı, bant hizalandı, 2 metre bant değiştirildi. Deneme çalıştırması sorunsuz.", "")
        val comments = listOf("Gergi ayarı yapıldı, bant hizalandı, 2 metre bant değiştirildi. Deneme çalıştırm", "ası sorunsuz.", "Eski not: müşteri aradı", " ")
        assertEquals(listOf(2), serviceUnloggedComments(comments, logged))
        assertEquals(listOf(0, 1, 2), serviceUnloggedComments(comments, emptyList()))
    }

    @Test fun `setup carries the technician's own resource for the labor suggestion`() {
        assertEquals("TEKN01", parseServiceSetup("""{"value":[{"id":"abc","myResourceNo":"TEKN01"}]}""").myResourceNo)
        assertEquals("", parseServiceSetup("{}").myResourceNo)
    }

    @Test fun `detail screen shows one next step`() {
        assertEquals(0, serviceStep(started = false, finished = false))
        assertEquals(1, serviceStep(started = true, finished = false))
        assertEquals(2, serviceStep(started = true, finished = true))
        // Finished without pressing start (older terminal) still counts as finished.
        assertEquals(2, serviceStep(started = false, finished = true))
    }

    @Test fun `progress line lists what happened and skips blanks`() {
        assertEquals("Başladı 13:23 · Bitti 13:25 · Rulo · Ses → Değişim", serviceProgressText("13:23", "13:25", "Rulo · Ses → Değişim", ""))
        assertEquals("Bekletiliyor: Parça sipariş edildi · Başladı 09:10", serviceProgressText("09:10", "", "", "Parça sipariş edildi"))
        assertEquals("", serviceProgressText("", "", "", ""))
    }

    @Test fun `address line does not repeat the post code or city`() {
        assertEquals("41780 KÖRFEZ KÖRFEZ-KOCAELİ KÖRFEZ/TÜTÜNÇİFTLİK/KOCAELİ",
            serviceAddressText("41780 KÖRFEZ ", "KÖRFEZ-KOCAELİ", "41780", "KÖRFEZ/TÜTÜNÇİFTLİK/KOCAELİ"))
        assertEquals("SÜLÜKLÜ GÖL MEVKİİ SAHİLKÖY ŞİLE-İSTANBUL 34", serviceAddressText("SÜLÜKLÜ GÖL MEVKİİ SAHİLKÖY ", "ŞİLE-İSTANBUL", "34", "İSTANBUL"))
        assertEquals("", serviceAddressText("", " ", "", ""))
    }
    @Test fun `job list puts urgent jobs first then the earliest promised date and undated jobs last`() {
        data class Job(val no: String, val priority: String, val responseDate: String)
        val jobs = listOf(Job("SS1", "Low", "2026-11-18"), Job("SS2", "High", ""), Job("SS3", "High", "2026-11-20"),
            Job("SS4", "Medium", "0001-01-01"), Job("SS5", "Medium", "2026-11-17"), Job("SS6", "High", "2026-11-20"))
        val sorted = jobs.sortedWith(compareBy<Job>({ servicePriorityRank(it.priority) }, { serviceDateSortKey(it.responseDate) }).thenByDescending { it.no })
        assertEquals(listOf("SS6", "SS3", "SS2", "SS5", "SS4", "SS1"), sorted.map { it.no })
        assertEquals("9999-12-31", serviceDateSortKey(""))
        assertEquals("2026-11-17", serviceDateSortKey("2026-11-17T00:00:00Z"))
    }
    @Test fun `checklist keeps general and own-group questions, general first`() {
        val rows = listOf(
            JSONObject().put("serviceItemGroupCode", "BANT").put("lineNo", 10000).put("question", "Bant gerginliği (mm)").put("answerType", "Number").put("required", true),
            JSONObject().put("serviceItemGroupCode", "").put("lineNo", 20000).put("question", "Alan temizlendi mi?").put("answerType", "YesNo").put("required", true),
            JSONObject().put("serviceItemGroupCode", "MOTOR").put("lineNo", 10000).put("question", "Motor sesi").put("answerType", "Text").put("required", false))
        val q = serviceChecklistFor(rows, "bant")
        assertEquals(listOf("Alan temizlendi mi?", "Bant gerginliği (mm)"), q.map { it.question })
        assertEquals("YesNo", q[0].answerType)
    }
    @Test fun `checklist requires answers, checks numbers and sends only answered questions`() {
        val q = listOf(ServiceCheckQuestion("", 10000, "Alan temizlendi mi?", "YesNo", true),
            ServiceCheckQuestion("BANT", 10000, "Gerginlik", "Number", false),
            ServiceCheckQuestion("BANT", 20000, "Not", "Text", false))
        assertEquals("Kontrol listesindeki \"Alan temizlendi mi?\" sorusunu cevaplayın.", serviceChecklistProblem(q, emptyMap()))
        val values = mapOf(q[0].key to "Yes", q[1].key to "abc")
        assertEquals("\"Gerginlik\" sorusu için sayı girin.", serviceChecklistProblem(q, values))
        assertNotNull(serviceChecklistProblem(q, values + (q[1].key to "1e3")))
        val ok = values + (q[1].key to "12,5")
        assertNull(serviceChecklistProblem(q, ok))
        val sent = org.json.JSONArray(serviceChecklistAnswersJson(q, ok))
        assertEquals(2, sent.length())
        assertEquals("BANT", sent.getJSONObject(1).getString("group"))
        assertEquals(10000, sent.getJSONObject(1).getInt("lineNo"))
        assertEquals("12.5", sent.getJSONObject(1).getString("answer"))
    }
    @Test fun `checklist log entries read as notes`() {
        assertEquals("Kontrol listesi", serviceLogTypeLabel("Checklist"))
        assertTrue(serviceLogIsNote("Checklist"))
    }
    @Test fun `position is rounded like BC stores it and bad fixes are dropped`() {
        val p = servicePositionOf(40.76543219, 29.94123449, 12.4f)!!
        assertEquals(40.765432, p.latitude, 0.0)
        assertEquals(29.941234, p.longitude, 0.0)
        assertEquals(12.0, p.accuracyMeters, 0.0)
        assertNull(servicePositionOf(0.0, 0.0, 5f))
        assertNull(servicePositionOf(91.0, 10.0, 5f))
        assertNull(servicePositionOf(Double.NaN, 10.0, 5f))
        assertEquals(0.0, servicePositionOf(1.0, 1.0, Float.NaN)!!.accuracyMeters, 0.0)
        val body = JSONObject(serviceLocationBody(10000, "start", p))
        assertEquals("start", body.getString("kind"))
        assertEquals(10000, body.getInt("serviceItemLineNo"))
        assertEquals(40.765432, body.getDouble("latitude"), 0.0)
    }
    @Test fun `setup reads the location switch and new log types have labels`() {
        assertTrue(parseServiceSetup("{\"value\":[{\"enabled\":true,\"recordLocation\":true}]}").recordLocation)
        assertFalse(parseServiceSetup("{\"value\":[{\"enabled\":true}]}").recordLocation)
        assertEquals("Konum", serviceLogTypeLabel("Location"))
        assertEquals("Cihaz uyarısı", serviceLogTypeLabel("Alert"))
        assertEquals("Müşteri bildirimi", serviceLogTypeLabel("Notification"))
        assertTrue(serviceLogIsNote("Alert"))
        assertFalse(serviceLogIsNote("Location"))
    }
}
