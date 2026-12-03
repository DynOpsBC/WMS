package com.dynops.bcwms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Element 4 ↔ DKC birleştirmesi (3 Ara 2026): müşteri başına açılan özellikler ve menü. */
class TenantFeatureTest {
    @Test
    fun `DKC uses every feature`() {
        TenantFeature.entries.forEach { assertTrue("$it", hasFeature(it, "emu")) }
        assertTrue(hasFeature(TenantFeature.ProductionOutput, "EMU"))
    }

    @Test
    fun `Element 4 gets production output but not box and pallet`() {
        assertTrue(hasFeature(TenantFeature.ProductionOutput, "kitoko"))
        assertFalse(hasFeature(TenantFeature.OutputBoxPallet, "kitoko"))
    }

    @Test
    fun `BADE and DynamicsOps get none of the DKC features`() {
        for (flavor in listOf("bade", "dynops", "", "unknown")) {
            TenantFeature.entries.forEach { assertFalse("$flavor $it", hasFeature(it, flavor)) }
        }
    }

    @Test
    fun `Element 4 menu gains production output and keeps the old production screen`() {
        val screens = operatorHomeScreens("kitoko")
        assertTrue(Screen.ProductionOutput in screens)
        assertTrue(Screen.Production in screens)
        // Bugünkü Element 4 menüsünün geri kalanı aynen: yalnız yeni kutu eklendi.
        assertEquals(setOf(Screen.ProductionOutput), screens - operatorHomeScreens("bade") - Screen.ProjectIssue)
        assertFalse(Screen.HierarchicalLP in screens)
    }

    @Test
    fun `BADE and DynamicsOps menus do not show production output`() {
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("bade"))
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("bade", includeAdminTestTools = true))
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("dynops"))
        assertTrue(Screen.ProductionOutput in operatorHomeScreens("emu"))
    }
}
