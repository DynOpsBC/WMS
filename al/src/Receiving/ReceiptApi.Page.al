page 72090 "DOPSWHS Receipt API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'receipt';
    EntitySetName = 'receipts';
    SourceTable = "Warehouse Receipt Header";
    DelayedInsert = true;
    ODataKeyFields = "No.";

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field(no; Rec."No.") { Caption = 'no'; }
                field(locationCode; Rec."Location Code") { Caption = 'locationCode'; }
                field(assignedUserId; Rec."Assigned User ID") { Caption = 'assignedUserId'; }
                field(assignedUserName; AssignedUserName) { Caption = 'assignedUserName'; Editable = false; }
                field(sourceNo; SourceNo) { Caption = 'sourceNo'; }
                field(sourceType; SourceType) { Caption = 'sourceType'; }
                field(vendorSourceName; VendorSourceName) { Caption = 'vendorSourceName'; }
                field(dueDate; DueDate) { Caption = 'dueDate'; }
                field(percentComplete; PercentComplete) { Caption = 'percentComplete'; }
                field(vendorShipmentNo; VendorShipmentNo) { Caption = 'vendorShipmentNo'; }
                field(vehicleInfoRequired; VehicleInfoRequired) { Caption = 'vehicleInfoRequired'; }
                field(vehiclePlateNo; VehiclePlateNo) { Caption = 'vehiclePlateNo'; }
                field(driverCode; DriverCode) { Caption = 'driverCode'; }
                field(driverName; DriverName) { Caption = 'driverName'; }
                field(lpNo; Rec."DOPSWHS LP No.") { Caption = 'lpNo'; }
                field(lpOpen; LpOpen) { Caption = 'lpOpen'; }
                // BADE (14 Eki 2026): terminal karma palet ve dağıtım iptalini bu bayrakla açar.
                field(mixedPalletSupported; MixedPalletSupported) { Caption = 'mixedPalletSupported'; Editable = false; }
                part(lines; "DOPSWHS Receipt Line API")
                {
                    Caption = 'lines';
                    EntityName = 'receiptLine';
                    EntitySetName = 'receiptLines';
                    SubPageLink = "No." = field("No.");
                }
            }
        }
    }

    trigger OnOpenPage()
    var
        FilterMgmt: Codeunit "DOPSWHS App Role Filter Mgmt";
        RecRef: RecordRef;
    begin
        RecRef.GetTable(Rec);
        FilterMgmt.ApplyForCurrentUser(RecRef, Enum::"DOPSWHS App Filter Entity"::Receipt);
        RecRef.SetTable(Rec);
    end;

    trigger OnAfterGetRecord()
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        AssignedUserName := Rec."Assigned User ID";
        if StrLen(Rec."Assigned User ID") <= MaxStrLen(LocalUser.Username) then
            if LocalUser.Get(CopyStr(Rec."Assigned User ID", 1, MaxStrLen(LocalUser.Username))) then
                AssignedUserName := LocalUser."Display Name";
        FillCalculatedFields();
    end;

    [ServiceEnabled]
    procedure assignToUser(userId: Code[50])
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        ReceiptMgmt.AssignUser(Rec, userId);
    end;

    [ServiceEnabled]
    procedure startLP(lpTemplateCode: Code[20]): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
        LpNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        LpNo := ReceiptMgmt.StartLP(Rec, lpTemplateCode);
        exit(LpNo);
    end;

    /// <summary>
    /// Element 4 (11 Ara 2026): okutulan/yazılan numarayla LP başlatır; LP yoksa o numarayla
    /// oluşturur. lpNo boşsa startLP ile aynıdır. Raf istenmez.
    /// </summary>
    [ServiceEnabled]
    procedure startLPWithNo(lpNo: Code[20]; lpTemplateCode: Code[20]): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
        StartedLpNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        StartedLpNo := ReceiptMgmt.StartLPWithNo(Rec, lpNo, lpTemplateCode);
        exit(StartedLpNo);
    end;

    /// <summary>lineNosJson: [10000, 20000] — LP'den önce miktarı girilmiş satırlar.</summary>
    [ServiceEnabled]
    procedure attachLinesToLp(lpNo: Code[20]; lineNosJson: Text): Integer
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        LineArray: JsonArray;
        LineToken: JsonToken;
        LineNos: List of [Integer];
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        if not LineArray.ReadFrom(lineNosJson) then
            Error('Satır listesi okunamadı.');
        foreach LineToken in LineArray do
            LineNos.Add(LineToken.AsValue().AsInteger());
        if LineNos.Count() = 0 then
            Error('LP''ye eklenecek satır seçilmedi.');
        exit(ReceiptMgmt.AttachLinesToLp(Rec, lpNo, LineNos));
    end;

    [ServiceEnabled]
    procedure stopLP(lpNo: Code[20]; printLabel: Boolean)
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        ReceiptMgmt.StopLP(Rec, lpNo, printLabel);
    end;

    [ServiceEnabled]
    procedure stopLPToPrinter(lpNo: Code[20]; printLabel: Boolean; printerId: Code[50])
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        ReceiptMgmt.StopLP(Rec, lpNo, printLabel, printerId);
    end;

    /// <summary>
    /// Creates empty pallet drafts for one receipt line. Product, tracking and quantity are
    /// written into the pallets only by the successful postAndCloseLP transaction.
    /// distributionJson is a flat array: groupId, quantity, lotNo, supplierLotNo, expiryDate.
    /// Every pallet uses one common tracking identity; a blank lotNo is generated once.
    /// </summary>
    [ServiceEnabled]
    procedure createBulkLPDistribution(lineNo: Integer; expectedQty: Decimal; distributionJson: Text; lpTemplateCode: Code[20]; printLabels: Boolean; printerId: Code[50]): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        exit(ReceiptMgmt.CreateBulkLPDistribution(
            Rec, lineNo, expectedQty, distributionJson, lpTemplateCode, printLabels, printerId));
    end;

    /// <summary>
    /// BADE (14 Eki 2026): birden çok ürünü aynı paletlere dağıtır (karma palet).
    /// distributionJson: {"lines":[{lineNo, expectedQty, lotNo, supplierLotNo, expiryDate}],
    /// "pallets":[{"items":[{lineNo, quantity}]}]}. Paletler boş taslak LP olarak açılır,
    /// ürünler Mal Kabulü Kaydet ile yazılır.
    /// </summary>
    [ServiceEnabled]
    procedure createMixedLPDistribution(distributionJson: Text; lpTemplateCode: Code[20]): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        exit(ReceiptMgmt.CreateMixedLPDistribution(Rec, distributionJson, lpTemplateCode));
    end;

    /// <summary>
    /// Satırın hazırlanmış Palet LP ya da karma palet dağıtımını geri alır (taslak
    /// LP'ler bozulur, satırın kabul miktarı sıfırlanır).
    /// </summary>
    [ServiceEnabled]
    procedure cancelLPDistribution(lineNo: Integer): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
    begin
        exit(ReceiptMgmt.CancelLPDistribution(Rec, lineNo));
    end;

    [ServiceEnabled]
    procedure post(print: Boolean; invoice: Boolean)
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        ReceiptMgmt.PostReceipt(Rec, print, invoice);
    end;

    [ServiceEnabled]
    procedure postToPrinter(print: Boolean; invoice: Boolean; printerId: Code[50])
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        ReceiptMgmt.PostReceipt(Rec, print, invoice, '', printerId);
    end;

    [ServiceEnabled]
    procedure postAndCloseLP(print: Boolean; invoice: Boolean; printerId: Code[50]; lpPrinterId: Code[50])
    begin
        postAndCloseLPWithMte(print, invoice, printerId, lpPrinterId, '');
    end;

    [ServiceEnabled]
    procedure postAndCloseLPWithMte(print: Boolean; invoice: Boolean; printerId: Code[50]; lpPrinterId: Code[50]; optionsJson: Text)
    var
        Setup: Record "DOPSWHS Setup";
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LegacyWI: Codeunit "DOPSWHS Legacy WI Publisher";
        DocNo: Code[20];
        PrintLpLabels: Boolean;
    begin
        DocNo := Rec."No.";
        LegacyWI.FireGetReceiptDocument(DocNo);
        // BADE (16 Eyl 2026): Kurulum "Manual Receipt Label Print" açıkken
        // etiket kayıtla basılmaz; operatör kayıt sonrası "Etiket Yazdır" der.
        PrintLpLabels := true;
        if Setup.Get('') then
            PrintLpLabels := not Setup."Manual Receipt Label Print";
        ReceiptMgmt.PostReceiptAndCloseLP(Rec, print, invoice, '', printerId, PrintLpLabels, lpPrinterId, optionsJson);
    end;

    /// <summary>
    /// BADE gibi tenant'larda mal kabul postu plaka + sürücü ister. Terminal bu
    /// aksiyonla başlığı doldurur; alanlar yoksa BC anlaşılır hata döner.
    /// </summary>
    [ServiceEnabled]
    procedure setVehicleInfo(vehiclePlateNo: Text; driverCode: Code[20]; vendorShipmentNo: Text)
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
    begin
        ReceiptMgmt.SetVehicleInfo(Rec, vehiclePlateNo, driverCode, vendorShipmentNo);
    end;

    /// <summary>JSON dizisi [{code,name}] — tenant'ta sürücü tablosu yoksa [].</summary>
    [ServiceEnabled]
    procedure listVehicleDrivers(): Text
    var
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
    begin
        exit(ReceiptMgmt.ListVehicleDrivers());
    end;

    var
        SourceNo: Code[20];
        SourceType: Text[30];
        VendorSourceName: Text[100];
        DueDate: Date;
        PercentComplete: Decimal;
        VendorShipmentNo: Text[35];
        VehicleInfoRequired: Boolean;
        VehiclePlateNo: Text[50];
        DriverCode: Code[20];
        DriverName: Text[200];
        LpOpen: Boolean;
        MixedPalletSupported: Boolean;

    local procedure FillCalculatedFields()
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        PurchaseHeader: Record "Purchase Header";
        TransferHeader: Record "Transfer Header";
        LPHeader: Record "DOPSWHS LP Header";
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        TotalQty: Decimal;
        HandledQty: Decimal;
    begin
        Clear(SourceNo);
        Clear(SourceType);
        Clear(VendorSourceName);
        Clear(DueDate);
        Clear(PercentComplete);
        Clear(VendorShipmentNo);
        Clear(VehicleInfoRequired);
        Clear(VehiclePlateNo);
        Clear(DriverCode);
        Clear(DriverName);
        Clear(LpOpen);
        MixedPalletSupported := true;

        // Terminal yeniden açıldığında açık LP'yi bulabilsin; aksi halde ikinci
        // bir LP başlatılıyor. StopLP başlıktaki LP No.'yu silmez, o yüzden
        // "açık mı" ayrıca bildirilir.
        if Rec."DOPSWHS LP No." <> '' then
            if LPHeader.Get(Rec."DOPSWHS LP No.") then
                // Palet LP / karma palet taslağı açık durumda bekler ama aktif
                // (ürün eklenebilir) LP değildir; terminal LP Başlat'ı göstermeli.
                LpOpen := (LPHeader.Status = LPHeader.Status::Open) and not LPHeader."Receipt Tracking Staged";

        VendorShipmentNo := CopyStr(ReceiptMgmt.GetTenantHeaderField(Rec, 'Vendor Shipment No.'), 1, MaxStrLen(VendorShipmentNo));
        VehicleInfoRequired := ReceiptMgmt.VehicleInfoRequired(Rec);
        if VehicleInfoRequired then begin
            VehiclePlateNo := CopyStr(ReceiptMgmt.GetTenantHeaderField(Rec, 'Vehicle Plate No'), 1, MaxStrLen(VehiclePlateNo));
            DriverCode := CopyStr(ReceiptMgmt.GetTenantHeaderField(Rec, 'Driver Code'), 1, MaxStrLen(DriverCode));
            DriverName := CopyStr(
                DelChr(ReceiptMgmt.GetTenantHeaderField(Rec, 'Driver Name') + ' ' + ReceiptMgmt.GetTenantHeaderField(Rec, 'Driver Surname'), '<>', ' '),
                1, MaxStrLen(DriverName));
        end;

        WhseReceiptLine.SetRange("No.", Rec."No.");
        if WhseReceiptLine.FindSet() then
            repeat
                if SourceNo = '' then begin
                    SourceNo := WhseReceiptLine."Source No.";
                    SourceType := Format(WhseReceiptLine."Source Type");
                    DueDate := WhseReceiptLine."Due Date";
                end;
                TotalQty += WhseReceiptLine.Quantity;
                HandledQty += WhseReceiptLine."Qty. Received";
            until WhseReceiptLine.Next() = 0;

        if SourceType = Format(Database::"Purchase Line") then
            if PurchaseHeader.Get(PurchaseHeader."Document Type"::Order, SourceNo) then
                VendorSourceName := PurchaseHeader."Buy-from Vendor Name";
        if SourceType = Format(Database::"Transfer Line") then
            if TransferHeader.Get(SourceNo) then
                VendorSourceName := TransferHeader."Transfer-from Name";

        if TotalQty <> 0 then
            PercentComplete := Round(HandledQty / TotalQty * 100, 1);
    end;
    var
        AssignedUserName: Text[100];
}
