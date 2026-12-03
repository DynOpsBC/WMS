table 72000 "DOPSWHS Setup"
{
    Caption = 'Advanced WMS Setup';
    DataClassification = CustomerContent;

    fields
    {
        field(1; "Primary Key"; Code[10])
        {
            Caption = 'Primary Key';
            InitValue = '';
            DataClassification = SystemMetadata;
        }
        field(10; "LP No. Series"; Code[20])
        {
            Caption = 'LP No. Series';
            TableRelation = "No. Series";
        }
        field(20; "SSCC No. Series"; Code[20])
        {
            Caption = 'SSCC No. Series';
            TableRelation = "No. Series";
        }
        field(30; "GS1 Company Prefix"; Code[12])
        {
            Caption = 'GS1 Company Prefix';
        }
        field(40; "Default Location Code"; Code[10])
        {
            Caption = 'Default Location Code';
            TableRelation = Location;
        }
        field(50; "Print Channel"; Enum "DOPSWHS Print Channel")
        {
            Caption = 'Print Channel';
        }
        field(60; "PrintNode API Key Set"; Boolean)
        {
            Caption = 'PrintNode API Key Set';
            Editable = false;
        }
        field(70; "Max LP Nesting Depth"; Integer)
        {
            Caption = 'Max LP Nesting Depth';
            InitValue = 3;
            DataClassification = CustomerContent;
        }
        field(80; "Webhook Endpoint"; Text[250])
        {
            Caption = 'Webhook Endpoint';
            DataClassification = CustomerContent;
            ExtendedDatatype = URL;
        }
        field(90; "Count Sheet No. Series"; Code[20])
        {
            Caption = 'Count Sheet No. Series';
            TableRelation = "No. Series";
            DataClassification = CustomerContent;
        }
        field(100; "License Tier"; Option)
        {
            Caption = 'License Tier';
            OptionMembers = Essentials,Advanced,Enterprise;
            OptionCaption = 'Essentials,Advanced,Enterprise';
            DataClassification = CustomerContent;
        }
        field(110; "Device Limit"; Integer)
        {
            Caption = 'Device Limit';
            InitValue = 10;
            DataClassification = CustomerContent;
        }
        field(120; "WI Migration Complete"; Boolean)
        {
            Caption = 'WI Migration Complete';
            DataClassification = CustomerContent;
        }
        field(130; "Print Relay URL"; Text[250])
        {
            Caption = 'Print Relay URL';
            DataClassification = CustomerContent;
            ExtendedDatatype = URL;
            ToolTip = 'Base URL of the print-relay Azure Function used by the self-hosted local agent.';
        }
        field(140; "Print Token TTL Hours"; Integer)
        {
            Caption = 'Print Token TTL Hours';
            DataClassification = CustomerContent;
            InitValue = 8760;
            ToolTip = 'Lifetime in hours of agent tokens. Zero disables rotation.';
        }
        field(150; "License Service URL"; Text[250])
        {
            Caption = 'License Service URL';
            DataClassification = CustomerContent;
            ExtendedDatatype = URL;
            ToolTip = 'Base URL of the DynOps licensing-service Azure Function (e.g. https://bcwms-licensing-func.azurewebsites.net).';
        }
        field(160; "License Key"; Text[2048])
        {
            Caption = 'License Key (JWT)';
            DataClassification = CustomerContent;
            ToolTip = 'RS256 JWT issued by DynOps licensing-service. Pasted from the customer portal.';
        }
        field(170; "License Status"; Enum "DOPSWHS License Status")
        {
            Caption = 'License Status';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(180; "License Last Verified At"; DateTime)
        {
            Caption = 'License Last Verified At';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(190; "License Expires At"; DateTime)
        {
            Caption = 'License Expires At';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(200; "License Seats"; Integer)
        {
            Caption = 'License Seats';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(210; "License Email"; Text[100])
        {
            Caption = 'License Email';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(220; "License Status Message"; Text[250])
        {
            Caption = 'License Status Message';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(230; "Show SO Shipment Mobile"; Boolean)
        {
            // Müşteri toplantısı kararı: sipariş bazlı (Sales Order) sevkiyat
            // terminalde opsiyonel olsun. Varsayılan açık — kapatınca el
            // terminali sadece Warehouse Shipment belgelerini gösterir.
            Caption = 'Show SO Shipment on Mobile';
            DataClassification = CustomerContent;
            InitValue = true;
        }
        field(240; "Lot No. Series"; Code[20])
        {
            // Otomatik Lot numarası üretimi (mal kabulde lot boş bırakılırsa).
            Caption = 'Lot No. Series';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";
        }
        field(250; "Serial No. Series"; Code[20])
        {
            // Otomatik Seri numarası üretimi (mal kabulde seri boş bırakılırsa).
            Caption = 'Serial No. Series';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";
        }
        field(260; "Azure SB Namespace"; Text[50])
        {
            Caption = 'Service Bus Namespace';
            DataClassification = CustomerContent;
            ToolTip = 'Azure Service Bus namespace name only, without protocol or DNS suffix.';

            trigger OnValidate()
            begin
                "Azure SB Namespace" := LowerCase(DelChr("Azure SB Namespace", '=', ' '));
            end;
        }
        field(270; "Azure Print Jobs Queue"; Text[260])
        {
            Caption = 'Print Jobs Queue';
            DataClassification = CustomerContent;
            InitValue = 'print-jobs-queue';

            trigger OnValidate()
            begin
                "Azure Print Jobs Queue" := LowerCase(DelChr("Azure Print Jobs Queue", '=', ' '));
            end;
        }
        field(280; "Azure Printer Status Queue"; Text[260])
        {
            Caption = 'Printer Status Queue';
            DataClassification = CustomerContent;
            InitValue = 'printer-status-queue';

            trigger OnValidate()
            begin
                "Azure Printer Status Queue" := LowerCase(DelChr("Azure Printer Status Queue", '=', ' '));
            end;
        }
        field(290; "Azure Jobs SAS Policy"; Text[50])
        {
            Caption = 'Jobs Send SAS Policy';
            DataClassification = CustomerContent;
            InitValue = 'bc-send-jobs';
            ToolTip = 'Name of the queue-scoped Service Bus policy with Send permission. The key is stored separately in Isolated Storage.';
        }
        field(300; "Azure Status SAS Policy"; Text[50])
        {
            Caption = 'Status Listen SAS Policy';
            DataClassification = CustomerContent;
            InitValue = 'bc-listen-status';
            ToolTip = 'Name of the queue-scoped Service Bus policy with Listen permission. The key is stored separately in Isolated Storage.';
        }
        field(310; "Azure Storage Account"; Text[24])
        {
            Caption = 'Storage Account';
            DataClassification = CustomerContent;

            trigger OnValidate()
            begin
                "Azure Storage Account" := LowerCase(DelChr("Azure Storage Account", '=', ' '));
            end;
        }
        field(320; "Azure Blob Container"; Text[63])
        {
            Caption = 'Print Blob Container';
            DataClassification = CustomerContent;
            InitValue = 'print-jobs';

            trigger OnValidate()
            begin
                "Azure Blob Container" := LowerCase(DelChr("Azure Blob Container", '=', ' '));
            end;
        }
        field(330; "Azure Blob Endpoint Suffix"; Text[100])
        {
            Caption = 'Blob Endpoint Suffix';
            DataClassification = CustomerContent;
            InitValue = 'blob.core.windows.net';
            ToolTip = 'DNS suffix for Azure Blob Storage. Keep the default for Azure public cloud.';
        }
        field(340; "Azure SB Endpoint Suffix"; Text[100])
        {
            Caption = 'Service Bus Endpoint Suffix';
            DataClassification = CustomerContent;
            InitValue = 'servicebus.windows.net';
            ToolTip = 'DNS suffix for Azure Service Bus. Keep the default for Azure public cloud.';
        }
        field(350; "Azure Dispatch Max Attempts"; Integer)
        {
            Caption = 'Maximum Dispatch Attempts';
            DataClassification = CustomerContent;
            InitValue = 5;
            MinValue = 1;
            MaxValue = 20;
        }
        field(360; "Azure Last Health Check"; DateTime)
        {
            Caption = 'Last Health Check';
            DataClassification = SystemMetadata;
            Editable = false;
        }
        field(370; "Azure Last Health Result"; Text[250])
        {
            Caption = 'Last Health Result';
            DataClassification = SystemMetadata;
            Editable = false;
        }
        field(380; "Azure Tenant Route ID"; Code[32])
        {
            Caption = 'Tenant Route ID';
            DataClassification = CustomerContent;
            ToolTip = 'First segment of every canonical station ID. This is a routing identifier, not a credential.';

            trigger OnValidate()
            begin
                "Azure Tenant Route ID" := CopyStr(UpperCase(DelChr("Azure Tenant Route ID", '=', ' ')), 1, MaxStrLen("Azure Tenant Route ID"));
            end;
        }
        field(390; "Azure Company Route ID"; Code[32])
        {
            Caption = 'Company Route ID';
            DataClassification = CustomerContent;
            ToolTip = 'Second segment of the station ID. With environment sharing enabled this is the shared deployment route, not the Business Central company name. Different BC environments require separate Azure deployments.';

            trigger OnValidate()
            begin
                "Azure Company Route ID" := CopyStr(UpperCase(DelChr("Azure Company Route ID", '=', ' ')), 1, MaxStrLen("Azure Company Route ID"));
            end;
        }
        field(400; "Azure Blob SAS Expires At"; DateTime)
        {
            Caption = 'Blob Upload SAS Expires At';
            DataClassification = SystemMetadata;
            Editable = false;
            ToolTip = 'UTC expiration of the Blob create/write SAS. Regenerate and re-import credentials before this time.';
        }
        field(410; "Azure Expiry Warning At"; DateTime)
        {
            Caption = 'Blob SAS Expiry Warning At';
            DataClassification = SystemMetadata;
            Editable = false;
        }
        field(520; "Environment Print Linked"; Boolean)
        {
            Caption = 'Environment Print Linked';
            DataClassification = SystemMetadata;
            Editable = false;
        }
        field(420; "Terminal Count Posting"; Boolean)
        {
            // BADE saha kararı (2 Eyl 2026): sayım stoklara yalnız Business
            // Central'den işlenir. Kapalıyken el terminalindeki "Onayla ve
            // Stoklara İşle" (countSheets/postSheet) reddedilir; BC Count Sheet
            // kartındaki Post eylemi bu ayardan bağımsız çalışır.
            // Varsayılan her şirkette KAPALI (yükseltmede de açılmaz; kullanıcı
            // kararı, 3 Eyl 2026). Terminalden işleme istenen şirkette kurulum
            // kartından açılır.
            Caption = 'Terminal Count Posting';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(430; "LP Scan Required"; Boolean)
        {
            // BADE saha kararı (9 Eyl 2026): toplama ve yerleştirmede fiziksel
            // doğrulama LP okutmasıyla yapılır. Açıkken kaynak LP okutulmadan
            // toplama satırı onaylanamaz ve yerleştirme LP'siz tamamlanamaz;
            // okutulan LP'nin madde/varyant/lot/raf bilgisi satırla karşılaştırılır.
            // Varsayılan KAPALI: yükseltme mevcut kurulumların davranışını
            // değiştirmez ve sahada bir sorun çıkarsa bu kutu kapatılarak eski
            // akışa tek adımda dönülür (yeni paket yayınlamaya gerek yoktur).
            Caption = 'LP Scan Required';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(530; "Prod. LP Consume Sync"; Boolean)
        {
            // BADE (24 Eyl 2026): opt-in. On = after production consumption the
            // LP named on the journal line or the LPs delivered to the same
            // order (same bin, item, lot) are reduced (codeunit 72409).
            Caption = 'Prod. LP Consume Sync';
            DataClassification = CustomerContent;
            InitValue = false;
            ObsoleteState = Pending;
            ObsoleteReason = 'Not used. The A.URETIM mismatch came from manual LP bin edits, not from consumption.';
            ObsoleteTag = '1.14.1.95';
        }
        field(540; "Prod. LP Sync Bin Filter"; Text[250])
        {
            // BADE (24 Eyl 2026): "Move stock to LP bin" only handles LPs whose
            // bin matches this filter, e.g. A.URETIM. Empty = none (codeunit 72409).
            Caption = 'Prod. LP Sync Bin Filter';
            DataClassification = CustomerContent;

            trigger OnValidate()
            var
                TempBin: Record Bin temporary;
            begin
                // Reject an invalid filter here, never during posting.
                if "Prod. LP Sync Bin Filter" <> '' then
                    TempBin.SetFilter(Code, "Prod. LP Sync Bin Filter");
            end;
        }
        field(550; "Prod. LP Sync Location"; Code[10])
        {
            // BADE (24 Eyl 2026): location of "Prod. LP Sync Bin Filter". A bin
            // code is only unique within a location. Empty = no LP is reduced.
            Caption = 'Prod. LP Sync Location';
            DataClassification = CustomerContent;
            TableRelation = Location;
        }
        field(500; "Count Relocates Found Stock"; Boolean)
        {
            // BADE (16–17 Eyl 2026, Merve): sayımda bir rafta BC'nin bilmediği
            // (fazla) ürün bulunduğunda kayıt, stoğu taşır: önce aynı fişte
            // eksik sayılan raftan (kapsam kuralı o rafı da saydırır; eksi+artı
            // yerine tek raf taşıması), sonra fiş dışındaki raflardan
            // (Count Mgmt.PlanFoundStockRelocations). Yalnız LP'siz serbest stok;
            // kalan fark artı düzeltme. Kapalıyken (varsayılan): eksik raf eksi,
            // bulunan raf artı düzeltme (satınalma girişi + artı giriş yan yana).
            Caption = 'Count Relocates Found Stock';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(490; "Manual Receipt Label Print"; Boolean)
        {
            // BADE (16 Eyl 2026): mal kabul kaydedilince MTE/LP etiketleri
            // kendiliğinden basılmasın; operatör kayıt sonrası ekranda
            // "Etiket Yazdır" ile bassın. Varsayılan KAPALI = eski davranış
            // (kayıtla birlikte otomatik baskı) korunur.
            Caption = 'Manual Receipt Label Print';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(450; "Label Width (mm)"; Decimal)
        {
            // Kitoko (19 Eki 2026): DKÇ/EMU etiket çıkarma. Size of the label
            // roll in the ZPL printer; item, bin and zone labels are laid out on
            // this canvas (codeunit "DOPSWHS Label Canvas"). 0 = 80 mm. LP and
            // MTE labels keep their own fixed layouts.
            Caption = 'Label Width (mm)';
            DataClassification = CustomerContent;
            DecimalPlaces = 0 : 1;
            MinValue = 0;
        }
        field(451; "Label Height (mm)"; Decimal)
        {
            Caption = 'Label Height (mm)';
            DataClassification = CustomerContent;
            DecimalPlaces = 0 : 1;
            MinValue = 0;
        }
        field(460; "MTE Report ID"; Integer)
        {
            // BADE (16 Eyl 2026): the terminal MTE runs the customer's own
            // "Madde Tanımlama Etiketi" report (BadeProduction 60150, with the
            // layout selected in BC) instead of the built-in copy. 0 = built-in.
            Caption = 'MTE Report ID';
            DataClassification = CustomerContent;
            TableRelation = AllObjWithCaption."Object ID" where("Object Type" = const(Report));
        }
        field(470; "Installed Edition"; Code[10])
        {
            // Stamped by install/upgrade with codeunit "DOPSWHS Edition".Current()
            // (BASE / BADE / EMU). The upgrade codeunit refuses a package of another
            // edition, so a customer tenant can no longer be "upgraded" with the
            // other customer's build (same app id, higher version). 16 Eyl 2026.
            Caption = 'Installed Edition';
            DataClassification = SystemMetadata;
            Editable = false;
        }
        field(900; "Project Dimension Code"; Code[20])
        {
            // Kitoko/Element4 #3338: terminalden saha iş emrine çıkışta proje kullanımına
            // eklenen boyut. Boş = 'PROJE'. Boyut değeri proje no. ile aynı kodda olmalı.
            Caption = 'Project Dimension Code';
            DataClassification = CustomerContent;
            TableRelation = Dimension.Code;
        }
        field(480; "Allow Edition Change"; Boolean)
        {
            // Escape hatch for the edition guard: an admin ticks this before
            // deliberately moving a company to another edition (e.g. a tenant
            // that received the wrong customer package). Cleared by the stamp.
            Caption = 'Allow Edition Change';
            DataClassification = SystemMetadata;
        }
        // Kitoko (Kas 2026) quality & inventory control. Every switch is OFF by
        // default: an upgrade changes nothing until a company opts in.
        field(600; "Receipt Quality Gate"; Boolean)
        {
            // KIT-009: purchase receipts in the scope of a quality rule cannot be
            // posted while their inspection has no result.
            Caption = 'Receipt Quality Gate';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(601; "Quality Lot Hold"; Boolean)
        {
            // KIT-010: a quality order blocks its lot/serial until it is passed;
            // put-away/movement of held stock is limited to the quarantine bin.
            Caption = 'Quality Lot Hold';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(602; "Assembly Quality Gate"; Boolean)
        {
            // INV-009: assembly orders in the scope of a quality rule cannot be
            // posted without a passed (or accepted) final inspection.
            Caption = 'Assembly Quality Gate';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(603; "Quality Scrap Jnl. Template"; Code[10])
        {
            // INV-010: item journal used to post scrap decisions.
            Caption = 'Quality Scrap Jnl. Template';
            DataClassification = CustomerContent;
            TableRelation = "Item Journal Template".Name where(Type = const(Item), Recurring = const(false));

            trigger OnValidate()
            begin
                if "Quality Scrap Jnl. Template" <> xRec."Quality Scrap Jnl. Template" then
                    "Quality Scrap Jnl. Batch" := '';
            end;
        }
        field(604; "Quality Scrap Jnl. Batch"; Code[10])
        {
            Caption = 'Quality Scrap Jnl. Batch';
            DataClassification = CustomerContent;
            TableRelation = "Item Journal Batch".Name where("Journal Template Name" = field("Quality Scrap Jnl. Template"));
        }
        field(610; "Count Tolerance Check"; Enum "DOPSWHS Count Tolerance Check")
        {
            // KIT-014: what happens when a count variance exceeds the tolerance.
            Caption = 'Count Tolerance Check';
            DataClassification = CustomerContent;
        }
        field(611; "Count Tolerance %"; Decimal)
        {
            Caption = 'Count Tolerance %';
            DataClassification = CustomerContent;
            DecimalPlaces = 0 : 2;
            MinValue = 0;
        }
        field(612; "Count Tolerance Amount"; Decimal)
        {
            // Absolute variance value (base quantity x item unit cost, LCY).
            Caption = 'Count Tolerance Amount (LCY)';
            DataClassification = CustomerContent;
            AutoFormatType = 1;
            MinValue = 0;
        }
        field(620; "Reclass Reason Mandatory"; Boolean)
        {
            // KIT-015: item reclassification journal lines need a reason code.
            Caption = 'Reclass Reason Code Mandatory';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(621; "Reclass Approval Required"; Boolean)
        {
            // KIT-015: only users on the inventory approver list with "Approve
            // Reclassification" may post item reclassification journals.
            Caption = 'Reclass Posting Restricted';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        field(630; "LP Label Hide Contents"; Boolean)
        {
            // Element4 (25 Kas 2026): LP etiketinde yalnız LP no, QR/barkod, yer ve tarih;
            // ürün, lot ve miktar basılmaz (içerik sık değişiyor, etiket yanıltıyordu).
            Caption = 'LP Etiketinde Ürünleri Gizle';
            DataClassification = CustomerContent;
            InitValue = false;
        }
        // Kitoko 17-wms 1.14.4.3'ten taşındı. Orada alan 630'du; bu hatta 630 = LP Label Hide Contents
        // olduğu için 631'e alındı. Satış/satınalma kayıt kontrolleri için ana anahtar, varsayılan kapalı.
        field(631; "Enforce Posting Controls"; Boolean)
        {
            Caption = 'Enforce Sales/Purch. Posting Controls';
            ToolTip = 'Açık olduğunda satış/satınalma belgelerinin serbest bırakma ve nakil (post) sırasında özel kontroller çalışır. Kapalıyken (varsayılan) kontroller atlanır.';
            DataClassification = CustomerContent;
        }
        // DKC hattından Element 4'e taşınan üretim özellikleri (3 Ara 2026). 640 ve 641 DKC ile aynı
        // ID'dedir; 642 ve 643 Element 4'te bu özelliklerin kendiliğinden devreye girmemesi içindir.
        // Hepsi varsayılan kapalı: açılmadıkça Element 4'ün bugünkü davranışı değişmez.
        field(640; "Output Times Required"; Boolean)
        {
            Caption = 'Üretim Çıktısında Süre Zorunlu';
            DataClassification = CustomerContent;
        }
        field(641; "Terminal Send Required"; Boolean)
        {
            Caption = 'Üretim Emri Terminale Gönderilmeli', Locked = true;
            DataClassification = CustomerContent;
        }
        field(642; "Activity Log Enabled"; Boolean)
        {
            Caption = 'WMS İşlem Günlüğü', Locked = true;
            DataClassification = CustomerContent;
        }
        field(644; "Auto Consume On Output"; Boolean)
        {
            Caption = 'Çıktıyla Birlikte Bileşenleri Tüket', Locked = true;
            DataClassification = CustomerContent;
        }
        field(643; "LP Reconcile Rules"; Boolean)
        {
            Caption = 'LP Atama ve Lot Fazlası Düzeltmesi', Locked = true;
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(PK; "Primary Key")
        {
            Clustered = true;
        }
    }

    trigger OnInsert()
    var
        ExistingSetup: Record "DOPSWHS Setup";
    begin
        "Primary Key" := '';
        if ExistingSetup.Get('') then
            Error('Only one Advanced WMS Setup row is allowed.');
        ApplyAzureDefaults();
    end;

    procedure ApplyAzureDefaults()
    begin
        if "Azure Print Jobs Queue" = '' then
            "Azure Print Jobs Queue" := 'print-jobs-queue';
        if "Azure Printer Status Queue" = '' then
            "Azure Printer Status Queue" := 'printer-status-queue';
        if "Azure Jobs SAS Policy" = '' then
            "Azure Jobs SAS Policy" := 'bc-send-jobs';
        if "Azure Status SAS Policy" = '' then
            "Azure Status SAS Policy" := 'bc-listen-status';
        if "Azure Blob Container" = '' then
            "Azure Blob Container" := 'print-jobs';
        if "Azure Blob Endpoint Suffix" = '' then
            "Azure Blob Endpoint Suffix" := 'blob.core.windows.net';
        if "Azure SB Endpoint Suffix" = '' then
            "Azure SB Endpoint Suffix" := 'servicebus.windows.net';
        if "Azure Dispatch Max Attempts" <= 0 then
            "Azure Dispatch Max Attempts" := 5;
    end;
}
