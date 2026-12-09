# Servis modülü — Codex devir notu (Ayıkband)

Son güncelleme: 20 Kas 2026. Bu not, servis modülünde çalışmaya başlayacak bir geliştiricinin (Codex) konuya hâkim olması için yazıldı. Ayrıntılı tasarım ve sürüm geçmişi: `docs/service/service-terminal-spec.md` (önce onu oku; bu not özet + güncel kararlar + tuzaklar).

## 1. Ne bu iş

Ayıkband (konveyör bandı servisi) saha teknisyenleri servis işlerini el terminalinden yürütür; ofis aynı işleri Business Central'da izler, servisi kaydeder ve faturalar.

- **BC standart Servis Yönetimi tabloları kullanılır:** Service Header, Service Item Line, Service Line, Service Order Allocation, Service Comment Line, Document Attachment.
- **Kendi iş emri tablosu YOK.** Eski `origin/feature/service-management-module` dalındaki özel tablolu deneme bu işin temeli değildir; ona dokunma.
- Terminal: BCWMS Android uygulamasının **Servis** modülü (`dynops` flavor, çok kiracılı giriş). Ayıkband'a özel flavor ya da güncelleme kanalı yok.

## 2. Kod ve sürüm

| | |
|---|---|
| Repo / worktree | `WMS-main`, dal **`feat/service-terminal`** (main/BASE üstü, origin'e push edildi) |
| BC uzantısı | BCWMSApp **1.14.0.9** (`al/app.json`) |
| Terminal | **1.14.115** (`android/app/build.gradle.kts`, versionCode 200115) |
| Son commit | `f4330e0` — işçilik süresi yalnız İşi Bitir'de |
| AL nesne aralığı | 72100–72199 (servis); tüm müşteri dallarında boş |

**BC tarafı (`al/src/Service/`):**
- `ServiceTerminalMgt.Codeunit.al`: bütün iş kuralları (başla, beklet, bitir, parça, işçilik, not, ek, sevkiyat kaydı). API sayfaları yalnız buna delege eder.
- `ServiceOrdersAPI.Page.al`: `dynops/warehouse/v2.0/serviceOrders` + eylemler: `startWork`, `setRepairStatus`, `finishWork`, `addLabor`, `addPart`, `deleteLine`, `addComment`, `addAttachment`, `postShipment`; geriye uyum için `assignTechnician` (kullanılmıyor).
- Katalog API'leri: `Svc*API.Page.al` (müşteriler, servis maddeleri, arıza alanı/belirti/arıza/çözüm kodları, iş türleri, bekletme nedenleri, teknisyenler, satış siparişleri, ekler, günlük).
- `ServiceBoard.Page.al` (72120) + `ServiceBoard.ControlAddIn.al` + `ServiceBoardData.Codeunit.al`: ofis panosu (List tipi sayfa = tam genişlik).
- `ServiceSummary.Page.al` (72126) + control add-in: yazdırılabilir Servis Özeti (satış siparişine istinaden).
- `ServiceLog*` (tablo 72103, sayfa 72125): Servis Günlüğü (terminal ve BC'de girilen metinler).
- `ServiceSetup.*` (72100), `ServiceTechnician.Table.al` + `ServiceTechnicians.Page.al` (72101): kullanıcı → kaynak eşlemesi.
- `ServiceSalesOrder.TableExt.al`: Service Header alanı 72101 `DOPSWHS Sales Order No.` (satış siparişi bağlantısı).
- `ServiceRoleCenterLinks.PageExt.al`, `ServiceAppArea.*`: rol merkezlerinde "Servis" menüsü (özel uygulama alanı `DOPSWHSService`).
- Türkçe başlıklar: `al/translations/DOPSWHS.tr-TR.xlf`.

**Terminal tarafı (`android/app/src/main/java/com/dynops/bcwms/feature/`):**
- `ServiceModule.kt`: liste (Açık işler / Kayıt bekleyen), iş kartı, + Yeni Servis, bütün pencereler.
- `ServiceWorkflow.kt`: saf yardımcılar (adım hesabı, süre yuvarlama, kalan süre, metin biçimleri) — birim testleri buna yazılır.

## 3. Akış (teknisyen → ofis)

1. **Servis** tuşu → liste: bütün açık servis siparişleri (öncelik → yanıt tarihi → en yeni). **Atama yok**: herkes her işi görür.
2. İşe dokun → **iş kartı**: müşteri, servis maddesi, yanıt zamanı, adres/telefon (yalnız yazı), adım göstergesi **Başla → Bitir → Kaydet**, tek büyük düğme, küçük işlem düğmeleri, altta Notlar.
3. **İşe Başla** (`startWork`): servis maddesi "İşlemde", başlama zamanı + teknisyen standart tahsise yazılır.
4. Çalışırken: **Parça** (`addPart`, Service Line tip Madde; stok düşmesi Kaydet'te), **Not** (`addComment` + Servis Günlüğü), **Fotoğraf** (`addAttachment`), gerekirse **Beklet** (`setRepairStatus`; yalnız *Waiting for Customer* / *Spare Part Ordered*).
5. **İşi Bitir** (`finishWork`): üç dokunmatik soru (alan / belirti / çözüm) + **işçilik süresi**. Süre önerisi = başlangıçtan beri geçen süre − bu teknisyenin daha önce girdiği süre. Arıza kodunu BC belirler (alan+belirti için tek kod varsa o, yoksa GENEL). Maddeyi herkes için bitirir.
6. **İmza** (`addAttachment`, `IMZA-` dosya adı), sonra **Servisi Kaydet** (`postShipment`): servis sevkiyatı oluşur, parçalar stoktan düşer, iş listeden çıkar.
7. Ofis (BC): pano sütunları **Bekliyor → Sahada → Beklemede → Tamamlandı**; Servis Siparişi kartı; Servis Özeti; Servis Günlüğü; Kayıtlı Servis Sevkiyatları; fatura standart BC.

Düğme kuralları (terminal): Parça ve Beklet iş **bitirilene** kadar; Not, Fotoğraf, İmza iş **kaydedilene** kadar. İşçilik ayrı düğme olarak YOK (20 Kas 2026 kararı).

## 4. Kullanıcı kararları (değiştirmeden önce sor)

- **Teknisyene atama kaldırıldı** (17 Kas): İşlerim, Tüm İşler, Teknisyen Ata, Bana ata, pano atama penceresi yok. Yeniden önerme.
- **İşçilik süresi en son, yalnız İşi Bitir'de** (20 Kas): ayrı İşçilik düğmesi iki kez süre girilmesine yol açıyordu.
- İş kartı **sade** olacak: tek iş kartı + adım göstergesi + tek büyük düğme; kod/etiket kalabalığından kaçın. Yol tarifi ve Ara düğmeleri kaldırıldı.
- Terminal açılışta otomatik Servis'e atlamaz; kutu adı "Servis". Servis diğer WMS ekranlarıyla birlikte görünür (Sandbox1611'de "Depo Modüllerini Gizle" kapalı).
- Kullanıcıya giden kılavuz basit ama açıklayıcı: her bölüm "ne zaman · adımlar · ekranlar · sonuç"; kırmızı numara = bas/yaz, mavi = bilgi.

## 5. Ortamlar

| Ortam | Kullanım |
|---|---|
| Tenant `cc7577dd-6e31-4933-980d-357fb34c2488`, giriş admin@ayik.com.tr | Ayıkband, BC 29 |
| **Production** | CANLI — **DOKUNMA**. BCWMS kurulu değil. Kurulum yalnız kullanıcı onayıyla. |
| ProdYedek, SB1707 | kullanılmıyor |
| **Sandbox1611** | test. Şirket "AYIK BAND 2022" (id `e46f0f93-d043-f111-a820-7ced8d57ddc4`). BCWMS 1.14.0.9 + "DynOps Sandbox Service Seed" yüklü. |

Sandbox demo verisi: `docs/service/sandbox-seed` (yalnız sandbox; `runSeed`, `resetSeed`, `addDemoOrder`). Kılavuz hikâyesi için satış siparişi STS0003467 (TÜPRAŞ) ve SS000011–SS000023 test siparişleri var.

## 6. Derleme ve test

- AL (macOS): `dotnet <al-ext>/bin/alc.dll /project:al /packagecachepath:al/.alpackages /out:<dosya>.app` — 0 hata bekle.
- Android: `JAVA_HOME=/opt/homebrew/opt/openjdk@17 ANDROID_HOME=$HOME/Library/Android/sdk ./gradlew :app:testDynopsDebugUnitTest :app:assembleDynopsDebug --max-workers=2 --no-daemon` (son: 374 test, 0 hata).
- Emülatör: AVD `Element4_Kitoko`, paket `com.dynops.bcwms.debug`. Bağlantı ekranında ortam Sandbox1611 + "Yönetici olarak devam et".
- Test APK teslim yeri: `~/Desktop/Ayikband-Servis/Ayikband-Servis-Terminal-1.14.115-test.apk`.
- Test başarısı yalnız çalıştırılan kontrolden alınır; derleme ≠ sandbox uçtan uca ≠ fiziksel cihaz. Kaydet (postShipment) sandbox'ta gerçek sevkiyat ve stok hareketi oluşturur.

## 7. Tuzaklar

- **Seri çakışması:** AYIK BAND 2022'de 2022'den SO000001–5 servis siparişleri var; sandbox'ta SRV-SIP/MAD/SEV/FAT serileri kullanılıyor.
- **Fault Reporting Level** None iken arıza alanı eklenemez; varsayılanlar IRIS düzeyine çeker.
- BC online AL `Time()` UTC döner → `Type Helper.GetCurrentDateTimeInUserTimeZone` kullan.
- **xlf tuzağı:** `<trans-unit>`'ler `<body><group id="body">` altında olmalı; yoksa BC çeviri dosyasının tamamını yok sayar.
- Rol merkezleri trigger kabul etmez; menü görünürlüğü özel uygulama alanıyla (`DOPSWHSService`) yönetilir.
- Pano Card/Worksheet tipinde dar açılıyor; List tipi tam genişlik.
- Müşteri araması yalnız ad/no/şehirde arar ("tupras" bulmaz, "petrol" bulur).

## 8. Açık konular

- Fiziksel el terminali, yalnız `DOPSWHS SERVICE` izinli (SUPER olmayan) teknisyen kullanıcısı, faturalama ve canlı kurulum denenmedi.
- Kılavuz (`~/Desktop/Ayikband-Servis/Ayikband-Servis-Kilavuzu.*`) hâlâ İşçilik düğmesini anlatıyor; 1.14.115 ekranlarıyla güncellenmeli.
- Servis Özeti'nde dahili notlar görünüyor; müşteriye giden çıktıda gizlenmesi değerlendirilmeli.
- Servis Teknisyenleri ekran görüntüsünde eski "Servis Yöneticisi" sütunu duruyor (kılavuz).
