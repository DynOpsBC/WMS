package com.dynops.bcwms.feature

import com.dynops.bcwms.ui.GridColumns
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Element 4 (11 Ara 2026): mal kabul DKC'deki gibi — hasFeature(TenantFeature.DkcReceiving). */
class DkcReceivingTest {
    @Test
    fun `dkc receipt does not require assignment but still requires complete data`() {
        assertTrue(canMutateReceipt(true, true, true, "", ""))
        assertTrue(canMutateReceipt(true, true, true, "BASKASI", "BEN"))
        assertFalse(canMutateReceipt(true, true, false, "", ""))
        assertFalse(canMutateReceipt(true, false, true, "", ""))
    }

    @Test
    fun `without the feature the assigned user lock is unchanged`() {
        // BADE: yalnız belgeye atanmış kullanıcı çalışır.
        assertFalse(canMutateReceipt(false, true, true, "", ""))
        assertFalse(canMutateReceipt(false, true, true, "BASKASI", "BEN"))
        assertTrue(canMutateReceipt(false, true, true, "USER1", "user1"))
        assertFalse(canMutateReceipt(false, true, false, "USER1", "user1"))
    }

    @Test
    fun `receipt preview lists distinct product names per document`() {
        val lines = listOf(
            JSONObject().put("no", "R1").put("itemNo", "A").put("description", "İlk ürün"),
            JSONObject().put("no", "R1").put("itemNo", "A").put("description", "İlk ürün"),
            JSONObject().put("no", "R1").put("itemNo", "B").put("description", "İkinci ürün"),
            JSONObject().put("no", "R2").put("itemNo", "C").put("description", ""),
            JSONObject().put("no", "").put("itemNo", "D"),
        )

        assertEquals(listOf("A · İlk ürün", "B · İkinci ürün"), receiptProductPreviews(lines)["R1"])
        assertEquals(listOf("C"), receiptProductPreviews(lines)["R2"])
        assertEquals(setOf("R1", "R2"), receiptProductPreviews(lines).keys)
    }

    @Test
    fun `LP label screen follows the product labels only when the post involves an LP`() {
        val plain = listOf(JSONObject().put("lineNo", 10000).put("qtyToReceive", 5.0))
        assertFalse(receiptPostInvolvesLp(plain, "", null))
        assertFalse(receiptPostInvolvesLp(plain, "null", " "))
        assertTrue(receiptPostInvolvesLp(plain, "", "LP000041"))
        assertTrue(receiptPostInvolvesLp(plain, "LP000040", null))
        assertTrue(receiptPostInvolvesLp(listOf(JSONObject().put("licensePlateNo", "LP000041")), "", null))
        assertTrue(receiptPostInvolvesLp(listOf(JSONObject().put("bulkLpCount", 3)), "", null))
        assertTrue(receiptPostInvolvesLp(listOf(JSONObject().put("receiptLpAllocations", """[{"lpNo":"LP1","quantity":5}]""")), "", null))
    }

    @Test
    fun `a lost post answer counts as posted only when a received quantity grew`() {
        val before = listOf(
            JSONObject().put("lineNo", 10000).put("qtyReceived", 0.0),
            JSONObject().put("lineNo", 20000).put("qtyReceived", 4.0),
        )
        assertFalse(receiptQtyReceivedIncreased(before, before))
        assertTrue(receiptQtyReceivedIncreased(before, listOf(JSONObject().put("lineNo", 20000).put("qtyReceived", 9.0))))
        // Belgeye sonradan eklenen satır kayıt kanıtı değildir.
        assertFalse(receiptQtyReceivedIncreased(before, listOf(JSONObject().put("lineNo", 30000).put("qtyReceived", 9.0))))
        assertFalse(receiptQtyReceivedIncreased(before, emptyList()))
        assertTrue(receiptPostUnverifiedStatus().startsWith("UYARI:"))
    }

    @Test
    fun `scanned or typed LP number is normalised`() {
        assertEquals("LP000123", normalizedReceiptLpNo("  lp000123 "))
        assertEquals("PLT-7", normalizedReceiptLpNo("plt - 7"))
        // "00" + SSCC (20 hane) → SSCC (18 hane).
        assertEquals("123456789012345678", normalizedReceiptLpNo("00123456789012345678"))
        assertEquals("", normalizedReceiptLpNo("   "))
    }

    @Test
    fun `LP number must fit the Business Central code field`() {
        assertNull(receiptLpNoError(""))
        assertNull(receiptLpNoError("LP000123"))
        assertNull(receiptLpNoError("E4-PLT_01.A/2"))
        assertNull(receiptLpNoError("12345678901234567890"))
        assertEquals("LP numarası en fazla 20 karakter olabilir.", receiptLpNoError("123456789012345678901"))
        assertEquals("LP numarası yalnız harf (A-Z), rakam ve - _ . / içerebilir.", receiptLpNoError("LP'1"))
        assertEquals("LP numarası yalnız harf (A-Z), rakam ve - _ . / içerebilir.", receiptLpNoError("PALET*"))
        assertEquals("LP numarası yalnız harf (A-Z), rakam ve - _ . / içerebilir.", receiptLpNoError("ÇUVAL1"))
    }

    @Test
    fun `start with number sends the number and the template`() {
        val body = JSONObject(receiptStartLpWithNoBody("LP000123", "PALLET-EUR"))
        assertEquals("LP000123", body.getString("lpNo"))
        assertEquals("PALLET-EUR", body.getString("lpTemplateCode"))
        assertEquals(2, body.length())
    }

    @Test
    fun `old Business Central without start-with-number is recognised, business errors are not`() {
        assertTrue(receiptStartLpWithNoMissing(404, """{"error":{"code":"BadRequest_NotFound","message":"No HTTP resource was found"}}"""))
        assertTrue(receiptStartLpWithNoMissing(400, """{"error":{"message":"Resource not found for the segment 'Microsoft.NAV.startLPWithNo'."}}"""))
        assertFalse(receiptStartLpWithNoMissing(400, """{"error":{"code":"Application_DialogException","message":"LP000123 LP'sinde ürün var. Mal kabulde boş LP kullanılır."}}"""))
        assertFalse(receiptStartLpWithNoMissing(500, "startLPWithNo"))
    }

    @Test
    fun `capabilities come from the published metadata`() {
        val old = """<Schema><Action Name="startLP" IsBound="true"/><Action Name="printProductionLabels" IsBound="true"/></Schema>"""
        val new = old.replace("</Schema>", """<Action Name="startLPWithNo" IsBound="true"/><Action Name='printReceiptLabels' IsBound="true"/></Schema>""")
        val oldCaps = parseReceivingCapabilities(old)
        assertEquals(false, oldCaps.productLabels)
        assertEquals(false, oldCaps.startLpWithNo)
        assertFalse(oldCaps.offersProductLabels)
        assertFalse(oldCaps.offersLpNoEntry)
        val newCaps = parseReceivingCapabilities(new)
        assertTrue(newCaps.offersProductLabels)
        assertTrue(newCaps.offersLpNoEntry)
        // Metadata okunamadı: seçenek sunulur, uç yoksa çağrı açık mesaj verir.
        assertTrue(ReceivingCapabilities.UNKNOWN.offersProductLabels)
        assertTrue(ReceivingCapabilities.UNKNOWN.offersLpNoEntry)
        // "startLP" adı "startLPWithNo" yerine geçmez.
        assertEquals(false, parseReceivingCapabilities("""<Action Name="startLP"/>""").startLpWithNo)
    }

    @Test
    fun `receipt grid without the feature is exactly the previous grid`() {
        val plain = GridColumns.receiptColumns(false)
        assertEquals(
            listOf("item", "openQty", "uom", "bin", "itemNo", "description", "gtin", "lotNo", "serialNo", "variant", "description2", "toReceive", "received", "lineNo"),
            plain.map { it.key },
        )
        assertTrue(plain.filter { it.key != "item" }.all { it.maxLines == 1 })
        val kgLine = JSONObject().put("quantity", 14100.0).put("qtyReceived", 0.0).put("unitOfMeasureCode", "KG")
            .put("baseUnitOfMeasure", "ADET").put("qtyPerUnitOfMeasure", 5.0)
        assertEquals("14100", plain.first { it.key == "openQty" }.value(kgLine))
        assertEquals("KG", plain.first { it.key == "uom" }.value(kgLine))
    }

    @Test
    fun `receipt grid with the feature shows the piece equivalent on a second line`() {
        val dkc = GridColumns.receiptColumns(true)
        val kgLine = JSONObject().put("quantity", 14100.0).put("qtyReceived", 0.0).put("unitOfMeasureCode", "KG")
            .put("baseUnitOfMeasure", "ADET").put("qtyPerUnitOfMeasure", 5.0)
        assertEquals("14100\n70.500", dkc.first { it.key == "openQty" }.value(kgLine))
        assertEquals("KG\nADET", dkc.first { it.key == "uom" }.value(kgLine))
        assertEquals("70.500 ADET", dkc.first { it.key == "baseQty" }.value(kgLine))
        assertFalse(dkc.first { it.key == "baseQty" }.defaultVisible)
        // Eski BC paketi çevrim alanlarını göndermez: hücre tek satır kalır.
        val oldBcLine = JSONObject().put("quantity", 10.0).put("qtyReceived", 4.0).put("unitOfMeasureCode", "KG")
        assertEquals("6", dkc.first { it.key == "openQty" }.value(oldBcLine))
        assertEquals("KG", dkc.first { it.key == "uom" }.value(oldBcLine))
        assertEquals("", dkc.first { it.key == "baseQty" }.value(oldBcLine))
    }

    @Test
    fun `bulk LP limit message names the tolerance only when asked`() {
        val rows = listOf(BulkReceiptLpRow("RECEIPT", 6.0, "", "", ""), BulkReceiptLpRow("RECEIPT", 5.0, "", "", ""))
        assertEquals("LP toplamı açık miktarı aşamaz.", manualBulkLpValidation(10.0, rows, expiryRequired = false))
        assertEquals(
            "LP toplamı alınabilecek en çok miktarı (tolerans dahil) aşamaz.",
            manualBulkLpValidation(10.0, rows, expiryRequired = false, toleranceLimit = true),
        )
        assertEquals(
            "Toplam kabul miktarı alınabilecek en çok miktarı (tolerans dahil) aşamaz.",
            manualBulkLpValidation(10.0, rows, expiryRequired = false, expectedQty = 11.0, toleranceLimit = true),
        )
        assertNull(manualBulkLpValidation(11.0, rows, expiryRequired = false, expectedQty = 11.0, toleranceLimit = true))
    }
}
