package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ServiceClosingTest {
    private fun problem(area: String = "A", symptom: String = "S", resolution: String = "R", note: String = "", hours: Double? = 1.0, already: Double = 0.0,
                        hasAreas: Boolean = true, hasSymptoms: Boolean = true, hasResolutions: Boolean = true) =
        serviceFinishProblem(hasAreas, area, hasSymptoms, symptom, hasResolutions, resolution, note, hours, already)

    @Test fun `every question with choices must be answered`() {
        assertNull(problem())
        assertEquals("1. soruyu cevaplayın: Arıza neredeydi?", problem(area = ""))
        assertEquals("2. soruyu cevaplayın: Sorun neydi?", problem(symptom = ""))
        assertEquals("3. soruyu cevaplayın: Ne yapıldı?", problem(resolution = "", note = "yazdım"))
    }
    @Test fun `questions without choices in BC are not asked, but the work must be described`() {
        assertNull(problem(area = "", symptom = "", resolution = "", note = "Rulo değişti", hasAreas = false, hasSymptoms = false, hasResolutions = false))
        assertEquals("Yapılan işi açıklamaya yazın.", problem(resolution = "", hasResolutions = false))
    }
    @Test fun `labor is required unless it was entered before`() {
        assertEquals("İşçilik süresini girin. İşçilik olmadan servis kaydedilemez.", problem(hours = 0.0))
        assertNull(problem(hours = 0.0, already = 1.5))
        assertEquals("Geçerli saat girin.", problem(hours = null))
        assertEquals("Geçerli saat girin.", problem(hours = -1.0))
    }
    @Test fun `unfinished items and next closing step`() {
        val done = JSONObject().put("lineNo", 10000).put("finishingDate", "2026-11-26")
        val open = JSONObject().put("lineNo", 20000).put("finishingDate", "0001-01-01")
        assertEquals(listOf(20000), serviceUnfinishedItems(listOf(done, open)).map { it.optInt("lineNo") })
        assertEquals("next", serviceAfterFinish(1, true, false))
        assertEquals("office", serviceAfterFinish(0, false, false))
        assertEquals("sign", serviceAfterFinish(0, true, false))
        assertEquals("post", serviceAfterFinish(0, true, true))
    }
    @Test fun `closing summary lists equipment result, lines and signature`() {
        val item = JSONObject().put("description", "Konveyör 1").put("faultAreaText", "Rulo").put("symptomText", "Ses").put("resolutionText", "Değişim")
        val labor = JSONObject().put("type", "Resource").put("description", "Teknisyen").put("quantity", 1.5).put("unitOfMeasureCode", "SAAT")
        val text = serviceClosingSummary(listOf(item), listOf(labor), signed = true)
        assertTrue(text, text.contains("✓ Konveyör 1"))
        assertTrue(text, text.contains("Teknisyen: 1,5 SAAT") || text.contains("Teknisyen: 1.5 SAAT"))
        assertTrue(text.contains("Müşteri imzası: alındı"))
    }
}
