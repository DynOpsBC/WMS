package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ServicePriceTest {
    private fun line(type: String, qty: Double, unit: Double, amount: Double, itemLine: Int = 10000, discount: Double = 0.0) =
        JSONObject().put("type", type).put("description", "Satır").put("quantity", qty).put("unitOfMeasureCode", "SAAT")
            .put("unitPrice", unit).put("lineAmount", amount).put("lineDiscountPercent", discount).put("serviceItemLineNo", itemLine)

    @Test fun `price info is null on a BC without the option and off when the order hides prices`() {
        assertNull(servicePriceInfo(null))
        assertNull(servicePriceInfo(JSONObject().put("no", "SS1")))
        assertEquals(ServicePriceInfo(false), servicePriceInfo(JSONObject().put("showPrice", false).put("priceGross", 999.0)))
    }
    @Test fun `price info carries the totals when the order shows prices`() {
        val info = servicePriceInfo(JSONObject().put("showPrice", true).put("priceNet", 3750.0).put("priceVat", 750.0).put("priceGross", 4500.0).put("priceCurrency", "TL"))!!
        assertTrue(info.show)
        assertEquals(4500.0, info.gross, 0.0)
        assertEquals("TL", info.currency)
    }
    @Test fun `money uses Turkish grouping and two decimals`() {
        assertEquals("4.500,00 TL", serviceMoneyText(4500.0, "TL"))
        assertEquals("1.234.567,50", serviceMoneyText(1234567.5))
        assertEquals("0,00", serviceMoneyText(Double.NaN))
    }
    @Test fun `line price reads unit times quantity and shows the discount`() {
        assertEquals("1.500,00 × 2 = 3.000,00", serviceLinePriceText(line("Resource", 2.0, 1500.0, 3000.0)))
        assertEquals("100,00 × 1 −%20 = 80,00", serviceLinePriceText(line("Item", 1.0, 100.0, 80.0, discount = 20.0)))
        assertEquals("", serviceLinePriceText(line("Item", 2.5, 0.0, 0.0)))
        // Hidden prices: BC sends zeros, nothing is shown.
        assertEquals("", serviceLinePriceText(JSONObject().put("quantity", 2.0)))
    }
    @Test fun `worksheet of the selected service item line, order lines included`() {
        val a = line("Item", 1.0, 1.0, 1.0, itemLine = 10000)
        val b = line("Item", 1.0, 1.0, 1.0, itemLine = 20000)
        val order = line("Resource", 1.0, 1.0, 1.0, itemLine = 0)
        assertEquals(3, serviceLinesForItem(listOf(a, b, order), 1, 10000).size)
        assertEquals(listOf(a, order), serviceLinesForItem(listOf(a, b, order), 2, 10000))
        assertEquals(listOf(b, order), serviceLinesForItem(listOf(a, b, order), 2, 20000))
    }
    @Test fun `closing summary shows the total only when prices are shown`() {
        val item = JSONObject().put("description", "Bant")
        val labor = line("Resource", 2.0, 1500.0, 3000.0)
        val shown = serviceClosingSummary(listOf(item), listOf(labor), true, ServicePriceInfo(true, 3000.0, 600.0, 3600.0, "TL"))
        assertTrue(shown.contains("3.000,00"))
        assertTrue(shown.contains("Toplam: 3.600,00 TL (KDV dahil)"))
        val hidden = serviceClosingSummary(listOf(item), listOf(labor), true, ServicePriceInfo(false))
        assertFalse(hidden.contains("3.000,00"))
        assertTrue(hidden.contains("Fiyat müşteriye gösterilmiyor; fatura sonra gelir."))
        val old = serviceClosingSummary(listOf(item), listOf(labor), true)
        assertFalse(old.contains("Fiyat"))
    }
}
