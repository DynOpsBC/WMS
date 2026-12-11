package com.dynops.bcwms

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dynops.bcwms.feature.*
import com.dynops.bcwms.ui.CompanyBrand
import com.dynops.bcwms.ui.CompanyLogo
import com.dynops.bcwms.ui.WmsGlyph
import com.dynops.bcwms.ui.WmsIcon
import com.dynops.bcwms.ui.WmsIconBadge
import com.dynops.bcwms.ui.WmsRefreshLabel
import com.dynops.bcwms.ui.WmsSplashScreen
import com.dynops.bcwms.ui.bcwmsStatus
import com.dynops.bcwms.ui.resolveCompanyBrand
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Cross-module navigator — Picking/PutAway/Shipment use this to deep-link
 *  to the MS Quality Management screen when an action errors out with a
 *  QC-block ("blocked by quality inspection ...") response. */
val LocalNavigator = compositionLocalOf<(Screen) -> Unit> {
    error("LocalNavigator used outside CompositionLocalProvider")
}

/** Bir modülde oluşturulan WHSE Pick'i Sevkiyat ekranında doğrudan açar. */
object WhsePickNavigation {
    private var pendingPickNo: String? = null

    fun request(pickNo: String) {
        pendingPickNo = pickNo.takeIf { it.isNotBlank() }
    }

    fun consume(): String? = pendingPickNo.also { pendingPickNo = null }
}

/**
 * BADE (17 Eyl 2026, Merve): a sheet created in BC with "V2 Scan Mode" on can
 * only be counted on the Sayım V2 screen. Opening it from the classic Sayım
 * screen used to end at a note; now that note carries the sheet over.
 */
object CountV2Handoff {
    private var pendingSheetNo: String? = null

    fun request(sheetNo: String) {
        pendingSheetNo = sheetNo.takeIf { it.isNotBlank() }
    }

    fun consume(): String? = pendingSheetNo.also { pendingSheetNo = null }
}

enum class Screen(val title: String) {
    Home("Ana Menü"),
    Connection("Bağlantı Ayarları"),
    LicensePlates("Palet / Kap"),
    HierarchicalLP("DKC Kutu ve Palet"),
    ItemInquiry("Ürün Sorgu"),
    BinInquiry("Raf Sorgu"),
    // Kitoko (19 Eki 2026): DKÇ/EMU etiket ekranı — ürün/raf/alan etiketi, A4 raf belgesi.
    Labels("Etiket Çıkar"),
    WhseEntries("Ambar Hareketleri"),
    Receiving("Mal Kabul"),
    Picking("Toplama"),
    Packing("Paketleme"),
    AdHocMove("Raf Değiştir"),
    Count("Sayım"),
    CountV2("Hızlı Sayım"),
    // Kitoko (22 Eki 2026): rafsız/alansız madde sayımı.
    FirstCount("İlk Sayım"),
    PutAway("Yerleştirme"),
    Shipping("Sevkiyat"),
    // Kitoko/Element4 #3338 (11 Kas 2026): saha iş emrine (projeye) malzeme çıkışı.
    ProjectIssue("Projeye Çıkış"),
    Production("Üretim"),
    // Element 4 (3 Ara 2026): DKC'nin Üretim Çıktısı ekranı; eski Üretim ekranı açık kalır.
    ProductionOutput("Üretim Çıktısı"),
    Subcontracting("Fason İşlemler"),
    Assembly("Montaj"),
    DirectedMove("Taşıma İşleri"),
    Quality("Kalite Denetimi"),
    QualityMgmt("MS Kalite Yönetimi"),
    TestCenter("Test Merkezi"),
    PostingTest("Kayıt Testi"),
    Printers("Yazıcılar"),
    SelfTest("Sistem Sağlığı"),
    FieldSettings("Alan Ayarları"),
    Help("Nasıl Kullanılır"),
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppRoot() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val forceProductionFlow = shouldForceProductionFlow(BuildConfig.FLAVOR)
    // rememberSaveable: sistem uygulamayı bellek baskısıyla öldürüp geri
    // getirirse operatör ana menüye düşmesin, son ekranda kalsın.
    // (Cihaz döndürmede zaten manifest'teki configChanges sayesinde Activity
    // yeniden yaratılmıyor — tüm ekran state'i olduğu gibi korunuyor.)
    var screen by rememberSaveable {
        mutableStateOf(if (BcApi.hasToken(context)) Screen.Home else Screen.Connection)
    }
    // Bir belirtecin diskte bulunması bağlantı anlamına gelmez. Şirket ve API
    // doğrulanana kadar operasyonlar kapalı kalır.
    var connected by remember { mutableStateOf(false) }
    var booting by remember { mutableStateOf(true) }
    var sessionEpoch by remember { mutableIntStateOf(0) }
    // V2 yerel bir özellik anahtarıdır: sunucu verisini değiştirmez ve klasik
    // ekranları silmez. Operatör aynı cihazda son seçimini korur.
    var v2Enabled by rememberSaveable {
        mutableStateOf(
            forceProductionFlow || context.getSharedPreferences(
                "bcwms_prefs",
                android.content.Context.MODE_PRIVATE,
            ).getBoolean("ui_mode_v2", false)
        )
    }

    // Kişiselleştirilmiş görünür alan tercihlerini yükle (satır kartları okur).
    com.dynops.bcwms.ui.FieldPrefs.load(context)

    LaunchedEffect(Unit) {
        val startedAt = android.os.SystemClock.elapsedRealtime()
        if (BcApi.hasToken(context)) {
            // Flavor-specific company must be resolved before testing the API;
            // BADE must not inherit the historical shared CRONUS company UUID.
            BcApi.ensurePreferredCompany(context)
            connected = BcApi.testConnection(context).ok
            if (connected && com.dynops.bcwms.isBadeFamily() && TerminalSession.authenticated(context)) {
                connected = TerminalSession.resume(context)
            }
        }
        // Marka açılışı görülebilsin ama operatörü gereksiz yere bekletmesin.
        val remaining = 850L - (android.os.SystemClock.elapsedRealtime() - startedAt)
        if (remaining > 0) delay(remaining)
        booting = false
    }

    // The public APK channel must remain available even when BC or PIN login is unavailable.
    if (com.dynops.bcwms.isBadeFamily()) UpdateChecker()

    if (booting) {
        WmsSplashScreen(
            resolveCompanyBrand(BcApi.getCompanyName(context), BuildConfig.FLAVOR),
        )
        return
    }

    var terminalAuthenticated by remember { mutableStateOf(connected && TerminalSession.authenticated(context)) }
    var openedOperator by remember { mutableStateOf("") }
    LaunchedEffect(sessionEpoch, connected, screen) {
        do {
            terminalAuthenticated = connected && TerminalSession.authenticated(context)
            if (!com.dynops.bcwms.isBadeFamily()) break
            delay(500)
        } while (true)
    }
    if (com.dynops.bcwms.isBadeFamily() && terminalAuthenticated && openedOperator.isBlank()) {
        openedOperator = BcApi.getLocalUser(context)
    }
    // Terminal Ekran Tasarımcısı: giriş/bağlanma sonrası hemen, devam ettirmede en fazla 5 dk'da bir.
    // API yoksa (eski BC) ya da hata olursa menü bugünkü gibi kalır.
    LaunchedEffect(connected, sessionEpoch, terminalAuthenticated) {
        if (connected) com.dynops.bcwms.layout.TerminalLayoutRepository.refresh(context, force = true)
    }
    val layoutLifecycle = androidx.compose.ui.platform.LocalLifecycleOwner.current
    val layoutScope = rememberCoroutineScope()
    val connectedForLayout by rememberUpdatedState(connected)
    DisposableEffect(layoutLifecycle) {
        val observer = androidx.lifecycle.LifecycleEventObserver { _, event ->
            if (event == androidx.lifecycle.Lifecycle.Event.ON_RESUME && connectedForLayout) {
                layoutScope.launch { com.dynops.bcwms.layout.TerminalLayoutRepository.refresh(context) }
            }
        }
        layoutLifecycle.lifecycle.addObserver(observer)
        onDispose { layoutLifecycle.lifecycle.removeObserver(observer) }
    }
    if (com.dynops.bcwms.isBadeFamily() && !terminalAuthenticated && openedOperator.isBlank()) {
        LoginFlow(onConnected = {
            connected = it
            sessionEpoch++
            terminalAuthenticated = TerminalSession.authenticated(context)
            if (it) screen = Screen.Home
        })
        return
    }

    // Depoda geri tuşu refleksle kullanılıyor: modül listesindeyken uygulamayı
    // kapatmak yerine Ana Menü'ye dönmeli. Ana Menü'de geri, sistemin normal
    // davranışına (uygulamadan çıkış) bırakılır (UAT gen-01).
    androidx.activity.compose.BackHandler(enabled = screen != Screen.Home) {
        screen = Screen.Home
    }

    Scaffold(
        topBar = {
            Column {
            TopAppBar(
                title = { Text(screen.title) },
                navigationIcon = {
                    if (screen != Screen.Home) {
                        TextButton(onClick = { screen = Screen.Home }) { Text("‹ Menü") }
                    }
                },
                actions = {
                    // BADE müşterisi yalnız doğrulanmış üretim akışını görür. Teknik
                    // "V2" anahtarı operatöre yanlışlıkla eski akışa dönme imkânı
                    // veriyor ve aynı iş için iki farklı ekran oluşturuyordu.
                    if (!forceProductionFlow) {
                        V2ModeButton(
                            enabled = v2Enabled,
                            onToggle = {
                                v2Enabled = !v2Enabled
                                context.getSharedPreferences("bcwms_prefs", android.content.Context.MODE_PRIVATE)
                                    .edit().putBoolean("ui_mode_v2", v2Enabled).apply()
                            },
                        )
                    }
                    if (com.dynops.bcwms.isBadeFamily() && screen == Screen.Home) {
                        TextButton(onClick = {
                            TerminalSession.signOut(context)
                            openedOperator = ""
                            terminalAuthenticated = false
                            connected = false
                            screen = Screen.Connection
                        }) { Text("Kullanıcı çıkışı") }
                    } else if (!com.dynops.bcwms.isBadeFamily()) {
                        ConnectionBadge(connected) { screen = Screen.Connection }
                    }
                }
            )
            if (com.dynops.bcwms.isBadeFamily()) {
                Surface(color = MaterialTheme.colorScheme.primaryContainer, modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                        Text("Aktif kullanıcı · ${TerminalSession.code(context)}", style = MaterialTheme.typography.labelMedium)
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                            Text(BcApi.getOperatorDisplayName(context), style = MaterialTheme.typography.titleLarge,
                                fontWeight = androidx.compose.ui.text.font.FontWeight.Bold, modifier = Modifier.weight(1f))
                            ActiveLabelPrinter(Modifier.weight(1f), refreshKey = screen)
                        }
                    }
                }
            }
            }
        }
    ) { padding ->
        CompositionLocalProvider(LocalNavigator provides { target -> screen = target }) {
        Box(Modifier.padding(padding).fillMaxSize()) {
            // Guard rendering as well as the menu: restored screens, help links and
            // cross-module navigation must never mount a restricted module.
            if (!canOpenOperationalScreen(context, screen)) {
                Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("Bu bölüm Production ortamında yalnızca Yönetici erişimine açıktır.")
                    Button(onClick = { screen = Screen.Home }) { Text("Ana Menüye Dön") }
                }
            } else when (screen) {
                Screen.Home -> HomeScreen(
                    connected = connected,
                    flavor = BuildConfig.FLAVOR,
                    onConnectionChanged = { connected = it },
                    onNavigate = { screen = it },
                )
                Screen.Connection -> LoginFlow(
                    onConnected = {
                        connected = it
                        sessionEpoch++
                        if (BuildConfig.FLAVOR == "kitoko" && !it && !TerminalSession.authenticated(context)) {
                            openedOperator = ""
                            terminalAuthenticated = false
                        }
                        if (it) screen = Screen.Home
                    },
                    startWithConnectionSettings = BuildConfig.FLAVOR == "kitoko",
                    onCancelSettings = if (BuildConfig.FLAVOR == "kitoko") ({ screen = Screen.Home }) else null,
                )
                Screen.LicensePlates -> LicensePlateModule()
                Screen.HierarchicalLP -> HierarchicalLpModule()
                Screen.ItemInquiry -> ItemInquiryModule()
                Screen.BinInquiry -> BinInquiryModule()
                Screen.Labels -> LabelsModule()
                Screen.WhseEntries -> WhseEntriesModule()
                Screen.Receiving -> ReceivingModule()
                Screen.Picking -> key(v2Enabled) { PickingModule(v2Enabled = v2Enabled) }
                Screen.Packing -> key(v2Enabled) { PackingModule(v2Enabled = v2Enabled) }
                Screen.AdHocMove -> AdHocMoveModule()
                Screen.Count -> CountModule(onOpenCountV2 = { sheetNo ->
                    CountV2Handoff.request(sheetNo)
                    screen = Screen.CountV2
                })
                Screen.CountV2 -> CountV2Module()
                Screen.FirstCount -> com.dynops.bcwms.feature.FirstCountModule()
                Screen.PutAway -> PutAwayModule()
                Screen.Shipping -> ShippingModule()
                Screen.ProjectIssue -> com.dynops.bcwms.feature.ProjectIssueModule()
                Screen.Production -> ProductionModule()
                // Özelliği kapalı müşteride (BADE) menüde yoktur; yine de açılmaz.
                Screen.ProductionOutput ->
                    if (hasFeature(TenantFeature.ProductionOutput)) com.dynops.bcwms.feature.ProductionOutputModule()
                    else LaunchedEffect(Unit) { screen = Screen.Home }
                Screen.Subcontracting -> SubcontractingModule()
                Screen.Assembly -> AssemblyModule()
                Screen.DirectedMove -> DirectedMoveModule()
                Screen.Quality -> QualityModule()
                Screen.QualityMgmt -> QualityManagementModule()
                Screen.TestCenter -> TestCenterScreen()
                Screen.PostingTest -> PostingTestModule()
                Screen.Printers -> PrintersModule()
                Screen.SelfTest -> SelfTestModule()
                Screen.FieldSettings -> FieldSettingsModule()
                Screen.Help -> TerminalHelpModule(connected = connected, onNavigate = { screen = it })
            }
            if (!com.dynops.bcwms.isBadeFamily()) UpdateChecker()
        }
        }
    }
    if (com.dynops.bcwms.isBadeFamily() && !terminalAuthenticated && openedOperator.isNotBlank()) {
        TerminalReauthenticationDialog(
            previousOperator = openedOperator,
            onVerified = { changed ->
                if (changed) screen = Screen.Home
                openedOperator = BcApi.getLocalUser(context)
                connected = true
                terminalAuthenticated = true
                sessionEpoch++
            },
            onConnectionSettings = {
                TerminalSession.signOut(context)
                openedOperator = ""
                screen = Screen.Connection
            },
        )
    }
}

/** Müşteri APK'ları tek, doğrulanmış operasyon akışıyla açılır. */
internal fun shouldForceProductionFlow(flavor: String): Boolean =
    isBadeFamily(flavor) || flavor.equals("emu", ignoreCase = true)

/** Bağlantı gerektiren operasyonlar çevrimdışıyken tıklanıp hata üretmemelidir. */
internal fun isHomeTileEnabled(screen: Screen, connected: Boolean): Boolean =
    connected || screen == Screen.Connection || screen == Screen.Help

/** Operatör ana menüsünde destek/test araçları gösterilmez; ekranlar koddan silinmez. */
internal fun operatorHomeScreens(flavor: String, includeAdminTestTools: Boolean = false): Set<Screen> {
    // Projeye Çıkış (saha iş emri) yalnız Kitoko/Element4 menüsünde.
    val projectIssue = if (flavor.equals("kitoko", ignoreCase = true)) emptySet() else setOf(Screen.ProjectIssue)
    // Üretim Çıktısı (DKC ekranı) yalnız özelliği açık müşterilerde: DKC. Kitoko/Element4'te 4 Ara 2026'da kapatıldı.
    val productionOutput = if (hasFeature(TenantFeature.ProductionOutput, flavor)) emptySet() else setOf(Screen.ProductionOutput)
    // Element 4 (11 Ara 2026): Paketleme kutusu yok.
    val packing = if (showsPackingTile(flavor)) emptySet() else setOf(Screen.Packing)
    return operatorHomeScreensBase(flavor, includeAdminTestTools) - projectIssue - productionOutput - packing
}

private fun operatorHomeScreensBase(flavor: String, includeAdminTestTools: Boolean): Set<Screen> {
    if (shouldForceProductionFlow(flavor)) {
        val hidden = mutableSetOf(
            Screen.Home,
            Screen.FieldSettings,
            Screen.SelfTest,
            Screen.TestCenter,
            Screen.PostingTest,
        )
        if (includeAdminTestTools) {
            hidden.remove(Screen.TestCenter)
            hidden.remove(Screen.PostingTest)
        }
        if (!flavor.equals("emu", ignoreCase = true)) hidden += Screen.HierarchicalLP
        return Screen.entries.toSet() - hidden
    }
    return Screen.entries.toSet() - setOf(Screen.Home, Screen.HierarchicalLP)
}

/** Tek dokunuşla klasik ve V2 operasyonlarını değiştirir. */
@Composable
private fun V2ModeButton(enabled: Boolean, onToggle: () -> Unit) {
    val container = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant
    val content = if (enabled) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant
    Surface(
        onClick = onToggle,
        shape = RoundedCornerShape(50),
        color = container,
        border = if (enabled) null else BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
        modifier = Modifier.padding(end = 6.dp),
    ) {
        Row(
            Modifier.padding(horizontal = 11.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(7.dp).clip(CircleShape).background(if (enabled) Color(0xFF7EF0B2) else content.copy(alpha = 0.45f)))
            Spacer(Modifier.width(6.dp))
            Text("Yeni Akış", color = content, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun ConnectionBadge(connected: Boolean, onClick: () -> Unit) {
    val status = bcwmsStatus()
    val c = if (connected) status.success else status.danger
    Surface(
        shape = RoundedCornerShape(50),
        color = c.copy(alpha = 0.14f),
        modifier = Modifier.padding(end = 8.dp).clickable { onClick() }
    ) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(Modifier.size(8.dp).clip(CircleShape).background(c))
            Spacer(Modifier.width(6.dp))
            Text(
                if (connected) "Bağlı" else "Bağlı değil",
                color = c,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold
            )
        }
    }
}

private data class HomeTile(
    val screen: Screen,
    val glyph: WmsGlyph,
    val label: String,
    val description: String,
)
// Kitoko (22 Eki 2026): tek sayım ekranı. Raf okut → LP/ürün okut → adet gir;
// yalnız okutulan raflar sayılır (V2 altyapısı). Klasik belge sayımı gizli.
private fun kitokoCountTiles(tiles: List<HomeTile>, flavor: String = BuildConfig.FLAVOR): List<HomeTile> =
    if (!flavor.equals("kitoko", ignoreCase = true)) tiles
    else tiles.filterNot { it.screen == Screen.Count }.flatMap {
        if (it.screen == Screen.CountV2) listOf(
            it.copy(label = "Sayım", description = "Alan, raf okut, LP/ürün okut, adet gir"),
            HomeTile(Screen.FirstCount, WmsGlyph.STOCK, "İlk Sayım", "Sadece madde okut, adet gir"),
        ) else listOf(it)
    }

private data class HomeCategory(val title: String, val accent: Color, val tiles: List<HomeTile>)

/** BC yerleşimini kutulara uygular; layout null ise liste aynen döner. */
private fun applyTerminalLayout(tiles: List<HomeTile>, layout: com.dynops.bcwms.layout.TerminalLayout?): List<HomeTile> {
    if (layout == null) return tiles
    val home = com.dynops.bcwms.layout.TerminalLayoutCatalog.HOME
    return com.dynops.bcwms.layout.applyHomeLayout(tiles, layout) { com.dynops.bcwms.layout.TerminalLayoutCatalog.tileKey(it.screen.name) }
        .map { tile ->
            val key = com.dynops.bcwms.layout.TerminalLayoutCatalog.tileKey(tile.screen.name) ?: return@map tile
            tile.copy(
                label = layout.label(home, key) ?: tile.label,
                description = layout.note(home, key) ?: tile.description,
            )
        }
}

private val HomeCategories = listOf(
    HomeCategory("Gelen", Color(0xFF26A65B), listOf(
        HomeTile(Screen.Receiving, WmsGlyph.RECEIVING, "Mal Kabul", "Gelen ürünü kaydet, paleti başlat"),
        HomeTile(Screen.PutAway, WmsGlyph.PUT_AWAY, "Yerleştirme", "Ürünü veya paleti rafına kaldır"),
    )),
    HomeCategory("Giden", Color(0xFF6C5CE7), listOf(
        HomeTile(Screen.Picking, WmsGlyph.PICKING, "Toplama", "Sipariş ürünlerini raflardan topla"),
        HomeTile(Screen.Packing, WmsGlyph.PACKING, "Paketleme", "Toplanan ürünleri kolilere ayır"),
        HomeTile(Screen.Shipping, WmsGlyph.SHIPPING, "Sevkiyat", "Belgeyi tamamla ve çıkışı kaydet"),
        HomeTile(Screen.ProjectIssue, WmsGlyph.PROJECT_ISSUE, "Projeye Çıkış", "Saha iş emrini seç, malzemeyi projeye düş"),
    )),
    HomeCategory("İç Operasyon", Color(0xFF2D9CDB), listOf(
        HomeTile(Screen.LicensePlates, WmsGlyph.LICENSE_PLATE, "Palet / Kap", "Palet ve kap işlemleri"),
        HomeTile(Screen.HierarchicalLP, WmsGlyph.LICENSE_PLATE, "Kutu ve Palet", "Ürün LP'lerini kutuya, kutuları palete bağla"),
        HomeTile(Screen.AdHocMove, WmsGlyph.AD_HOC, "Raf Değiştir", "Ürünü ya da paleti başka rafa taşı"),
        HomeTile(Screen.DirectedMove, WmsGlyph.DIRECTED_MOVE, "Taşıma İşleri", "Ofisin hazırladığı taşımayı yap"),
        HomeTile(Screen.Count, WmsGlyph.COUNT, "Sayım", "Hazır sayım belgesini tamamla"),
        HomeTile(Screen.CountV2, WmsGlyph.COUNT_V2, "Hızlı Sayım", "QR okutarak sıfırdan sayım yap"),
    )),
    HomeCategory("Üretim", Color(0xFFE2873B), listOf(
        HomeTile(Screen.Production, WmsGlyph.PRODUCTION, "Üretim", "Tüketim ve üretim çıkışı kaydet"),
        HomeTile(Screen.ProductionOutput, WmsGlyph.PRODUCTION_OUTPUT, "Üretim Çıktısı", "Emri seç, çıkan miktarı bildir, etiketini bas"),
        HomeTile(Screen.Subcontracting, WmsGlyph.SUBCONTRACTING, "Fason İşlemler", "Fasona sevk ve referansla teslim alma"),
        HomeTile(Screen.Assembly, WmsGlyph.ASSEMBLY, "Montaj", "Montaj emrinin sarf ve çıktıları"),
    )),
    HomeCategory("Kalite", Color(0xFF14B8A6), listOf(
        HomeTile(Screen.Quality, WmsGlyph.QUALITY, "Kalite Denetimi", "Kontrol sonuçlarını değerlendir"),
        HomeTile(Screen.QualityMgmt, WmsGlyph.QUALITY_MANAGEMENT, "MS Kalite", "Lot blokajlarını ve ölçümleri yönet"),
    )),
    HomeCategory("Sorgu", Color(0xFF9B59B6), listOf(
        HomeTile(Screen.ItemInquiry, WmsGlyph.ITEM_SEARCH, "Ürün Sorgu", "Ürünün raf, lot ve miktarını bul"),
        HomeTile(Screen.Labels, WmsGlyph.LABEL, "Etiket Çıkar", "Ürün etiketi · Raf etiketi · A4 belge"),
        HomeTile(Screen.BinInquiry, WmsGlyph.BIN_SEARCH, "Raf Sorgu", "Bir rafın mevcut içeriğini gör"),
        HomeTile(Screen.WhseEntries, WmsGlyph.ENTRIES, "Ambar Hareketleri", "Geçmiş stok hareketlerini incele"),
    )),
    // Yardım bu listede DEĞİL: ana sayfanın en altındaki HelpButton ile açılır.
    // Aynı ekrana hem kutu hem buton koymak menüyü gereksiz kalabalıklaştırıyordu.
    HomeCategory("Destek ve Ayarlar", Color(0xFF64748B), listOf(
        HomeTile(Screen.FieldSettings, WmsGlyph.FIELD_SETTINGS, "Alan Ayarları", "Kartlarda gösterilen bilgileri seç"),
        HomeTile(Screen.SelfTest, WmsGlyph.HEALTH, "Sistem Sağlığı", "Bağlantıları ve servisleri kontrol et"),
        HomeTile(Screen.Printers, WmsGlyph.PRINTER, "Yazıcılar", "Etiket ve belge yazıcısını seç"),
        HomeTile(Screen.TestCenter, WmsGlyph.TEST, "Test Merkezi", "Operasyon test sonuçlarını incele"),
        HomeTile(Screen.PostingTest, WmsGlyph.POSTING, "Kayıt Testi", "BC kayıt servislerini doğrula"),
        HomeTile(Screen.Connection, WmsGlyph.CONNECTION, "Bağlantı", "Hesap, ortam ve şirket ayarları"),
    )),
)

@Composable
private fun HomeScreen(
    connected: Boolean,
    flavor: String,
    onConnectionChanged: (Boolean) -> Unit,
    onNavigate: (Screen) -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    // ELOG multi-company: şirket değişince header + alt ekranlar tazelensin diye
    // basit bir sürüm sayacı. setCompany sonrası artırılır.
    var companyEpoch by remember { mutableStateOf(0) }
    var showSwitcher by remember { mutableStateOf(false) }
    // companyEpoch değişince company adını yeniden oku.
    val companyName = remember(companyEpoch) { BcApi.getCompanyName(context) }
    val companyBrand = remember(companyName, flavor) { resolveCompanyBrand(companyName, flavor) }
    val operatorName = remember(companyEpoch, connected) { BcApi.getOperatorDisplayName(context) }
    var accessible by remember(companyEpoch, connected) { mutableStateOf(BcApi.getAccessibleCompanies(context)) }
    var discovering by remember { mutableStateOf(false) }
    // ELOG: liste boşsa (login switcher eklenmeden yapılmış / AAD-only atlama)
    // bağlıyken bir kez erişilebilir şirketleri hesapla → switcher görünür olur.
    LaunchedEffect(connected, companyEpoch) {
        if (connected && accessible.isEmpty()) {
            BcApi.refreshAccessibleCompaniesIfEmpty(context)
            accessible = BcApi.getAccessibleCompanies(context)
        }
    }
    // Switcher açılınca listeyi tazele: kayıtlı liste eski olabilir (yeni şirket
    // eklenmiş ya da ilk keşif tek şirketle sonuçlanmış olabilir).
    LaunchedEffect(showSwitcher) {
        if (!showSwitcher || !connected) return@LaunchedEffect
        discovering = true
        runCatching { BcApi.rediscoverAccessibleCompanies(context) }
        accessible = BcApi.getAccessibleCompanies(context)
        discovering = false
    }
    // Production release menus stay unchanged. A debug BADE build in the explicit admin-test
    // session can expose the real BC posting harness without creating a second EMU-only APK.
    val visibleScreens = operatorHomeScreens(
        flavor,
        includeAdminTestTools = BuildConfig.DEBUG && BcApi.isAdminTestSession(context),
    )
    // Kitoko (22 Eki 2026): ana menüde LP QR'ı / SSCC okutulursa LP ekranında içerik kartı
    // açılır. Yalnız ana menü dinler; iş akışlarındaki LP okutmalarının anlamı değişmez.
    val lpCardAllowed = Screen.LicensePlates in visibleScreens && canOpenOperationalScreen(context, Screen.LicensePlates)
    com.dynops.bcwms.feature.LpScanListener(enabled = connected && lpCardAllowed && !showSwitcher) { ref ->
        com.dynops.bcwms.feature.LpCardNavigation.request(ref)
        onNavigate(Screen.LicensePlates)
    }
    // Terminal Ekran Tasarımcısı (BC): önce terminalin kendi yetki kuralları, sonra
    // BC yerleşimi yalnız gizler/sıralar/yeniden adlandırır. Yerleşim yoksa menü aynen kalır.
    val terminalLayout = com.dynops.bcwms.layout.TerminalLayoutRepository.current(context)
    LaunchedEffect(companyEpoch) {
        if (companyEpoch > 0) com.dynops.bcwms.layout.TerminalLayoutRepository.refresh(context, force = true)
    }
    val visibleCategories = HomeCategories.mapNotNull { category ->
        val allowed = kitokoCountTiles(category.tiles).filter { it.screen in visibleScreens && canOpenOperationalScreen(context, it.screen) }
        category.copy(tiles = applyTerminalLayout(allowed, terminalLayout))
            .takeIf { it.tiles.isNotEmpty() }
    }

    // Yatay ekranda (ve tablette) iki sütunluk dizilim ekranın yarısını boş
    // bırakıp menüyü uzun bir şeride çeviriyordu. Sütun sayısı ve kutu boyu
    // pencereye göre hesaplanıyor; alan daraldıkça portre düzenine döner.
    val cfg = LocalConfiguration.current
    // Yatayda kutuları genişletmek işe yaramıyor (kategoriler 2-3 kutuluk, sağ
    // taraf boş kalıyor). Bunun yerine KATEGORİLER yan yana iki kolona diziliyor;
    // kutu düzeni her kolonda ikişerli kalıyor, dikey kaydırma yarıya iniyor.
    val homeColumns = 2
    val homeSideBySide = cfg.screenWidthDp >= 600
    val homeTileHeight = if (cfg.screenHeightDp < 420) 104.dp else 116.dp

    Column(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        HomeHeader(
            env = BcApi.getEnvironment(context),
            company = companyName,
            brand = companyBrand,
            operatorName = if (isBadeFamily(flavor)) "${TerminalSession.code(context)} · $operatorName" else operatorName,
            connected = connected,
            canSwitch = accessible.size > 1,
            onSwitchClick = { showSwitcher = true },
            onEnvironmentClick = if (flavor == "kitoko") ({ onNavigate(Screen.Connection) }) else null,
        )
        if (showSwitcher) {
            CompanySwitcherSheet(
                companies = accessible,
                currentId = BcApi.getCompanyId(context),
                loading = discovering,
                onDismiss = { showSwitcher = false },
                onSelect = { c ->
                    showSwitcher = false
                    onConnectionChanged(false)
                    scope.launch {
                        BcApi.setCompany(context, c.id, c.displayName)
                        val ok = BcApi.testConnection(context).ok
                        onConnectionChanged(ok)
                        if (ok) {
                            companyEpoch++
                        } else {
                            onNavigate(Screen.Connection)
                        }
                    }
                },
            )
        }
        Spacer(Modifier.height(16.dp))

        if (!connected) {
            NotConnectedCard()
            Spacer(Modifier.height(16.dp))
        }

        if (homeSideBySide) {
            val left = visibleCategories.filterIndexed { i, _ -> i % 2 == 0 }
            val right = visibleCategories.filterIndexed { i, _ -> i % 2 == 1 }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                listOf(left, right).forEach { column ->
                    Column(Modifier.weight(1f)) {
                        column.forEachIndexed { index, category ->
                            CategorySection(category, connected, onNavigate, homeColumns, homeTileHeight)
                            if (index != column.lastIndex) Spacer(Modifier.height(18.dp))
                        }
                    }
                }
            }
        } else {
            visibleCategories.forEachIndexed { index, category ->
                CategorySection(category, connected, onNavigate, homeColumns, homeTileHeight)
                if (index != visibleCategories.lastIndex) Spacer(Modifier.height(18.dp))
            }
        }
        Spacer(Modifier.height(22.dp))
        HelpButton(onClick = { onNavigate(Screen.Help) })
        Spacer(Modifier.height(8.dp))
    }
}

@Composable
private fun HomeHeader(
    env: String,
    company: String,
    brand: CompanyBrand,
    operatorName: String,
    connected: Boolean,
    canSwitch: Boolean = false,
    onSwitchClick: () -> Unit = {},
    onEnvironmentClick: (() -> Unit)? = null,
) {
    val status = bcwmsStatus()
    val statusColor = if (connected) status.success else Color(0xFFFF7A7A)
    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(
                Brush.linearGradient(
                    listOf(brand.primary, brand.secondary)
                )
            )
            .padding(14.dp)
    ) {
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CompanyLogo(brand = brand, height = 26.dp)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(
                        if (operatorName.isBlank()) "Hoş geldiniz" else operatorName,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        color = Color.White
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = if (canSwitch) Modifier.clip(RoundedCornerShape(6.dp)).clickable { onSwitchClick() }.padding(vertical = 2.dp) else Modifier,
                    ) {
                        Text(
                            company.ifBlank { brand.shortName },
                            style = MaterialTheme.typography.bodySmall,
                            color = Color.White.copy(alpha = 0.82f),
                            maxLines = 1
                        )
                        if (canSwitch) {
                            Spacer(Modifier.width(4.dp))
                            Text("▾", fontSize = 13.sp, color = Color.White)
                        }
                    }
                }
            }
            Spacer(Modifier.height(11.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Surface(
                    shape = RoundedCornerShape(50),
                    color = Color.White.copy(alpha = 0.16f)
                ) {
                    Row(
                        Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(Modifier.size(8.dp).clip(CircleShape).background(statusColor))
                        Spacer(Modifier.width(6.dp))
                        Text(
                            if (connected) "Bağlı" else "Bağlı değil",
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White
                        )
                    }
                }
                // "Şirket Değiştir" bağlıyken HER ZAMAN görünür. Eskiden yalnız
                // birden çok erişilebilir şirket kayıtlıysa çıkıyordu; liste eski
                // ya da eksik olduğunda buton hiç görünmüyor, operatör şirket
                // değiştiremiyordu. Artık tek şirkette de açılıyor — sayfa
                // erişilebilir şirketleri yeniden keşfedip listeliyor.
                if (connected && onEnvironmentClick == null) {
                    Spacer(Modifier.width(8.dp))
                    Surface(
                        shape = RoundedCornerShape(50),
                        color = Color.White.copy(alpha = 0.26f),
                        modifier = Modifier.clip(RoundedCornerShape(50)).clickable { onSwitchClick() },
                    ) {
                        Text(
                            "Şirket Değiştir",
                            Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.Bold,
                            color = Color.White
                        )
                    }
                }
            }
            Text(
                "Ortam: $env",
                modifier = Modifier.padding(top = 7.dp),
                style = MaterialTheme.typography.labelSmall,
                color = Color.White.copy(alpha = 0.62f),
            )
            if (onEnvironmentClick != null) {
                Spacer(Modifier.height(10.dp))
                OutlinedButton(
                    onClick = onEnvironmentClick,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = Color.White),
                    border = androidx.compose.foundation.BorderStroke(1.dp, Color.White.copy(alpha = 0.5f)),
                ) { Text("Ortam / şirket değiştir", fontWeight = FontWeight.Bold) }
            }
        }
    }
}

/**
 * Yardım girişi ana sayfanın EN ALTINDA sade bir buton. Eskiden banner'ın hemen
 * altında büyük bir karttı; her açılışta modüllerin önüne geçiyordu. Operatör
 * modüllere bakar, yardıma ihtiyaç duyarsa aşağı iner.
 */
@Composable
private fun HelpButton(
    onClick: () -> Unit,
) {
    FilledTonalButton(
        onClick = onClick,
        shape = RoundedCornerShape(14.dp),
        modifier = Modifier.fillMaxWidth().height(52.dp),
    ) {
        WmsIcon(WmsGlyph.HELP, MaterialTheme.colorScheme.primary, Modifier.size(20.dp))
        Spacer(Modifier.width(9.dp))
        Text("Terminali Nasıl Kullanırım?", fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun NotConnectedCard() {
    val warn = bcwmsStatus().warning
    Card(
        colors = CardDefaults.cardColors(containerColor = warn.copy(alpha = 0.12f)),
        shape = RoundedCornerShape(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            WmsIcon(WmsGlyph.WARNING, warn, Modifier.size(23.dp))
            Spacer(Modifier.width(10.dp))
            Text(
                "Henüz bağlanmadınız. Bağlantı ekranından giriş yapın.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurface
            )
        }
    }
}

/**
 * ELOG: aynı ortamdaki farklı BC şirketleri (BADE / BS / ...) arasında login
 * yapmadan geçiş. Yalnız operatörün erişebildiği şirketler listelenir. Seçim
 * BcApi.setCompany'yi çağırır; sonraki tüm API çağrıları yeni şirkete gider.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CompanySwitcherSheet(
    companies: List<BcApi.Company>,
    currentId: String,
    loading: Boolean = false,
    onDismiss: () -> Unit,
    onSelect: (BcApi.Company) -> Unit,
) {
    com.dynops.bcwms.ui.SheetScaffold(onDismiss = onDismiss) {
        Text("Şirket Seç", fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text(
            "Erişebildiğiniz şirketler. Seçince tüm belgeler o şirketten gelir.",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(12.dp))
        if (loading) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
                CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                Spacer(Modifier.width(10.dp))
                Text("Şirketler kontrol ediliyor...", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        companies.forEach { c ->
            val selected = c.id.equals(currentId, ignoreCase = true)
            val brand = resolveCompanyBrand(c.displayName, BuildConfig.FLAVOR)
            Card(
                onClick = { onSelect(c) },
                enabled = !selected && !loading,
                modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                colors = CardDefaults.cardColors(
                    containerColor = if (selected) MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)
                    else MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.4f),
                ),
                shape = RoundedCornerShape(12.dp),
            ) {
                Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                    CompanyLogo(brand = brand, height = 22.dp)
                    Spacer(Modifier.width(10.dp))
                    Text(c.displayName, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f), maxLines = 2)
                    if (selected) Text("● Aktif", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                }
            }
        }
        // Tek şirket varsa operatöre nedenini söyle — buton çalışmıyor sanmasın.
        if (!loading && companies.size <= 1) {
            Spacer(Modifier.height(10.dp))
            Text(
                "Bu ortamda erişebildiğiniz başka şirket bulunamadı. Şirketin WMS eklentisi " +
                    "kurulu ve sizin o şirkette WMS kullanıcınız olmalı.",
                fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        // Vazgeçme yolu yalnız donanım geri tuşuydu; yanlışlıkla satıra dokunan
        // operatör şirketi değiştiriyordu (UAT gen-04).
        Spacer(Modifier.height(12.dp))
        OutlinedButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth()) {
            Text("Vazgeç — şirketi değiştirme")
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun CategorySection(
    category: HomeCategory,
    connected: Boolean,
    onNavigate: (Screen) -> Unit,
    columns: Int = 2,
    tileHeight: Dp = 116.dp,
) {
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(width = 4.dp, height = 18.dp).clip(RoundedCornerShape(3.dp)).background(category.accent))
            Spacer(Modifier.width(9.dp))
            Text(
                category.title.uppercase(),
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Spacer(Modifier.height(10.dp))
        val rows = category.tiles.chunked(columns)
        rows.forEachIndexed { index, rowTiles ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                rowTiles.forEach { tile ->
                    HomeTileCard(
                        tile = tile,
                        accent = category.accent,
                        enabled = isHomeTileEnabled(tile.screen, connected),
                        modifier = Modifier.weight(1f),
                        tileHeight = tileHeight,
                        onNavigate = onNavigate,
                    )
                }
                // Son satır eksikse kalan sütunlar boş bırakılır ki kutular
                // satır boyunca gerilmesin.
                repeat(columns - rowTiles.size) { Spacer(Modifier.weight(1f)) }
            }
            if (index != rows.lastIndex) Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun HomeTileCard(
    tile: HomeTile,
    accent: Color,
    enabled: Boolean,
    modifier: Modifier,
    onNavigate: (Screen) -> Unit,
    tileHeight: Dp = 116.dp,
) {
    Card(
        onClick = { onNavigate(tile.screen) },
        enabled = enabled,
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp, pressedElevation = 6.dp),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.32f)),
        modifier = modifier.height(tileHeight).alpha(if (enabled) 1f else 0.42f)
    ) {
        Column(
            Modifier.fillMaxSize().padding(12.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            WmsIconBadge(tile.glyph, accent, size = 52.dp, iconSize = 29.dp)
            Spacer(Modifier.height(9.dp))
            Text(
                tile.label,
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurface,
                textAlign = TextAlign.Center,
                maxLines = 2
            )
        }
    }
}

@Composable
private fun TestCenterScreen() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }

    fun load() {
        scope.launch {
            loading = true; status = "Test Run'lar yükleniyor..."
            val r = BcApi.getWithStandardFallback(context, "testRuns?\$top=20&\$select=runNo,status,totalCases,passed,failed,passRate,durationSec")
            loading = false
            if (r.ok) {
                rows = BcApi.parseValueArray(r.body)
                status = if (rows.isEmpty()) "BOŞ: Test run bulunamadı (HTTP ${r.httpCode})." else "TAMAM: ${rows.size} Test Run (HTTP ${r.httpCode})."
            } else status = "BOŞ: Test Center servisi yanıt vermedi (HTTP ${r.httpCode})."
        }
    }
    LaunchedEffect(Unit) { load() }

    Column(Modifier.fillMaxSize().padding(12.dp)) {
        Button(onClick = { load() }, enabled = !loading) { WmsRefreshLabel(loading) }
        Spacer(Modifier.height(4.dp))
        Text(status, fontSize = 12.sp, color = Color.Gray)
        Spacer(Modifier.height(8.dp))
        LazyColumn(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items(rows) { run ->
                val passRate = run.optInt("passRate")
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(run.optString("runNo"), fontWeight = FontWeight.Bold)
                            Text(
                                "%$passRate",
                                color = if (passRate >= 100) Color(0xFF2E7D32) else Color(0xFFEF6C00),
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Text("Durum: ${com.dynops.bcwms.feature.bcStatusLabelTr(run.optString("status"))}", fontSize = 12.sp)
                        Text(
                            "Geçen: ${run.optInt("passed")}/${run.optInt("totalCases")} · Kalan: ${run.optInt("failed")} · ${run.optDouble("durationSec")}s",
                            fontSize = 12.sp, color = Color.Gray
                        )
                    }
                }
            }
            if (rows.isEmpty() && !loading) {
                item { EmptyState("TR-000001..TR-000004 test run kayıtları bulunamadı.") }
            }
        }
    }
}

private fun firstValue(obj: JSONObject, vararg keys: String): String {
    for (key in keys) {
        val value = obj.optString(key)
        if (value.isNotBlank() && value != "null") return value
    }
    return "-"
}

@Composable
private fun EmptyState(message: String) {
    Card(
        Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = Color(0xFFF5F5F5))
    ) {
        Text(message, Modifier.padding(16.dp), fontSize = 13.sp, color = Color(0xFF616161))
    }
}
