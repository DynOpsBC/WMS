# Servis müşteri portalı — ağ geçidi (örnek)

Müşteri, kendisine verilen bağlantıyı açar; servis kayıtlarının durumunu görür ve yeni servis talebi açar.
Business Central tarafı BCWMSApp 1.14.0.16 ile gelir. Bu klasördeki ağ geçidi **örnek bir uygulamadır:
internete açık hiçbir yere kurulmadı**, yalnız yerelde Ayıkband Sandbox1611'e karşı denendi.

## Nasıl çalışır

```
Müşteri tarayıcısı ──► ağ geçidi (server.mjs) ──► Business Central API (servis hesabı)
   /p/<token>             BC adresi ve belirteci        serviceSetups(<id>)/Microsoft.NAV.portal*
                          yalnız burada durur
```

- Bağlantıdaki `<token>` müşteriye özel gizli anahtardır (GUID). Business Central her çağrıda token'ın
  hangi müşteriye ait olduğuna bakar ve yalnız o müşterinin kayıtlarını döndürür.
- Bilinmeyen token, kapatılmış bağlantı ve kapalı portal aynı yanıtı verir ("Portal bağlantısı geçersiz
  veya kapatılmış…"); deneme yanılmayla bilgi edinilemez.
- Müşteri sayfasında betik (JavaScript) yoktur; form doğrudan ağ geçidine gönderilir.

## Business Central'da hazırlık

1. **Servis Terminali Kurulumu** → *Müşteri Portalı* → **Müşteri Portalını Kullan** açılır.
   *Portal Adresi* alanına ağ geçidinin adresi yazılır (ör. `https://servis.firma.com`); bu alan yalnız
   bağlantının tamamını göstermek içindir.
2. **Servis Portalı Erişimi** sayfasında müşteri satırı eklenir; bağlantı kendiliğinden oluşur.
   - **Bağlantıyı Göster**: müşteriye gönderilecek adres.
   - **Aktif** kapatılırsa bağlantı o anda çalışmaz olur.
   - **Bağlantıyı Yenile**: yeni token üretir, eski bağlantı geçersiz kalır.
3. Müşterinin açtığı talep, **Orta** öncelikli normal bir servis siparişidir. Servis Günlüğü'nde
   "Müşteri Portalı Talebi" olarak görünür; tercih edilen tarih, ilgili kişi ve telefon günlükte ve
   siparişin yorumlarında durur. SLA kullanılıyorsa orta öncelik yanıt süresi uygulanır.

## Ağ geçidini çalıştırma (yerel deneme)

Node 18 veya üstü yeterlidir; paket kurulmaz.

```bash
export BC_BASE='https://api.businesscentral.dynamics.com/v2.0/<tenant>/<ortam>/api/dynops/warehouse/v2.0/companies(<şirket id>)/'
export BC_TOKEN='<Business Central erişim belirteci>'
export SETUP_ID='<serviceSetups kaydının id değeri>'
export PORT=8787            # isteğe bağlı
node docs/service/portal/server.mjs
```

Tarayıcıda: `http://localhost:8787/p/<token>`

| Uç | Ne yapar |
|---|---|
| `GET /p/<token>` | Müşteri sayfası: servis kayıtları + "Yeni servis talebi" formu |
| `GET /api/<token>/orders` | `{"customerName":"","orders":[{"no","description","status","orderDate","responseDate","technician","equipment"}]}` (son 20 kayıt) |
| `GET /api/<token>/items` | `[{"no","description","serialNo"}]` (müşterinin servis maddeleri) |
| `POST /api/<token>/requests` | Gövde: `{"serviceItemNo","description","preferredDate","contactName","phoneNo"}` → `{"no":"SS000040"}` |

`SETUP_ID` için: `GET {BC_BASE}serviceSetups` çağrısındaki `id` değeri.

## Canlıya almak için gerekenler (yapılmadı)

Bu örnek, elle verilen bir erişim belirteciyle çalışır; belirteç yaklaşık bir saatte dolar. Gerçek kullanımda:

1. **Azure uygulama kaydı (Microsoft Entra ID)** — Business Central API izni (`API.ReadWrite.All`,
   uygulama izni) ve istemci gizli anahtarı. Ağ geçidi belirteci *client credentials* akışıyla kendisi
   alıp yenilemelidir (bu örnekte yok).
2. **Servis hesabı** — Business Central'da *Microsoft Entra Uygulamaları* sayfasında uygulama
   tanımlanır ve yalnız gereken izinler verilir: `DOPSWHS SERVICE` izin kümesi (portal eylemleri
   `serviceSetups` API sayfası üzerinden çalışır). Kişisel kullanıcı hesabı kullanılmaz.
3. **Barındırma** — HTTPS zorunlu (token adres satırındadır). Azure App Service / Container Apps veya
   benzeri; `BC_*` değerleri ortam ayarı / gizli kasa olarak verilir, kaynak koduna yazılmaz.
4. **Koruma** — örnekteki istek sınırı (adres başına dakikada 60) tek süreç içindir; birden çok kopya
   çalışacaksa ön tarafta bir sınırlandırıcı (WAF, API Management) kullanılmalıdır. Business Central
   ayrıca müşteri başına günde en çok 20 talep kabul eder.
5. **KVKK** — sayfada müşteri adı, servis kayıtları ve teknisyen adı görünür. Bağlantı yalnız ilgili
   müşteriye gönderilmeli; çalışan değişikliğinde **Bağlantıyı Yenile** kullanılmalıdır.

## Denendi / denenmedi

- Denendi (26 Kas 2026, Sandbox1611, yerel): sayfa servis kayıtlarını gösterdi; JSON ve form ile talep
  açıldı; geçersiz ve biçimsiz token aynı hata sayfasını verdi; geçmiş tarihli talep reddedildi.
- Denenmedi: internete açık barındırma, Entra uygulamasıyla belirteç yenileme, yük altında davranış.
