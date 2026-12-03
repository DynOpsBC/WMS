page 72061 "DOPSWHS Setup"
{
    Caption = 'Advanced WMS Setup';
    PageType = Card;
    SourceTable = "DOPSWHS Setup";
    ApplicationArea = All;
    UsageCategory = Administration;
    InsertAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            group(General)
            {
                field("Installed Edition"; Rec."Installed Edition")
                {
                    ApplicationArea = All;
                    Editable = false;
                    ToolTip = 'Bu ortama kurulu BCWMS müşteri sürümü (BASE / BADE / EMU). Paket yüklerken bu değerle eşleşmeyen sürüm reddedilir.';
                }
                field("Allow Edition Change"; Rec."Allow Edition Change")
                {
                    ApplicationArea = All;
                    ToolTip = 'Bilinçli olarak başka bir müşteri sürümüne geçilecekse (yanlış paket yüklenmiş ortamı düzeltmek gibi) yükseltmeden önce işaretleyin. Yükseltme tamamlanınca kendiliğinden kapanır.';
                }
                field("LP No. Series"; Rec."LP No. Series")
                {
                    ApplicationArea = All;
                }
                field("SSCC No. Series"; Rec."SSCC No. Series")
                {
                    ApplicationArea = All;
                }
                field("GS1 Company Prefix"; Rec."GS1 Company Prefix")
                {
                    ApplicationArea = All;
                }
                field("Default Location Code"; Rec."Default Location Code")
                {
                    ApplicationArea = All;
                }
                field("Print Channel"; Rec."Print Channel")
                {
                    ApplicationArea = All;
                }
                field("PrintNode API Key Set"; Rec."PrintNode API Key Set")
                {
                    ApplicationArea = All;
                }
                field("Print Relay URL"; Rec."Print Relay URL")
                {
                    ApplicationArea = All;
                }
                field("Print Token TTL Hours"; Rec."Print Token TTL Hours")
                {
                    ApplicationArea = All;
                }
                field("Max LP Nesting Depth"; Rec."Max LP Nesting Depth")
                {
                    ApplicationArea = All;
                }
                field("Webhook Endpoint"; Rec."Webhook Endpoint")
                {
                    ApplicationArea = All;
                }
                field("Show SO Shipment Mobile"; Rec."Show SO Shipment Mobile")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açık: el terminalinde "Sales Order" sevkiyat sekmesi gösterilir. Kapalı: sadece Warehouse Shipment belgeleri gösterilir.';
                }
                field("Lot No. Series"; Rec."Lot No. Series")
                {
                    ApplicationArea = All;
                    ToolTip = 'Ayarlanırsa, mal kabulde lot boş bırakılınca otomatik lot numarası üretilir. Boş = elle giriş.';
                }
                field("Serial No. Series"; Rec."Serial No. Series")
                {
                    ApplicationArea = All;
                    ToolTip = 'Ayarlanırsa, mal kabulde seri boş bırakılınca otomatik seri numarası üretilir. Boş = elle giriş.';
                }
                field("Prod. LP Sync Location"; Rec."Prod. LP Sync Location")
                {
                    ApplicationArea = All;
                    Caption = 'LP düzeltme lokasyonu';
                    ToolTip = 'LP düzeltme gözlerinin bulunduğu lokasyon (örnek: MERKEZDEPO). "Seçili LP''lerin Stoğunu LP Gözüne Taşı" yalnız bu lokasyondaki LP''leri işler. Boş bırakılırsa hiçbir LP işlenmez.';
                }
                field("Prod. LP Sync Bin Filter"; Rec."Prod. LP Sync Bin Filter")
                {
                    ApplicationArea = All;
                    Caption = 'LP düzeltme gözleri';
                    ToolTip = 'Düzeltilecek LP''lerin gözü (filtre; örnek: A.URETIM). "Seçili LP''lerin Stoğunu LP Gözüne Taşı" yalnız gözü bu filtreye uyan LP''leri işler. Boş bırakılırsa hiçbir LP işlenmez.';
                }
                field("Count Relocates Found Stock"; Rec."Count Relocates Found Stock")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açık: sayımda bir rafta BC''nin bilmediği (fazla) ürün bulunursa kayıt sırasında stok taşınır: önce aynı sayımda eksik sayılan raftan (sistem bu rafı da saydırır; orada yoksa eksi+artı yerine tek raf taşıması olur), sonra sayım dışındaki raflardan. Yalnız LP''siz serbest stok taşınır; kalan fark artı düzeltme olur. Kapalı (varsayılan): eksik raf eksi, bulunan raf artı düzeltme olur.';
                }
                field("Terminal Count Posting"; Rec."Terminal Count Posting")
                {
                    ApplicationArea = All;
                    ToolTip = 'Kapalı (varsayılan): sayım belgeleri stoklara yalnız Business Central''den işlenir (Sayım Belgesi → Post); el terminalindeki "Onayla ve Stoklara İşle" reddedilir. Açık: terminal kullanıcısı da sayımı onaylayıp stoklara işleyebilir.';
                }
                field("Output Times Required"; Rec."Output Times Required")
                {
                    ApplicationArea = All;
                    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; alan/düğme gizli. Veri ve API yerinde durur.
                    Visible = false;
                    ToolTip = 'Açıksa üretim çıktısı başlangıç saati, bitiş saati ve (rotalı emirde) çalışma süresi girilmeden kaydedilmez; alanlar boş gelir. Çıktı günlüğü, terminal ve ShopFloor dahil bütün kayıt yolları için geçerlidir. Otomatik (geri/ileri) çıktı, iptal kayıtları ve fason operasyon hariçtir.';
                }
                field("Terminal Send Required"; Rec."Terminal Send Required")
                {
                    ApplicationArea = All;
                    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; alan/düğme gizli. Veri ve API yerinde durur.
                    Visible = false;
                    ToolTip = 'Açıksa terminalin Üretim Çıktısı ekranında yalnız "Terminale Gönder" ile gönderilen serbest bırakılmış emirler listelenir; gönderilmeyen emre terminalden çıktı kaydedilmez. Açmadan önce devam eden emirleri gönderin. Toplama ve ShopFloor etkilenmez.', Locked = true;
                }
                field("Auto Consume On Output"; Rec."Auto Consume On Output")
                {
                    ApplicationArea = All;
                    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; alan/düğme gizli. Veri ve API yerinde durur.
                    Visible = false;
                    ToolTip = 'Açıksa terminalin Üretim Çıktısı ekranından kaydedilen her çıktıda, ileri tüketilmeyen bileşenler çıktı oranında aynı işlemde tüketilir; toplama zorunlu lokasyonda toplanmamış bileşen varsa çıktı da kaydedilmez. Kapalı (varsayılan): çıktı tek başına kaydedilir, tüketim bugünkü yoldan (terminal Üretim ekranı, ShopFloor ya da BC) yapılır.', Locked = true;
                }
                field("Activity Log Enabled"; Rec."Activity Log Enabled")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açıksa deftere işlenen her depo, stok ve LP hareketi ile terminal işlemleri "WMS İşlem Günlüğü"ne yazılır; günlük kayıtları değiştirilemez ve silinemez. Kapalı (varsayılan): günlük tutulmaz.', Locked = true;
                }
                field("LP Reconcile Rules"; Rec."LP Reconcile Rules")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açıksa (1) bir yerleştirme belgesi hangi yoldan kapanırsa kapansın, ona atanmış LP''ler kayıtlı yerleştirme satırlarındaki hedef rafa taşınır ve ataması kaldırılır; (2) tüketim ya da negatif düzeltmeden sonra LP''lerdeki lot miktarı lotun kalan stoğunu aşıyorsa fazlası LP''den düşülür. Kapalı (varsayılan): LP''ler bugünkü kurallarla yönetilir.', Locked = true;
                }
                field("LP Scan Required"; Rec."LP Scan Required")
                {
                    ApplicationArea = All;
                    ToolTip = 'Kapalı (varsayılan): toplama satırı kaynak LP okutulmadan da onaylanabilir, yerleştirmede ürün barkodu okutulur. Açık: toplamada kaynak LP okutmak zorunludur ve yerleştirme LP okutmasıyla doğrulanır; okutulan LP''nin maddesi, varyantı, lotu ve rafı satırla uyuşmazsa işlem reddedilir.';
                }
                field("Manual Receipt Label Print"; Rec."Manual Receipt Label Print")
                {
                    ApplicationArea = All;
                    ToolTip = 'Kapalı (varsayılan): mal kabul kaydedilince palet MTE etiketleri otomatik basılır. Açık: etiket basılmaz; operatör kayıt sonrası açılan ekranda paletleri seçip "Etiket Yazdır" der.';
                }
                field("MTE Report ID"; Rec."MTE Report ID")
                {
                    ApplicationArea = All;
                    ToolTip = 'Terminaldeki MTE Yazdır bu raporu çalıştırır. BADE''de 60150 seçiliyse terminal için ayrı 60298 LP raporu kullanılır; 60150''nin BC düzeni değişmez. 0 = BCWMS''in kendi MTE raporu.';
                }
            }
            group(PostingControls)
            {
                Caption = 'Posting Controls';
                field("Enforce Posting Controls"; Rec."Enforce Posting Controls")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açık olduğunda satış/satınalma belgelerinin serbest bırakma ve nakil (post) sırasında özel kontroller çalışır. Kapalıyken (varsayılan) kontroller atlanır.';
                }
            }
            // Kitoko (Kas 2026): quality & inventory control (KIT-009, KIT-010,
            // INV-009, INV-010, KIT-014, KIT-015). All switches default to off.
            group(QualityInventoryControl)
            {
                Caption = 'Quality & Inventory Control';
                InstructionalText = 'Optional controls for quality inspection, quality hold, count tolerance and reclassification. Each switch is off by default; nothing changes until it is turned on.';
                field("Receipt Quality Gate"; Rec."Receipt Quality Gate")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies that purchase receipt lines covered by a quality inspection rule (Before Posting) cannot be posted until their quality order has a result. After Posting rules create the quality orders when the receipt is posted.';
                }
                field("Quality Lot Hold"; Rec."Quality Lot Hold")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies that the lot or serial number of an open or failed quality order is blocked, so it cannot be picked, shipped, consumed or reserved. Held stock can only be put away or moved to the quality order''s quarantine bin. Passing the order releases the block.';
                }
                field("Assembly Quality Gate"; Rec."Assembly Quality Gate")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies that assembly orders covered by an Assembly Output quality rule can only be posted after their final inspection is passed or accepted with deviation.';
                }
                field("Quality Scrap Jnl. Template"; Rec."Quality Scrap Jnl. Template")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the item journal template used to post scrap decisions of failed quality orders.';
                }
                field("Quality Scrap Jnl. Batch"; Rec."Quality Scrap Jnl. Batch")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the item journal batch used to post scrap decisions. Keep it empty; it is posted as a whole.';
                }
                field("Count Tolerance Check"; Rec."Count Tolerance Check")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies what happens when a count variance exceeds the tolerance: nothing (Disabled), a confirmation (Warning) or an approval by an inventory control approver (Approval Required). Applies to WMS count sheets and phys. inventory journals.';
                }
                field("Count Tolerance %"; Rec."Count Tolerance %")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the allowed variance in percent of the system quantity. 0 = not used. With both tolerance values 0 every variance exceeds the tolerance.';
                }
                field("Count Tolerance Amount"; Rec."Count Tolerance Amount")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the allowed variance value in LCY (variance in base unit x item unit cost) per line. 0 = not used.';
                }
                field("Reclass Reason Mandatory"; Rec."Reclass Reason Mandatory")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies that every item reclassification journal line must have a reason code. Batches the WMS posts itself for terminal moves are exempt.';
                }
                field("Reclass Approval Required"; Rec."Reclass Approval Required")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies that only users on the Inventory Control Approvers list with Approve Reclassification can post item reclassification journals.';
                }
            }
            // Kitoko (19 Eki 2026): DKÇ/EMU etiket çıkarma, etiket rulosu ölçüsü.
            group(LabelStock)
            {
                Caption = 'Etiket Rulosu (ZPL)';
                InstructionalText = 'Zebra etiket yazıcısındaki rulonun etiket ölçüsü. Ürün, raf ve alan etiketleri bu ölçüye göre yerleştirilir; boş bırakılırsa 80 x 40 mm kabul edilir. LP ve MTE etiketleri değişmez.';
                field("Label Width (mm)"; Rec."Label Width (mm)")
                {
                    ApplicationArea = All;
                    ToolTip = 'Etiketin genişliği (mm). Boş/0 = 80 mm. Yaygın rulolar: 80x40, 100x50 (4x2 inç), 100x80, 100x100.';
                }
                field("Label Height (mm)"; Rec."Label Height (mm)")
                {
                    ApplicationArea = All;
                    ToolTip = 'Etiketin yüksekliği (mm). Boş/0 = 40 mm. Yazıcıdaki rulo değişince yalnız bu iki değer güncellenir; yeni paket gerekmez.';
                }
                field("LP Label Hide Contents"; Rec."LP Label Hide Contents")
                {
                    ApplicationArea = All;
                    ToolTip = 'Açıksa LP (palet / kap) etiketinde ürün, lot ve miktar basılmaz; yalnız LP numarası, QR / barkod, yer ve tarih basılır. İçeriği sık değişen paletlerde etiketin yanıltmasını önler.';
                }
            }
            group(ProjectIssue)
            {
                Caption = 'Projeye Çıkış (Saha İş Emri)';
                field("Project Dimension Code"; Rec."Project Dimension Code")
                {
                    ApplicationArea = All;
                    Caption = 'Proje Boyutu';
                    ToolTip = 'Terminalden saha iş emrine çıkışta kayda eklenen boyut. Boş = PROJE. Boyut değeri proje no. ile aynı kodda tanımlıysa eklenir.';
                }
            }
            group(License)
            {
                Caption = 'License';
                field("License Service URL"; Rec."License Service URL")
                {
                    ApplicationArea = All;
                }
                field("License Key"; Rec."License Key")
                {
                    ApplicationArea = All;
                    MultiLine = true;
                    trigger OnValidate()
                    var
                        Mgmt: Codeunit "DOPSWHS License Mgmt";
                    begin
                        if Rec."License Key" <> '' then
                            Mgmt.VerifyNow();
                    end;
                }
                field("License Tier"; Rec."License Tier")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
                field("License Status"; Rec."License Status")
                {
                    ApplicationArea = All;
                    Editable = false;
                    StyleExpr = LicenseStyle;
                }
                field("License Seats"; Rec."License Seats")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
                field("License Expires At"; Rec."License Expires At")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
                field("License Email"; Rec."License Email")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
                field("License Last Verified At"; Rec."License Last Verified At")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
                field("License Status Message"; Rec."License Status Message")
                {
                    ApplicationArea = All;
                    Editable = false;
                }
            }
            group(AzureDirectPrint)
            {
                Caption = 'Azure Direct Print';
                Editable = not EnvironmentPrintEnabled;
                field(EnvironmentPrintEnabled; EnvironmentPrintEnabled)
                {
                    Caption = 'Ortam Bazlı Ortak Yazıcılar';
                    ApplicationArea = All;
                    Editable = false;
                    ToolTip = 'Bu BC ortamındaki şirketler aynı Azure bağlantısını ve yazıcıları kullanır. Baskı işleri ve terminal seçimleri şirket bazında kalır.';
                }
                field(HttpClientInstruction; HttpClientInstruction)
                {
                    Caption = 'Required Extension Setting';
                    ApplicationArea = All;
                    Editable = false;
                    MultiLine = true;
                    ToolTip = 'Azure Direct uses outbound HTTPS for Blob Storage and Service Bus.';
                }
                field("Azure Tenant Route ID"; Rec."Azure Tenant Route ID") { ApplicationArea = All; }
                field("Azure Company Route ID"; Rec."Azure Company Route ID") { ApplicationArea = All; }
                field("Azure SB Namespace"; Rec."Azure SB Namespace") { ApplicationArea = All; }
                field("Azure Print Jobs Queue"; Rec."Azure Print Jobs Queue") { ApplicationArea = All; Editable = false; }
                field("Azure Printer Status Queue"; Rec."Azure Printer Status Queue") { ApplicationArea = All; Editable = false; }
                field("Azure Jobs SAS Policy"; Rec."Azure Jobs SAS Policy") { ApplicationArea = All; Editable = false; }
                field("Azure Status SAS Policy"; Rec."Azure Status SAS Policy") { ApplicationArea = All; Editable = false; }
                field("Azure Storage Account"; Rec."Azure Storage Account") { ApplicationArea = All; }
                field("Azure Blob Container"; Rec."Azure Blob Container") { ApplicationArea = All; Editable = false; }
                field("Azure Blob Endpoint Suffix"; Rec."Azure Blob Endpoint Suffix") { ApplicationArea = All; Editable = false; }
                field("Azure SB Endpoint Suffix"; Rec."Azure SB Endpoint Suffix") { ApplicationArea = All; Editable = false; }
                field("Azure Dispatch Max Attempts"; Rec."Azure Dispatch Max Attempts") { ApplicationArea = All; }
                field("Azure Blob SAS Expires At"; Rec."Azure Blob SAS Expires At")
                {
                    ApplicationArea = All;
                    StyleExpr = BlobSasExpiryStyle;
                    ToolTip = 'UTC expiration of the Blob create/write SAS. Rotate the credential before this time; the health check warns during the final seven days.';
                }
                field(BlobUploadSecretSet; BlobUploadSecretSet)
                {
                    Caption = 'Blob Upload SAS Set';
                    ApplicationArea = All;
                    Editable = false;
                }
                field(JobsSecretSet; JobsSecretSet)
                {
                    Caption = 'Jobs Send Key Set';
                    ApplicationArea = All;
                    Editable = false;
                }
                field(StatusSecretSet; StatusSecretSet)
                {
                    Caption = 'Status Listen Key Set';
                    ApplicationArea = All;
                    Editable = false;
                }
                field("Azure Last Health Check"; Rec."Azure Last Health Check") { ApplicationArea = All; }
                field("Azure Last Health Result"; Rec."Azure Last Health Result") { ApplicationArea = All; }
                field(StaleDispatchedJobs; StaleDispatchedJobs)
                {
                    Caption = 'Stale Dispatched Jobs';
                    ApplicationArea = All;
                    Editable = false;
                    ToolTip = 'Azure jobs waiting more than 8 days for an agent result. Inspect the agent outbox and Azure dead-letter queues before using the controlled retry action.';
                }
                field(UnavailableActivePrinters; UnavailableActivePrinters)
                {
                    Caption = 'Selected Printers Not Online';
                    ApplicationArea = All;
                    Editable = false;
                    ToolTip = 'Active Azure Direct printers whose agent status is offline/error/unknown or whose heartbeat is older than 15 minutes. Jobs may still be queued durably while the workstation is offline.';
                }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            group(DemoData)
            {
                Caption = 'Demo Data';
                action(RunDemoSetup)
                {
                    Caption = 'Run Demo Setup';
                    ToolTip = 'Tüm konfigürasyon tablolarını best-practice değerlerle doldurur (No. Series, LP Templates, Device Configs, Barcode Rules, Short Pick Reasons, IWX Report Selection, Demo Devices).';
                    ApplicationArea = All;
                    Image = Setup;
                    Promoted = true;
                    PromotedCategory = Process;
                    PromotedIsBig = true;
                    RunObject = codeunit "DOPSWHS Demo Data Setup";
                }
                action(RunDemoTransactions)
                {
                    Caption = 'Create Demo Transactions';
                    ToolTip = '5 demo License Plate ve 1 aktif Count Sheet oluşturur. Demo Setup tamamlandıktan sonra kullanın.';
                    ApplicationArea = All;
                    Image = Inventory;
                    Promoted = true;
                    PromotedCategory = Process;
                    PromotedIsBig = true;
                    RunObject = codeunit "DOPSWHS Demo Transactions";
                }
                action(RunDemoE2ESuite)
                {
                    Caption = 'Run Demo E2E Suite (100 tx)';
                    ToolTip = 'Tüm 10 WMS fonksiyonu (LP/Receive/PutAway/Pick/Ship/Move/Count/Quality/Production/Assembly) için 10''ar transaction çalıştırır = 100 demo transaction. Mobil app''in API ile çağırdığı aynı codeunit''ları AL üzerinden uçtan-uca koşturur. Sonuçlar Demo E2E Results sayfasında.';
                    ApplicationArea = All;
                    Image = TestFile;
                    Promoted = true;
                    PromotedCategory = Process;
                    PromotedIsBig = true;
                    RunObject = codeunit "DOPSWHS Demo E2E Suite";
                }
                action(ShowDemoE2EResults)
                {
                    Caption = 'Show Demo E2E Results';
                    ToolTip = '100 demo transaction''ın sonuç sayfasını açar (Pass/Fail badge, durasyon, üretilen LP/dokuman).';
                    ApplicationArea = All;
                    Image = TestReport;
                    Promoted = true;
                    PromotedCategory = Process;
                    RunObject = page "DOPSWHS Demo E2E Results";
                }
            }
            // Kitoko (Kas 2026): quality & inventory control lists.
            group(QualityInventoryControlActions)
            {
                Caption = 'Quality & Inventory Control';
                action(QualityRulesAction)
                {
                    Caption = 'Quality Inspection Rules';
                    ApplicationArea = All;
                    Image = CheckRulesSyntax;
                    RunObject = page "DOPSWHS Quality Rules";
                    ToolTip = 'Define which purchase receipts and assembly outputs require a quality inspection.';
                }
                action(QualityOrdersAction)
                {
                    Caption = 'Quality Orders';
                    ApplicationArea = All;
                    Image = TaskQualityMeasure;
                    RunObject = page "DOPSWHS Quality Orders";
                    ToolTip = 'Open the quality orders.';
                }
                action(InventoryApproversAction)
                {
                    Caption = 'Inventory Control Approvers';
                    ApplicationArea = All;
                    Image = UserSetup;
                    RunObject = page "DOPSWHS Inventory Approvers";
                    ToolTip = 'Define who may approve count variances above tolerance and post item reclassification journals.';
                }
                action(CycleCountPlanAction)
                {
                    Caption = 'Cycle Count Plan';
                    ApplicationArea = All;
                    Image = PeriodEntries;
                    RunObject = page "DOPSWHS Cycle Count Plan";
                    ToolTip = 'Show the items with a counting period and create count sheets for the due ones.';
                }
            }
            group(LicenseActions)
            {
                Caption = 'License';
                action(VerifyLicense)
                {
                    Caption = 'Verify License Now';
                    ApplicationArea = All;
                    Image = ValidateEmailLoggingSetup;
                    Promoted = true;
                    PromotedCategory = Process;
                    ToolTip = 'Forces an immediate call to the licensing-service /verify endpoint and refreshes the status.';
                    trigger OnAction()
                    var
                        Mgmt: Codeunit "DOPSWHS License Mgmt";
                    begin
                        Mgmt.VerifyNow();
                        CurrPage.Update(false);
                        Message('License verification complete.');
                    end;
                }
            }
            group(PrinterBridge)
            {
                Caption = 'Printer Bridge';
                action(PrintersListAction)
                {
                    Caption = 'Printers';
                    ApplicationArea = All;
                    Image = Printer;
                    Promoted = true;
                    PromotedCategory = Process;
                    ToolTip = 'Register printers attached to local agents.';
                    RunObject = page "DOPSWHS Printer List";
                }
                action(DevicePrinterMapAction)
                {
                    Caption = 'Device Printer Mapping';
                    ApplicationArea = All;
                    Image = LinkAccount;
                    Promoted = true;
                    PromotedCategory = Process;
                    ToolTip = 'Map each device/user to a default printer per usage.';
                    RunObject = page "DOPSWHS Device Printer Map";
                }
                // Kitoko (20 Eki 2026): ürün/raf/alan etiket tasarımı ekranı.
                action(LabelLayoutsAction)
                {
                    Caption = 'Etiket Tasarımları';
                    ApplicationArea = All;
                    Image = Template;
                    ToolTip = 'Ürün, raf ve alan etiketlerinin yerleşimini mm cinsinden düzenler.';
                    RunObject = page "DOPSWHS Label Layout List";
                }
                action(EnableEnvironmentPrinting)
                {
                    Caption = 'Yazıcıları Bu Ortamda Ortak Kullan';
                    ApplicationArea = All;
                    Image = Setup;
                    AccessByPermission = tabledata "DOPSWHS Setup" = D;
                    ToolTip = 'İçe aktarılan Azure bağlantısını ve yazıcıları bu BC ortamındaki tüm şirketlerde kullanılabilir yapar. Mevcut Print Agent kurulumu korunur.';

                    trigger OnAction()
                    begin
                        PrintEnvironment.Enable();
                        EnvironmentPrintEnabled := PrintEnvironment.IsEnabled();
                        Rec.Get('');
                        CurrPage.Update(false);
                        Message('Bu ortamdaki şirketler ortak Azure bağlantısını ve yazıcıları kullanacak. Diğer şirketlerde Yazıcılar sayfasını veya terminal yazıcı listesini açmanız yeterlidir. Azure durum kuyruğunu bu şirketin WMS yazdırma görevi okuyacak.');
                    end;
                }
                action(ImportAzureRuntimeConfig)
                {
                    Caption = 'Import BC Azure Print Config';
                    ApplicationArea = All;
                    Image = ImportDatabase;
                    Promoted = true;
                    PromotedCategory = Process;
                    PromotedIsBig = true;
                    AccessByPermission = tabledata "DOPSWHS Setup" = D;
                    ToolTip = 'Imports schemaVersion 1 business-central.runtime.secrets.json. With environment sharing enabled the connection applies to every company in this BC environment. Credentials stay in Isolated Storage. Enable Allow HttpClient Requests first.';

                    trigger OnAction()
                    var
                        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
                        ConfigStream: InStream;
                    begin
                        if not UploadIntoStream('JSON files (*.json)|*.json', ConfigStream) then
                            exit;
                        AzureBridge.ImportRuntimeConfiguration(ConfigStream);
                        RefreshAzureSecretIndicators();
                        CurrPage.Update(false);
                        Message('Azure Direct print configuration imported and activated. No credential was stored in a table. In Extension Management, make sure Allow HttpClient Requests is enabled for BCWMSApp, then run Validate Azure Print.');
                    end;
                }
                action(ConfigureAzureSecrets)
                {
                    Caption = 'Configure Azure Secrets';
                    ApplicationArea = All;
                    Image = EncryptionKeys;
                    AccessByPermission = tabledata "DOPSWHS Setup" = D;
                    ToolTip = 'Stores or rotates Azure credentials in Isolated Storage. With environment sharing enabled the new credentials apply to all companies in this BC environment. A new Blob SAS requires its expiry date.';

                    trigger OnAction()
                    var
                        SecretDialog: Page "DOPSWHS Azure Print Secrets";
                        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
                    begin
                        if SecretDialog.RunModal() <> Action::OK then
                            exit;
                        AzureBridge.ConfigureSecrets(
                            SecretDialog.GetBlobUploadSas(),
                            SecretDialog.GetBlobSasExpiresAt(),
                            SecretDialog.GetJobsSharedKey(),
                            SecretDialog.GetStatusSharedKey());
                        RefreshAzureSecretIndicators();
                        CurrPage.Update(false);
                        Message('Azure print credentials were stored securely.');
                    end;
                }
                action(ClearAzureSecrets)
                {
                    Caption = 'Clear Azure Secrets';
                    ApplicationArea = All;
                    Image = ClearLog;
                    AccessByPermission = tabledata "DOPSWHS Setup" = D;

                    trigger OnAction()
                    var
                        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
                    begin
                        if not Confirm('Clear all Azure Direct print credentials for this company?', false) then
                            exit;
                        AzureBridge.ClearSecrets();
                        RefreshAzureSecretIndicators();
                        CurrPage.Update(false);
                    end;
                }
                action(ValidateAzurePrint)
                {
                    Caption = 'Validate Azure Print';
                    ApplicationArea = All;
                    Image = TestFile;
                    AccessByPermission = tabledata "DOPSWHS Setup" = M;

                    trigger OnAction()
                    var
                        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
                        Worker: Codeunit "DOPSWHS Azure Print Worker";
                        StaleCount: Integer;
                        UnavailableCount: Integer;
                    begin
                        AzureBridge.ValidateConfiguration(true);
                        Worker.ScheduleWorkerJob();
                        Worker.RunNow();
                        StaleCount := AzureBridge.CountStaleDispatched();
                        UnavailableCount := AzureBridge.CountUnavailableActivePrinters();
                        Rec."Azure Last Health Check" := CurrentDateTime();
                        if AzureBridge.BlobSasExpiresSoon() then
                            Rec."Azure Last Health Result" := CopyStr(
                                StrSubstNo('WARNING: Blob SAS expires at %1. Offline selected printers: %2; stale jobs: %3.', Rec."Azure Blob SAS Expires At", UnavailableCount, StaleCount),
                                1,
                                MaxStrLen(Rec."Azure Last Health Result"))
                        else
                            if UnavailableCount > 0 then
                                Rec."Azure Last Health Result" := CopyStr(
                                    StrSubstNo('WARNING: %1 selected printer(s) not online; jobs remain queued. Stale dispatched jobs: %2.', UnavailableCount, StaleCount),
                                    1,
                                    MaxStrLen(Rec."Azure Last Health Result"))
                            else
                                Rec."Azure Last Health Result" := CopyStr(
                                    StrSubstNo('Configuration valid; worker completed. Stale dispatched jobs: %1.', StaleCount),
                                    1,
                                    MaxStrLen(Rec."Azure Last Health Result"));
                        Rec.Modify(true);
                        if AzureBridge.BlobSasExpiresSoon() then
                            Message('Azure Direct configuration is valid, but the Blob SAS expires at %1. Rotate it now. Selected printers not online: %2. Stale dispatched jobs: %3.', Rec."Azure Blob SAS Expires At", UnavailableCount, StaleCount)
                        else
                            if UnavailableCount > 0 then
                                Message('Azure Direct configuration is valid. %1 selected printer(s) are not online; new jobs can still wait in Azure until the agent returns. Stale dispatched jobs: %2.', UnavailableCount, StaleCount)
                            else
                                Message('Azure Direct configuration is valid and the worker completed one cycle. Stale dispatched jobs: %1. Use a ZPL printer Test Print or a standard BC report on a PDF printer to verify Blob upload, queue send and physical output.', StaleCount);
                    end;
                }
                action(PrintJobQueueAction)
                {
                    Caption = 'Print Job Queue';
                    ApplicationArea = All;
                    Image = Queue;
                    RunObject = page "DOPSWHS Print Job Queue";
                }
            }
            group(TestScenarios)
            {
                Caption = 'Test Scenarios';
                action(GenerateAllScenarios)
                {
                    Caption = 'Generate All Test Scenarios';
                    ToolTip = 'Eldeki master data ve referansları kullanarak tüm alternatif test senaryolarını idempotent olarak yaratır (PO/SO/LP/Count). Tekrar çalıştırıldığında mevcut belgeler atlanır.';
                    ApplicationArea = All;
                    Image = CreateDocument;
                    Promoted = true;
                    PromotedCategory = Process;
                    PromotedIsBig = true;
                    trigger OnAction()
                    var
                        Gen: Codeunit "DOPSWHS Scenario Generator";
                        Result: Text;
                    begin
                        Result := Gen.GenerateAll();
                        Message(Result);
                    end;
                }
                action(CleanupScenarios)
                {
                    Caption = 'Cleanup Generated Scenarios';
                    ToolTip = 'gen.* prefix''ine sahip tüm generated PO/SO belgelerini siler (test reset). LP ve Count Sheet''ler için manuel temizlik gerekir.';
                    ApplicationArea = All;
                    Image = ClearLog;
                    Promoted = true;
                    PromotedCategory = Process;
                    trigger OnAction()
                    var
                        Gen: Codeunit "DOPSWHS Scenario Generator";
                        DeletedCount: Integer;
                    begin
                        DeletedCount := Gen.CleanupGenerated();
                        Message('Silinen belge: %1', DeletedCount);
                    end;
                }
            }
        }
    }

    trigger OnOpenPage()
    begin
        PrintEnvironment.SyncCompany();
        EnvironmentPrintEnabled := PrintEnvironment.IsEnabled();
        if not Rec.Get('') then begin
            Rec.Init();
            Rec.Insert(true);
        end;
        UpdateLicenseStyle();
        HttpClientInstruction := 'Required: open Extension Management, select BCWMSApp, and enable Allow HttpClient Requests before importing/testing Azure Direct.';
        RefreshAzureSecretIndicators();
    end;

    trigger OnAfterGetRecord()
    begin
        UpdateLicenseStyle();
        RefreshAzureSecretIndicators();
    end;

    var
        PrintEnvironment: Codeunit "DOPSWHS Print Environment";
        EnvironmentPrintEnabled: Boolean;
        LicenseStyle: Text;
        BlobUploadSecretSet: Boolean;
        JobsSecretSet: Boolean;
        StatusSecretSet: Boolean;
        HttpClientInstruction: Text[250];
        StaleDispatchedJobs: Integer;
        UnavailableActivePrinters: Integer;
        BlobSasExpiryStyle: Text;

    local procedure UpdateLicenseStyle()
    begin
        case Rec."License Status" of
            Rec."License Status"::Active:
                LicenseStyle := 'Favorable';
            Rec."License Status"::Offline:
                LicenseStyle := 'Ambiguous';
            Rec."License Status"::Expired, Rec."License Status"::Invalid, Rec."License Status"::Revoked:
                LicenseStyle := 'Unfavorable';
            else
                LicenseStyle := 'Standard';
        end;
    end;

    local procedure RefreshAzureSecretIndicators()
    var
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
    begin
        BlobUploadSecretSet := AzureBridge.BlobSecretIsSet();
        JobsSecretSet := AzureBridge.JobsSecretIsSet();
        StatusSecretSet := AzureBridge.StatusSecretIsSet();
        StaleDispatchedJobs := AzureBridge.CountStaleDispatched();
        UnavailableActivePrinters := AzureBridge.CountUnavailableActivePrinters();
        if (Rec."Azure Blob SAS Expires At" = 0DT) or
           (Rec."Azure Blob SAS Expires At" <= CurrentDateTime())
        then
            BlobSasExpiryStyle := 'Unfavorable'
        else
            if AzureBridge.BlobSasExpiresSoon() then
                BlobSasExpiryStyle := 'Ambiguous'
            else
                BlobSasExpiryStyle := 'Favorable';
    end;
}
