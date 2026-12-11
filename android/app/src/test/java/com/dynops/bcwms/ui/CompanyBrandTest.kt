package com.dynops.bcwms.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class CompanyBrandTest {
    @Test
    fun `known Business Central company names select their own brands`() {
        assertEquals(CompanyBrand.BADE, resolveCompanyBrand("BADE NATURAL DOĞAL YAŞAM ÜRÜNLERİ SAN. TİC. A.Ş."))
        assertEquals(CompanyBrand.BS, resolveCompanyBrand("BS GROUP COSMETICS"))
        assertEquals(CompanyBrand.PIM, resolveCompanyBrand("PİM GRUP DANIŞMANLIK A.Ş."))
    }

    @Test
    fun `bade flavor keeps its brand before a company is resolved`() {
        assertEquals(CompanyBrand.BADE, resolveCompanyBrand("", "bade"))
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("CRONUS USA, Inc.", "dynops"))
    }

    @Test
    fun `Element 4 shows its own logo`() {
        assertEquals(CompanyBrand.ELEMENT4, resolveCompanyBrand("Element 4 Dizayn Müh. End. A.Ş", "kitoko"))
        assertEquals(CompanyBrand.ELEMENT4, resolveCompanyBrand("Element4 - Sandbox Eğitim ve Test", "kitoko"))
        assertEquals(CompanyBrand.ELEMENT4, resolveCompanyBrand("", "kitoko"))
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("Kitoko Aydınlatma ve Müh. A.Ş.", "kitoko"))
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("Element 4 Dizayn", "emu"))
    }

    @Test
    fun `emu flavor never inherits customer logos`() {
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("", "emu"))
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("BADE NATURAL", "emu"))
        assertEquals(CompanyBrand.DEFAULT, resolveCompanyBrand("BS GROUP", "emu"))
    }
}
