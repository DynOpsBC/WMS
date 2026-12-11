package com.dynops.bcwms

/**
 * Kitoko (19 Eki 2026) BADE hattının kopyasıdır: BADE'nin terminal oturumu,
 * palet/LP iş akışları ve güncelleme davranışı Kitoko'da da geçerlidir.
 * Marka/logo ve kiracı ayarları flavor'a özel kalır (CompanyBrand, build.gradle).
 */
fun isBadeFamily(flavor: String = BuildConfig.FLAVOR): Boolean =
    flavor.equals("bade", ignoreCase = true) || flavor.equals("kitoko", ignoreCase = true)

/**
 * Müşteriye göre açılan özellikler (3 Ara 2026, Element 4 ↔ DKC birleştirmesi).
 * DKC'den taşınan kod flavor adına bakmaz, özelliği sorar: emu (DKC) hepsini
 * kullanır, Kitoko/Element 4 yalnız seçilenleri, BADE ve DynamicsOps hiçbirini.
 * Yeni bir DKC özelliği taşınırken buraya bir satır eklenir.
 */
enum class TenantFeature {
    /** "Üretim Çıktısı" ekranı: emir listesi, çıktı bildirimi, üretim etiketi, çıktıyı LP'ye koyma. */
    ProductionOutput,

    /** Üretim çıktısı kutularını palete koyma. Element 4'te karar verilmedi: kapalı. */
    OutputBoxPallet,

    /** DKC'nin parçalı toplaması: tek kuyruk, satıra miktar girilir, girilen kadar kaydedilir. */
    PartialPick,

    /** Mal kabul DKC'deki gibi: liste hep tümü, sahiplik kilidi yok, kayıttan sonra ürün etiketi, A4 belge. */
    DkcReceiving,

    /** Yerleştirme DKC'deki gibi: belge kartında ürün adları, Palet Yerleştir. */
    DkcPutAway,
}

fun hasFeature(feature: TenantFeature, flavor: String = BuildConfig.FLAVOR): Boolean = when {
    flavor.equals("emu", ignoreCase = true) -> true
    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; çıktı ShopFloor'dan girilir.
    // Ekran koddan silinmedi; yeniden açmak için ProductionOutput -> true yeterli.
    flavor.equals("kitoko", ignoreCase = true) -> when (feature) {
        TenantFeature.ProductionOutput -> false
        TenantFeature.OutputBoxPallet -> false
        // 11 Ara 2026, kullanıcı kararı: toplama DKC ile aynı.
        TenantFeature.PartialPick -> true
        // 11 Ara 2026, kullanıcı kararı: mal kabul ve yerleştirme de DKC'nin son sürümü gibi.
        TenantFeature.DkcReceiving -> true
        TenantFeature.DkcPutAway -> true
    }
    else -> false
}

/** Ana menüde "Paketleme" kutusu. Element 4'te kullanılmıyor (11 Ara 2026, kullanıcı kararı). */
fun showsPackingTile(flavor: String = BuildConfig.FLAVOR): Boolean = !flavor.equals("kitoko", ignoreCase = true)
