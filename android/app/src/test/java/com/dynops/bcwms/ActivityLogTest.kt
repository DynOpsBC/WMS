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
        assertNull(ActivityLog.describe("POST", "localUsers('A')/Microsoft.NAV.verify", "{}"))
        assertNull(ActivityLog.describe("GET", "picks", null))
    }
    @Test fun plainCreateAndPatch() {
        assertEquals("movements.create", ActivityLog.describe("POST", "movements", """{"itemNo":"A","fromBin":"R1","toBin":"R2","quantity":2}""")!!.action)
        val p = ActivityLog.describe("PATCH", "licensePlates('LP000001')", "{}")!!
        assertEquals("licensePlates.update", p.action); assertEquals("LP000001", p.documentNo)
    }
}
