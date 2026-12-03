package com.dynops.bcwms.feature

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kutu → palet (TenantFeature.OutputBoxPallet): Element 4'te kapalı, kurallar DKC ile aynı. */
class OutputPalletWorkflowTest {
    @Test
    fun defaultTemplatePrefersPallet() {
        val t = listOf(JSONObject().put("code", "KUTU"), JSONObject().put("code", "P1").put("description", "Euro Palet"))
        assertEquals("P1", defaultPalletTemplate(t))
        assertEquals("KUTU", defaultPalletTemplate(t.take(1)))
        assertEquals("", defaultPalletTemplate(emptyList()))
    }

    @Test
    fun parsesBoundActionResult() {
        val inner = """{"palletLpNo":"LP000456","binCode":"ÜR.0003","boxCount":2,"totalBoxCount":5,"boxes":["LP1","LP2"]}"""
        val r = parsePalletizeResult(JSONObject().put("value", inner).toString())!!
        assertEquals("LP000456", r.palletLpNo)
        assertEquals(2, r.boxCount)
        assertEquals(5, r.totalBoxCount)
        assertEquals("ÜR.0003", r.binCode)
        assertNull(parsePalletizeResult("""{"value":"{}"}"""))
        assertNull(parsePalletizeResult("not json"))
    }

    @Test
    fun boxListParsesAndSelectionBodyJoinsChosenBoxes() {
        val body = JSONObject().put("value", "[{\"lpNo\":\"LP000471\",\"binCode\":\"ÜR.0003\",\"quantity\":100,\"unit\":\"ADET\",\"lotNo\":\"L1\"},{\"lpNo\":\"LP000472\",\"binCode\":\"ÜR.0003\",\"quantity\":12.5,\"unit\":\"KG\",\"lotNo\":\"\"}]").toString()
        val boxes = parseOutputBoxes(body)!!
        assertEquals(listOf("LP000471", "LP000472"), boxes.map { it.lpNo })
        assertEquals("100", outputBoxQtyText(boxes[0].quantity))
        assertEquals("12,5", outputBoxQtyText(boxes[1].quantity))
        assertEquals(emptyList<OutputBox>(), parseOutputBoxes("{\"value\":\"[]\"}"))
        assertNull(parseOutputBoxes("bozuk"))
        val sent = JSONObject(palletizeBoxesBody("PALET", "", listOf("LP000471", "LP000473")))
        assertEquals("LP000471,LP000473", sent.getString("boxLpNos"))
        assertEquals("PALET", sent.getString("templateCode"))
        assertEquals("", sent.getString("palletLpNo"))
        assertTrue(outputLinePath("UR'1", 10000, "listOutputBoxes").endsWith("prodOrderNo='UR''1',lineNo=10000)/Microsoft.NAV.listOutputBoxes"))
        assertTrue(outputLinePath("UR1", 10000, "palletizeOutputBoxes").startsWith("productionOrderLines(status='Released',"))
    }
}
