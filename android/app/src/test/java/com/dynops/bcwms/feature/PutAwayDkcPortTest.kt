package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Element 4 yerleştirmesine DKC'den taşınan davranışların saf kuralları (TenantFeature.DkcPutAway). */
class PutAwayDkcPortTest {
    @Test
    fun `the port is on for Element 4 and off for BADE and DynamicsOps`() {
        assertTrue(com.dynops.bcwms.hasFeature(com.dynops.bcwms.TenantFeature.DkcPutAway, "kitoko"))
        assertFalse(com.dynops.bcwms.hasFeature(com.dynops.bcwms.TenantFeature.DkcPutAway, "bade"))
        assertFalse(com.dynops.bcwms.hasFeature(com.dynops.bcwms.TenantFeature.DkcPutAway, "dynops"))
    }

    // --- Yönlendirilmiş yerleştirme: bir önceki adım -------------------------------------

    @Test
    fun `previous step walks back through the steps of the open line and stops at the first`() {
        val steps = putAwayScanSteps(lpScanRequired = false, expectedLp = "", expectedSource = "KABUL")
        assertEquals(listOf(PutAwayStep.SOURCE_BIN, PutAwayStep.ITEM, PutAwayStep.TARGET_BIN, PutAwayStep.QTY), steps)
        assertEquals(PutAwayStep.TARGET_BIN, previousPutAwayStep(steps, PutAwayStep.QTY))
        assertEquals(PutAwayStep.ITEM, previousPutAwayStep(steps, PutAwayStep.TARGET_BIN))
        assertEquals(PutAwayStep.SOURCE_BIN, previousPutAwayStep(steps, PutAwayStep.ITEM))
        assertNull(previousPutAwayStep(steps, PutAwayStep.SOURCE_BIN))
    }

    @Test
    fun `previous step skips steps the line does not have`() {
        // LP zorunlu: ürün adımı yok; kaynak raf da yoksa LP'den hedef rafa geçilir.
        val steps = putAwayScanSteps(lpScanRequired = true, expectedLp = "LP1", expectedSource = "")
        assertEquals(listOf(PutAwayStep.LP, PutAwayStep.TARGET_BIN, PutAwayStep.QTY), steps)
        assertEquals(PutAwayStep.LP, previousPutAwayStep(steps, PutAwayStep.TARGET_BIN))
        assertNull(previousPutAwayStep(steps, PutAwayStep.LP))
        // Listede olmayan adım için geri yok.
        assertNull(previousPutAwayStep(steps, PutAwayStep.ITEM))
    }

    // --- Yönlendirilmiş yerleştirme: kısa arama önerisi ----------------------------------

    @Test
    fun `source bin suggestion needs two characters and only offers the expected bin`() {
        fun suggest(q: String) = putAwaySearchSuggestion(PutAwayStep.SOURCE_BIN, q, "KABUL-01", "M-100", "Vida M8")
        assertNull(suggest("K"))
        assertNull(suggest("  K "))
        assertEquals(PutAwaySearchSuggestion("KABUL-01", "KABUL-01 rafını seç"), suggest("kab"))
        assertEquals("KABUL-01", suggest("-01")?.value)
        assertNull(suggest("RAF"))
        // Beklenen kaynak raf yoksa öneri de yok.
        assertNull(putAwaySearchSuggestion(PutAwayStep.SOURCE_BIN, "KAB", "", "M-100", "Vida M8"))
    }

    @Test
    fun `item suggestion matches item number or description and shows both`() {
        fun suggest(q: String, description: String = "Vida M8") =
            putAwaySearchSuggestion(PutAwayStep.ITEM, q, "KABUL-01", "M-100", description)
        assertEquals(PutAwaySearchSuggestion("M-100", "M-100 · Vida M8"), suggest("m-1"))
        assertEquals("M-100", suggest("vida")?.value)
        assertEquals("M-100", suggest("M-100", description = "")?.label)
        assertNull(suggest("somun"))
        assertNull(putAwaySearchSuggestion(PutAwayStep.ITEM, "vida", "KABUL-01", "", "Vida M8"))
    }

    @Test
    fun `no suggestion on LP target bin and quantity steps`() {
        listOf(PutAwayStep.LP, PutAwayStep.TARGET_BIN, PutAwayStep.QTY).forEach { step ->
            assertNull(putAwaySearchSuggestion(step, "KABUL", "KABUL-01", "KABUL", "KABUL"))
        }
    }

    // --- Palet Yerleştir: belge içinden okutma -------------------------------------------

    @Test
    fun `an LP with boxes is placed as a pallet only when nothing else is half scanned`() {
        assertEquals(PalletScanDecision.PLACE_PALLET, palletScanDecision(headerOk = true, boxesComplete = true, boxCount = 4, scannedLpCount = 0))
        assertEquals(
            PalletScanDecision.FINISH_SCANNED_LPS_FIRST,
            palletScanDecision(headerOk = true, boxesComplete = true, boxCount = 4, scannedLpCount = 2),
        )
    }

    @Test
    fun `an unknown LP or an LP without boxes is not part of the document`() {
        // Başlık bulunamadı: kutu sorgusu yapılmadı.
        assertEquals(PalletScanDecision.NOT_IN_DOCUMENT, palletScanDecision(headerOk = true, boxesComplete = null, boxCount = 0, scannedLpCount = 0))
        assertEquals(PalletScanDecision.NOT_IN_DOCUMENT, palletScanDecision(headerOk = true, boxesComplete = true, boxCount = 0, scannedLpCount = 3))
    }

    @Test
    fun `a failed lookup never turns into a pallet placement`() {
        assertEquals(PalletScanDecision.UNREADABLE, palletScanDecision(headerOk = false, boxesComplete = null, boxCount = 0, scannedLpCount = 0))
        // Kutu listesi yarım geldiyse eksik kutuyla palet taşınmaz.
        assertEquals(PalletScanDecision.UNREADABLE, palletScanDecision(headerOk = true, boxesComplete = false, boxCount = 7, scannedLpCount = 0))
    }

    // --- Palet Yerleştir: BC istekleri ---------------------------------------------------

    @Test
    fun `pallet header is looked up by SSCC only for an 18 digit code`() {
        assertEquals("licensePlates?\$filter=no eq 'LP000123'&\$select=no&\$top=1", palletHeaderLookupPath(" LP000123 "))
        assertEquals(
            "licensePlates?\$filter=sscc eq '386800000000001234'&\$select=no&\$top=1",
            palletHeaderLookupPath("386800000000001234"),
        )
        // 18 karakter ama rakam değil, ya da 17 hane: LP numarasıdır.
        assertTrue(palletHeaderLookupPath("38680000000000123A").contains("no eq '38680000000000123A'"))
        assertTrue(palletHeaderLookupPath("38680000000000123").contains("no eq '38680000000000123'"))
        assertTrue(palletHeaderLookupPath("LP'1").contains("no eq 'LP''1'"))
    }

    @Test
    fun `box and suggested bin queries escape the LP number`() {
        assertEquals("licensePlates?\$filter=parentLpNo eq 'PL''1'&\$select=no,binCode,status", palletBoxesPath("PL'1"))
        assertEquals(
            "putAwayLines?\$filter=lpNo eq 'LP''7' and actionType eq 'Place'&\$select=binCode&\$top=1",
            palletSuggestedBinPath("LP'7"),
        )
    }

    @Test
    fun `pallet move body carries the trimmed target bin and operator`() {
        val body = JSONObject(palletMoveBody(" A-01-01 ", " AYSE "))
        assertEquals("A-01-01", body.getString("targetBinCode"))
        assertEquals("AYSE", body.getString("userId"))
        assertEquals(2, body.length())
    }

    // --- Palet Yerleştir: sunucu desteği -------------------------------------------------

    @Test
    fun `pallet put-away is offered only when the server says so`() {
        assertTrue(parsePalletPutAwaySupported("""{"userId":"AYSE","lpScanRequired":false,"palletPutAway":true}"""))
        assertFalse(parsePalletPutAwaySupported("""{"userId":"AYSE","palletPutAway":false}"""))
    }

    @Test
    fun `an older package without the field or an unreadable answer hides pallet put-away`() {
        // Eski BC paketi: alan yok.
        assertFalse(parsePalletPutAwaySupported("""{"userId":"AYSE","lpScanRequired":true,"manualReceiptLabelPrint":false}"""))
        assertFalse(parsePalletPutAwaySupported(""))
        assertFalse(parsePalletPutAwaySupported("<html>502</html>"))
        assertFalse(parsePalletPutAwaySupported("""{"palletPutAway":"evet"}"""))
    }
}
