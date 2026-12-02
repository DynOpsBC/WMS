package com.dynops.bcwms

import org.junit.Assert.assertEquals
import org.junit.Test

class EnvironmentListTest {
    private val body = """{"value":[
        {"applicationFamily":"BusinessCentral","type":"production","name":"Production"},
        {"applicationFamily":"BusinessCentral","type":"sandbox","name":"DemoSandbox"},
        {"applicationFamily":"BusinessCentral","type":"sandbox","name":"PreProd_Sandbox"},
        {"applicationFamily":"Other","type":"sandbox","name":"X"}]}"""

    @Test
    fun everyBusinessCentralEnvironmentIsListedProductionLast() {
        assertEquals(listOf("DemoSandbox", "PreProd_Sandbox", "Production"), BcApi.environmentNamesFromList(body, true))
    }

    @Test
    fun productionIsLeftOutWhenTheBuildDoesNotAllowIt() {
        assertEquals(listOf("DemoSandbox", "PreProd_Sandbox"), BcApi.environmentNamesFromList(body, false))
    }
}
