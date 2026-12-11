page 72092 "DOPSWHS Pick API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'pick';
    EntitySetName = 'picks';
    SourceTable = "Warehouse Activity Header";
    SourceTableView = where(Type = const(Pick));
    DelayedInsert = true;
    ODataKeyFields = "No.";
    InsertAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field(no; Rec."No.") { Caption = 'no'; Editable = false; }
                field(locationCode; Rec."Location Code") { Caption = 'locationCode'; Editable = false; }
                // SALT-OKUNUR: atama yalnızca claim/assignToMe (kural kontrollü) ya da
                // forceReassign (yönetici) uçlarından değişir. Alan yazılabilir kalsaydı
                // PATCH ile başkasının üstündeki toplama sessizce devralınabilirdi —
                // eş zamanlılık kontrollerinin tamamı atlanmış olurdu.
                field(assignedUserId; Rec."Assigned User ID") { Caption = 'assignedUserId'; Editable = false; }
                field(assignedUserName; AssignedUserName) { Caption = 'assignedUserName'; Editable = false; }
                field(pickMode; Rec."DOPSWHS Pick Mode") { Caption = 'pickMode'; Editable = false; }
                // ELOG: araç bilgisini sorumlu masadan girer; terminal salt-okunur gösterir.
                field(vehicleNo; Rec."DOPSWHS Vehicle No.") { Caption = 'vehicleNo'; Editable = false; }
                // Ana sepet: terminal toplamaya başlarken PATCH'ler; ekrandan
                // çıkıp girince kaybolmasın diye kalıcı. Paketleme de okur.
                field(productionLpStaged; Rec."DOPSWHS Prod LP Staged") { Editable = false; }
                field(productionStageBin; Rec."DOPSWHS Prod Stage Bin") { Editable = false; }
                field(mainLpNo; Rec."DOPSWHS Main LP No.") { Caption = 'mainLpNo'; Editable = false; }
                field(sourceNo; SourceNo) { Caption = 'sourceNo'; }
                // DKC'deki gibi (11 Ara 2026): toplamanın çekildiği bütün kaynak belgeler, "Satış siparişi: SS0001 · …".
                field(sourceSummary; SourceSummary) { Caption = 'sourceSummary'; }
                field(status; StatusText) { Caption = 'status'; }
                field(dueDate; DueDate) { Caption = 'dueDate'; }
                field(percentComplete; PercentComplete) { Caption = 'percentComplete'; }
                part(lines; "DOPSWHS Pick Line API")
                {
                    Caption = 'lines';
                    EntityName = 'pickLine';
                    EntitySetName = 'pickLines';
                    SubPageLink = "Activity Type" = field(Type), "No." = field("No.");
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
        FilterMgmt.ApplyForCurrentUser(RecRef, Enum::"DOPSWHS App Filter Entity"::Pick);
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
    procedure assignToMe()
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.AssignToMe(Rec);
    end;

    /// <summary>
    /// Terminaldeki "Üzerime Al" — WMS oturumundaki operatör kendi adına üstlenir.
    /// Toplama başka bir operatördeyse reddedilir (bkz. PickMgmt.ClaimPick).
    /// </summary>
    [ServiceEnabled]
    procedure claim(userId: Code[50])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.ClaimPick(Rec, userId, ClaimReasonLbl);
    end;

    [ServiceEnabled]
    procedure startShippingLP(lpTemplateCode: Code[20]): Code[20]
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        // Sevk LP'si açmak toplamanın parçası: belge bu operatörde olmalı.
        // (StartShippingLP masadaki Warehouse Pick kartından da çağrıldığı için
        // kontrol codeunit'e değil, terminale bakan bu uca konuldu.)
        PickMgmt.EnsurePickOperator(Rec);
        exit(PickMgmt.StartShippingLP(Rec, lpTemplateCode));
    end;

    [ServiceEnabled]
    procedure startProductionLPFor(userId: Code[50]; lpTemplateCode: Code[20]): Code[20]
    var
        Mgt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        exit(Mgt.StartProductionLPFor(Rec, userId, lpTemplateCode));
    end;

    [ServiceEnabled]
    procedure prepareProductionLPFor(userId: Code[50]; targetBinCode: Code[20]; palletPlan: Text)
    var
        Mgt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        Mgt.PrepareProductionLPFor(Rec, userId, targetBinCode, palletPlan);
    end;

    [ServiceEnabled]
    procedure deliverProductionLPFor(userId: Code[50]; targetBinCode: Code[20]; palletPlan: Text)
    var
        Mgt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        Mgt.DeliverProductionLPFor(Rec, userId, targetBinCode, palletPlan);
    end;

    [ServiceEnabled]
    procedure stopShippingLP(lpNo: Code[20]; printLabel: Boolean): Code[18]
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.EnsurePickOperator(Rec);
        exit(PickMgmt.StopShippingLP(Rec, lpNo, printLabel));
    end;

    [ServiceEnabled]
    procedure stopShippingLPToPrinter(lpNo: Code[20]; printLabel: Boolean; printerId: Code[50]): Code[18]
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.EnsurePickOperator(Rec);
        exit(PickMgmt.StopShippingLP(Rec, lpNo, printLabel, printerId));
    end;

    [ServiceEnabled]
    procedure markShort(lineNo: Integer; qty: Decimal; reasonCode: Code[20])
    var
        PickLine: Record "Warehouse Activity Line";
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickLine.Get(Rec.Type, Rec."No.", lineNo);
        PickMgmt.RegisterShortPick(PickLine, qty, reasonCode);
    end;

    /// <summary>
    /// Satır onayı — operatör kimliğiyle. Paylaşımlı BC hesabında sahipliği kesin
    /// doğrulayan tek yol budur (pickLines PATCH yolu kimlik taşımaz).
    /// </summary>
    [ServiceEnabled]
    procedure confirmLine(lineNo: Integer; qtyToHandle: Decimal; lotNo: Code[50]; sourceLpNo: Code[20]; userId: Code[50])
    var
        PickLine: Record "Warehouse Activity Line";
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickLine.Get(Rec.Type, Rec."No.", lineNo);
        PickMgmt.ConfirmPickLineFor(PickLine, qtyToHandle, lotNo, sourceLpNo, userId);
    end;

    /// <summary>
    /// Bu satır için okutulabilecek kaynak paletler (raf + palet + lot +
    /// paletteki miktar). Terminal, operatörü sıradaki palete yönlendirmek ve
    /// okutulan paleti sunucuya gitmeden önce elemek için kullanır.
    /// Salt-okunur; belge sahipliği aranmaz çünkü hiçbir kaydı değiştirmez.
    /// </summary>
    [ServiceEnabled]
    procedure pickLineSources(lineNo: Integer): Text
    var
        PickLine: Record "Warehouse Activity Line";
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickLine.Get(Rec.Type, Rec."No.", lineNo);
        exit(PickMgmt.ListPickLineSources(PickLine));
    end;

    [ServiceEnabled]
    procedure register()
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.RegisterPick(Rec);
    end;

    /// <summary>
    /// Terminalin kullanması gereken strict kayıt yolu. userId WMS oturumundaki
    /// operatördür; shared BC hesabıyla yanlış operatör adına register engellenir.
    /// </summary>
    [ServiceEnabled]
    procedure registerFor(userId: Code[50])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.RegisterPickFor(Rec, userId);
    end;

    /// <summary>Register exactly the scanned LP quantities in one transaction.</summary>
    [ServiceEnabled]
    procedure registerScannedFor(userId: Code[50]; palletPlan: Text)
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.RegisterScannedPickFor(Rec, userId, palletPlan);
    end;

    /// <summary>Explicit capability for intact production LP registration.</summary>
    [ServiceEnabled]
    procedure registerProductionPalletsFor(userId: Code[50]; palletPlan: Text)
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.RegisterProductionPalletsFor(Rec, userId, palletPlan);
    end;

    /// <summary>
    /// Genel DELETE yerine kontrollü iptal: yalnız atanmış operatör ve henüz
    /// hareket kaydetmemiş açık pick için çalışır.
    /// </summary>
    [ServiceEnabled]
    procedure cancelFor(userId: Code[50])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.CancelPickFor(Rec, userId);
    end;

    /// <summary>
    /// Terminal bu ucu YALNIZCA kendine atama için çağırır ("Bana Ata"/"Üzerine Al",
    /// userId = oturumdaki operatör). Bu yüzden zorla devretme değil, kural
    /// kontrollü üstlenme (ClaimPick) çalıştırılır: belge başkasındaysa reddedilir.
    /// Zorla devretme masa tarafındadır (Warehouse Pick kartı, Toplanacak
    /// Siparişler, Pick Board) ve API'de forceReassign ucundan yapılır.
    /// </summary>
    [ServiceEnabled]
    procedure reassign(userId: Code[50]; reason: Text[250])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.ClaimPick(Rec, userId, reason);
    end;

    /// <summary>Yönetici yolu: belgeyi başka bir operatörden zorla devralır/devreder.</summary>
    [ServiceEnabled]
    procedure forceReassign(userId: Code[50]; reason: Text[250])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.ReassignPick(Rec, userId, reason);
    end;

    // ELOG: sipariş başına tote (sepet) bağlama — bkz. "DOPSWHS Pick Tote Assignment".
    // Sahiplik kontrolü PickMgmt.AssignTote içinde (EnsurePickOperator).
    [ServiceEnabled]
    procedure assignTote(sourceOrderNo: Code[20]; lpNo: Code[20])
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        PickMgmt.AssignTote(Rec, sourceOrderNo, lpNo);
    end;

    [ServiceEnabled]
    procedure toteForOrder(sourceOrderNo: Code[20]): Code[20]
    var
        PickMgmt: Codeunit "DOPSWHS Pick Mgmt";
    begin
        exit(PickMgmt.GetToteForOrder(Rec."No.", sourceOrderNo));
    end;

    var
        SourceNo: Code[20];
        SourceSummary: Text;
        DueDate: Date;
        PercentComplete: Decimal;
        StatusText: Text[30];
        ClaimReasonLbl: Label 'Terminalden üzerine alındı.';

    local procedure SourceDocumentCaption(SourceType: Integer; SourceSubtype: Integer; SourceDocNo: Code[20]): Text
    begin
        if SourceDocNo = '' then
            exit('');
        case SourceType of
            Database::"Sales Line":
                if SourceSubtype = 1 then
                    exit('Satış siparişi: ' + SourceDocNo);
            Database::"Prod. Order Component", Database::"Prod. Order Line":
                if SourceSubtype = 3 then
                    exit('Serbest bırakılmış üretim emri: ' + SourceDocNo);
            Database::"Job Planning Line":
                exit('Proje: ' + SourceDocNo);
        end;
        exit('Kaynak belge: ' + SourceDocNo);
    end;

    local procedure FillCalculatedFields()
    var
        PickLine: Record "Warehouse Activity Line";
        Sources: List of [Text];
        SourceText: Text;
        TotalQty: Decimal;
        HandledQty: Decimal;
    begin
        Clear(SourceNo);
        Clear(SourceSummary);
        Clear(DueDate);
        Clear(PercentComplete);
        Clear(StatusText);

        PickLine.SetRange("Activity Type", Rec.Type);
        PickLine.SetRange("No.", Rec."No.");
        PickLine.SetRange("Action Type", PickLine."Action Type"::Take);
        if PickLine.FindSet() then
            repeat
                if SourceNo = '' then begin
                    SourceNo := PickLine."Source No.";
                    DueDate := PickLine."Due Date";
                end;
                SourceText := SourceDocumentCaption(PickLine."Source Type", PickLine."Source Subtype", PickLine."Source No.");
                if (SourceText <> '') and (not Sources.Contains(SourceText)) then begin
                    Sources.Add(SourceText);
                    if SourceSummary <> '' then
                        SourceSummary += ' · ';
                    SourceSummary += SourceText;
                end;
                TotalQty += PickLine.Quantity;
                // BC yeni toplamada "Qty. to Handle" alanını önceden doldurur;
                // ilerleme ve durum gerçekten kaydedilmiş (register) miktara bakmalı,
                // yoksa hiç okutma yapılmamış belge %100 / Done görünür.
                HandledQty += PickLine."Qty. Handled";
            until PickLine.Next() = 0;

        if TotalQty > 0 then begin
            PercentComplete := Round(HandledQty / TotalQty * 100, 1);
            if PercentComplete > 100 then
                PercentComplete := 100;
        end;

        // Warehouse Activity Header has no lifecycle status that maps cleanly
        // to the handheld contract. Derive the stable API values from the
        // actual Take-line progress and assignment instead of returning blank.
        if (TotalQty > 0) and (HandledQty >= TotalQty) then
            StatusText := 'Done'
        else
            if (HandledQty > 0) or (Rec."Assigned User ID" <> '') then
                StatusText := 'InProgress'
            else
                StatusText := 'Open';
    end;
    var
        AssignedUserName: Text[100];
}
