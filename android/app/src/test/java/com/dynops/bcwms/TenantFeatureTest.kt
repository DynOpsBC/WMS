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
    fun `Element 4 does not use production output or box and pallet`() {
        // 4 Ara 2026 (kullanıcı kararı): Element 4 WMS'de üretim çıktısı yok; çıktı ShopFloor'dan girilir.
        assertFalse(hasFeature(TenantFeature.ProductionOutput, "kitoko"))
        assertFalse(hasFeature(TenantFeature.OutputBoxPallet, "kitoko"))
    }

    @Test
    fun `BADE and DynamicsOps get none of the DKC features`() {
        for (flavor in listOf("bade", "dynops", "", "unknown")) {
            TenantFeature.entries.forEach { assertFalse("$flavor $it", hasFeature(it, flavor)) }
        }
    }

    @Test
    fun `Element 4 menu has no production output and keeps the old production screen`() {
        val screens = operatorHomeScreens("kitoko")
        assertFalse(Screen.ProductionOutput in screens)
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("kitoko", includeAdminTestTools = true))
        assertTrue(Screen.Production in screens)
        // Element 4 menüsü: BADE menüsü + Projeye Çıkış, Paketleme hariç (11 Ara 2026).
        assertEquals(emptySet<Screen>(), screens - operatorHomeScreens("bade") - Screen.ProjectIssue)
        assertEquals(setOf(Screen.Packing), operatorHomeScreens("bade") - screens)
        assertFalse(Screen.HierarchicalLP in screens)
    }

    @Test
    fun `Element 4 picks like DKC and has no packing tile`() {
        // 11 Ara 2026 (kullanıcı kararı): toplama DKC'deki parçalı toplama, Paketleme kutusu yok.
        assertTrue(hasFeature(TenantFeature.PartialPick, "kitoko"))
        assertTrue(hasFeature(TenantFeature.PartialPick, "emu"))
        assertFalse(hasFeature(TenantFeature.PartialPick, "bade"))
        assertFalse(Screen.Packing in operatorHomeScreens("kitoko"))
        assertFalse(Screen.Packing in operatorHomeScreens("kitoko", includeAdminTestTools = true))
        assertTrue(Screen.Packing in operatorHomeScreens("bade"))
        assertTrue(Screen.Packing in operatorHomeScreens("emu"))
        assertTrue(Screen.Picking in operatorHomeScreens("kitoko"))
    }

    @Test
    fun `BADE and DynamicsOps menus do not show production output`() {
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("bade"))
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("bade", includeAdminTestTools = true))
        assertFalse(Screen.ProductionOutput in operatorHomeScreens("dynops"))
        assertTrue(Screen.ProductionOutput in operatorHomeScreens("emu"))
    }
}
