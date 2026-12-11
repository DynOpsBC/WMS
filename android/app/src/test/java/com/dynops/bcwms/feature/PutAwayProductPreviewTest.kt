package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

/** Yerleştirme belge kartındaki ürün adları (DKC'den; TenantFeature.DkcPutAway). */
class PutAwayProductPreviewTest {
    private fun line(no: String, itemNo: String, description: String = "", action: String = "Place") =
        JSONObject().put("no", no).put("itemNo", itemNo).put("description", description).put("actionType", action)

    @Test
    fun `preview path selects only fields every package has and escapes document numbers`() {
        assertEquals(
            "putAwayLines?\$select=no,itemNo,description&\$filter=(no eq 'PU0001' or no eq 'PU''2')",
            putAwayProductPreviewPath(listOf("PU0001", "PU'2")),
        )
        assertThrows(IllegalArgumentException::class.java) { putAwayProductPreviewPath(emptyList()) }
    }

    @Test
    fun `take and place lines of one product collapse into a single name per document`() {
        val previews = putAwayProductPreviews(
            listOf(
                line("PU1", "M-100", "Vida M8", "Take"),
                line("PU1", "M-100", "Vida M8", "Place"),
                line("PU1", "M-200", "", "Take"),
                line("PU1", "M-200", "Somun M8", "Place"),
                line("PU2", "M-300"),
            ),
        )
        assertEquals(listOf("M-100 · Vida M8", "M-200 · Somun M8"), previews["PU1"])
        // Açıklaması olmayan ürün yalnız numarasıyla gösterilir.
        assertEquals(listOf("M-300"), previews["PU2"])
    }

    @Test
    fun `lines without document or item are ignored and unknown documents have no entry`() {
        val previews = putAwayProductPreviews(listOf(line("", "M-1", "X"), line("PU9", "", "Y"), line("PU9", "M-2", "Z")))
        assertEquals(listOf("M-2 · Z"), previews["PU9"])
        assertNull(previews["PU404"])
        assertEquals(emptyMap<String, List<String>>(), putAwayProductPreviews(emptyList()))
    }
}
