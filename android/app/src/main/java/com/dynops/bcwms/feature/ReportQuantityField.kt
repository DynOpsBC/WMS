package com.dynops.bcwms.feature

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

private val Red = Color(0xFFD50000)

/**
 * Üretim çıktısı bildiriminde miktar alanı (DKC, 1 Ara 2026): ekranın en göze batan alanı. Beyaz zeminde büyük kırmızı
 * yazı ve kalın kırmızı çerçeve; koyu temada da aynı görünür.
 */
@Composable
internal fun ReportQuantityField(value: String, onValueChange: (String) -> Unit, unit: String, enabled: Boolean) {
    Surface(
        Modifier.fillMaxWidth().padding(vertical = 8.dp),
        shape = RoundedCornerShape(14.dp), color = Color.White, border = BorderStroke(4.dp, Red),
    ) {
        Column(Modifier.padding(horizontal = 8.dp, vertical = 10.dp)) {
            Text("BU BİLDİRİMİN MİKTARI", Modifier.fillMaxWidth(), color = Red, fontSize = 25.sp, lineHeight = 30.sp,
                fontWeight = FontWeight.Black, textAlign = TextAlign.Center)
            OutlinedTextField(
                value = value, onValueChange = onValueChange, enabled = enabled, singleLine = true,
                placeholder = { Text("0", Modifier.fillMaxWidth(), color = Red.copy(alpha = 0.35f), fontSize = 48.sp, lineHeight = 52.sp, fontWeight = FontWeight.Black, textAlign = TextAlign.Center) },
                suffix = { Text(unit, color = Red, fontSize = 30.sp, fontWeight = FontWeight.Black) },
                textStyle = TextStyle(fontSize = 48.sp, lineHeight = 52.sp, fontWeight = FontWeight.Black, textAlign = TextAlign.Center),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Red, unfocusedTextColor = Red, cursorColor = Red,
                    focusedBorderColor = Color.Transparent, unfocusedBorderColor = Color.Transparent, disabledBorderColor = Color.Transparent,
                ),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Bu bildirimin miktarı ($unit)" },
            )
        }
    }
}
