package com.dynops.bcwms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ActivityLogTest {
    @Test fun boundActionWithBody() {
        val e = ActivityLog.describe("POST", "picks('PI000486')/Microsoft.NAV.confirmLine",
            """{"lineNo":30000,"qtyToHandle":1500,"lotNo":"L1","password":"x"}""")!!
        assertEquals("picks.confirmLine", e.action)
        assertEquals("PI000486", e.documentNo)
        assertEquals(1500.0, e.quantity!!, 0.0)
        assertEquals("L1", e.lotNo)
        assertEquals("lineNo=30000", e.details)
    }
    @Test fun readOnlyAndOwnCallsSkipped() {
        assertNull(ActivityLog.describe("POST", "appUserProfiles('DEFAULT')/Microsoft.NAV.resolveCurrent", null))
        assertNull(ActivityLog.describe("POST", "items('X')/Microsoft.NAV.getStock", null))
        assertNull(ActivityLog.describe("POST", "activityLogs", "{}"))
        assertNull(ActivityLog.describe("GET", "picks", null))
    }
    @Test fun plainCreateAndPatch() {
        assertEquals("movements.create", ActivityLog.describe("POST", "movements", """{"itemNo":"A","fromBin":"R1","toBin":"R2","quantity":2}""")!!.action)
        val p = ActivityLog.describe("PATCH", "licensePlates('LP000001')", "{}")!!
        assertEquals("licensePlates.update", p.action); assertEquals("LP000001", p.documentNo)
    }
    @Test fun lineKeyIsNotTheDocumentNumber() {
        assertEquals("RE000163", ActivityLog.describe("PATCH", "receiptLines(no='RE000163',lineNo=10000)", "{}")!!.documentNo)
        assertEquals("UR000450", ActivityLog.describe("POST", "productionOrderLines(status='Released',prodOrderNo='UR000450',lineNo=10000)/Microsoft.NAV.prepareOutput", "{}")!!.documentNo)
        assertEquals("PU000552", ActivityLog.describe("PATCH", "putAwayLines(activityType='Put-away',no='PU000552',lineNo=20000)", "{}")!!.documentNo)
    }
    @Test fun signInIsLoggedWithoutThePin() {
        val e = ActivityLog.describe("POST", "localUsers('TUNAY.KAYA')/Microsoft.NAV.verify", """{"pin":"1234","password":"x"}""")!!
        assertEquals("localUsers.verify", e.action); assertEquals("TUNAY.KAYA", e.documentNo); assertEquals("", e.details)
    }
    @Test fun undeliveredRowsWaitAndOldServersAreSupported() {
        assertEquals(ActivityLog.Delivery.DONE, ActivityLog.delivery(201, true, "", true))
        assertEquals(ActivityLog.Delivery.RETRY, ActivityLog.delivery(0, false, "timeout", true))
        assertEquals(ActivityLog.Delivery.RETRY, ActivityLog.delivery(503, false, "", true))
        assertEquals(ActivityLog.Delivery.RETRY, ActivityLog.delivery(401, false, "", true))
        assertEquals(ActivityLog.Delivery.UNSUPPORTED, ActivityLog.delivery(404, false, "", true))
        assertEquals(ActivityLog.Delivery.WITHOUT_ID, ActivityLog.delivery(400, false, "The property 'clientId' does not exist", true))
        assertEquals(ActivityLog.Delivery.DONE, ActivityLog.delivery(400, false, "Bu günlük satırı zaten kayıtlı.", true))
    }

    @Test fun operatorCodeTravelsWithThePrinterOnly() {
        assertEquals("""{"printerId":"P1|OP0003"}""", BcApi.withOperatorCode("""{"printerId":"P1"}""", "OP0003"))
        assertEquals("""{"printerId":"|OP0003"}""", BcApi.withOperatorCode("""{"printerId":""}""", "OP0003"))
        assertEquals("""{"quantity":1}""", BcApi.withOperatorCode("""{"quantity":1}""", "OP0003"))
        assertEquals("""{"printerId":"P1"}""", BcApi.withOperatorCode("""{"printerId":"P1"}""", ""))
    }
    @Test fun tappedFieldNeverLogsTypedText() {
        assertEquals("Alan: Şifre", com.dynops.bcwms.ui.semanticsLabel(listOf("Şifre"), emptyList(), true))
        assertEquals("Kaydet · 1", com.dynops.bcwms.ui.semanticsLabel(listOf("Kaydet · 1"), emptyList(), false))
        assertEquals("Kamera ile okut", com.dynops.bcwms.ui.semanticsLabel(emptyList(), listOf("Kamera ile okut"), false))
    }
    @Test fun actionsReadAsTurkish() {
        assertEquals("Mal kabul miktarı/lotu girdi", ActivityLog.actionText("receiptLines.update"))
        assertEquals("Etiket bastı", ActivityLog.actionText("items.printLabel"))
    }
}
