package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OutputLpWorkflowTest {
    @Test
    fun splitWholeQuantityGivesRemainderToLastLp() {
        assertEquals(listOf(1000.0, 1000.0, 1000.0), splitOutputQuantity(3000.0, 3))
        assertEquals(listOf(333.0, 333.0, 334.0), splitOutputQuantity(1000.0, 3))
        assertEquals(listOf(10000.0), splitOutputQuantity(10000.0, 1))
    }

    @Test
    fun splitRejectsInvalidInput() {
        assertEquals(emptyList<Double>(), splitOutputQuantity(0.0, 2))
        assertEquals(emptyList<Double>(), splitOutputQuantity(5.0, 0))
        assertEquals(emptyList<Double>(), splitOutputQuantity(2.0, 3))
    }

    @Test
    fun splitFractionalQuantitySumsToTotal() {
        val parts = splitOutputQuantity(10.5, 4)
        assertEquals(4, parts.size)
        assertEquals(10.5, parts.sum(), 0.00001)
    }

    @Test
    fun targetLpChecks() {
        val ok = JSONObject().put("no", "LP1").put("status", "Built").put("locationCode", "ANA DEPO")
        assertNull(outputTargetLpProblem(ok, "LP1", "ANA DEPO"))
        assertNotNull(outputTargetLpProblem(null, "LP1", "ANA DEPO"))
        assertNotNull(outputTargetLpProblem(JSONObject(ok.toString()).put("status", "Used"), "LP1", "ANA DEPO"))
        assertNotNull(outputTargetLpProblem(JSONObject(ok.toString()).put("locationCode", "BASKA"), "LP1", "ANA DEPO"))
    }

    @Test
    fun lineBodyCarriesLotAndSourceBin() {
        val body = JSONObject(outputLpLineBody("I1", "ADET", 50.0, "L1", "URT-01", "U1"))
        assertEquals("URT-01", body.getString("sourceBinCode"))
        assertEquals("L1", body.getString("lotNo"))
        assertEquals(50.0, body.getDouble("quantity"), 0.0)
        assertEquals("", body.getString("serialNo"))
        assertEquals("U1", body.getString("userId"))
    }

    @Test
    fun quantityFieldStartsWithoutGroupingAndWithADecimalComma() {
        assertEquals("10000,5", outputQtyInput(10000.5))
        assertEquals("100", outputQtyInput(100.0))
        assertEquals("0", outputQtyInput(-3.0))
    }

    private fun t(code: String, description: String = code, copies: Int? = null) =
        JSONObject().put("code", code).put("description", description).apply { copies?.let { put("labelCopies", it) } }

    @Test
    fun templateKindWordFollowsCodeOrDescription() {
        assertEquals("Kutu", lpKindWord("KUTU", "Üretim kutusu"))
        assertEquals("Palet", lpKindWord("PALLET-EUR", "Euro palet"))
        assertEquals("Koli", lpKindWord("K1", "Koli 40x60"))
        assertEquals("Kasa", lpKindWord("KASA", "KASA"))
        assertEquals("LP", lpKindWord("STD", "Standart"))
        assertEquals("LP", outputLpNoun("LP"))
        assertEquals("palet LP'si", outputLpNoun("Palet"))
    }

    @Test
    fun boxFlowOffersBoxThenCrateWithTheTemplatesLabelCopies() {
        val templates = listOf(t("CARTON-M"), t("KASA"), t("KUTU"), t("PALET"))
        assertEquals(listOf("KUTU", "KASA", "CARTON-M", "PALET"), outputTemplateOrder(templates).map { it.optString("code") })
        assertEquals("KUTU", outputLpDefaultTemplate(templates, boxFirst = true))
        assertEquals(listOf("KUTU", "KASA", "CARTON-M", "PALET"), outputLpTemplateChoices(templates, true, "KUTU").map { it.optString("code") })
        assertEquals("3", templateLabelCopies(t("KASA", copies = 3)))
        assertEquals("1", templateLabelCopies(t("KASA")))
        assertEquals("1", templateLabelCopies(t("KASA", copies = 0)))
        assertEquals("10", templateLabelCopies(t("KASA", copies = 25)))
    }

    @Test
    fun element4DefaultsToThePalletTemplateBecauseBoxPalletIsOff() {
        val templates = listOf(t("CARTON-S", "Küçük koli"), t("KUTU", "Kutu"), t("PALLET-EUR", "Euro palet"))
        assertEquals("PALLET-EUR", outputLpDefaultTemplate(templates, boxFirst = false))
        assertEquals(listOf("PALLET-EUR", "CARTON-S", "KUTU"),
            outputLpTemplateChoices(templates, false, "PALLET-EUR").map { it.optString("code") })
        // Palet şablonu belirsizse kod sırasındaki ilk şablon; şablon yoksa boş.
        assertEquals("A1", outputLpDefaultTemplate(listOf(t("B2", "Taşıyıcı"), t("A1", "Taşıyıcı")), boxFirst = false))
        assertEquals("TEK", outputLpDefaultTemplate(listOf(t("TEK", "Tek şablon")), boxFirst = false))
        assertEquals("", outputLpDefaultTemplate(emptyList(), boxFirst = false))
        assertEquals("", outputLpDefaultTemplate(listOf(t("")), boxFirst = true))
    }

    @Test
    fun existingLpIsLookedUpByNumberOrSscc() {
        assertTrue(outputTargetLpPath("LP000123").contains("\$filter=no eq 'LP000123'"))
        assertTrue(outputTargetLpPath("LP'1").contains("no eq 'LP''1'"))
        assertTrue(outputTargetLpPath("123456789012345678").contains("\$filter=sscc eq '123456789012345678'"))
        assertTrue(outputTargetLpPath("LP000123").endsWith("&\$select=no,locationCode,binCode,status&\$top=1"))
    }

    @Test
    fun labelNoteTellsWhatWasPrintedAndWhatWasNot() {
        fun outcome(printed: List<String>, failures: Map<String, String> = emptyMap(), error: String = "") =
            LpLabelPrintOutcome("ZEBRA1", "", printed, failures, error)
        assertEquals(" 2 LP etiketi yazıcıya gönderildi.", outputLpLabelNote(outcome(listOf("LP1")), requested = 1, copies = 2))
        assertEquals(" Her LP için 1 etiket yazıcıya gönderildi.", outputLpLabelNote(outcome(listOf("LP1", "LP2")), requested = 2, copies = 1))
        assertEquals(" Etiketi gönderilemeyen LP: LP2 — LP ekranından yazdırın.",
            outputLpLabelNote(outcome(listOf("LP1"), mapOf("LP2" to "yazıcı kapalı")), requested = 2, copies = 1))
        assertTrue(outputLpLabelNote(outcome(emptyList(), error = "Bu terminal için etiket yazıcısı seçilmedi."), 1, 1)
            .startsWith(" LP etiketi basılmadı: Bu terminal için etiket yazıcısı seçilmedi."))
    }
}
