package com.dynops.bcwms.feature

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.draw.clip
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.dynops.bcwms.BcApi
import com.dynops.bcwms.BuildConfig
import com.dynops.bcwms.DeviceAuth
import com.dynops.bcwms.shouldForceProductionFlow
import com.dynops.bcwms.ui.CompanyLogo
import com.dynops.bcwms.ui.StatusText
import com.dynops.bcwms.ui.operatorFacingStatus
import com.dynops.bcwms.ui.resolveCompanyBrand
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import androidx.compose.ui.graphics.luminance

/** Giriş ekranı renkleri: açık ve koyu temada zemin ile yazı birlikte değişir. */
private object LoginColors {
    val dark: Boolean @Composable get() = MaterialTheme.colorScheme.background.luminance() < 0.5f
    val text: Color @Composable get() = MaterialTheme.colorScheme.onSurface
    val muted: Color @Composable get() = MaterialTheme.colorScheme.onSurfaceVariant
    val accent: Color @Composable get() = MaterialTheme.colorScheme.onPrimaryContainer
    val card: Color @Composable get() = MaterialTheme.colorScheme.surfaceVariant
    val picked: Color @Composable get() = MaterialTheme.colorScheme.primaryContainer
    val selected: Color @Composable get() = if (dark) Color(0xFF17392A) else Color(0xFFDFF4E5)
    val warn: Color @Composable get() = if (dark) Color(0xFF3B2A12) else Color(0xFFFFF3E0)
    val warnText: Color @Composable get() = if (dark) Color(0xFFFFD59A) else Color(0xFF8A3B00)
}

private enum class Step { Email, DeviceCode, SelectEnvCompany, LocalUser, SelectCompanyAfterLogin }

/** Girişte listelenecek kayıtlı WMS operatörü. */
data class LocalUserOption(val username: String, val displayName: String)

/**
 * Kurulum ve saha testi sırasında BC servis hesabıyla yönetici geçişi gerekir.
 * Tüm uygulama flavor'larında kart görünür; operatör girişleri yine Local WMS
 * Users üzerinden yapılmaya devam eder.
 */
internal fun allowAdminBypass(flavor: String): Boolean = true

/**
 * DKÇ (17 Eyl 2026): operators must not see an "admin, no password" card at
 * the top of their own list. Customer builds keep the admin route, but under
 * "Gelişmiş" at the bottom of the screen.
 */
internal fun showAdminShortcutCard(flavor: String): Boolean =
    allowAdminBypass(flavor) && !com.dynops.bcwms.shouldForceProductionFlow(flavor)

/**
 * DKÇ (19 Kas 2026): BC'de hiç WMS kullanıcısı tanımlı değilse bu bir hata
 * değil, müşterinin çalışma biçimidir — terminal seçilir ve doğrudan girilir.
 * Sahada yeni kurulan terminaller, "kullanıcı yok" uyarısı ile altındaki silik
 * düğmeyi hata sanıp giriş ekranında kalıyordu.
 */
internal fun directTerminalEntry(flavor: String, usersLoaded: Boolean, userCount: Int): Boolean =
    flavor.equals("emu", ignoreCase = true) && usersLoaded && userCount == 0

internal fun directEntryLabel(terminalCode: String): String =
    if (terminalCode.isBlank()) "Önce terminal seçin" else "$terminalCode ile devam et"

/**
 * Email-based sign-in: email → device-code (browser) → environment + company selection → connect.
 * No token paste required. Token-paste remains available as an "advanced" fallback.
 */
@Composable
fun LoginFlow(onConnected: (Boolean) -> Unit, onEntered: () -> Unit = {}) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    // Paylaşımlı BC lisansı modeli: BC servis hesabı + ortam zaten bağlıysa
    // ekran doğrudan WMS operatör girişinden başlar (vardiya/kullanıcı değişimi
    // de "Bağlı" rozetine dokunup buradan yapılır).
    // EMU (DKÇ, 21 Eki 2026): a Microsoft sign-in waiting for the Authenticator
    // approval survives leaving the app, activity recreation and process death.
    // The screen opens on the same code again instead of "Cihaz kurulumu".
    val simpleSignIn = simpleMicrosoftSignIn(BuildConfig.FLAVOR)
    val signInRepo = remember { pendingSignInRepository(context) }
    val resumedSignIn = remember { if (simpleSignIn) signInRepo.resumable() else null }
    var step by remember {
        mutableStateOf(
            when {
                resumedSignIn != null -> Step.DeviceCode
                BcApi.hasToken(context) -> Step.LocalUser
                else -> Step.Email
            }
        )
    }
    var email by remember {
        mutableStateOf(
            resumedSignIn?.email?.takeIf { it.isNotBlank() }
                ?: BcApi.getLoginEmail(context, BuildConfig.LOGIN_DEFAULT_EMAIL)
        )
    }
    var editEmail by remember { mutableStateOf(email.isBlank()) }
    var password by remember { mutableStateOf("") }
    var localUsername by remember { mutableStateOf("") }
    var localPassword by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var showAdvanced by remember { mutableStateOf(false) }

    // Kayıtlı WMS operatörleri (BC localUsers) — girişte listeden seçilir.
    var localUsers by remember { mutableStateOf<List<LocalUserOption>>(emptyList()) }
    var terminals by remember { mutableStateOf<List<WmsTerminalOption>>(emptyList()) }
    var selectedTerminal by remember { mutableStateOf(WmsTerminalSession.code(context)) }
    var terminalsLoading by remember { mutableStateOf(false) }
    var terminalsError by remember { mutableStateOf("") }
    var usersLoading by remember { mutableStateOf(false) }
    var usersError by remember { mutableStateOf("") }
    var manualUserEntry by remember { mutableStateOf(false) }
    var directEntry by remember { mutableStateOf(false) }
    var showPassword by remember { mutableStateOf(false) }
    var showForgotPassword by remember { mutableStateOf(false) }
    // Giriş sonrası şirket seçimi (operatör birden çok şirkete erişebiliyorsa).
    var loginCompanies by remember { mutableStateOf<List<BcApi.Company>>(emptyList()) }
    var companyDiscovering by remember { mutableStateOf(false) }
    var signedInAs by remember { mutableStateOf("") }

    var deviceCode by remember { mutableStateOf<DeviceAuth.DeviceCode?>(null) }
    // EMU Microsoft sign-in (device code + Authenticator) state.
    var pendingSignIn by remember { mutableStateOf(resumedSignIn) }
    var signInExpired by remember { mutableStateOf(false) }
    var signInOffline by remember { mutableStateOf(false) }
    var signInApproved by remember { mutableStateOf(false) }
    var codeCopied by remember { mutableStateOf(false) }
    var showPasswordSignIn by remember { mutableStateOf(false) }
    var nowMs by remember { mutableLongStateOf(System.currentTimeMillis()) }
    val lifecycleOwner = LocalLifecycleOwner.current
    var envList by remember { mutableStateOf<List<BcApi.EnvCompanies>>(emptyList()) }
    var selectedEnv by remember { mutableStateOf<BcApi.EnvCompanies?>(null) }
    var manualEnv by remember { mutableStateOf("") }
    var lastToken by remember { mutableStateOf("") }

    fun startVerifiedAdminSession() {
        if (busy) return
        if (selectedTerminal.isBlank()) {
            status = "Önce bu cihazın terminalini seçin."
            return
        }
        scope.launch {
            busy = true
            status = "BC bağlantısı doğrulanıyor..."
            val result = BcApi.testConnection(context)
            busy = false
            if (result.ok) {
                BcApi.startAdminTestSession(context)
                status = "Yönetici olarak bağlandı."
                onConnected(true)
                onEntered()
            } else {
                status = "🔴 ${BcApi.connectionFailureMessage(result)}"
                onConnected(false)
            }
        }
    }

    /**
     * Direct username/password sign-in via AAD ROPC. Bypasses browser; works for cloud-only
     * accounts without MFA / Conditional Access blocks. On success: flows into the same
     * env+company selector as the browser path.
     */
    fun startPasswordSignIn() {
        scope.launch {
            busy = true; status = "BC'ye bağlanılıyor..."
            when (val t = DeviceAuth.loginWithPassword(email.trim(), password)) {
                is DeviceAuth.TokenResult.Success -> {
                    BcApi.saveLoginEmail(context, email)
                    BcApi.saveToken(context, t.accessToken)
                    BcApi.saveRefreshToken(context, t.refreshToken)
                    BcApi.saveTokenExpiry(context, t.expiresInSec)
                    status = "Token alındı, ortamlar keşfediliyor..."
                    lastToken = t.accessToken
                    envList = BcApi.discoverEnvironments(t.accessToken)
                    busy = false
                    // Ortam otomatik bulunamasa bile ekrana geç: kullanıcı ortam
                    // adını (ör. "Production") elle girip yoklayabilir.
                    selectedEnv = envList.firstOrNull()
                    step = Step.SelectEnvCompany
                    status = if (envList.isEmpty())
                        "⚠️ Otomatik ortam bulunamadı — ortam adınızı aşağıya yazıp 'Ortamı Bul' deyin"
                    else ""
                }
                is DeviceAuth.TokenResult.Failure -> { busy = false; status = "🔴 ${t.error}" }
                is DeviceAuth.TokenResult.Pending -> { busy = false; status = t.reason }
            }
        }
    }

    /**
     * Local WMS user (no email/AAD) sign-in. Requires that an admin/service AAD token is already
     * saved in BcApi prefs — that token is used as the carrier for the BC API call; BC server
     * verifies the local username/password and returns a resolved profile with roles.
     */
    fun startLocalSignIn() {
        scope.launch {
            if (!BcApi.hasToken(context)) {
                status = "🔴 Önce admin/servis erişim ayarlayın (Gelişmiş → token paste veya e-posta ile giriş)."
                return@launch
            }
            if (selectedTerminal.isBlank()) {
                status = "🔴 Önce bu cihazın terminalini seçin."
                return@launch
            }
            // Sanitize the username before interpolating into the OData URL key. Reject any
            // character outside the lowercase-alphanumeric + .-_ allowlist so an attacker
            // cannot break out of the single-quoted key and inject extra path segments or
            // OData functions. Matches BC's "DOPSWHS Local User".Username (Code[20]) shape.
            val rawUser = localUsername.trim().lowercase()
            if (!rawUser.matches(Regex("^[a-z0-9._-]{1,20}$"))) {
                status = "🔴 Kullanıcı adı geçersiz (sadece a-z, 0-9, . _ - karakterleri ve 1-20 karakter)."
                return@launch
            }
            // Even with allowlist there is no apostrophe possible, but escape per OData v4
            // spec (single-quote → double single-quote) for defence in depth and URL-encode.
            val safeKey = java.net.URLEncoder.encode(rawUser.replace("'", "''"), "UTF-8")
            busy = true; status = "WMS hesabı doğrulanıyor..."
            val body = JSONObject().apply { put("password", localPassword) }.toString()
            val r = BcApi.post(context, "localUsers('$safeKey')/Microsoft.NAV.verify", body)
            busy = false
            if (r.ok) {
                val resolved = BcApi.scalarValue(r.body)
                BcApi.saveLocalUser(context, rawUser, resolved)
                signedInAs = displayNameFromJson(resolved) ?: rawUser
                status = "🟢 $signedInAs olarak bağlandı."

                // Şirket keşfi ARKA PLANDA: operatör beklemesin. Aktif şirket
                // hemen kaydedilir, keşif bitince liste genişler ve seçim adımı
                // birden çok şirket varsa açılır.
                val activeCompany = BcApi.Company(
                    BcApi.getCompanyId(context), BcApi.getCompanyName(context), BcApi.getCompanyName(context),
                )
                if (BcApi.getAccessibleCompanies(context).isEmpty())
                    BcApi.saveAccessibleCompanies(context, listOf(activeCompany))

                val candidates = selectedEnv?.companies ?: listOf(activeCompany)
                companyDiscovering = true
                val accessible = runCatching {
                    BcApi.probeAccessibleCompanies(context, BcApi.getEnvironment(context), rawUser, candidates)
                }.getOrDefault(emptyList())
                companyDiscovering = false
                val finalList = accessible.ifEmpty { listOf(activeCompany) }
                BcApi.saveAccessibleCompanies(context, finalList)

                // Birden çok şirkete erişim varsa hangisine gireceğini SOR —
                // eskiden sessizce son şirkete giriliyordu, operatör yanlış
                // şirkette çalıştığını fark etmiyordu.
                if (finalList.size > 1) {
                    loginCompanies = finalList
                    step = Step.SelectCompanyAfterLogin
                } else {
                    onConnected(true)
                    // Giriş başarılı: operatör doğrudan ana menüye geçer;
                    // bağlantı ekranında kalıp tekrar "Bağlan"a basmasın.
                    onEntered()
                }
            } else {
                val msg = BcApi.errorMessage(r.body).ifBlank { "HTTP ${r.httpCode}" }
                status = "🔴 ${if (msg.contains("Invalid username")) "Kullanıcı adı veya şifre hatalı." else msg}"
            }
        }
    }

    fun startSignIn() {
        scope.launch {
            busy = true; status = "Giriş kodu alınıyor..."
            val res = DeviceAuth.requestCode(email.trim())
            busy = false
            res.onSuccess { code ->
                deviceCode = code
                step = Step.DeviceCode
                status = ""
                // (User taps "Tarayıcıda Aç" to open the browser — keeps the code visible in-app first.)
                // Poll for completion.
                scope.launch {
                    busy = true; status = "Tarayıcıda giriş bekleniyor..."
                    when (val t = DeviceAuth.pollForToken(code)) {
                        is DeviceAuth.TokenResult.Success -> {
                            BcApi.saveLoginEmail(context, email)
                            BcApi.saveToken(context, t.accessToken)
                    BcApi.saveRefreshToken(context, t.refreshToken)
                    BcApi.saveTokenExpiry(context, t.expiresInSec)
                            status = "Token alındı, ortamlar keşfediliyor..."
                            lastToken = t.accessToken
                            envList = BcApi.discoverEnvironments(t.accessToken)
                            busy = false
                            selectedEnv = envList.firstOrNull()
                            step = Step.SelectEnvCompany
                            if (envList.isEmpty()) {
                                status = "⚠️ Otomatik ortam bulunamadı — ortam adınızı yazıp 'Ortamı Bul' deyin"
                            } else {
                                status = ""
                            }
                        }
                        is DeviceAuth.TokenResult.Failure -> { busy = false; status = "🔴 ${t.error}" }
                        is DeviceAuth.TokenResult.Pending -> { busy = false; status = t.reason }
                    }
                }
            }.onFailure { busy = false; status = "🔴 ${it.message}" }
        }
    }

    /** EMU: token from the Microsoft sign-in → same environment/company selection as before. */
    suspend fun acceptMicrosoftToken(t: DeviceAuth.TokenResult.Success, signInEmail: String) {
        BcApi.saveLoginEmail(context, signInEmail)
        BcApi.saveToken(context, t.accessToken)
        BcApi.saveRefreshToken(context, t.refreshToken)
        BcApi.saveTokenExpiry(context, t.expiresInSec)
        status = "Giriş onaylandı, ortamlar yükleniyor..."
        lastToken = t.accessToken
        envList = BcApi.discoverEnvironments(t.accessToken)
        selectedEnv = envList.firstOrNull()
        step = Step.SelectEnvCompany
        status = if (envList.isEmpty())
            "⚠️ Otomatik ortam bulunamadı — ortam adınızı yazıp 'Ortamı Bul' deyin"
        else ""
    }

    /** EMU: request a device code, keep it on disk and show the code screen. */
    fun startMicrosoftSignIn() {
        if (busy) return
        scope.launch {
            busy = true; status = "Giriş kodu alınıyor..."
            val signInEmail = email.trim()
            val res = DeviceAuth.requestCode(signInEmail)
            busy = false
            res.onSuccess { code ->
                pendingSignIn = signInRepo.save(code, signInEmail)
                signInExpired = false
                signInOffline = false
                signInApproved = false
                codeCopied = false
                nowMs = System.currentTimeMillis()
                step = Step.DeviceCode
                status = ""
            }.onFailure {
                status = if (it is java.io.IOException)
                    "🔴 Giriş kodu alınamadı. İnternet bağlantısını kontrol edip tekrar deneyin."
                else "🔴 Giriş kodu alınamadı: ${it.message}"
            }
        }
    }

    fun cancelMicrosoftSignIn() {
        signInRepo.clear()
        pendingSignIn = null
        signInExpired = false
        signInOffline = false
        step = Step.Email
        status = ""
    }

    // EMU: the code is copied as soon as it is shown (also after a resume).
    LaunchedEffect(step, pendingSignIn?.userCode) {
        val pending = pendingSignIn
        if (!simpleSignIn || step != Step.DeviceCode || pending == null || codeCopied) return@LaunchedEffect
        codeCopied = copySignInCode(context, pending.userCode)
    }

    // EMU: remaining-time clock of the code screen.
    LaunchedEffect(step, pendingSignIn) {
        if (!simpleSignIn || step != Step.DeviceCode || pendingSignIn == null) return@LaunchedEffect
        while (true) {
            nowMs = System.currentTimeMillis()
            delay(1_000L)
        }
    }

    // EMU: wait for the Authenticator approval. Polls only while BCWMS is on
    // screen (Android cuts network for background apps); every return from the
    // browser/Authenticator restarts the block, so the first poll is immediate.
    // Network errors never end the sign-in, they are retried.
    LaunchedEffect(step, pendingSignIn) {
        val pending = pendingSignIn
        if (!simpleSignIn || step != Step.DeviceCode || pending == null) return@LaunchedEffect
        lifecycleOwner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            var delayMs = pending.pollIntervalMs()
            while (true) {
                val result = DeviceAuth.pollOnce(pending.toDeviceCode(System.currentTimeMillis()))
                when (val next = nextDevicePollStep(result, delayMs, pending, System.currentTimeMillis())) {
                    is DevicePollStep.Wait -> {
                        signInOffline = next.offline
                        delayMs = next.nextDelayMs
                        delay(delayMs)
                    }
                    is DevicePollStep.Done -> {
                        signInRepo.clear()
                        signInOffline = false
                        signInApproved = true
                        // Outside this effect: clearing pendingSignIn cancels the effect.
                        scope.launch {
                            try {
                                acceptMicrosoftToken(next.token, pending.email.ifBlank { email.trim() })
                            } finally {
                                signInApproved = false
                            }
                        }
                        pendingSignIn = null
                        return@repeatOnLifecycle
                    }
                    is DevicePollStep.Stop -> {
                        signInRepo.clear()
                        signInOffline = false
                        pendingSignIn = null
                        if (next.expired) {
                            signInExpired = true
                            status = ""
                        } else {
                            step = Step.Email
                            status = "🔴 ${next.message}"
                        }
                        return@repeatOnLifecycle
                    }
                }
            }
        }
    }

    // WMS giriş adımına gelince kayıtlı operatörleri çek (token varsa).
    LaunchedEffect(step) {
        if (step != Step.LocalUser || localUsers.isNotEmpty() || !BcApi.hasToken(context)) return@LaunchedEffect
        usersLoading = true
        // Sade sorgu: $select/$orderby bazı BC sürümlerinde bu entity'de hata
        // veriyor ve liste sessizce boş kalıyordu. Önce sade dene, olmazsa
        // seçili alanlarla tekrar dene.
        var page = runCatching { BcApi.getAllPages(context, "localUsers?\$top=200") }.getOrNull()
        if (page?.complete != true)
            page = runCatching {
                BcApi.getAllPages(context, "localUsers?\$select=username,displayName,disabled&\$top=200")
            }.getOrNull()

        if (page?.complete == true) {
            val list = page.rows.mapNotNull { o ->
                if (o.optBoolean("disabled", false)) return@mapNotNull null
                val u = o.optString("username").trim()
                if (u.isBlank()) null else LocalUserOption(u, o.optString("displayName").trim())
            }.sortedBy { it.displayName.ifBlank { it.username }.lowercase() }
            localUsers = list
            directEntry = directTerminalEntry(BuildConfig.FLAVOR, usersLoaded = true, userCount = list.size)
            if (directEntry) {
                manualUserEntry = false
                usersError = ""
            } else if (list.isEmpty()) {
                manualUserEntry = true
                usersError = "BC'de tanımlı WMS kullanıcısı yok. Yönetici \"Local WMS Users\" sayfasından oluşturmalı."
            } else usersError = ""
        } else {
            // Eksik listede var olan kullanıcıyı "yok" sayıp farklı kimlikle
            // giriş yaptırma; bağlantı düzelene kadar kesin olarak kapalı kal.
            manualUserEntry = false
            directEntry = false
            usersError = "Kullanıcı listesi alınamadı. Bağlantıyı kontrol edip tekrar deneyin."
        }
        usersLoading = false
    }

    LaunchedEffect(step, BcApi.getCompanyId(context)) {
        if (step != Step.LocalUser || !BcApi.hasToken(context)) return@LaunchedEffect
        terminalsLoading = true
        val page = runCatching {
            BcApi.getAllPages(context, "wmsTerminals?\$filter=disabled eq false&\$top=100")
        }.getOrNull()
        if (page?.complete == true) {
            terminals = page.rows.mapNotNull { row ->
                val code = row.optString("code").trim()
                if (code.isBlank()) null else WmsTerminalOption(
                    code, row.optString("labelPrinterCode"), row.optString("documentPrinterCode"),
                )
            }.sortedBy { it.code }
            val current = terminals.firstOrNull { it.code == WmsTerminalSession.code(context) }
            if (current != null) {
                WmsTerminalSession.select(context, current)
                selectedTerminal = current.code
            } else {
                WmsTerminalSession.clear(context)
                selectedTerminal = ""
            }
            terminalsError = if (terminals.isEmpty())
                "BC'de WMS Terminalleri listesinden Terminal 1, Terminal 2 gibi kayıtları oluşturun."
            else ""
        } else {
            terminals = emptyList()
            terminalsError = "Terminal listesi alınamadı. BC paketini güncelleyip bağlantıyı kontrol edin."
        }
        terminalsLoading = false
    }

    if (showForgotPassword) {
        ForgotPasswordSheet(
            username = localUsername,
            onDismiss = { showForgotPassword = false },
        )
    }

    val loginBrand = resolveCompanyBrand(BcApi.getCompanyName(context), BuildConfig.FLAVOR)
    // Koyu temada DKC'nin siyahı zeminde kaybolur; okunur vurgu rengine geçilir.
    val brandTone = if (LoginColors.dark && loginBrand.primary.luminance() < 0.2f) LoginColors.accent else loginBrand.primary
    val screenScroll = rememberScrollState()
    // EMU: the code screen starts at the top so the code is the first thing seen.
    val microsoftCodeScreen = simpleSignIn && step == Step.DeviceCode
    LaunchedEffect(microsoftCodeScreen) { if (microsoftCodeScreen) screenScroll.scrollTo(0) }
    Column(Modifier.fillMaxSize().padding(20.dp).verticalScroll(screenScroll)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            CompanyLogo(brand = loginBrand, height = 28.dp)
            Spacer(Modifier.width(12.dp))
            Column {
                Text("WMS Girişi", fontWeight = FontWeight.Bold, fontSize = 20.sp)
            }
        }
        Spacer(Modifier.height(20.dp))

        if (!microsoftCodeScreen) {
            AppUpdateCard()
            Spacer(Modifier.height(20.dp))
        }

        when (step) {
            Step.Email -> {
                Text("Cihaz kurulumu", fontWeight = FontWeight.Bold, fontSize = 18.sp)
                Text("Bir kez yapılır, cihaz hatırlar.", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(14.dp))
                if (editEmail) {
                    OutlinedTextField(
                        value = email,
                        onValueChange = { email = it },
                        label = { Text("Business Central e-postası") },
                        placeholder = { Text(BuildConfig.LOGIN_EMAIL_HINT) },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                } else {
                    Card(
                        colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = brandTone.copy(alpha = 0.10f)),
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(
                                Modifier.size(38.dp).clip(RoundedCornerShape(11.dp))
                                    .background(brandTone.copy(alpha = 0.16f)),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text("@", fontWeight = FontWeight.Black, color = brandTone)
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text("Bağlantı hesabı", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Text(email, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                            }
                            TextButton(onClick = { editEmail = true }) { Text("Değiştir") }
                        }
                    }
                }
                if (simpleSignIn) {
                    // EMU (DKÇ): one obvious sign-in button. The tenant requires
                    // Authenticator (MFA), so the password route rarely works and
                    // stays behind a small link.
                    Spacer(Modifier.height(14.dp))
                    Button(
                        onClick = { startMicrosoftSignIn() },
                        enabled = !busy && email.isNotBlank(),
                        shape = RoundedCornerShape(14.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = brandTone,
                            contentColor = if (brandTone.luminance() > 0.4f) Color(0xFF0A0E18) else Color.White,
                        ),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 64.dp),
                    ) {
                        Text(
                            if (busy && !showPasswordSignIn) "Kod alınıyor…" else "Microsoft ile Giriş Yap",
                            fontWeight = FontWeight.Bold,
                            fontSize = 17.sp,
                        )
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "Bir kod gösterilir; Microsoft sayfasında girip Authenticator'da onaylarsınız.",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(4.dp))
                    TextButton(onClick = { showPasswordSignIn = !showPasswordSignIn }) {
                        Text(if (showPasswordSignIn) "Şifre ile bağlan ▴" else "Şifre ile bağlan ▾", fontSize = 12.sp)
                    }
                    if (showPasswordSignIn) {
                        OutlinedTextField(
                            value = password, onValueChange = { password = it },
                            label = { Text("Microsoft hesabı şifresi") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            visualTransformation = PasswordVisualTransformation(),
                            singleLine = true, modifier = Modifier.fillMaxWidth()
                        )
                        Spacer(Modifier.height(8.dp))
                        OutlinedButton(
                            onClick = { startPasswordSignIn() },
                            enabled = !busy && email.isNotBlank() && password.isNotBlank(),
                            modifier = Modifier.fillMaxWidth().height(48.dp)
                        ) { Text(if (busy) "Bağlanıyor…" else "Bağlan", fontWeight = FontWeight.Bold) }
                    }
                } else {
                Spacer(Modifier.height(10.dp))
                OutlinedTextField(
                    value = password, onValueChange = { password = it },
                    label = { Text("Microsoft hesabı şifresi") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    visualTransformation = PasswordVisualTransformation(),
                    singleLine = true, modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(12.dp))
                Button(
                    onClick = { startPasswordSignIn() },
                    enabled = !busy && email.isNotBlank() && password.isNotBlank(),
                    modifier = Modifier.fillMaxWidth().height(52.dp)
                ) { Text(if (busy) "Bağlanıyor…" else "Bağlan", fontWeight = FontWeight.Bold) }
                Spacer(Modifier.height(10.dp))
                OutlinedButton(
                    onClick = { startSignIn() },
                    enabled = !busy && email.isNotBlank(),
                    modifier = Modifier.fillMaxWidth().height(48.dp)
                ) { Text("Tarayıcıda Microsoft ile Giriş", fontSize = 13.sp) }
                }
                Spacer(Modifier.height(20.dp))
                HorizontalDivider()
                Spacer(Modifier.height(16.dp))
                OutlinedButton(
                    onClick = { step = Step.LocalUser; status = "" },
                    enabled = !busy,
                    modifier = Modifier.fillMaxWidth().height(48.dp)
                ) { Text("Depo Girişi", fontSize = 13.sp) }
            }

            Step.LocalUser -> {
                var showAdvanced by remember { mutableStateOf(false) }
                Text("Depo Girişi", fontWeight = FontWeight.Bold, fontSize = 18.sp)
                // DKÇ (17 Eyl 2026): one quiet line instead of a "Bağlantı bilgisi" card.
                if (BcApi.hasToken(context)) Text(
                    listOf(BcApi.getCompanyName(context), BcApi.getEnvironment(context)).filter(String::isNotBlank).joinToString(" · "),
                    fontSize = 12.sp,
                    color = LoginColors.muted,
                )
                Spacer(Modifier.height(12.dp))
                Text("Bu cihazın terminali", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = LoginColors.muted)
                Spacer(Modifier.height(6.dp))
                when {
                    terminalsLoading -> Row(verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(8.dp))
                        Text("Terminaller yükleniyor...", fontSize = 12.sp)
                    }
                    terminals.isNotEmpty() -> terminals.forEach { terminal ->
                        val selected = selectedTerminal == terminal.code
                        Card(
                            onClick = {
                                WmsTerminalSession.select(context, terminal)
                                selectedTerminal = terminal.code
                                status = ""
                            },
                            colors = CardDefaults.cardColors(
                                contentColor = LoginColors.text,
                                containerColor = if (selected) LoginColors.selected else LoginColors.card,
                            ),
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier.fillMaxWidth().padding(bottom = 6.dp),
                        ) {
                            Row(Modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(terminal.code, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                                    Text(
                                        "Etiket: ${terminal.labelPrinterCode.ifBlank { "Seçilmedi" }} · Belge: ${terminal.documentPrinterCode.ifBlank { "Seçilmedi" }}",
                                        fontSize = 11.sp, color = LoginColors.muted,
                                    )
                                }
                                Text(if (selected) "✓" else "›", fontSize = 20.sp, color = LoginColors.accent)
                            }
                        }
                    }
                    terminalsError.isNotBlank() -> Text(terminalsError, fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                }
                Spacer(Modifier.height(12.dp))
                if (!BcApi.hasToken(context)) {
                    Card(colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.warn)) {
                        Text(
                            "Bu cihaz henüz kurulmamış. Yöneticiniz kurulumu yapmalı.",
                            Modifier.fillMaxWidth().padding(12.dp),
                            fontSize = 12.sp,
                            color = LoginColors.warnText,
                        )
                    }
                    Spacer(Modifier.height(12.dp))
                }
                // Kayıtlı operatörler: BC'den çekilen listeden seç → şifre alanına odaklan.
                // Liste boşsa (API yok / yetki yok) elle yazma alanına düşer.
                if (localUsername.isBlank()) {
                    when {
                        usersLoading -> {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                                Spacer(Modifier.width(10.dp))
                                Text("Kullanıcılar yükleniyor...", fontSize = 12.sp, color = LoginColors.muted)
                            }
                            Spacer(Modifier.height(8.dp))
                        }
                        localUsers.isNotEmpty() -> {
                            Text("Adınıza dokunun", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = LoginColors.muted)
                            Spacer(Modifier.height(8.dp))

                            // Kurulum/saha testi için servis hesabıyla yönetici geçişi.
                            if (showAdminShortcutCard(BuildConfig.FLAVOR)) Card(
                                onClick = { startVerifiedAdminSession() },
                                enabled = !busy,
                                colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.warn),
                                shape = RoundedCornerShape(12.dp),
                                modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
                            ) {
                                Row(
                                    Modifier.fillMaxWidth().padding(14.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Box(
                                        Modifier.size(38.dp).clip(RoundedCornerShape(12.dp))
                                            .background(LoginColors.warnText.copy(alpha = 0.15f)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text("A", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = LoginColors.warnText)
                                    }
                                    Spacer(Modifier.width(12.dp))
                                    Column(Modifier.weight(1f)) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text("Yönetici", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                                            Spacer(Modifier.width(6.dp))
                                            Surface(
                                                shape = RoundedCornerShape(50),
                                                color = LoginColors.warnText.copy(alpha = 0.15f),
                                            ) {
                                                Text(
                                                    "destek",
                                                    Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                                                    fontSize = 10.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    color = LoginColors.warnText,
                                                )
                                            }
                                        }
                                        Text(
                                            "Şifresiz, BC hesabıyla devam et",
                                            fontSize = 11.sp, color = LoginColors.muted,
                                        )
                                    }
                                    Text("›", fontSize = 20.sp, color = LoginColors.warnText)
                                }
                            }

                            localUsers.forEach { u ->
                                Card(
                                    onClick = { localUsername = u.username; manualUserEntry = false; status = "" },
                                    colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.card),
                                    shape = RoundedCornerShape(12.dp),
                                    modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
                                ) {
                                    Row(
                                        Modifier.fillMaxWidth().padding(14.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        // Avatar: adın baş harfi (emoji yerine — kurumsal görünüm).
                                        Box(
                                            Modifier.size(38.dp).clip(RoundedCornerShape(12.dp))
                                                .background(LoginColors.accent.copy(alpha = 0.15f)),
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            Text(
                                                u.displayName.ifBlank { u.username }.take(1).uppercase(),
                                                fontSize = 17.sp,
                                                fontWeight = FontWeight.Bold,
                                                color = LoginColors.accent,
                                            )
                                        }
                                        Spacer(Modifier.width(12.dp))
                                        Column(Modifier.weight(1f)) {
                                            Text(
                                                u.displayName.ifBlank { u.username },
                                                fontWeight = FontWeight.SemiBold,
                                                fontSize = 15.sp,
                                            )
                                            Text(u.username, fontSize = 11.sp, color = LoginColors.muted)
                                        }
                                        Text("›", fontSize = 20.sp, color = LoginColors.accent)
                                    }
                                }
                            }
                            Spacer(Modifier.height(4.dp))
                            TextButton(onClick = { manualUserEntry = true }) {
                                Text("Listede yokum", fontSize = 12.sp)
                            }
                        }
                        // Liste boş/çekilemedi: nedenini göster + yönetici yolu
                        // sun; elle yazma alanı zaten aşağıda görünür.
                        else -> {
                            if (usersError.isNotBlank()) {
                                Card(
                                    colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.warn),
                                    shape = RoundedCornerShape(12.dp),
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Text(
                                        operatorFacingStatus(usersError),
                                        Modifier.padding(12.dp),
                                        fontSize = 11.sp,
                                        color = LoginColors.warnText,
                                    )
                                }
                                Spacer(Modifier.height(10.dp))
                            }
                            if (directEntry) {
                                Button(
                                    onClick = { startVerifiedAdminSession() },
                                    enabled = !busy && selectedTerminal.isNotBlank(),
                                    modifier = Modifier.fillMaxWidth().height(56.dp),
                                ) {
                                    Text(
                                        if (busy) "Bağlanıyor..." else directEntryLabel(selectedTerminal),
                                        fontSize = 16.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                                if (status.isNotBlank()) {
                                    Spacer(Modifier.height(8.dp))
                                    Text(
                                        operatorFacingStatus(status),
                                        fontSize = 13.sp,
                                        color = if (status.startsWith("🔴")) MaterialTheme.colorScheme.error else LoginColors.muted,
                                    )
                                }
                                Spacer(Modifier.height(10.dp))
                            } else if (allowAdminBypass(BuildConfig.FLAVOR)) {
                                OutlinedButton(
                                    onClick = { startVerifiedAdminSession() },
                                    enabled = !busy,
                                    modifier = Modifier.fillMaxWidth().height(48.dp),
                                ) { Text("Yönetici olarak devam et", fontSize = 13.sp) }
                                Spacer(Modifier.height(10.dp))
                            }
                        }
                    }
                }

                // Seçilmiş kullanıcı rozeti + değiştir
                if (localUsername.isNotBlank() && !manualUserEntry) {
                    Card(
                        colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.picked),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            val disp = localUsers.firstOrNull { it.username == localUsername }?.displayName.orEmpty()
                            Box(
                                Modifier.size(34.dp).clip(RoundedCornerShape(10.dp))
                                    .background(LoginColors.accent.copy(alpha = 0.18f)),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    disp.ifBlank { localUsername }.take(1).uppercase(),
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = LoginColors.accent,
                                )
                            }
                            Spacer(Modifier.width(10.dp))
                            Column(Modifier.weight(1f)) {
                                Text(disp.ifBlank { localUsername }, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                if (disp.isNotBlank()) Text(localUsername, fontSize = 11.sp, color = LoginColors.muted)
                            }
                            TextButton(onClick = { localUsername = ""; localPassword = ""; status = "" }) {
                                Text("Değiştir", fontSize = 12.sp, color = LoginColors.accent)
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                }

                if (manualUserEntry) {
                    OutlinedTextField(
                        value = localUsername, onValueChange = { localUsername = it },
                        label = { Text("WMS Kullanıcı Adı") },
                        placeholder = { Text("wms-op-01") },
                        singleLine = true, modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(8.dp))
                }

                if (localUsername.isNotBlank() || manualUserEntry) {
                    OutlinedTextField(
                        value = localPassword, onValueChange = { localPassword = it },
                        label = { Text("Şifre") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        visualTransformation = if (showPassword) androidx.compose.ui.text.input.VisualTransformation.None
                            else PasswordVisualTransformation(),
                        trailingIcon = {
                            TextButton(onClick = { showPassword = !showPassword }) {
                                Text(if (showPassword) "Gizle" else "Göster", fontSize = 12.sp)
                            }
                        },
                        singleLine = true, modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(16.dp))
                    Button(
                        onClick = { startLocalSignIn() },
                        enabled = !busy && !companyDiscovering && selectedTerminal.isNotBlank() && localUsername.isNotBlank() && localPassword.isNotBlank() && BcApi.hasToken(context),
                        modifier = Modifier.fillMaxWidth().height(52.dp)
                    ) {
                        Text(
                            when {
                                busy -> "..."
                                companyDiscovering -> "Şirketler kontrol ediliyor..."
                                else -> "Bağlan"
                            },
                            fontWeight = FontWeight.Bold,
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    TextButton(
                        onClick = { showForgotPassword = true },
                        modifier = Modifier.align(Alignment.CenterHorizontally),
                    ) { Text("Şifremi unuttum", fontSize = 12.sp, color = LoginColors.accent) }
                }
                Spacer(Modifier.height(12.dp))
                // DKÇ (17 Eyl 2026): setup routes (device connection, environment,
                // admin session) live under one small "Gelişmiş" toggle so the
                // operator screen is just the name list and the password.
                TextButton(onClick = { showAdvanced = !showAdvanced }) {
                    Text(if (showAdvanced) "Gelişmiş ▴" else "Gelişmiş ▾", fontSize = 12.sp, color = LoginColors.muted)
                }
                if (showAdvanced) TextButton(onClick = { step = Step.Email; status = ""; manualUserEntry = false }) { Text("Cihaz bağlantısı", fontSize = 12.sp) }
                if (showAdvanced && !showAdminShortcutCard(BuildConfig.FLAVOR) && allowAdminBypass(BuildConfig.FLAVOR)) {
                    TextButton(onClick = { startVerifiedAdminSession() }, enabled = !busy) { Text("Yönetici girişi", fontSize = 12.sp) }
                }
                // Ortam (sandbox) değiştirmek için eskiden baştan e-posta girişi
                // yapmak gerekiyordu — oysa AAD token'ı zaten kayıtlı. Kayıtlı
                // token'la ortamları doğrudan yeniden keşfedip seçiciye geçiyoruz.
                if (showAdvanced && BcApi.hasToken(context)) {
                    TextButton(
                        enabled = !busy,
                        onClick = {
                            scope.launch {
                                busy = true; status = "Ortamlar aranıyor…"
                                val token = BcApi.getToken(context)
                                envList = runCatching { BcApi.discoverEnvironments(token) }
                                    .getOrDefault(emptyList())
                                lastToken = token
                                selectedEnv = envList.firstOrNull {
                                    it.environment == BcApi.getEnvironment(context)
                                } ?: envList.firstOrNull()
                                busy = false
                                step = Step.SelectEnvCompany
                                status = if (envList.isEmpty())
                                    "Ortam listelenemedi — ortam adını yazıp 'Ortamı Bul' deyin"
                                else ""
                            }
                        },
                    ) { Text("Ortam değiştir (${BcApi.getEnvironment(context)})", fontSize = 12.sp) }
                }
                // Not: yönetici girişi artık kullanıcı listesinin başındaki
                // "Yönetici (demo sürüm)" kartından yapılıyor.
            }

            // Operatör birden çok şirkete erişebiliyorsa hangisinde çalışacağını
            // giriş anında seçsin — yanlış şirkette iş yapmanın önüne geçer.
            Step.SelectCompanyAfterLogin -> {
                Text("Hangi şirkette çalışacaksınız?", fontWeight = FontWeight.Bold, fontSize = 17.sp)
                if (signedInAs.isNotBlank()) {
                    Spacer(Modifier.height(4.dp))
                    Text("$signedInAs olarak girdiniz", fontSize = 12.sp, color = LoginColors.muted)
                }
                Spacer(Modifier.height(14.dp))
                val activeId = BcApi.getCompanyId(context)
                loginCompanies.forEach { c ->
                    val isActive = c.id.equals(activeId, ignoreCase = true)
                    Card(
                        onClick = {
                            onConnected(false)
                            scope.launch {
                                busy = true
                                status = "${c.displayName} doğrulanıyor..."
                                BcApi.setCompany(context, c.id, c.displayName)
                                val result = BcApi.testConnection(context)
                                busy = false
                                if (result.ok) {
                                    status = "🟢 ${c.displayName} şirketine bağlandı."
                                    onConnected(true)
                                    onEntered()
                                } else {
                                    status = "🔴 ${BcApi.connectionFailureMessage(result)}"
                                    onConnected(false)
                                }
                            }
                        },
                        enabled = !busy,
                        colors = CardDefaults.cardColors(
                            contentColor = LoginColors.text,
                            containerColor = if (isActive) LoginColors.picked else LoginColors.card,
                        ),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(c.displayName, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                                if (isActive)
                                    Text("son kullandığınız şirket", fontSize = 11.sp, color = LoginColors.accent)
                            }
                            Text("›", fontSize = 20.sp, color = LoginColors.accent)
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
                Text(
                    "Şirketi sonradan ana ekrandaki \"Şirket Değiştir\" ile de değiştirebilirsiniz.",
                    fontSize = 11.sp, color = LoginColors.muted,
                )
            }

            Step.DeviceCode -> if (simpleSignIn) {
                val pending = pendingSignIn
                MicrosoftCodePanel(
                    pending = pending,
                    nowMs = nowMs,
                    expired = signInExpired || pending == null || pending.isExpired(nowMs),
                    offline = signInOffline,
                    approved = signInApproved,
                    copied = codeCopied,
                    busy = busy,
                    brandColor = brandTone,
                    onCopyAndOpen = {
                        if (pending != null) {
                            codeCopied = copySignInCode(context, pending.userCode) || codeCopied
                            if (!openSignInPage(context, pending.verificationUri))
                                status = "⚠️ Tarayıcı açılamadı. ${pending.verificationUri} adresine gidip kodu girin."
                        }
                    },
                    onNewCode = { startMicrosoftSignIn() },
                    onCancel = { cancelMicrosoftSignIn() },
                )
            } else {
                val code = deviceCode
                Card(colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.picked)) {
                    Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("Tarayıcıda şu kodu girin:", fontSize = 13.sp)
                        Spacer(Modifier.height(8.dp))
                        Text(code?.userCode ?: "", fontWeight = FontWeight.Bold, fontSize = 30.sp, color = LoginColors.accent)
                        Spacer(Modifier.height(8.dp))
                        Text(code?.verificationUri ?: "", fontSize = 13.sp, color = LoginColors.accent, textAlign = TextAlign.Center)
                    }
                }
                Spacer(Modifier.height(12.dp))
                OutlinedButton(
                    onClick = {
                        val uri = code?.verificationUri?.trim().orEmpty()
                        if (uri.isBlank()) {
                            status = "HATA: Giriş bağlantısı hazır değil. Geri dönüp yeniden deneyin."
                        } else if (runCatching {
                                context.startActivity(
                                    Intent(Intent.ACTION_VIEW, Uri.parse(uri))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                )
                            }.isFailure
                        ) {
                            status = "HATA: Tarayıcı açılamadı. Yukarıdaki adresi tarayıcıya elle girin."
                        }
                    },
                    enabled = !busy,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Tarayıcıda Aç") }
                Spacer(Modifier.height(12.dp))
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                Spacer(Modifier.height(8.dp))
                TextButton(onClick = { step = Step.Email; status = "" }) { Text("‹ Geri") }
            }

            Step.SelectEnvCompany -> {
                Text("Ortam seçin", fontWeight = FontWeight.Medium)
                Spacer(Modifier.height(6.dp))
                // Otomatik keşif her müşterinin ortam adını bilemez (BADE =
                // "Production" vb.) — kullanıcı ortam adını elle yoklayabilir.
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = manualEnv, onValueChange = { manualEnv = it },
                    label = { Text("Ortam adı (ör. ${BuildConfig.BC_DEFAULT_ENVIRONMENT})") },
                        singleLine = true, modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Button(
                        enabled = !busy && manualEnv.isNotBlank() && lastToken.isNotBlank(),
                        onClick = {
                            scope.launch {
                                busy = true; status = "'${manualEnv.trim()}' yoklanıyor..."
                                val ec = BcApi.probeEnvironment(BcApi.getTenant(context), manualEnv.trim(), lastToken)
                                busy = false
                                if (ec != null) {
                                    if (envList.none { it.environment == ec.environment }) envList = envList + ec
                                    selectedEnv = ec
                                    status = "🟢 ${ec.environment} bulundu (${ec.companies.size} şirket)"
                                } else status = "🔴 '${manualEnv.trim()}' bulunamadı ya da şirket yok — ortam adını kontrol edin"
                            }
                        },
                    ) { Text("Bul") }
                }
                Spacer(Modifier.height(10.dp))
                envList.forEach { ec ->
                    val sel = ec.environment == selectedEnv?.environment
                    Card(
                        onClick = { selectedEnv = ec },
                        modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                        colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = if (sel) LoginColors.picked else LoginColors.card)
                    ) {
                        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            RadioButton(selected = sel, onClick = { selectedEnv = ec })
                            Text("${ec.environment} (${ec.companies.size} şirket)", fontWeight = FontWeight.Medium)
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                Text("Şirket seçin", fontWeight = FontWeight.Medium)
                Spacer(Modifier.height(6.dp))
                selectedEnv?.companies?.forEach { c ->
                    Card(
                        onClick = {
                            scope.launch {
                                onConnected(false)
                                busy = true; status = "Bağlanılıyor: ${c.displayName}..."
                                BcApi.setEnvironment(context, selectedEnv!!.environment)
                                BcApi.setCompany(context, c.id, c.displayName)
                                val r = BcApi.testConnection(context)
                                busy = false
                                if (r.ok) {
                                    // ELOG multi-company: WMS kullanıcı girişi ATLANSA bile (admin/AAD)
                                    // üstteki şirket değiştirici çalışsın diye erişilebilir (WMS kurulu)
                                    // şirketleri şimdi hesapla/sakla. WMS kullanıcı girişi yapılırsa
                                    // orada kullanıcı-bazlı daha dar listeyle üzerine yazılır.
                                    val wmsCompanies = runCatching {
                                        BcApi.probeWmsCompanies(context, selectedEnv!!.environment, selectedEnv!!.companies)
                                    }.getOrDefault(emptyList())
                                    BcApi.saveAccessibleCompanies(
                                        context,
                                        wmsCompanies.ifEmpty { listOf(c) },
                                    )
                                    // Paylaşımlı BC lisansı: ortam bağlantısı servis hesabıyla
                                    // yapıldı; oturum ancak WMS operatörü kendi kullanıcı adı +
                                    // şifresiyle doğrulanınca açılır (BC → WMS Users / Local User).
                                    status = "🟢 Ortam bağlandı: ${selectedEnv!!.environment} / ${c.displayName} — şimdi WMS kullanıcınızla giriş yapın"
                                    step = Step.LocalUser
                                } else { status = "🔴 ${BcApi.connectionFailureMessage(r)}"; onConnected(false) }
                            }
                        },
                        modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp), shape = RoundedCornerShape(10.dp)
                    ) {
                        Column(Modifier.padding(12.dp)) {
                            Text(c.displayName, fontWeight = FontWeight.Medium)
                            Text("Seçmek için dokunun →", fontSize = 11.sp, color = LoginColors.accent)
                        }
                    }
                }
                // Vazgeçme yolu: bu adımda şirket seçmeden çıkılamıyordu, ortamı
                // yanlışlıkla açan operatör ekranda kilitli kalıyordu.
                if (BcApi.hasToken(context)) {
                    Spacer(Modifier.height(8.dp))
                    TextButton(onClick = { step = Step.LocalUser; status = "" }) {
                        Text("‹ Vazgeç (WMS girişine dön)", fontSize = 12.sp)
                    }
                }
            }
        }

        Spacer(Modifier.height(16.dp))
        // Doğrudan girişte durum, düğmenin hemen altında gösterilir.
        if (!(directEntry && step == Step.LocalUser)) StatusText(status)

        Spacer(Modifier.height(24.dp))
        // Servis hesabı belirteci bir operatör ayarı değildir. Müşteri saha
        // sürümünde yanlışlıkla paylaşılmasını/değiştirilmesini önlemek için
        // yalnızca geliştirme varyantlarında gösterilir.
        if (!shouldForceProductionFlow(BuildConfig.FLAVOR)) {
            TextButton(onClick = { showAdvanced = !showAdvanced }) { Text(if (showAdvanced) "Token girişini gizle" else "Gelişmiş: token ile giriş") }
            if (showAdvanced) TokenPasteFallback(onConnected = onConnected)
        }
    }
}

/** Parses the inner displayName from the resolveProfile JSON envelope. */
private fun displayNameFromJson(jsonText: String): String? = try {
    JSONObject(jsonText.replace("{,", "{")).optString("displayName").ifBlank { null }
} catch (_: Exception) { null }

/** Advanced fallback: paste an az-CLI access token directly (the prior flow). */
@Composable
private fun TokenPasteFallback(onConnected: (Boolean) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var token by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    Column(Modifier.fillMaxWidth()) {
        Text("az account get-access-token --resource https://api.businesscentral.dynamics.com --query accessToken -o tsv",
            fontSize = 10.sp, color = LoginColors.muted)
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(token, { token = it }, label = { Text("Erişim belirteci") }, modifier = Modifier.fillMaxWidth(), maxLines = 3)
        Spacer(Modifier.height(8.dp))
        Button(enabled = token.isNotBlank(), onClick = {
            BcApi.saveToken(context, token)
            scope.launch {
                BcApi.ensurePreferredCompany(context)
                val r = BcApi.testConnection(context)
                status = if (r.ok) "🟢 Bağlandı" else "🔴 ${BcApi.connectionFailureMessage(r)}"
                onConnected(r.ok)
            }
        }) { Text("Token ile Bağlan") }
        StatusText(status)
    }
}

/**
 * "Şifremi unuttum" — WMS operatör şifreleri BC'de hash'li tutulur, terminalden
 * sıfırlanamaz. Bu sayfa operatöre kimden yardım isteyeceğini net söyler ve
 * yöneticiye BC'deki adımı hatırlatır.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ForgotPasswordSheet(username: String, onDismiss: () -> Unit) {
    com.dynops.bcwms.ui.SheetScaffold(onDismiss = onDismiss, contentPadding = PaddingValues(0.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 28.dp)) {
            Text("Şifremi unuttum", fontWeight = FontWeight.Bold, fontSize = 18.sp)
            Spacer(Modifier.height(6.dp))
            Text(
                if (username.isNotBlank()) "Kullanıcı: $username" else "WMS operatör şifresi",
                fontSize = 12.sp, color = LoginColors.muted,
            )
            Spacer(Modifier.height(16.dp))
            Card(
                colors = CardDefaults.cardColors(contentColor = LoginColors.text, containerColor = LoginColors.warn),
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(Modifier.padding(14.dp)) {
                    Text("Şifreniz terminalden sıfırlanamaz", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "Güvenlik gereği WMS şifreleri Business Central'da şifrelenmiş saklanır. " +
                            "Depo sorumlunuz size yeni bir şifre belirlemeli.",
                        fontSize = 12.sp, color = LoginColors.warnText,
                    )
                }
            }
            Spacer(Modifier.height(16.dp))
            Text("Depo sorumlusu için adımlar", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            Spacer(Modifier.height(8.dp))
            listOf(
                "1. Business Central'da \"Local WMS Users\" sayfasını açın",
                "2. İlgili kullanıcıyı seçip Düzenle deyin",
                "3. \"Şifre\" bölümüne yeni şifreyi yazın (kaydedilince hash'lenir)",
                "4. Yeni şifreyi operatöre güvenli kanaldan iletin",
            ).forEach {
                Text(it, fontSize = 12.sp, modifier = Modifier.padding(vertical = 3.dp))
            }
            Spacer(Modifier.height(20.dp))
            Button(onClick = onDismiss, modifier = Modifier.fillMaxWidth().height(48.dp)) {
                Text("Anladım")
            }
        }
    }
}
