package com.dynops.bcwms.feature

import androidx.compose.animation.core.*
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * DKC (30 Kas 2026): "Bu bildirimin miktarı" ekranın en göze batan yeri olmalı.
 * Alevli, parlayan kart; beyaz zeminde kocaman rakam, birim yanında.
 */
@Composable
internal fun FlameQuantityField(value: String, onValueChange: (String) -> Unit, unit: String, enabled: Boolean) {
    val motion = rememberInfiniteTransition(label = "alev")
    val sweep by motion.animateFloat(0f, 900f, infiniteRepeatable(tween(1800, easing = LinearEasing), RepeatMode.Reverse), label = "kor")
    val pulse by motion.animateFloat(0f, 1f, infiniteRepeatable(tween(650, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "nabiz")
    val fire = Brush.linearGradient(
        listOf(Color(0xFFB91C1C), Color(0xFFEF4444), Color(0xFFFB923C), Color(0xFFFACC15), Color(0xFFF97316), Color(0xFFB91C1C)),
        start = Offset(sweep - 500f, 0f), end = Offset(sweep + 600f, 420f),
    )
    val shape = RoundedCornerShape(20.dp)
    Column(
        Modifier.fillMaxWidth().padding(vertical = 10.dp)
            .shadow((8 + 14 * pulse).dp, shape, ambientColor = Color(0xFFF97316), spotColor = Color(0xFFDC2626))
            .clip(shape).background(fire).padding(12.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("🔥", fontSize = 30.sp, modifier = Modifier.scale(0.9f + 0.25f * pulse))
            Text("BU BİLDİRİMİN MİKTARI", color = Color.White, fontWeight = FontWeight.Black, fontSize = 18.sp,
                textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
            Text("🔥", fontSize = 30.sp, modifier = Modifier.scale(1.15f - 0.25f * pulse).graphicsLayer { scaleX = -1f })
        }
        Spacer(Modifier.height(8.dp))
        Surface(shape = RoundedCornerShape(14.dp), color = Color.White,
            border = BorderStroke(3.dp, Color(0xFFFACC15).copy(alpha = 0.5f + 0.5f * pulse))) {
            OutlinedTextField(
                value = value, onValueChange = onValueChange, enabled = enabled, singleLine = true,
                placeholder = { Text("0", Modifier.fillMaxWidth(), color = Color(0xFFFDBA74), fontSize = 42.sp, fontWeight = FontWeight.Black, textAlign = TextAlign.Center) },
                suffix = { Text(unit, color = Color(0xFFB91C1C), fontSize = 24.sp, fontWeight = FontWeight.Black) },
                textStyle = TextStyle(fontSize = 42.sp, fontWeight = FontWeight.Black, textAlign = TextAlign.Center),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Color(0xFFB91C1C), unfocusedTextColor = Color(0xFFB91C1C), cursorColor = Color(0xFFDC2626),
                    focusedBorderColor = Color.Transparent, unfocusedBorderColor = Color.Transparent, disabledBorderColor = Color.Transparent,
                ),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Bu bildirimin miktarı ($unit)" },
            )
        }
    }
}
