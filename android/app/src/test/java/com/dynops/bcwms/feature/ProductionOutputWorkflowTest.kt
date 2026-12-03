package com.dynops.bcwms.feature

import com.dynops.bcwms.ui.operatorFacingStatus
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProductionOutputWorkflowTest {
    @Test
    fun ledgerQueryScopesTheExactOrderLineAndProductWithoutTruncatingReversals() {
        val path = productionOutputEntriesPath("UR'1", 20000, "TEL'5")
        assertTrue(path.contains("orderNo eq 'UR''1' and orderLineNo eq 20000"))
        assertTrue(path.contains("itemNo eq 'TEL''5' and entryType eq 'Output'"))
        assertFalse(path.contains("\$top="))
    }

    @Test
    fun invalidLabelQuantitiesAndUnknownBaseUnitAreRejected() {
        listOf(Double.NaN, Double.POSITIVE_INFINITY, -5.0, 0.0).forEach { qty ->
            assertTrue(productionLabelRows("X", "", "L", qty, "KG", 1).isEmpty())
        }
        assertTrue(productionLabelRows("X", "", "L", 5.0, "", 1).isEmpty())
    }

    @Test
    fun labelBatchesKeepTheProductionOrderLotBaseQuantityAndCopies() {
        val rows = productionLabelRows("TEL", "Tel", "L1", 12.5, "KG", 23)
        val batches = receiptLabelBatches(rows)
        assertEquals(listOf(10, 10, 3), batches.map { batch -> batch.sumOf { it.copies } })
        val json = org.json.JSONArray(receiptLabelRowsJson(batches.first(), "UR001", "18.11.2026")).getJSONObject(0)
        assertEquals("UR001", json.getString("receiptNo"))
        assertEquals("L1", json.getString("lotNo"))
        assertEquals("12,5 KG", json.getString("quantityText"))
    }

    @Test
    fun labelRowsCarryTheOutputEntrySoBcStampsItsDateAndTime() {
        val rows = receiptLabelRowsJson(productionLabelRows("TEL", "Tel", "L1", 5.0, "KG", 2), "UR001", "03.12.2026")
        assertEquals(42, org.json.JSONArray(withOutputEntry(rows, 42)).getJSONObject(0).getInt("entryNo"))
        // Lot toplamı (hareket yok): gövde değişmez.
        assertEquals(rows, withOutputEntry(rows, 0))
    }

    @Test
    fun percentComparesOutputWithThePlannedQuantity() {
        assertEquals(10, productionOutputPercent(1000.0, 100.0))
        assertEquals(0, productionOutputPercent(1000.0, 0.0))
        assertEquals(0, productionOutputPercent(0.0, 50.0))
        assertEquals(120, productionOutputPercent(500.0, 600.0))
    }

    @Test
    fun datesAreShownDayFirst() {
        assertEquals("18.11.2026", productionDateText("2026-11-18"))
        assertEquals("", productionDateText("0001-01-01"))
        assertEquals("", productionDateText(""))
    }

    @Test
    fun searchLooksAtOrderItemAndDescription() {
        val line = JSONObject().put("prodOrderNo", "UR000381").put("itemNo", "BILLET BPS").put("description", "BİLLET KURŞUN BPS")
        assertTrue(productionOutputMatches(line, ""))
        assertTrue(productionOutputMatches(line, "ur000381"))
        assertTrue(productionOutputMatches(line, "billet"))
        assertTrue(productionOutputMatches(line, "KURŞUN"))
        assertFalse(productionOutputMatches(line, "TEL"))
    }

    @Test
    fun labelRowCarriesLotQuantityAndCopies() {
        val rows = productionLabelRows("BILLET BPS", "BİLLET KURŞUN BPS", "DKC26L601-003", 100.0, "KG", 3)
        assertEquals(1, rows.size)
        assertEquals("DKC26L601-003", rows[0].lotNo)
        assertEquals(3, rows[0].copies)
        assertEquals("100 KG", receiptLabelQtyText(rows[0].quantity, rows[0].unit))
        assertTrue(productionLabelRows("BILLET BPS", "", "", 0.0, "KG", 1).isEmpty())
        assertTrue(productionLabelRows("", "", "", 5.0, "KG", 1).isEmpty())
        assertEquals(RECEIPT_LABEL_COPIES_MAX, productionLabelRows("X", "", "", 5.0, "KG", 999)[0].copies)
    }

    @Test
    fun quantitiesAreWrittenTheTurkishWay() {
        assertEquals("25.060 KG", receiptLabelQtyText(25060.0, "KG"))
        assertEquals("1.234,567 ADET", receiptLabelQtyText(1234.567, " ADET "))
        assertEquals("0", receiptLabelQtyText(0.0, ""))
    }

    private fun order(no: String, item: String, required: Boolean, sent: Boolean, status: String = "Released") = JSONObject()
        .put("prodOrderNo", no).put("itemNo", item).put("status", status)
        .put("terminalSendRequired", required).put("sentToTerminal", sent)

    @Test
    fun onlySentOrdersAreWorkedWhenTheSettingIsOn() {
        assertTrue(sentToTerminal(order("U1", "A", required = false, sent = false)))
        assertTrue(sentToTerminal(order("U1", "A", required = true, sent = true)))
        assertFalse(sentToTerminal(order("U1", "A", required = true, sent = false)))
        assertTrue(sentToTerminal(order("U1", "A", required = true, sent = false, status = "Finished")))
        assertTrue("eski BC", sentToTerminal(JSONObject().put("prodOrderNo", "U1")))
    }

    @Test
    fun scanFindsTheOrderFirstAndAlsoUnsentOnes() {
        val rows = listOf(order("U1", "U2", true, true), order("U2", "A", true, false))
        assertEquals(listOf("U2"), scannedProductionLines(rows, listOf("u2 ")).map { it.optString("prodOrderNo") })
        assertEquals(listOf("U2"), scannedProductionLines(rows, listOf("A")).map { it.optString("prodOrderNo") })
        assertTrue(scannedProductionLines(rows, listOf("", "Z")).isEmpty())
    }

    @Test
    fun openOrderListTellsBcWhichTerminalAsks() {
        val base = "productionOrderLines?\$filter=status eq 'Released'"
        assertEquals("$base and terminalFilter eq 'TERMİNAL-1'", productionOrderLinesPath(base, " TERMİNAL-1 ", finished = false))
        assertEquals("$base and terminalFilter eq 'T''1'", productionOrderLinesPath(base, "T'1", finished = false))
        assertEquals(base, productionOrderLinesPath(base, "", finished = false))
        assertEquals(base, productionOrderLinesPath(base, "TERMİNAL-1", finished = true))
    }

    @Test
    fun aTerminalOutsideTheProductionTerminalsIsToldSo() {
        assertTrue(productionTerminalBlocked(JSONObject().put("productionTerminalsInUse", true).put("showsProductionOrders", false)))
        assertFalse(productionTerminalBlocked(JSONObject().put("productionTerminalsInUse", true).put("showsProductionOrders", true)))
        assertFalse(productionTerminalBlocked(JSONObject().put("productionTerminalsInUse", false).put("showsProductionOrders", false)))
        assertFalse("eski BC", productionTerminalBlocked(JSONObject().put("code", "T1")))
        assertFalse(productionTerminalBlocked(null))
    }

    // ---- Element 4: BC'de uç/alan yokken (eski BC 1.14.4.9) anlaşılır mesaj ----

    private val unknownEntitySet = """{"error":{"code":"BadRequest_NotFound","message":"No HTTP resource was found that matches the request URI."}}"""
    private val unknownField = """{"error":{"code":"BadRequest","message":"Could not find a property named 'orderNo' on type 'Microsoft.NAV.itemLedgerEntry'."}}"""
    private val businessError = """{"error":{"code":"Application_DialogException","message":"Bu emir terminale gönderilmedi."}}"""

    @Test
    fun missingEndpointOrFieldIsToldApartFromBusinessErrors() {
        assertTrue(productionBackendMissing(404, unknownEntitySet))
        assertTrue(productionBackendMissing(404, ""))
        assertTrue(productionBackendMissing(400, unknownField))
        assertTrue(productionBackendMissing(400, """{"error":{"code":"BadRequest_ResourceNotFound","message":"Resource not found for the segment 'Microsoft.NAV.printProductionLabels'."}}"""))
        assertFalse(productionBackendMissing(400, businessError))
        assertFalse(productionBackendMissing(500, unknownEntitySet))
        assertFalse(productionBackendMissing(401, "Oturum süresi doldu. Kullanıcınızı seçip PIN girin."))
        assertFalse(productionBackendMissing(-1, "Hata: timeout"))
    }

    @Test
    fun orderListOnAnOldBcSaysTheScreenIsNotAvailableInsteadOfFailing() {
        assertEquals(PRODUCTION_OUTPUT_NOT_AVAILABLE,
            productionOutputListStatus(emptyList(), complete = false, errorHttpCode = 404, errorBody = unknownEntitySet, finished = false, notProductionTerminal = false))
        assertEquals("HATA: Üretim emirleri alınamadı. Yenileyin.",
            productionOutputListStatus(emptyList(), complete = false, errorHttpCode = -1, errorBody = "Hata: timeout", finished = false, notProductionTerminal = false))
        // BC'nin kendi hatası (ör. lisans) "ekran yok" diye gösterilmez.
        assertEquals("HATA: Üretim emirleri alınamadı. Yenileyin.",
            productionOutputListStatus(emptyList(), complete = false, errorHttpCode = 400, errorBody = businessError, finished = false, notProductionTerminal = false))
    }

    @Test
    fun orderListStatusCoversTerminalSendAndEmptyLists() {
        fun status(rows: List<JSONObject>, finished: Boolean = false, blocked: Boolean = false, complete: Boolean = true) =
            productionOutputListStatus(rows, complete, null, "", finished, blocked)
        assertEquals(NOT_PRODUCTION_TERMINAL, status(emptyList(), blocked = true))
        assertEquals("Açık üretim emri yok.", status(emptyList()))
        assertEquals("Biten üretim emri yok.", status(emptyList(), finished = true))
        assertEquals("Terminale gönderilmiş üretim emri yok.", status(listOf(order("U1", "A", required = true, sent = false))))
        val mixed = listOf(order("U1", "A", true, true), order("U2", "B", true, false), order("U3", "C", true, true))
        assertEquals("2 üretim emri satırı", status(mixed))
        assertEquals("2 üretim emri satırı (ilk kayıtlar)", status(mixed, complete = false))
    }

    @Test
    fun outputEntriesStatusExplainsAMissingBcField() {
        assertEquals("HATA: Çıktı kayıtları bu ortamda listelenemiyor. Sistem yöneticinize bildirin.",
            productionOutputEntriesStatus(0, complete = false, errorHttpCode = 400, errorBody = unknownField))
        assertEquals("HATA: Çıktı kayıtlarının tamamı alınamadı. Yenileyin.",
            productionOutputEntriesStatus(0, complete = false, errorHttpCode = -1, errorBody = ""))
        assertEquals("Bu üretim emrinden henüz çıktı kaydı yok.", productionOutputEntriesStatus(0, true, null, ""))
        assertEquals("3 çıktı var. Etiket veya LP için çıktıya dokunun.", productionOutputEntriesStatus(3, true, null, ""))
    }

    @Test
    fun operatorMessagesReachTheScreenUnmasked() {
        // StatusText teknik görünen metni REF koduna çevirir; bu mesajlar olduğu gibi kalmalı.
        listOf(
            PRODUCTION_OUTPUT_NOT_AVAILABLE,
            NOT_PRODUCTION_TERMINAL,
            "HATA: $NOT_SENT_TO_TERMINAL UR000381",
            productionOutputEntriesStatus(0, false, 400, unknownField),
            "HATA: Üretim etiketi bu ortamda henüz kullanılamıyor. Sistem yöneticinize bildirin.",
            "HATA: Bu emir satırı bulunamadı; emir bitmiş ya da kapatılmış olabilir. Bildirimi iptal edip emirleri yenileyin.",
            "HATA: Etiket yazıcısı seçilmedi. Yazıcılar ekranından etiket yazıcısını seçin.",
            productionPostedStatus("100 ADET", componentsConsumed = false),
        ).forEach { assertEquals(it, operatorFacingStatus(it)) }
    }
}
