codeunit 72043 "DOPSWHS Receipt Mgmt"
{
    Access = Public;
    // Kayıt sonrası put-away doğrulama/oluşturma ve LP damgalama kayıtlı
    // tablolara yazar; terminal kullanıcısının lisansı bunlara doğrudan izin
    // vermeyebilir. Dolaylı izinle akış kullanıcı lisansından bağımsız çalışır.
    Permissions =
        tabledata "Reservation Entry" = rimd,
        tabledata "Whse. Item Tracking Line" = rimd,
        tabledata "Lot No. Information" = rimd,
        tabledata "Purchase Header" = r,
        tabledata "Posted Whse. Receipt Header" = rm,
        tabledata "Posted Whse. Receipt Line" = rm,
        tabledata "Warehouse Activity Header" = rim,
        tabledata "Warehouse Activity Line" = rim,
        tabledata "DOPSWHS LP Header" = rm,
        tabledata "DOPSWHS LP Line" = rmd,
        tabledata "DOPSWHS Receipt Mixed Alloc." = rimd;

    /// <summary>Geriye dönük imza: operatör kimliği belgenin atamasından okunur.</summary>
    procedure PostReceipt(var WhseReceiptHeader: Record "Warehouse Receipt Header"; PrintReport: Boolean; Invoice: Boolean)
    begin
        PostReceipt(WhseReceiptHeader, PrintReport, Invoice, '');
    end;

    /// <summary>
    /// Mal kabul kaydı. OperatorUserId = işlemi yapan WMS operatörü; terminal
    /// kimliği taşıyorsa buradan geçirir, taşımıyorsa belgeye atanmış kullanıcıya
    /// düşülür. NEDEN: BC'ye tüm çağrılar paylaşımlı servis hesabıyla geldiği
    /// için UserId() "kim postaladı" sorusunu cevaplamıyor.
    /// </summary>
    procedure PostReceipt(var WhseReceiptHeader: Record "Warehouse Receipt Header"; PrintReport: Boolean; Invoice: Boolean; OperatorUserId: Code[50])
    begin
        PostReceipt(WhseReceiptHeader, PrintReport, Invoice, OperatorUserId, '');
    end;

    procedure PostReceipt(var WhseReceiptHeader: Record "Warehouse Receipt Header"; PrintReport: Boolean; Invoice: Boolean; OperatorUserId: Code[50]; PrinterId: Code[50])
    begin
        PostReceiptAndCloseLP(WhseReceiptHeader, PrintReport, Invoice, OperatorUserId, PrinterId, false, '');
    end;

    procedure PostReceiptAndCloseLP(var WhseReceiptHeader: Record "Warehouse Receipt Header"; PrintReport: Boolean; Invoice: Boolean; OperatorUserId: Code[50]; PrinterId: Code[50]; PrintLpLabels: Boolean; LpPrinterId: Code[50])
    begin
        PostReceiptAndCloseLP(WhseReceiptHeader, PrintReport, Invoice, OperatorUserId, PrinterId, PrintLpLabels, LpPrinterId, '');
    end;

    procedure PostReceiptAndCloseLP(var WhseReceiptHeader: Record "Warehouse Receipt Header"; PrintReport: Boolean; Invoice: Boolean; OperatorUserId: Code[50]; PrinterId: Code[50]; PrintLpLabels: Boolean; LpPrinterId: Code[50]; MteOptionsJson: Text)
    var
        LPBinSync: Codeunit "DOPSWHS LP Bin Sync";
        WhseReceiptLine: Record "Warehouse Receipt Line";
        PostedWhseReceiptHeader: Record "Posted Whse. Receipt Header";
        WhsePostReceipt: Codeunit "Whse.-Post Receipt";
        LpPropagation: Codeunit "DOPSWHS LP Propagation";
        PrintDispatcher: Codeunit "DOPSWHS Print Dispatcher";
        Telemetry: Codeunit "DOPSWHS Telemetry";
        LpNo: Code[20];
        ReceiptNo: Code[20];
        PostedNo: Code[20];
        PutAwayNo: Code[20];
        LocationCode: Code[10];
        AssignedUserId: Code[50];
        ClosedLpNos: List of [Code[20]];
        ClosedLpNo: Code[20];
        ClosedLP: Record "DOPSWHS LP Header";
    begin
        if PrintReport then begin
            EnsureReceiptReportConfigured();
            PrintDispatcher.EnsureDocumentPrinter(PrinterId, Enum::"DOPSWHS IWX Report Usage"::Receipt);
        end;
        // Posting deletes the working receipt. Preserve the keys which are
        // needed to stamp the posted document and finish the LP afterwards.
        ReceiptNo := WhseReceiptHeader."No.";
        LpNo := WhseReceiptHeader."DOPSWHS LP No.";
        LocationCode := WhseReceiptHeader."Location Code";
        AssignedUserId := WhseReceiptHeader."Assigned User ID";
        Log('Receipt.Post', ReceiptNo, EffectiveOperator(OperatorUserId, WhseReceiptHeader."Assigned User ID"));
        // BADE'nin tenant özelleştirmesi post sırasında bu DateTime alanını
        // zorunlu kılıyor. Alan başka bir PTE'ye ait olduğundan derleme-zamanı
        // bağımlılığı kurmadan RecordRef ile bulup yalnız boşsa dolduruyoruz.
        // Alanın olmadığı diğer müşterilerde işlem standart akışta devam eder.
        EnsurePostingDate(WhseReceiptHeader);
        EnsureActualReceiptDateTime(WhseReceiptHeader);
        // BADE'nin mal kabul doğrulaması ayrıca Warehouse Receipt Header
        // üzerindeki "Vendor Shipment No." alanını zorunlu tutuyor. Satın
        // alma siparişinde bir tedarikçi irsaliye numarası varsa onu, yoksa
        // izlenebilir ve benzersiz kaynak sipariş numarasını kullanıyoruz.
        // Alan BADE PTE'sine ait olduğu için bağımlılık oluşturmadan
        // dinamik olarak dolduruluyor; diğer tenant'larda no-op kalır.
        EnsureVendorShipmentNo(WhseReceiptHeader);
        // LP numaraları taslakta boş palet olarak bekler. Ürün/lot/miktar ancak
        // bu kayıt transaction'ı başarıyla tamamlanacaksa LP içine yazılır;
        // daha sonraki bir Error tüm içerik eklemelerini de geri alır.
        PrepareReceiptLPs(ReceiptNo);
        EnsureReceiptLinesHaveLp(ReceiptNo, LpNo);
        // Daha eski mobil sürümler tedarikçi lotunu yalnız Lot No.
        // Information kartına yazıyordu. Hazırlanmış satırları da
        // yeniden giriş istemeden BADE takip kolonuna taşı.
        SyncSupplierLotsToReservations(WhseReceiptHeader);
        // Mobil dışından veya eski bir istemciden yazılmış takip satırları da
        // post sırasında geçmiş SKT ile stoğa girememelidir.
        EnsureReceiptExpirationDatesNotPast(WhseReceiptHeader);
        // BADE ayrıca plaka ve sürücü kodunu zorunlu tutuyor. Bunlar operatör
        // girdisidir (e-irsaliye verisi), varsayılan atanamaz. BC'nin İngilizce
        // TestField hatası yerine terminalin gösterebileceği net mesajla erken dur.
        EnsureVehicleInfoComplete(WhseReceiptHeader);
        // A terminal operator can post without first tapping "LP Kapat". An
        // open LP must be completed before the warehouse receipt disappears;
        // otherwise it cannot be assigned to the resulting put-away.
        EnsureReceiptLPsReady(ReceiptNo, LpNo, ClosedLpNos);
        // This distinguishes the standard posting deletion from an operator
        // cancelling the document. A posting error rolls this flag and every
        // LP status change back as one transaction.
        WhseReceiptHeader."DOPSWHS Posting In Progress" := true;
        WhseReceiptHeader.Modify(true);
        WhseReceiptLine.SetRange("No.", ReceiptNo);
        if WhseReceiptLine.FindFirst() then begin
            // Keep receipt posting, put-away verification and LP assignment in
            // one transaction. If the required put-away cannot be produced,
            // the API returns an error without leaving a half-posted receipt.
            WhsePostReceipt.SetSuppressCommit(true);
            WhsePostReceipt.SetHideValidationDialog(true);
            LPBinSync.EnterTerminalPosting();
            WhsePostReceipt.Run(WhseReceiptLine);
            LPBinSync.ExitTerminalPosting();
        end;

        // Partial posting may keep the working header. It must remain
        // cancellable after this successful wave.
        if WhseReceiptHeader.Get(ReceiptNo) then begin
            WhseReceiptHeader."DOPSWHS Posting In Progress" := false;
            WhseReceiptHeader.Modify(true);
        end;

        PostedWhseReceiptHeader.SetRange("Whse. Receipt No.", ReceiptNo);
        if PostedWhseReceiptHeader.FindLast() then
            PostedNo := PostedWhseReceiptHeader."No.";

        // Resolve every posted line from its source LP line. A header carries
        // only one active LP and is therefore not a valid source for receipts
        // containing multiple pallets/lots.
        LpPropagation.StampPostedReceiptLines(ReceiptNo, PostedNo);
        LpPropagation.StampPostedReceiptHeader(ReceiptNo, PostedNo);
        // The Item Jnl. event runs before the working warehouse receipt is fully
        // traceable and can miss the LP. At this point BC has created its exact
        // Posted Whse. Receipt Line -> Item Ledger Entry relations, so persist it
        // deterministically onto Item/Value Ledger Entries.
        LpPropagation.StampPostedReceiptLedgerEntries(PostedNo, '');

        // Standard BC normally creates this activity while posting. Validate
        // the result and retry through the official posted-receipt API when a
        // tenant customization suppresses the first attempt. Never report a
        // successful LP receipt while its required put-away is missing.
        PutAwayNo := EnsurePutAwayCreated(PostedNo, LocationCode, AssignedUserId);
        if PutAwayNo <> '' then begin
            // BADE (14 Eki 2026): yalnız bu dalgada kapanan LP'ler. Kısmi kabulde
            // önceki dalganın (yerleştirmesi bitmiş, tekrar Built) LP satırları
            // aynı mal kabul satırını gösterir ve bölmeyi bozuyordu.
            SplitPutAwayByReceiptLPs(ReceiptNo, PostedNo, ClosedLpNos);
            StampPutAwayWithLP(PostedNo);
            // LP satirlarini bolen/degistiren tenant subscriber'lari da calisip
            // bittikten sonra belge sahipligini son kez dogrula. Atama sessizce
            // kaybolursa mal kabul basarili donmemeli; ayni transaction geri alinmali.
            // BADE 1.14.1.152: Kurulum "Put-away Assignment" atanmamış diyorsa
            // yerleştirme boş bırakılır (bkz. ApplyPutAwayAssignment).
            ApplyPutAwayAssignment(PutAwayNo, AssignedUserId);
        end;

        if PrintReport then begin
            ClearLastError();
            if not QueuePostedReceiptPrint(PostedNo, PrinterId) then
                Telemetry.LogWarning(
                    'Print.ReceiptFailed',
                    CopyStr(StrSubstNo('Receipt %1 posted, but its print job could not be queued: %2', PostedNo, GetLastErrorText()), 1, 250),
                    EffectiveOperator(OperatorUserId, WhseReceiptHeader."Assigned User ID"));
        end;

        if PutAwayNo <> '' then
            AssignReceiptLPs(ReceiptNo, PostedNo, LpNo, Enum::"DOPSWHS Assigned Doc Type"::WhsePutaway, PutAwayNo)
        else
            AssignReceiptLPs(ReceiptNo, PostedNo, LpNo, Enum::"DOPSWHS Assigned Doc Type"::WhseReceipt, PostedNo);

        // Label output is deliberately last. The LP is closed and assigned
        // only if receipt posting succeeded; a cancelled/failed receipt can no
        // longer leave a labelled pallet carrying unposted stock.
        if PrintLpLabels then
            foreach ClosedLpNo in ClosedLpNos do
                if ClosedLP.Get(ClosedLpNo) then begin
                    ClearLastError();
                    if not TryPrintCombinedMteLabel(ClosedLP, LpPrinterId, MteOptionsJson) then
                        Telemetry.LogWarning(
                            'Print.ReceiptLpLabelsFailed',
                            CopyStr(StrSubstNo('%1 LP etiketi yazdırılamadı: %2', ClosedLpNo, GetLastErrorText()), 1, 250),
                            EffectiveOperator(OperatorUserId, AssignedUserId));
                end;
    end;

    local procedure EnsureActualReceiptDateTime(var WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        ReceiptRef: RecordRef;
        CandidateField: FieldRef;
        ExistingValue: DateTime;
        FieldIndex: Integer;
    begin
        ReceiptRef.GetTable(WhseReceiptHeader);
        for FieldIndex := 1 to ReceiptRef.FieldCount do begin
            CandidateField := ReceiptRef.FieldIndex(FieldIndex);
            // 1.14.1.186: alan BadeProduction'da "Actual Receipt DateTime" adıyla tanımlı;
            // başlığı yalnız Türkçe oturumda "Fiili Alış Tarihi - Saati" döner. Terminal
            // API oturumu İngilizce olduğundan yalnız başlığa bakmak alanı bulamıyor,
            // kayıt "zorunlu alan boş" ile düşüyordu (RE001387).
            if (CandidateField.Type = FieldType::DateTime) and
               ((CandidateField.Name = 'Actual Receipt DateTime') or
                (CandidateField.Name = 'Fiili Alış Tarihi - Saati') or
                (CandidateField.Caption = 'Fiili Alış Tarihi - Saati') or
                (CandidateField.Caption = 'Actual Receipt DateTime'))
            then begin
                ExistingValue := CandidateField.Value;
                if ExistingValue = 0DT then begin
                    CandidateField.Value := CurrentDateTime();
                    ReceiptRef.Modify(true);
                    ReceiptRef.SetTable(WhseReceiptHeader);
                end;
                exit;
            end;
        end;
    end;

    local procedure EnsureVendorShipmentNo(var WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        PurchaseHeader: Record "Purchase Header";
        ReceiptRef: RecordRef;
        CandidateField: FieldRef;
        VendorShipmentNo: Code[35];
        FieldIndex: Integer;
    begin
        WhseReceiptLine.SetRange("No.", WhseReceiptHeader."No.");
        WhseReceiptLine.SetRange("Source Type", Database::"Purchase Line");
        if not WhseReceiptLine.FindFirst() then
            exit;

        if PurchaseHeader.Get(PurchaseHeader."Document Type"::Order, WhseReceiptLine."Source No.") then
            VendorShipmentNo := PurchaseHeader."Vendor Shipment No.";
        if VendorShipmentNo = '' then
            VendorShipmentNo := CopyStr(WhseReceiptLine."Source No.", 1, MaxStrLen(VendorShipmentNo));

        ReceiptRef.GetTable(WhseReceiptHeader);
        for FieldIndex := 1 to ReceiptRef.FieldCount do begin
            CandidateField := ReceiptRef.FieldIndex(FieldIndex);
            if (CandidateField.Type in [FieldType::Code, FieldType::Text]) and
               ((CandidateField.Name = 'Vendor Shipment No.') or
                (CandidateField.Caption = 'Vendor Shipment No.'))
            then begin
                if Format(CandidateField.Value) = '' then begin
                    CandidateField.Value := CopyStr(VendorShipmentNo, 1, CandidateField.Length);
                    ReceiptRef.Modify(true);
                    ReceiptRef.SetTable(WhseReceiptHeader);
                end;
                exit;
            end;
        end;
    end;

    local procedure EnsurePostingDate(var WhseReceiptHeader: Record "Warehouse Receipt Header")
    begin
        if WhseReceiptHeader."Posting Date" <> 0D then
            exit;
        WhseReceiptHeader.Validate("Posting Date", WorkDate());
        WhseReceiptHeader.Modify(true);
    end;

    /// <summary>
    /// Tenant özelleştirmesi (BADE) mal kabul başlığında plaka ve sürücü kodu
    /// istiyorsa bunlar terminalden girilmiş olmalı. Alanlar yoksa no-op.
    /// </summary>
    local procedure EnsureVehicleInfoComplete(WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        Missing: Text;
    begin
        if not VehicleInfoRequired(WhseReceiptHeader) then
            exit;
        if GetTenantHeaderField(WhseReceiptHeader, VehiclePlateFieldTok) = '' then
            Missing := PlateTxt;
        if GetTenantHeaderField(WhseReceiptHeader, DriverCodeFieldTok) = '' then
            if Missing = '' then
                Missing := DriverTxt
            else
                Missing := Missing + ' ' + AndTxt + ' ' + DriverTxt;
        if Missing <> '' then
            Error(VehicleInfoMissingErr, Missing);
    end;

    /// <summary>True when the tenant's receipt header carries the BADE vehicle fields.</summary>
    procedure VehicleInfoRequired(WhseReceiptHeader: Record "Warehouse Receipt Header"): Boolean
    var
        ReceiptRef: RecordRef;
        PlateField: FieldRef;
        DriverField: FieldRef;
    begin
        ReceiptRef.GetTable(WhseReceiptHeader);
        exit(FindFieldByName(ReceiptRef, VehiclePlateFieldTok, PlateField) and
             FindFieldByName(ReceiptRef, DriverCodeFieldTok, DriverField));
    end;

    /// <summary>
    /// Başka bir PTE'ye ait başlık alanını adıyla okur; alan yoksa ''. NEDEN:
    /// BCWMS, BADE uzantısına derleme-zamanı bağımlılığı kurmadan aynı kodla
    /// tüm müşterilerde çalışmalı.
    /// </summary>
    procedure GetTenantHeaderField(WhseReceiptHeader: Record "Warehouse Receipt Header"; FieldName: Text): Text
    var
        ReceiptRef: RecordRef;
        TenantField: FieldRef;
    begin
        ReceiptRef.GetTable(WhseReceiptHeader);
        if not FindFieldByName(ReceiptRef, FieldName, TenantField) then
            exit('');
        exit(Format(TenantField.Value));
    end;

    /// <summary>
    /// Terminalden gelen araç/irsaliye başlık bilgisi. Validate ile sürücü adı
    /// vb. alanlar BADE tablo uzantısının OnValidate tetikleyicisinde dolar.
    /// </summary>
    procedure SetVehicleInfo(var WhseReceiptHeader: Record "Warehouse Receipt Header"; VehiclePlateNo: Text; DriverCode: Code[20]; VendorShipmentNo: Text)
    var
        ReceiptRef: RecordRef;
        Changed: Boolean;
    begin
        if not VehicleInfoRequired(WhseReceiptHeader) then
            Error(VehicleInfoUnsupportedErr);
        ReceiptRef.GetTable(WhseReceiptHeader);
        Changed := WriteFieldByName(ReceiptRef, VehiclePlateFieldTok, UpperCase(DelChr(VehiclePlateNo, '<>', ' ')));
        Changed := WriteFieldByName(ReceiptRef, DriverCodeFieldTok, DriverCode) or Changed;
        if DelChr(VendorShipmentNo, '<>', ' ') <> '' then
            Changed := WriteFieldByName(ReceiptRef, VendorShipmentFieldTok, DelChr(VendorShipmentNo, '<>', ' ')) or Changed;
        if Changed then begin
            ReceiptRef.Modify(true);
            ReceiptRef.SetTable(WhseReceiptHeader);
        end;
        Log('Receipt.VehicleInfo', StrSubstNo(VehicleInfoLogTxt, WhseReceiptHeader."No.", VehiclePlateNo, DriverCode), WhseReceiptHeader."Assigned User ID");
    end;

    /// <summary>
    /// Sürücü ana verisi BADE PTE'sinin tablosunda; bağımlılık kurmadan tablo
    /// adıyla açılır. Tablo yoksa boş JSON dizisi döner. Çıktı: [{code,name}].
    /// </summary>
    procedure ListVehicleDrivers(): Text
    var
        AllObj: Record AllObjWithCaption;
        DriverRef: RecordRef;
        CodeField: FieldRef;
        BlockedField: FieldRef;
        Drivers: JsonArray;
        Driver: JsonObject;
        Result: Text;
    begin
        AllObj.SetRange("Object Type", AllObj."Object Type"::Table);
        AllObj.SetRange("Object Name", VehicleDriverTableTok);
        if not AllObj.FindFirst() then
            exit('[]');
        DriverRef.Open(AllObj."Object ID");
        if not FindFieldByName(DriverRef, 'Code', CodeField) then
            exit('[]');
        if FindFieldByName(DriverRef, 'Blocked', BlockedField) then
            BlockedField.SetRange(false);
        if DriverRef.FindSet() then
            repeat
                Clear(Driver);
                Driver.Add('code', Format(CodeField.Value));
                Driver.Add('name', DriverDisplayName(DriverRef));
                Drivers.Add(Driver);
            until DriverRef.Next() = 0;
        DriverRef.Close();
        Drivers.WriteTo(Result);
        exit(Result);
    end;

    local procedure DriverDisplayName(var DriverRef: RecordRef): Text
    var
        NameField: FieldRef;
        SurnameField: FieldRef;
        FullName: Text;
    begin
        if FindFieldByName(DriverRef, 'Full Name', NameField) then
            FullName := Format(NameField.Value);
        if FullName = '' then begin
            if FindFieldByName(DriverRef, 'Name', NameField) then
                FullName := Format(NameField.Value);
            if FindFieldByName(DriverRef, 'Surname', SurnameField) then
                FullName := DelChr(FullName + ' ' + Format(SurnameField.Value), '<>', ' ');
        end;
        exit(FullName);
    end;

    local procedure FindFieldByName(var RecRef: RecordRef; FieldName: Text; var Found: FieldRef): Boolean
    var
        FieldIndex: Integer;
    begin
        for FieldIndex := 1 to RecRef.FieldCount do begin
            Found := RecRef.FieldIndex(FieldIndex);
            if (Found.Name = FieldName) or (Found.Caption = FieldName) then
                exit(true);
        end;
        exit(false);
    end;

    local procedure WriteFieldByName(var RecRef: RecordRef; FieldName: Text; NewValue: Text): Boolean
    var
        Target: FieldRef;
    begin
        if not FindFieldByName(RecRef, FieldName, Target) then
            exit(false);
        if not (Target.Type in [FieldType::Code, FieldType::Text]) then
            exit(false);
        if Format(Target.Value) = NewValue then
            exit(false);
        Target.Validate(CopyStr(NewValue, 1, Target.Length));
        exit(true);
    end;

    local procedure EnsureReceiptLPsReady(ReceiptNo: Code[20]; HeaderLpNo: Code[20]; var ClosedLpNos: List of [Code[20]])
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        ReceiptLPLine: Record "DOPSWHS LP Line";
        HeaderLP: Record "DOPSWHS LP Header";
        CheckedLPs: Dictionary of [Code[20], Boolean];
    begin
        // A receipt can survive several partial waves. Only LPs participating
        // in the current wave may be closed; earlier LPs are already assigned
        // to their put-away and must not block the next post.
        WhseReceiptLine.SetRange("No.", ReceiptNo);
        WhseReceiptLine.SetFilter("Qty. to Receive", '>0');
        WhseReceiptLine.SetFilter("DOPSWHS LP No.", '<>%1', '');
        if WhseReceiptLine.FindSet() then
            repeat
                if not CheckedLPs.ContainsKey(WhseReceiptLine."DOPSWHS LP No.") then begin
                    EnsureReceiptLPReady(WhseReceiptLine."DOPSWHS LP No.", ClosedLpNos);
                    CheckedLPs.Add(WhseReceiptLine."DOPSWHS LP No.", true);
                end;
            until WhseReceiptLine.Next() = 0;

        // Bulk distribution deliberately leaves the receipt-line LP field
        // blank because one line can own many physical pallets. After pending
        // contents are materialized, close every LP found through its exact
        // source metadata.
        ReceiptLPLine.SetRange("Source Document Type", ReceiptLPLine."Source Document Type"::WhseReceipt);
        ReceiptLPLine.SetRange("Source Document No.", ReceiptNo);
        ReceiptLPLine.SetFilter(Quantity, '>0');
        if ReceiptLPLine.FindSet() then
            repeat
                if not CheckedLPs.ContainsKey(ReceiptLPLine."LP No.") then
                    if HeaderLP.Get(ReceiptLPLine."LP No.") and
                       (HeaderLP.Status in [HeaderLP.Status::Open, HeaderLP.Status::Built])
                    then begin
                        EnsureReceiptLPReady(ReceiptLPLine."LP No.", ClosedLpNos);
                        CheckedLPs.Add(ReceiptLPLine."LP No.", true);
                    end;
            until ReceiptLPLine.Next() = 0;

        // Legacy clients may have only the active header LP. Ignore a stale
        // Assigned/Consumed reference left by an earlier partial wave.
        // Boş aktif LP kapatılmaz: içeriksiz, etiketli bir palet bırakıyordu.
        if (HeaderLpNo <> '') and (not CheckedLPs.ContainsKey(HeaderLpNo)) then
            if HeaderLP.Get(HeaderLpNo) then
                if HeaderLP.Status in [HeaderLP.Status::Open, HeaderLP.Status::Built] then begin
                    ReceiptLPLine.Reset();
                    ReceiptLPLine.SetRange("LP No.", HeaderLpNo);
                    if not ReceiptLPLine.IsEmpty() then
                        EnsureReceiptLPReady(HeaderLpNo, ClosedLpNos);
                end;
    end;

    local procedure EnsureReceiptLPReady(LpNo: Code[20]; var ClosedLpNos: List of [Code[20]])
    var
        LP: Record "DOPSWHS LP Header";
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        if LpNo = '' then
            exit;
        if not LP.Get(LpNo) then
            Error('%1 LP kaydı bulunamadığı için mal kabul tamamlanamadı.', LpNo);

        if LP.Status = LP.Status::Open then begin
            LPMgt.Stop(LP, false);
            ClosedLpNos.Add(LpNo);
        end;

        if LP.Status <> LP.Status::Built then
            Error('%1 LP''si mal kabul için uygun durumda değil. Mevcut durum: %2.', LpNo, Format(LP.Status));
    end;

    internal procedure PrepareReceiptLPs(ReceiptNo: Code[20])
    begin
        // Runs inside the posting transaction, without commits. LP contents and
        // tracking therefore roll back together if standard receipt posting fails.
        MaterializePendingReceiptLPs(ReceiptNo);
        PrepareLpReceiptTracking(ReceiptNo);
    end;

    local procedure MaterializePendingReceiptLPs(ReceiptNo: Code[20])
    var
        LP: Record "DOPSWHS LP Header";
        WhseReceiptLine: Record "Warehouse Receipt Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        PendingLpNos: List of [Code[20]];
        PendingLpNo: Code[20];
        LotNo: Code[50];
        SerialNo: Code[50];
        ExpiryDate: Date;
    begin
        LP.SetRange("Pending Receipt No.", ReceiptNo);
        if not LP.FindSet() then
            exit;
        repeat
            PendingLpNos.Add(LP."No.");
        until LP.Next() = 0;

        // Pending Receipt is part of the active key. Collect the LP numbers
        // first, then clear that key safely while materializing each pallet.
        foreach PendingLpNo in PendingLpNos do begin
            LP.Get(PendingLpNo);
            // Satır no 0 = karma palet taslağı: içerik LP'ye bağlı mal kabul
            // satırlarından okunur (bir LP'de birden çok ürün/satır). Karma
            // palet dağıtımında (14 Eki 2026) içerik dağıtım planından gelir.
            if LP."Pending Receipt Line No." = 0 then begin
                if MixedAllocationExists(LP."No.") then
                    MaterializeMixedReceiptLP(LP, ReceiptNo)
                else
                    MaterializeMultiLineReceiptLP(LP, ReceiptNo);
            end else begin
                if not WhseReceiptLine.Get(ReceiptNo, LP."Pending Receipt Line No.") then
                    Error('%1 LP''sinin bekleyen mal kabul satırı bulunamadı.', LP."No.");
                // Partial posting may deliberately leave another receipt line at
                // zero. Its empty LP draft must wait for the next receipt wave.
                if WhseReceiptLine."Qty. to Receive" > 0 then begin
                    if LP."Planned Quantity" <= 0 then
                        Error('%1 LP''sinin bekleyen miktarı geçersizdir.', LP."No.");
                    if LP.Status = LP.Status::Built then
                        LPMgt.Reopen(LP);
                    if LP.Status <> LP.Status::Open then
                        Error('%1 LP''si mal kabul kaydı için açık durumda değil.', LP."No.");

                    if LP."Receipt Tracking Staged" then begin
                        LotNo := LP."Pending Receipt Lot No.";
                        Clear(SerialNo);
                        ExpiryDate := LP."Pending Receipt Expiry";
                    end else
                        GetItemTracking(WhseReceiptLine, LotNo, SerialNo, ExpiryDate);
                    LPMgt.AddLine(
                        LP, WhseReceiptLine."Item No.", WhseReceiptLine."Unit of Measure Code",
                        LP."Planned Quantity", LotNo, SerialNo, ExpiryDate);
                    StampReceiptSourceOnLastLpLine(LP."No.", WhseReceiptLine);
                    Clear(LP."Pending Receipt No.");
                    LP."Pending Receipt Line No." := 0;
                    ClearPendingReceiptTracking(LP);
                    LP.Modify(true);
                end;
            end;
        end;
    end;

    /// <summary>
    /// BADE (8 Eki 2026): şişe + kapak gibi farklı ürünler fiziksel olarak tek
    /// palettedir. Taslak LP'ye bağlı her mal kabul satırı, kayıt
    /// transaction'ı içinde kendi miktarı ve takip bilgisiyle LP'ye yazılır.
    /// </summary>
    local procedure MaterializeMultiLineReceiptLP(var LP: Record "DOPSWHS LP Header"; ReceiptNo: Code[20])
    var
        ReceiptLine: Record "Warehouse Receipt Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LotNo: Code[50];
        SerialNo: Code[50];
        ExpiryDate: Date;
    begin
        ReceiptLine.SetRange("No.", ReceiptNo);
        ReceiptLine.SetRange("DOPSWHS LP No.", LP."No.");
        if ReceiptLine.IsEmpty() then begin
            // Satırlar başka LP'ye taşındı ya da LP'den çıkarıldı: taslak serbest kalır.
            ReleaseReceiptDraft(LP);
            exit;
        end;
        ReceiptLine.SetFilter("Qty. to Receive", '>0');
        // Kısmi kayıtta palet tamamen dışarıda kaldıysa sonraki dalgayı bekler.
        if ReceiptLine.IsEmpty() then
            exit;
        if LP.Status = LP.Status::Built then
            LPMgt.Reopen(LP);
        if LP.Status <> LP.Status::Open then
            Error('%1 LP''si mal kabul kaydı için açık durumda değil.', LP."No.");
        ReceiptLine.FindSet();
        repeat
            GetItemTracking(ReceiptLine, LotNo, SerialNo, ExpiryDate);
            LPMgt.AddLine(
                LP, ReceiptLine."Item No.", ReceiptLine."Unit of Measure Code",
                ReceiptLine."Qty. to Receive", LotNo, SerialNo, ExpiryDate);
            StampReceiptSourceOnLastLpLine(LP."No.", ReceiptLine);
        until ReceiptLine.Next() = 0;
        // Bu dalgada nakledilmeyen satırlar kapanan bu palete sonradan eklenemez.
        ReceiptLine.SetRange("Qty. to Receive", 0);
        ReceiptLine.ModifyAll("DOPSWHS LP No.", '', false);
        LP.Get(LP."No.");
        ReleaseReceiptDraft(LP);
    end;

    local procedure ReleaseReceiptDraft(var LP: Record "DOPSWHS LP Header")
    begin
        Clear(LP."Pending Receipt No.");
        LP."Pending Receipt Line No." := 0;
        LP."Planned Quantity" := 0;
        ClearPendingReceiptTracking(LP);
        LP.Modify(true);
    end;

    local procedure IsMultiLineReceiptDraft(LpNo: Code[20]; ReceiptNo: Code[20]): Boolean
    var
        LP: Record "DOPSWHS LP Header";
    begin
        if (LpNo = '') or (ReceiptNo = '') then
            exit(false);
        if not LP.Get(LpNo) then
            exit(false);
        exit((LP."Pending Receipt No." = ReceiptNo) and (LP."Pending Receipt Line No." = 0));
    end;

    local procedure KeepsClosedDraftLp(StoredLpNo: Code[20]; ReceiptNo: Code[20]; RequestedLpNo: Code[20]): Boolean
    var
        LP: Record "DOPSWHS LP Header";
    begin
        if not IsMultiLineReceiptDraft(StoredLpNo, ReceiptNo) then
            exit(false);
        if RequestedLpNo = '' then
            exit(true);
        if RequestedLpNo = StoredLpNo then
            exit(false);
        LP.Get(StoredLpNo);
        exit(LP.Status = LP.Status::Built);
    end;

    /// <summary>
    /// BADE (8 Eki 2026): "LP Başlat"tan önce miktarı girilmiş satırlar,
    /// terminal operatörün onayıyla açık LP'ye bağlanır. Sunucu "hazır" satırı
    /// kendisi tahmin etmez; BC yeni belgede Alınacak Miktar'ı önceden doldurabilir.
    /// </summary>
    procedure AttachLinesToLp(var WhseReceiptHeader: Record "Warehouse Receipt Header"; LpNo: Code[20]; LineNos: List of [Integer]): Integer
    var
        LP: Record "DOPSWHS LP Header";
        ReceiptLine: Record "Warehouse Receipt Line";
        PendingLP: Record "DOPSWHS LP Header";
        LineNo: Integer;
        AttachedCount: Integer;
    begin
        Log('Receipt.AttachLinesToLp', WhseReceiptHeader."No.", WhseReceiptHeader."Assigned User ID");
        if not LP.Get(LpNo) then
            Error('%1 LP kaydı bulunamadı.', LpNo);
        if LP.Status <> LP.Status::Open then
            Error('%1 LP''si açık değil. Satırları eklemek için yeni LP başlatın.', LpNo);
        foreach LineNo in LineNos do begin
            if not ReceiptLine.Get(WhseReceiptHeader."No.", LineNo) then
                Error('%1 mal kabul belgesinde %2 satırı bulunamadı.', WhseReceiptHeader."No.", LineNo);
            if ReceiptLine."Qty. to Receive" <= 0 then
                Error('%1 satırında alınacak miktar yok.', LineNo);
            PendingLP.SetRange("Pending Receipt No.", ReceiptLine."No.");
            PendingLP.SetRange("Pending Receipt Line No.", ReceiptLine."Line No.");
            if not PendingLP.IsEmpty() then
                Error('%1 satırı Palet LP dağıtımıyla hazırlandı; başka LP''ye eklenemez.', LineNo);
            if LineHasMixedAllocation(ReceiptLine."No.", ReceiptLine."Line No.") then
                Error('%1 satırı karma palet dağıtımıyla hazırlandı; başka LP''ye eklenemez.', LineNo);
            if (ReceiptLine."DOPSWHS LP No." <> '') and (ReceiptLine."DOPSWHS LP No." <> LpNo) then
                Error('%1 satırı zaten %2 LP''sinde.', LineNo, ReceiptLine."DOPSWHS LP No.");
            LP.Get(LpNo);
            BindLpToReceiptBin(LP, ReceiptLine);
            ReceiptLine."DOPSWHS LP No." := LpNo;
            ReceiptLine.Modify(true);
            LP.Get(LpNo);
            StageReceiptLP(LP, ReceiptLine, ReceiptLine."Qty. to Receive");
            AttachedCount += 1;
        end;
        WhseReceiptHeader.Get(WhseReceiptHeader."No.");
        if WhseReceiptHeader."DOPSWHS LP No." = '' then begin
            WhseReceiptHeader."DOPSWHS LP No." := LpNo;
            WhseReceiptHeader.Modify(true);
        end;
        exit(AttachedCount);
    end;

    /// <summary>
    /// LP ile çalışılan belgede LP'siz satır nakledilmez: canlıda stok LP'siz
    /// girip LP boş kalmıştı. Palet LP dağıtımı satırları kendi LP satırlarıyla sayılır.
    /// </summary>
    internal procedure EnsureReceiptLinesHaveLp(ReceiptNo: Code[20]; HeaderLpNo: Code[20])
    var
        ReceiptLine: Record "Warehouse Receipt Line";
        MissingLines: Text;
    begin
        if HeaderLpNo = '' then
            exit;
        ReceiptLine.SetRange("No.", ReceiptNo);
        ReceiptLine.SetFilter("Qty. to Receive", '>0');
        ReceiptLine.SetRange("DOPSWHS LP No.", '');
        if ReceiptLine.FindSet() then
            repeat
                if not LineHasOpenReceiptLp(ReceiptLine) then begin
                    if MissingLines <> '' then
                        MissingLines += ', ';
                    MissingLines += StrSubstNo('%1 (%2)', ReceiptLine."Line No.", ReceiptLine."Item No.");
                end;
            until ReceiptLine.Next() = 0;
        if MissingLines <> '' then
            Error(
                'Şu satırlar bir LP''ye bağlı değil: %1. LP Başlat ile satırları bir LP''ye ekleyin veya miktarlarını sıfırlayın.',
                MissingLines);
    end;

    /// <summary>
    /// Bu kayıtta dolan (açık) bir LP'de satırın içeriği var mı? Önceki dalganın
    /// LP satırları aynı mal kabul satırını gösterir; onlar LP'siz satırı örtmemeli.
    /// </summary>
    local procedure LineHasOpenReceiptLp(ReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        LPLine: Record "DOPSWHS LP Line";
        LPHeader: Record "DOPSWHS LP Header";
    begin
        LPLine.SetRange("Source Document Type", LPLine."Source Document Type"::WhseReceipt);
        LPLine.SetRange("Source Document No.", ReceiptLine."No.");
        LPLine.SetRange("Source Document Line No.", ReceiptLine."Line No.");
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                if LPHeader.Get(LPLine."LP No.") and (LPHeader.Status = LPHeader.Status::Open) then
                    exit(true);
            until LPLine.Next() = 0;
        exit(false);
    end;

    /// <summary>
    /// Önceki sürümün tek satırlık LP taslağını karma palet taslağına çevirir.
    /// Yalnız satırın kendisi LP'yi gösteriyorsa (aktif LP akışı) güvenlidir;
    /// palet dağıtımı (Palet LP) taslakları kendi satırına bağlı kalır.
    /// </summary>
    local procedure ConvertToMultiLineDraft(var LP: Record "DOPSWHS LP Header"): Boolean
    var
        PendingLine: Record "Warehouse Receipt Line";
    begin
        // Karma palet planı LP Başlat taslağı değildir; LP Kapat ile kapatılmaz.
        if MixedAllocationExists(LP."No.") then
            exit(false);
        if LP."Pending Receipt Line No." = 0 then
            exit(true);
        if LP."Receipt Tracking Staged" then
            exit(false);
        if not PendingLine.Get(LP."Pending Receipt No.", LP."Pending Receipt Line No.") then
            exit(false);
        if PendingLine."DOPSWHS LP No." <> LP."No." then
            exit(false);
        LP."Pending Receipt Line No." := 0;
        LP."Planned Quantity" := DraftPlannedQuantity(LP."No.", LP."Pending Receipt No.");
        LP.Modify(true);
        exit(true);
    end;

    /// <summary>Karma taslakta LP kartının gösterdiği toplam: LP'ye bağlı satırların kabul miktarı.</summary>
    local procedure DraftPlannedQuantity(LpNo: Code[20]; ReceiptNo: Code[20]): Decimal
    var
        ReceiptLine: Record "Warehouse Receipt Line";
    begin
        ReceiptLine.SetRange("No.", ReceiptNo);
        ReceiptLine.SetRange("DOPSWHS LP No.", LpNo);
        ReceiptLine.CalcSums("Qty. to Receive");
        exit(ReceiptLine."Qty. to Receive");
    end;

    local procedure StageReceiptLP(var LP: Record "DOPSWHS LP Header"; WhseReceiptLine: Record "Warehouse Receipt Line"; Quantity: Decimal)
    var
        ExistingLPLine: Record "DOPSWHS LP Line";
    begin
        // Karma palet planlı taslağa satır bağlanırsa içerik kayıtta plandan
        // yazılır, bağlanan satır LP'siz stoğa girerdi.
        if MixedAllocationExists(LP."No.") then
            Error('%1 LP''si karma palet dağıtımına ait. Bu LP''ye ürün eklenemez; yeni LP başlatın.', LP."No.");
        if (LP."Pending Receipt No." <> '') and (LP."Pending Receipt No." <> WhseReceiptLine."No.") then
            Error('%1 LP''si %2 mal kabulünü bekliyor. Bu belge için yeni LP başlatın.', LP."No.", LP."Pending Receipt No.");
        // BADE (8 Eki 2026): bir LP aynı belgenin birden çok satırını (farklı
        // ürünleri) taşıyabilir. Önceki sürümün tek satırlık taslağı çevrilir.
        if (LP."Pending Receipt No." = WhseReceiptLine."No.") and
           (LP."Pending Receipt Line No." <> 0) and
           (LP."Pending Receipt Line No." <> WhseReceiptLine."Line No.")
        then
            if not ConvertToMultiLineDraft(LP) then
                Error(
                    '%1 LP''si %2 satırının palet dağıtımına ait. Bu LP''ye başka ürün eklenemez; yeni LP başlatın.',
                    LP."No.", LP."Pending Receipt Line No.");
        // "LP Kapat" ile kapatılmış taslak yalnız kendi satırının düzeltmesini kabul eder.
        if not ((LP.Status = LP.Status::Open) or
                ((LP.Status = LP.Status::Built) and IsMultiLineReceiptDraft(LP."No.", WhseReceiptLine."No.")))
        then
            Error('%1 LP''si açık değil. Mal kabul için yeni LP başlatın.', LP."No.");
        ExistingLPLine.SetRange("LP No.", LP."No.");
        if (LP."Pending Receipt No." = '') and (not ExistingLPLine.IsEmpty()) then
            Error(
                '%1 LP''sinde eski akıştan ürün bulunuyor. Çift miktar oluşmaması için bu belgeyi iptal edip yeni mal kabul açın.',
                LP."No.");

        if Quantity <= 0 then begin
            // Satır kayıttan çıkar; karma taslak diğer satırları için kalır.
            if LP."Pending Receipt Line No." = WhseReceiptLine."Line No." then begin
                Clear(LP."Pending Receipt No.");
                LP."Pending Receipt Line No." := 0;
                LP."Planned Quantity" := 0;
            end;
        end else begin
            // Miktar ve takip, kayıt anında LP'ye bağlı satırlardan okunur.
            LP."Pending Receipt No." := WhseReceiptLine."No.";
            LP."Pending Receipt Line No." := 0;
        end;
        if LP."Pending Receipt Line No." = 0 then
            LP."Planned Quantity" := DraftPlannedQuantity(LP."No.", WhseReceiptLine."No.");
        ClearPendingReceiptTracking(LP);
        LP.Modify(true);
    end;

    local procedure ClearPendingReceiptTracking(var LP: Record "DOPSWHS LP Header")
    begin
        Clear(LP."Pending Receipt Lot No.");
        Clear(LP."Pending Receipt Expiry");
        LP."Receipt Tracking Staged" := false;
    end;

    /// <summary>
    /// Removes only unposted LP contents owned completely by a cancelled
    /// warehouse receipt. Assigned/consumed LPs and mixed-document LPs are
    /// never touched, so posted stock history cannot be damaged by deletion.
    /// </summary>
    procedure CleanupCanceledReceiptLPs(ReceiptNo: Code[20])
    var
        OtherLPLine: Record "DOPSWHS LP Line";
        LP: Record "DOPSWHS LP Header";
        Mixed: Record "DOPSWHS Receipt Mixed Alloc.";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LpNos: Dictionary of [Code[20], Boolean];
        LpNo: Code[20];
        HasOtherSource: Boolean;
    begin
        if ReceiptNo = '' then
            exit;
        // İptal edilen belgenin karma palet planı da silinir; taslak LP'ler aşağıda bozulur.
        Mixed.SetRange("Receipt No.", ReceiptNo);
        if not Mixed.IsEmpty() then
            Mixed.DeleteAll(true);
        // 1.14.1.186: yalnız HÂLÂ bu mal kabulünü bekleyen taslak LP'ler temizlenir.
        // Önceki sürüm, satırında bu belge no'su yazan bütün LP'leri de topluyordu;
        // kısmen nakledilmiş bir ambar alış irsaliyesinin kalanı BC'den silinince
        // nakledilip rafa kaldırılmış LP'ler (ve içeriği o LP'lerden aktarılmış
        // başka LP'ler) bozuluyor, stok LP'siz kalıyordu (LP001703 ve ~50 LP).
        // Nakledilen LP'nin "Pending Receipt No." alanı kayıt anında boşaltılır;
        // dolayısıyla bu alan taslak ile stoktaki LP'yi kesin ayırır.
        LP.SetRange("Pending Receipt No.", ReceiptNo);
        if LP.FindSet() then
            repeat
                if not LpNos.ContainsKey(LP."No.") then
                    LpNos.Add(LP."No.", true);
            until LP.Next() = 0;
        LP.Reset();

        foreach LpNo in LpNos.Keys do
            if LP.Get(LpNo) and (LP."Pending Receipt No." = ReceiptNo) and
               (LP.Status in [LP.Status::Open, LP.Status::Built])
            then begin
                OtherLPLine.SetRange("LP No.", LpNo);
                HasOtherSource := false;
                if OtherLPLine.FindSet() then
                    repeat
                        if (OtherLPLine."Source Document Type" <> OtherLPLine."Source Document Type"::WhseReceipt) or
                           (OtherLPLine."Source Document No." <> ReceiptNo)
                        then
                            HasOtherSource := true;
                    until (OtherLPLine.Next() = 0) or HasOtherSource;
                if not HasOtherSource then begin
                    Clear(LP."Pending Receipt No.");
                    LP."Pending Receipt Line No." := 0;
                    LP."Planned Quantity" := 0;
                    ClearPendingReceiptTracking(LP);
                    LP.Modify(true);
                    LPMgt.Unbuild(LP);
                end;
            end;
    end;

    /// <summary>
    /// 1.14.1.150 (BADE, WRCPT): terminalde hazırlanmış taslak LP'ler, mal kabul
    /// BC'den kaydedilince (Whse.-Post Receipt başlığı tetiksiz siler) silinmiş
    /// belgeye bağlı, içi boş kalıyordu ve "Stoktan LP Oluştur"u engelliyordu.
    /// Yalnız: bekleyen mal kabulü artık bulunmayan, satırı olmayan, Açık veya
    /// Oluşturuldu durumundaki LP'ler bozulur. ApplyChanges = false: yalnız sayar.
    /// </summary>
    procedure CleanupOrphanDraftLPs(ApplyChanges: Boolean): Integer
    var
        LP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        WhseReceiptHeader: Record "Warehouse Receipt Header";
        Mixed: Record "DOPSWHS Receipt Mixed Alloc.";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LpNos: List of [Code[20]];
        ReceiptNos: List of [Code[20]];
        LpNo: Code[20];
        ReceiptNo: Code[20];
    begin
        LP.SetCurrentKey("Pending Receipt No.", "Pending Receipt Line No.");
        LP.SetFilter("Pending Receipt No.", '<>%1', '');
        LP.SetFilter(Status, '%1|%2', LP.Status::Open, LP.Status::Built);
        if LP.FindSet() then
            repeat
                if not WhseReceiptHeader.Get(LP."Pending Receipt No.") then begin
                    LPLine.SetRange("LP No.", LP."No.");
                    if LPLine.IsEmpty() then begin
                        LpNos.Add(LP."No.");
                        if not ReceiptNos.Contains(LP."Pending Receipt No.") then
                            ReceiptNos.Add(LP."Pending Receipt No.");
                    end;
                end;
            until LP.Next() = 0;
        if not ApplyChanges then
            exit(LpNos.Count());
        foreach ReceiptNo in ReceiptNos do begin
            Mixed.SetRange("Receipt No.", ReceiptNo);
            if not Mixed.IsEmpty() then
                Mixed.DeleteAll(true);
        end;
        foreach LpNo in LpNos do begin
            LP.Get(LpNo);
            Clear(LP."Pending Receipt No.");
            LP."Pending Receipt Line No." := 0;
            LP."Planned Quantity" := 0;
            ClearPendingReceiptTracking(LP);
            LP.Modify(true);
            LPMgt.Unbuild(LP);
        end;
        exit(LpNos.Count());
    end;

    local procedure EnsurePutAwayCreated(PostedReceiptNo: Code[20]; LocationCode: Code[10]; AssignedUserId: Code[50]): Code[20]
    var
        Location: Record Location;
        PostedWhseReceiptLine: Record "Posted Whse. Receipt Line";
        PutAwayNo: Code[20];
    begin
        if PostedReceiptNo = '' then
            Error('Mal kabul kaydedildi ancak oluşan kayıtlı mal kabul belgesi bulunamadı. İşlem geri alındı; tekrar deneyin.');

        if not Location.Get(LocationCode) then
            exit('');
        if not Location.RequirePutaway(LocationCode) then
            exit('');
        if Location."Use Put-away Worksheet" then
            exit('');

        PutAwayNo := FindPutAwayNo(PostedReceiptNo);
        if PutAwayNo <> '' then begin
            // BC yerleştirmeyi kendi postu sırasında ürettiyse burada erken
            // çıkılıyordu ve operatör ataması hiç yapılmıyordu: belge "Atanan: —"
            // kalıyor, terminalde "Bana atanan" listesinde görünmüyordu.
            ApplyPutAwayAssignment(PutAwayNo, AssignedUserId);
            exit(PutAwayNo);
        end;

        PostedWhseReceiptLine.SetRange("No.", PostedReceiptNo);
        PostedWhseReceiptLine.SetFilter(Quantity, '>0');
        PostedWhseReceiptLine.SetFilter(Status, '<>%1', PostedWhseReceiptLine.Status::"Completely Put Away");
        if PostedWhseReceiptLine.IsEmpty() then
            exit('');

        PostedWhseReceiptLine.SetHideValidationDialog(true);
        if LeavePutAwayUnassigned() then
            PostedWhseReceiptLine.CreatePutAwayDoc(PostedWhseReceiptLine, '')
        else
            PostedWhseReceiptLine.CreatePutAwayDoc(PostedWhseReceiptLine, AssignedUserId);

        PutAwayNo := FindPutAwayNo(PostedReceiptNo);
        if PutAwayNo = '' then
            Error(
                '%1 kayıtlı mal kabulü oluştu ancak zorunlu yerleştirme belgesi üretilemedi. Lokasyonun yerleştirme şablonu ve hedef raf kapasitesini kontrol edin; işlem geri alındı.',
                PostedReceiptNo);
        // Standart CreatePutAwayDoc "Assigned User ID"yi her zaman taşımıyor;
        // mal kabulü yapan operatör yerleştirmede de sahibi olsun (terminalde
        // "Bana atanan" listesi boş kalmasın). BADE 1.14.1.152: kurulum
        // atanmamış diyorsa boş bırakılır.
        ApplyPutAwayAssignment(PutAwayNo, AssignedUserId);
        exit(PutAwayNo);
    end;

    /// <summary>
    /// Satırı posttan çıkarır: "Qty. to Receive" (ve taban miktarı) 0 yapılır,
    /// satırın kendi doğrulama zinciri çalıştırılmadan. Kısmi mal kabulde
    /// okutulmayan satırların lot/seri zorunluluğu yüzünden tüm postun
    /// düşmesini önler.
    /// </summary>
    procedure ExcludeLineFromPost(var WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        WhseItemTrackingLine: Record "Whse. Item Tracking Line";
    begin
        if WhseReceiptLine."Qty. to Receive" = 0 then
            exit;
        WhseReceiptLine."Qty. to Receive" := 0;
        WhseReceiptLine."Qty. to Receive (Base)" := 0;
        WhseReceiptLine.Modify(false);
        // Satır posttan çıktıysa ona bağlı ambar izleme satırları da işlenmemeli.
        WhseItemTrackingLine.SetRange("Source Type", Database::"Warehouse Receipt Line");
        WhseItemTrackingLine.SetRange("Source ID", WhseReceiptLine."No.");
        WhseItemTrackingLine.SetRange("Source Ref. No.", WhseReceiptLine."Line No.");
        if WhseItemTrackingLine.FindSet() then
            repeat
                if WhseItemTrackingLine."Qty. to Handle (Base)" <> 0 then begin
                    WhseItemTrackingLine."Qty. to Handle (Base)" := 0;
                    WhseItemTrackingLine."Qty. to Handle" := 0;
                    WhseItemTrackingLine.Modify(false);
                end;
            until WhseItemTrackingLine.Next() = 0;
    end;

    /// <summary>
    /// BADE (23 Eki 2026, 1.14.1.152 - Merve): mal kabulü yapan ile yerleştirmeyi yapan
    /// farklı kişiler; terminal mal kabulünün ürettiği yerleştirme o kişiye atanınca
    /// "Atanan: OP..." görünüyor ve yerleştirmeci belgeyi alamıyordu. Kurulum
    /// "Put-away Assignment" atanmamış diyorsa (BADE varsayılanı) standart BC'nin mal
    /// kabul sahibinden kopyaladığı atama silinir; aksi halde eski davranış
    /// (EnsurePutAwayAssigned) sürer. Elle atama ("Bana Ata", BC'den atama) değişmez.
    /// </summary>
    procedure ApplyPutAwayAssignment(PutAwayNo: Code[20]; ReceiptOperatorId: Code[50])
    begin
        if LeavePutAwayUnassigned() then
            ClearPutAwayAssignment(PutAwayNo, ReceiptOperatorId)
        else
            EnsurePutAwayAssigned(PutAwayNo, ReceiptOperatorId);
    end;

    /// <summary>True: terminal mal kabulünün oluşturduğu yerleştirme atanmamış kalmalı.</summary>
    procedure LeavePutAwayUnassigned(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
        Edition: Codeunit "DOPSWHS Edition";
    begin
        if not Setup.Get('') then
            exit(Edition.Current() = 'BADE');
        case Setup."Put-away Assignment" of
            Setup."Put-away Assignment"::Unassigned:
                exit(true);
            Setup."Put-away Assignment"::"Receipt Operator":
                exit(false);
            else
                exit(Edition.Current() = 'BADE');
        end;
    end;

    /// <summary>
    /// Yalnız mal kabulü yapanın (veya hiç kimsenin) atamasını siler; başka bir
    /// kullanıcıya bilinçli yapılmış atamaya dokunmaz.
    /// </summary>
    local procedure ClearPutAwayAssignment(PutAwayNo: Code[20]; ReceiptOperatorId: Code[50])
    var
        WhseActivityHeader: Record "Warehouse Activity Header";
    begin
        if PutAwayNo = '' then
            exit;
        if not WhseActivityHeader.Get(WhseActivityHeader.Type::"Put-away", PutAwayNo) then
            Error('%1 yerleştirme belgesinin başlığı bulunamadı. Mal kabul işlemi geri alındı.', PutAwayNo);
        if WhseActivityHeader."Assigned User ID" = '' then
            exit;
        if (ReceiptOperatorId <> '') and (WhseActivityHeader."Assigned User ID" <> ReceiptOperatorId) then
            exit;
        WhseActivityHeader."Assigned User ID" := '';
        WhseActivityHeader."Assignment Date" := 0D;
        WhseActivityHeader."Assignment Time" := 0T;
        WhseActivityHeader.Modify(true);
    end;

    /// <summary>
    /// Mal kabulden uretilen yerleştirmenin sahibi, mal kabul belgesinin sahibiyle
    /// ayni olmalidir. Dogrudan atama, WMS yerel kullanicisinin Warehouse Employee
    /// tablosunda bulunmadigi kurulumlari destekler. Yazim sonrasi tekrar okuyarak
    /// subscriber kaynakli sessiz atama kaybini fail-safe hale getirir.
    /// </summary>
    procedure EnsurePutAwayAssigned(PutAwayNo: Code[20]; AssignedUserId: Code[50])
    var
        WhseActivityHeader: Record "Warehouse Activity Header";
    begin
        if (PutAwayNo = '') or (AssignedUserId = '') then
            exit;
        if not WhseActivityHeader.Get(WhseActivityHeader.Type::"Put-away", PutAwayNo) then
            Error('%1 yerleştirme belgesinin başlığı bulunamadı. Mal kabul işlemi geri alındı.', PutAwayNo);
        if WhseActivityHeader."Assigned User ID" = AssignedUserId then
            exit;
        WhseActivityHeader."Assigned User ID" := CopyStr(AssignedUserId, 1, MaxStrLen(WhseActivityHeader."Assigned User ID"));
        WhseActivityHeader.Modify(true);
        WhseActivityHeader.Get(WhseActivityHeader.Type::"Put-away", PutAwayNo);
        if WhseActivityHeader."Assigned User ID" <> AssignedUserId then
            Error(
                '%1 yerleştirme belgesi %2 kullanıcısına atanamadı. Mal kabul işlemi geri alındı.',
                PutAwayNo, AssignedUserId);
    end;

    local procedure FindPutAwayNo(PostedReceiptNo: Code[20]): Code[20]
    var
        WhseActivityLine: Record "Warehouse Activity Line";
    begin
        WhseActivityLine.SetRange("Activity Type", WhseActivityLine."Activity Type"::"Put-away");
        WhseActivityLine.SetRange("Whse. Document Type", WhseActivityLine."Whse. Document Type"::Receipt);
        WhseActivityLine.SetRange("Whse. Document No.", PostedReceiptNo);
        if WhseActivityLine.FindFirst() then
            exit(WhseActivityLine."No.");
        exit('');
    end;

    local procedure StampPutAwayWithLP(PostedReceiptNo: Code[20])
    var
        WhseActivityLine: Record "Warehouse Activity Line";
        ResolvedLpNo: Code[20];
    begin
        WhseActivityLine.SetRange("Activity Type", WhseActivityLine."Activity Type"::"Put-away");
        WhseActivityLine.SetRange("Whse. Document Type", WhseActivityLine."Whse. Document Type"::Receipt);
        WhseActivityLine.SetRange("Whse. Document No.", PostedReceiptNo);
        if WhseActivityLine.FindSet(true) then
            repeat
                ResolvedLpNo := ResolvePutAwayLineLp(PostedReceiptNo, WhseActivityLine);
                if (ResolvedLpNo <> '') and (WhseActivityLine."LP No." <> ResolvedLpNo) then begin
                    // Direct assignment is intentional: validating one activity
                    // line recursively updates companions and may overwrite an
                    // LP belonging to a different receipt line.
                    WhseActivityLine."LP No." := ResolvedLpNo;
                    WhseActivityLine.Modify(true);
                end;
            until WhseActivityLine.Next() = 0;
    end;

    /// <summary>
    /// Standard BC creates one aggregated put-away pair for a posted receipt line. A bulk
    /// receipt may represent many physical LPs on that same line, so split the Take/Place
    /// pair into one pair per LP before the operator sees the document.
    /// </summary>
    procedure SplitPutAwayByReceiptLPs(ReceiptNo: Code[20]; PostedReceiptNo: Code[20])
    var
        AnyLp: List of [Code[20]];
    begin
        SplitPutAwayByReceiptLPs(ReceiptNo, PostedReceiptNo, AnyLp, false);
    end;

    procedure SplitPutAwayByReceiptLPs(ReceiptNo: Code[20]; PostedReceiptNo: Code[20]; WaveLpNos: List of [Code[20]])
    begin
        SplitPutAwayByReceiptLPs(ReceiptNo, PostedReceiptNo, WaveLpNos, true);
    end;

    local procedure SplitPutAwayByReceiptLPs(ReceiptNo: Code[20]; PostedReceiptNo: Code[20]; WaveLpNos: List of [Code[20]]; RestrictToWave: Boolean)
    var
        PlaceLine: Record "Warehouse Activity Line";
        PlaceLineNos: List of [Integer];
        PlaceLineNo: Integer;
    begin
        PlaceLine.SetRange("Activity Type", PlaceLine."Activity Type"::"Put-away");
        PlaceLine.SetRange("Whse. Document Type", PlaceLine."Whse. Document Type"::Receipt);
        PlaceLine.SetRange("Whse. Document No.", PostedReceiptNo);
        PlaceLine.SetRange("Action Type", PlaceLine."Action Type"::Place);
        PlaceLine.SetRange("Breakbulk No.", 0);
        if PlaceLine.FindSet() then
            repeat
                PlaceLineNos.Add(PlaceLine."Line No.");
            until PlaceLine.Next() = 0;

        foreach PlaceLineNo in PlaceLineNos do begin
            PlaceLine.Reset();
            if PlaceLine.Get(PlaceLine."Activity Type"::"Put-away", FindPutAwayNo(PostedReceiptNo), PlaceLineNo) then
                if PlaceLine."LP No." = '' then
                    SplitOnePutAwayPairByReceiptLPs(ReceiptNo, PostedReceiptNo, PlaceLine, WaveLpNos, RestrictToWave);
        end;
    end;

    local procedure SplitOnePutAwayPairByReceiptLPs(ReceiptNo: Code[20]; PostedReceiptNo: Code[20]; var PlaceLine: Record "Warehouse Activity Line"; WaveLpNos: List of [Code[20]]; RestrictToWave: Boolean)
    var
        PostedReceiptLine: Record "Posted Whse. Receipt Line";
        SourceLPLine: Record "DOPSWHS LP Line";
        SourceLPHeader: Record "DOPSWHS LP Header";
        TakeLine: Record "Warehouse Activity Line";
        OriginalPlaceLine: Record "Warehouse Activity Line";
        OriginalTakeLine: Record "Warehouse Activity Line";
        NewLine: Record "Warehouse Activity Line";
        LPQuantities: Dictionary of [Code[20], Decimal];
        LpNo: Code[20];
        ExistingQty: Decimal;
        LpQty: Decimal;
        TotalLpQty: Decimal;
        FirstLp: Boolean;
        HasTakeLine: Boolean;
        ReceiptLineNo: Integer;
    begin
        // Historical repair must not reshape a pallet that an operator has
        // already started placing. New documents always enter with zero handled.
        if PlaceLine."Qty. Handled" <> 0 then
            exit;
        if not PostedReceiptLine.Get(PostedReceiptNo, PlaceLine."Whse. Document Line No.") then
            exit;

        ReceiptLineNo := PostedReceiptLine."Whse Receipt Line No.";
        if ReceiptLineNo = 0 then
            ReceiptLineNo := PostedReceiptLine."Line No.";

        SourceLPLine.SetRange("Source Document Type", SourceLPLine."Source Document Type"::WhseReceipt);
        SourceLPLine.SetRange("Source Document No.", ReceiptNo);
        SourceLPLine.SetRange("Source Document Line No.", ReceiptLineNo);
        SourceLPLine.SetRange("Item No.", PlaceLine."Item No.");
        SourceLPLine.SetRange("Variant Code", PlaceLine."Variant Code");
        SourceLPLine.SetRange("Lot No.", PlaceLine."Lot No.");
        SourceLPLine.SetRange("Serial No.", PlaceLine."Serial No.");
        SourceLPLine.SetFilter(Quantity, '>0');
        if SourceLPLine.FindSet() then
            repeat
                if SourceLPHeader.Get(SourceLPLine."LP No.") and
                   (SourceLPHeader.Status = SourceLPHeader.Status::Built) and
                   ((not RestrictToWave) or WaveLpNos.Contains(SourceLPLine."LP No."))
                then
                    if (SourceLPLine."Unit of Measure" = '') or
                       (SourceLPLine."Unit of Measure" = PlaceLine."Unit of Measure Code")
                    then begin
                        if LPQuantities.Get(SourceLPLine."LP No.", ExistingQty) then
                            LPQuantities.Set(SourceLPLine."LP No.", ExistingQty + SourceLPLine.Quantity)
                        else
                            LPQuantities.Add(SourceLPLine."LP No.", SourceLPLine.Quantity);
                        TotalLpQty += SourceLPLine.Quantity;
                    end;
            until SourceLPLine.Next() = 0;

        if LPQuantities.Count() = 0 then
            exit;
        if Abs(TotalLpQty - PlaceLine.Quantity) > 0.00001 then
            Error(
                '%1 ürünü, lot %2 için LP toplamı (%3) yerleştirme miktarına (%4) eşit değil. İşlem geri alındı.',
                PlaceLine."Item No.", PlaceLine."Lot No.", TotalLpQty, PlaceLine.Quantity);

        FindRelatedPutAwayTakeLine(PlaceLine, TakeLine, HasTakeLine);
        OriginalPlaceLine := PlaceLine;
        if HasTakeLine then
            OriginalTakeLine := TakeLine;

        FirstLp := true;
        foreach LpNo in LPQuantities.Keys do begin
            LPQuantities.Get(LpNo, LpQty);
            if FirstLp then begin
                ApplyPutAwayLpQuantity(PlaceLine, LpNo, LpQty);
                PlaceLine.Modify(true);
                if HasTakeLine then begin
                    ApplyPutAwayLpQuantity(TakeLine, LpNo, LpQty);
                    TakeLine.Modify(true);
                end;
                FirstLp := false;
            end else begin
                InsertPutAwayLpLine(OriginalPlaceLine, LpNo, LpQty, NewLine);
                if HasTakeLine then
                    InsertPutAwayLpLine(OriginalTakeLine, LpNo, LpQty, NewLine);
            end;
        end;
    end;

    local procedure FindRelatedPutAwayTakeLine(PlaceLine: Record "Warehouse Activity Line"; var TakeLine: Record "Warehouse Activity Line"; var Found: Boolean)
    begin
        Clear(Found);
        TakeLine.SetRange("Activity Type", PlaceLine."Activity Type");
        TakeLine.SetRange("No.", PlaceLine."No.");
        TakeLine.SetRange("Action Type", TakeLine."Action Type"::Take);
        TakeLine.SetRange("Whse. Document Type", PlaceLine."Whse. Document Type");
        TakeLine.SetRange("Whse. Document No.", PlaceLine."Whse. Document No.");
        TakeLine.SetRange("Whse. Document Line No.", PlaceLine."Whse. Document Line No.");
        TakeLine.SetRange("Item No.", PlaceLine."Item No.");
        TakeLine.SetRange("Variant Code", PlaceLine."Variant Code");
        TakeLine.SetRange("Lot No.", PlaceLine."Lot No.");
        TakeLine.SetRange("Serial No.", PlaceLine."Serial No.");
        TakeLine.SetRange("Breakbulk No.", PlaceLine."Breakbulk No.");
        Found := TakeLine.FindFirst();
    end;

    local procedure ApplyPutAwayLpQuantity(var ActivityLine: Record "Warehouse Activity Line"; LpNo: Code[20]; Quantity: Decimal)
    begin
        ActivityLine.Validate(Quantity, Quantity);
        ActivityLine."LP No." := LpNo;
    end;

    local procedure InsertPutAwayLpLine(TemplateLine: Record "Warehouse Activity Line"; LpNo: Code[20]; Quantity: Decimal; var NewLine: Record "Warehouse Activity Line")
    begin
        NewLine.Init();
        NewLine.TransferFields(TemplateLine, false);
        // TransferFields(false) deliberately avoids reusing the complete primary
        // key, but the new line must still belong to the template's document.
        NewLine."Activity Type" := TemplateLine."Activity Type";
        NewLine."No." := TemplateLine."No.";
        NewLine."Line No." := NextPutAwayLineNo(TemplateLine."Activity Type", TemplateLine."No.");
        ApplyPutAwayLpQuantity(NewLine, LpNo, Quantity);
        NewLine.Insert(true);
    end;

    local procedure NextPutAwayLineNo(ActivityType: Enum "Warehouse Activity Type"; ActivityNo: Code[20]): Integer
    var
        ActivityLine: Record "Warehouse Activity Line";
    begin
        ActivityLine.SetRange("Activity Type", ActivityType);
        ActivityLine.SetRange("No.", ActivityNo);
        if ActivityLine.FindLast() then
            exit(ActivityLine."Line No." + 10000);
        exit(10000);
    end;

    /// <summary>
    /// BADE (19 Kas 2026, Merve): mal kabul rafındaki LP için yerleştirme belgesi
    /// oluştuktan sonra LP kısmen bölünürse (ör. 5.000'in 2.000'i üretime), yeni LP
    /// belgede olmadığı için terminalden yerleştirilemiyordu; belge silinip yeniden
    /// oluşturuluyordu. Artık bölme anında belge de güncellenir: kaynak LP'nin Al/Koy
    /// çifti kalan miktara iner, yeni LP aynı belgede ayrı bir Al/Koy çifti olur.
    /// Toplam miktar değişmez. LP bir yerleştirmede değilse hiçbir şey yapmaz.
    /// Belge güvenle güncellenemiyorsa (kısmen kaydedilmiş satır, birden çok rafa
    /// bölünmüş Al satırı, hedef LP başka bir yerleştirmede) hiçbir satır yazmadan false
    /// döner: bölme eskisi gibi tamamlanır, yeni LP belgede olmaz. Hedef LP bu belgede
    /// zaten varsa (birleştirme) taşınan miktar onun çiftine eklenir.
    /// </summary>
    /// <returns>True: yerleştirme belgesi güncellendi.</returns>
    procedure SyncPutAwayAfterLpSplit(SourceLpNo: Code[20]; TargetLpNo: Code[20]; MovedLine: Record "DOPSWHS LP Line"): Boolean
    var
        TakeLine: Record "Warehouse Activity Line";
        PlaceLine: Record "Warehouse Activity Line";
        TargetTake: Record "Warehouse Activity Line";
        TargetPlace: Record "Warehouse Activity Line";
        NewLine: Record "Warehouse Activity Line";
        SourceLP: Record "DOPSWHS LP Header";
        LPVerification: Codeunit "DOPSWHS LP Verification";
        OtherDocLine: Record "Warehouse Activity Line";
        OriginalPlace: Record "Warehouse Activity Line";
        OriginalTake: Record "Warehouse Activity Line";
        TargetLP: Record "DOPSWHS LP Header";
        TargetLpNos: List of [Code[20]];
        MovedBase: Decimal;
        TakeBase: Decimal;
        QtyPerUoM: Decimal;
        MovedPlaceQty: Decimal;
        MovedTakeQty: Decimal;
        TargetHasPair: Boolean;
        OriginalDocNo: Code[20];
    begin
        if (SourceLpNo = '') or (TargetLpNo = '') or (SourceLpNo = TargetLpNo) or (MovedLine.Quantity <= 0) then
            exit(false);

        TakeLine.SetRange("Activity Type", TakeLine."Activity Type"::"Put-away");
        TakeLine.SetRange("Action Type", TakeLine."Action Type"::Take);
        TakeLine.SetRange("LP No.", SourceLpNo);
        TakeLine.SetRange("Item No.", MovedLine."Item No.");
        TakeLine.SetRange("Variant Code", MovedLine."Variant Code");
        TakeLine.SetRange("Lot No.", MovedLine."Lot No.");
        TakeLine.SetRange("Serial No.", MovedLine."Serial No.");
        TakeLine.SetRange("Breakbulk No.", 0);
        if TakeLine.IsEmpty() then
            exit(false);
        if TakeLine.Count() <> 1 then
            exit(false);
        TakeLine.LockTable();
        TakeLine.FindFirst();
        if TakeLine."Qty. Handled" <> 0 then
            exit(false);

        PlaceLine.SetRange("Activity Type", TakeLine."Activity Type");
        PlaceLine.SetRange("No.", TakeLine."No.");
        PlaceLine.SetRange("Action Type", PlaceLine."Action Type"::Place);
        PlaceLine.SetRange("LP No.", SourceLpNo);
        PlaceLine.SetRange("Whse. Document Type", TakeLine."Whse. Document Type");
        PlaceLine.SetRange("Whse. Document No.", TakeLine."Whse. Document No.");
        PlaceLine.SetRange("Whse. Document Line No.", TakeLine."Whse. Document Line No.");
        PlaceLine.SetRange("Item No.", TakeLine."Item No.");
        PlaceLine.SetRange("Variant Code", TakeLine."Variant Code");
        PlaceLine.SetRange("Lot No.", TakeLine."Lot No.");
        PlaceLine.SetRange("Serial No.", TakeLine."Serial No.");
        PlaceLine.SetRange("Breakbulk No.", 0);
        if PlaceLine.Count() <> 1 then
            exit(false);
        PlaceLine.FindFirst();
        if (PlaceLine."Qty. Handled" <> 0) or (Abs(PlaceLine."Qty. (Base)" - TakeLine."Qty. (Base)") > 0.00001) then
            exit(false);

        // Taşınan miktar temel birimde; LP biriminin boş olması satır birimi demektir.
        QtyPerUoM := TakeLine."Qty. per Unit of Measure";
        if QtyPerUoM <= 0 then
            QtyPerUoM := 1;
        if (MovedLine."Unit of Measure" = '') or (MovedLine."Unit of Measure" = TakeLine."Unit of Measure Code") then
            MovedBase := Round(MovedLine.Quantity * QtyPerUoM, 0.00001)
        else
            MovedBase := LPVerification.LineBaseQuantity(MovedLine);
        TakeBase := TakeLine."Qty. (Base)";
        if MovedBase > TakeBase + 0.00001 then
            exit(false);

        // Hedef LP bu belgede aynı ürün/lot için zaten varsa (birleştirme) miktarı ona eklenir.
        TargetTake.CopyFilters(TakeLine);
        TargetTake.SetRange("No.", TakeLine."No.");
        TargetTake.SetRange("LP No.", TargetLpNo);
        TargetPlace.CopyFilters(PlaceLine);
        TargetPlace.SetRange("LP No.", TargetLpNo);

        // Hedef LP başka bir yerleştirme belgesindeyse iki belgeye birden girmesin.
        OtherDocLine.SetRange("Activity Type", TakeLine."Activity Type");
        OtherDocLine.SetFilter("No.", '<>%1', TakeLine."No.");
        OtherDocLine.SetRange("LP No.", TargetLpNo);
        if not OtherDocLine.IsEmpty() then
            exit(false);

        OriginalDocNo := TakeLine."No.";
        TargetHasPair := TargetTake.FindFirst() and TargetPlace.FindFirst();
        if TargetHasPair then
            if (TargetTake."Qty. Handled" <> 0) or (TargetPlace."Qty. Handled" <> 0) or
               (TargetTake.Count() <> 1) or (TargetPlace.Count() <> 1)
            then
                exit(false);

        // Buradan sonrası yazar. Sıra: önce kaynak çift küçülür, sonra hedef büyür;
        // böylece Koy rafının kapasitesi aynı miktarı iki kez saymaz.
        if MovedBase >= TakeBase - 0.00001 then begin
            // Satırın tamamı hedef LP'ye geçti.
            if TargetHasPair then begin
                MovedPlaceQty := PlaceLine.Quantity;
                MovedTakeQty := TakeLine.Quantity;
                // Delete(false): standart OnDelete onay ister (API'de "update was interrupted")
                // ve aynı mal kabul satırının BÜTÜN Al/Koy çiftlerini siler. Burada miktar
                // belgeden çıkmıyor, hedef LP'nin çiftine geçiyor; yalnız bu çift kalkar.
                PlaceLine.Delete(false);
                TakeLine.Delete(false);
                ApplyPutAwayLpQuantity(TargetPlace, TargetLpNo, TargetPlace.Quantity + MovedPlaceQty);
                TargetPlace.Modify(true);
                ApplyPutAwayLpQuantity(TargetTake, TargetLpNo, TargetTake.Quantity + MovedTakeQty);
                TargetTake.Modify(true);
            end else begin
                PlaceLine."LP No." := TargetLpNo;
                PlaceLine.Modify(true);
                TakeLine."LP No." := TargetLpNo;
                TakeLine.Modify(true);
            end;
        end else begin
            MovedPlaceQty := BinLpLineQuantity(MovedBase, PlaceLine);
            MovedTakeQty := BinLpLineQuantity(MovedBase, TakeLine);
            OriginalPlace := PlaceLine;
            OriginalTake := TakeLine;
            ApplyPutAwayLpQuantity(PlaceLine, SourceLpNo, BinLpLineQuantity(TakeBase - MovedBase, PlaceLine));
            PlaceLine.Modify(true);
            ApplyPutAwayLpQuantity(TakeLine, SourceLpNo, BinLpLineQuantity(TakeBase - MovedBase, TakeLine));
            TakeLine.Modify(true);
            if TargetHasPair then begin
                ApplyPutAwayLpQuantity(TargetPlace, TargetLpNo, TargetPlace.Quantity + MovedPlaceQty);
                TargetPlace.Modify(true);
                ApplyPutAwayLpQuantity(TargetTake, TargetLpNo, TargetTake.Quantity + MovedTakeQty);
                TargetTake.Modify(true);
            end else begin
                InsertPutAwayLpLine(OriginalPlace, TargetLpNo, MovedPlaceQty, NewLine);
                InsertPutAwayLpLine(OriginalTake, TargetLpNo, MovedTakeQty, NewLine);
            end;
        end;

        // Kaynak LP bu yerleştirmeye atanmışsa yeni LP de atanır; kayıt sonrası
        // FinalizePutAwayLp yalnız belgeye atanmış LP'leri serbest bırakır.
        if SourceLP.Get(SourceLpNo) then
            if (SourceLP.Status = SourceLP.Status::Assigned) and
               (SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhsePutaway) and
               (SourceLP."Assigned Document No." = OriginalDocNo)
            then
                // Atama yalnız tamamlanmış (Built) LP'ye yapılabilir; açık LP'yi operatör kapatınca atanır.
                if TargetLP.Get(TargetLpNo) and (TargetLP.Status = TargetLP.Status::Built) then begin
                    TargetLpNos.Add(TargetLpNo);
                    AssignBinLpsToPutAway(OriginalDocNo, TargetLpNos);
                end;
        exit(true);
    end;

    /// <summary>
    /// BADE (21 Eki 2026): A put-away created later from standard BC ("Create Put-away"
    /// on the posted receipt or the put-away worksheet) is one aggregated Take/Place
    /// pair without an LP, while the receipt LPs still stand in the Take bin. The
    /// terminal needs one LP per pair, so every blank-LP pair is split into one pair
    /// per LP found in its Take bin. LPs are taken from the bin and not from receipt
    /// metadata: unbuilding/merging pallets after posting leaves LP lines whose source
    /// document no longer points at the receipt. Any Error rolls the whole split back.
    /// </summary>
    /// <returns>Number of put-away lines (Take + Place) that now carry an LP.</returns>
    procedure SplitPutAwayByBinLPs(PutAwayNo: Code[20]): Integer
    var
        LockLine: Record "Warehouse Activity Line";
        PlanPlaceLineNos: List of [Integer];
        PlanTakeLineNos: List of [Integer];
        PlanLpNos: List of [Code[20]];
        PlanPlaceQtys: List of [Decimal];
        PlanTakeQtys: List of [Decimal];
        RemainderBaseQty: Decimal;
    begin
        LockLine.LockTable();
        BuildBinLpSplitPlan(PutAwayNo, PlanPlaceLineNos, PlanTakeLineNos, PlanLpNos, PlanPlaceQtys, PlanTakeQtys, RemainderBaseQty);
        if PlanLpNos.Count() = 0 then
            exit(0);
        exit(ApplyBinLpSplitPlan(PutAwayNo, PlanPlaceLineNos, PlanTakeLineNos, PlanLpNos, PlanPlaceQtys, PlanTakeQtys));
    end;

    /// <summary>Computes the SplitPutAwayByBinLPs plan without changing any record.</summary>
    procedure PreviewSplitPutAwayByBinLPs(PutAwayNo: Code[20]; var LpCount: Integer; var LineCount: Integer; var RemainderBaseQty: Decimal)
    var
        PlanPlaceLineNos: List of [Integer];
        PlanTakeLineNos: List of [Integer];
        PlanLpNos: List of [Code[20]];
        PlanPlaceQtys: List of [Decimal];
        PlanTakeQtys: List of [Decimal];
    begin
        BuildBinLpSplitPlan(PutAwayNo, PlanPlaceLineNos, PlanTakeLineNos, PlanLpNos, PlanPlaceQtys, PlanTakeQtys, RemainderBaseQty);
        LpCount := PlanLpNos.Count();
        // Every planned LP gets exactly one Take and one Place line.
        LineCount := 2 * LpCount;
    end;

    local procedure BuildBinLpSplitPlan(PutAwayNo: Code[20]; var PlanPlaceLineNos: List of [Integer]; var PlanTakeLineNos: List of [Integer]; var PlanLpNos: List of [Code[20]]; var PlanPlaceQtys: List of [Decimal]; var PlanTakeQtys: List of [Decimal]; var RemainderBaseQty: Decimal)
    var
        PutAwayHeader: Record "Warehouse Activity Header";
        PlaceLine: Record "Warehouse Activity Line";
        TakeLine: Record "Warehouse Activity Line";
        UsedTakeLineNos: List of [Integer];
        EligibleLps: Dictionary of [Code[20], Decimal];
        LpNo: Code[20];
        LpBaseQty: Decimal;
        LeftOverBaseQty: Decimal;
        LeftOverCount: Integer;
    begin
        Clear(RemainderBaseQty);
        if not PutAwayHeader.Get(PutAwayHeader.Type::"Put-away", PutAwayNo) then
            Error('Yerleştirme belgesi %1 bulunamadı.', PutAwayNo);

        PlaceLine.SetRange("Activity Type", PlaceLine."Activity Type"::"Put-away");
        PlaceLine.SetRange("No.", PutAwayNo);
        PlaceLine.SetRange("Action Type", PlaceLine."Action Type"::Place);
        PlaceLine.SetRange("LP No.", '');
        PlaceLine.SetRange("Breakbulk No.", 0);
        PlaceLine.SetRange("Qty. Handled", 0);
        PlaceLine.SetFilter("Qty. (Base)", '>0');
        if PlaceLine.FindSet() then
            repeat
                if FindBinLpSplitTakeLine(PlaceLine, UsedTakeLineNos, TakeLine) then begin
                    UsedTakeLineNos.Add(TakeLine."Line No.");
                    PlanBinLpSplitPair(
                        PutAwayNo, PlaceLine, TakeLine, EligibleLps,
                        PlanPlaceLineNos, PlanTakeLineNos, PlanLpNos, PlanPlaceQtys, PlanTakeQtys, RemainderBaseQty);
                end;
            until PlaceLine.Next() = 0;

        // An LP is moved as a whole. If the bin holds more matching LP quantity than
        // the open pairs, choosing a subset would put the wrong pallets on the
        // document; stop and let the user correct the LP contents first.
        foreach LpNo in EligibleLps.Keys do
            if not PlanLpNos.Contains(LpNo) then begin
                EligibleLps.Get(LpNo, LpBaseQty);
                LeftOverBaseQty += LpBaseQty;
                LeftOverCount += 1;
            end;
        if LeftOverCount > 0 then
            Error(
                '%1 yerleştirmesinde gözdeki LP toplamı LP''siz satır miktarını aşıyor: %2 LP (toplam %3, temel birim) hiçbir Al/Koy çiftine sığmadı. Gözdeki LP içeriklerini kontrol edin. Hiçbir satır değiştirilmedi.',
                PutAwayNo, LeftOverCount, LeftOverBaseQty);
    end;

    local procedure FindBinLpSplitTakeLine(PlaceLine: Record "Warehouse Activity Line"; UsedTakeLineNos: List of [Integer]; var TakeLine: Record "Warehouse Activity Line"): Boolean
    begin
        TakeLine.Reset();
        TakeLine.SetRange("Activity Type", PlaceLine."Activity Type");
        TakeLine.SetRange("No.", PlaceLine."No.");
        TakeLine.SetRange("Action Type", TakeLine."Action Type"::Take);
        TakeLine.SetRange("Whse. Document Type", PlaceLine."Whse. Document Type");
        TakeLine.SetRange("Whse. Document No.", PlaceLine."Whse. Document No.");
        TakeLine.SetRange("Whse. Document Line No.", PlaceLine."Whse. Document Line No.");
        TakeLine.SetRange("Item No.", PlaceLine."Item No.");
        TakeLine.SetRange("Variant Code", PlaceLine."Variant Code");
        TakeLine.SetRange("Lot No.", PlaceLine."Lot No.");
        TakeLine.SetRange("Serial No.", PlaceLine."Serial No.");
        TakeLine.SetRange("Breakbulk No.", 0);
        TakeLine.SetRange("LP No.", '');
        TakeLine.SetRange("Qty. Handled", 0);
        // Only an unambiguous 1:1 pair is reshaped. A Take split over several
        // Place bins (or manually split lines) is left for the user.
        if TakeLine.Count() <> 1 then
            exit(false);
        TakeLine.FindFirst();
        if UsedTakeLineNos.Contains(TakeLine."Line No.") then
            exit(false);
        if TakeLine."Bin Code" = '' then
            exit(false);
        exit(Abs(TakeLine."Qty. (Base)" - PlaceLine."Qty. (Base)") <= 0.00001);
    end;

    local procedure PlanBinLpSplitPair(PutAwayNo: Code[20]; PlaceLine: Record "Warehouse Activity Line"; TakeLine: Record "Warehouse Activity Line"; var EligibleLps: Dictionary of [Code[20], Decimal]; var PlanPlaceLineNos: List of [Integer]; var PlanTakeLineNos: List of [Integer]; var PlanLpNos: List of [Code[20]]; var PlanPlaceQtys: List of [Decimal]; var PlanTakeQtys: List of [Decimal]; var RemainderBaseQty: Decimal)
    var
        LP: Record "DOPSWHS LP Header";
        LpBaseQty: Decimal;
        RemainingBaseQty: Decimal;
        PlannedForPair: Boolean;
    begin
        RemainingBaseQty := PlaceLine."Qty. (Base)";
        LP.SetCurrentKey("Location Code", "Bin Code", Status);
        LP.SetRange("Location Code", TakeLine."Location Code");
        LP.SetRange("Bin Code", TakeLine."Bin Code");
        LP.SetFilter(Status, '%1|%2', LP.Status::Built, LP.Status::Assigned);
        LP.SetRange("Pending Receipt No.", '');
        LP.SetRange("Parent LP No.", '');
        if LP.FindSet() then
            repeat
                // Content first (indexed by LP), then the assignment/open-line checks.
                if not PlanLpNos.Contains(LP."No.") then
                    if BinLpMatchingBaseQty(LP."No.", TakeLine, LpBaseQty) then
                        if BinLpUsableForPutAway(LP, PutAwayNo, PlaceLine) then begin
                            if not EligibleLps.ContainsKey(LP."No.") then
                                EligibleLps.Add(LP."No.", LpBaseQty);
                            // Whole LPs only, and never more than the original pair.
                            if LpBaseQty <= RemainingBaseQty + 0.00001 then begin
                                PlanPlaceLineNos.Add(PlaceLine."Line No.");
                                PlanTakeLineNos.Add(TakeLine."Line No.");
                                PlanLpNos.Add(LP."No.");
                                PlanPlaceQtys.Add(BinLpLineQuantity(LpBaseQty, PlaceLine));
                                PlanTakeQtys.Add(BinLpLineQuantity(LpBaseQty, TakeLine));
                                RemainingBaseQty -= LpBaseQty;
                                PlannedForPair := true;
                            end;
                        end;
            until LP.Next() = 0;
        if PlannedForPair and (RemainingBaseQty > 0.00001) then
            RemainderBaseQty += RemainingBaseQty;
    end;

    /// <summary>
    /// Built LPs are free. An Assigned LP is used only when it already belongs to this
    /// put-away, to the posted receipt the pair comes from, or to a document that no
    /// longer exists (e.g. a deleted put-away). An LP on another open activity line is
    /// never taken.
    /// </summary>
    local procedure BinLpUsableForPutAway(LP: Record "DOPSWHS LP Header"; PutAwayNo: Code[20]; PlaceLine: Record "Warehouse Activity Line"): Boolean
    var
        OpenLine: Record "Warehouse Activity Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        if LP.Status = LP.Status::Assigned then
            if not (((LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePutaway) and
                     (LP."Assigned Document No." = PutAwayNo)) or
                    ((LP."Assigned Document Type" = LP."Assigned Document Type"::WhseReceipt) and
                     (PlaceLine."Whse. Document Type" = PlaceLine."Whse. Document Type"::Receipt) and
                     (LP."Assigned Document No." = PlaceLine."Whse. Document No.")) or
                    LPMgt.IsAssignmentOrphaned(LP))
            then
                exit(false);
        if not (LP.Status in [LP.Status::Built, LP.Status::Assigned]) then
            exit(false);
        OpenLine.SetRange("LP No.", LP."No.");
        OpenLine.SetFilter("Qty. Outstanding", '>0');
        exit(OpenLine.IsEmpty());
    end;

    /// <summary>
    /// Sums every active line of the LP in base units. The LP must carry only the
    /// pair's item/variant/lot/serial: the register moves the LP header with the
    /// pair, so a mixed or nested pallet is never split here.
    /// </summary>
    local procedure BinLpMatchingBaseQty(LpNo: Code[20]; TakeLine: Record "Warehouse Activity Line"; var BaseQty: Decimal): Boolean
    var
        LPLine: Record "DOPSWHS LP Line";
        LPVerification: Codeunit "DOPSWHS LP Verification";
        QtyPerUoM: Decimal;
    begin
        Clear(BaseQty);
        LPLine.SetRange("LP No.", LpNo);
        LPLine.SetFilter("Child LP No.", '<>%1', '');
        if not LPLine.IsEmpty() then
            exit(false);
        LPLine.SetRange("Child LP No.");
        LPLine.SetFilter(Quantity, '<>0');
        if not LPLine.FindSet() then
            exit(false);
        QtyPerUoM := TakeLine."Qty. per Unit of Measure";
        if QtyPerUoM <= 0 then
            QtyPerUoM := 1;
        repeat
            if (LPLine.Quantity < 0) or
               (LPLine."Item No." <> TakeLine."Item No.") or
               (LPLine."Variant Code" <> TakeLine."Variant Code") or
               (LPLine."Lot No." <> TakeLine."Lot No.") or
               (LPLine."Serial No." <> TakeLine."Serial No.")
            then
                exit(false);
            // Same rule as the receipt split: a blank LP unit means the line's unit.
            if (LPLine."Unit of Measure" = '') or (LPLine."Unit of Measure" = TakeLine."Unit of Measure Code") then
                BaseQty += Round(LPLine.Quantity * QtyPerUoM, 0.00001)
            else
                BaseQty += LPVerification.LineBaseQuantity(LPLine);
        until LPLine.Next() = 0;
        exit(BaseQty > 0);
    end;

    local procedure BinLpLineQuantity(BaseQty: Decimal; ActivityLine: Record "Warehouse Activity Line"): Decimal
    var
        QtyPerUoM: Decimal;
        LineQty: Decimal;
    begin
        QtyPerUoM := ActivityLine."Qty. per Unit of Measure";
        if QtyPerUoM <= 0 then
            QtyPerUoM := 1;
        LineQty := Round(BaseQty / QtyPerUoM, 0.00001);
        if Abs(LineQty * QtyPerUoM - BaseQty) > 0.0001 then
            Error(
                '%1 ürününün LP miktarı (%2, temel birim) %3 birimine tam çevrilemiyor. Hiçbir satır değiştirilmedi.',
                ActivityLine."Item No.", BaseQty, ActivityLine."Unit of Measure Code");
        exit(LineQty);
    end;

    local procedure ApplyBinLpSplitPlan(PutAwayNo: Code[20]; PlanPlaceLineNos: List of [Integer]; PlanTakeLineNos: List of [Integer]; PlanLpNos: List of [Code[20]]; PlanPlaceQtys: List of [Decimal]; PlanTakeQtys: List of [Decimal]) LpLineCount: Integer
    var
        PlaceLine: Record "Warehouse Activity Line";
        TakeLine: Record "Warehouse Activity Line";
        OriginalPlaceLine: Record "Warehouse Activity Line";
        OriginalTakeLine: Record "Warehouse Activity Line";
        NewLine: Record "Warehouse Activity Line";
        LpNo: Code[20];
        PlaceQty: Decimal;
        TakeQty: Decimal;
        PlaceRemaining: Decimal;
        TakeRemaining: Decimal;
        CurrentPlaceLineNo: Integer;
        Index: Integer;
        PairOpen: Boolean;
    begin
        // Same shape as SplitOnePutAwayPairByReceiptLPs: the first LP reuses the
        // original Take/Place pair, every further LP gets a new Place + Take pair, and
        // both lines carry the LP (the terminal pairs Take/Place by LP).
        for Index := 1 to PlanLpNos.Count() do begin
            LpNo := PlanLpNos.Get(Index);
            PlaceQty := PlanPlaceQtys.Get(Index);
            TakeQty := PlanTakeQtys.Get(Index);
            if (not PairOpen) or (PlanPlaceLineNos.Get(Index) <> CurrentPlaceLineNo) then begin
                if PairOpen then
                    InsertBinLpRemainderPair(OriginalPlaceLine, OriginalTakeLine, PlaceRemaining, TakeRemaining);
                CurrentPlaceLineNo := PlanPlaceLineNos.Get(Index);
                PlaceLine.Get(PlaceLine."Activity Type"::"Put-away", PutAwayNo, CurrentPlaceLineNo);
                TakeLine.Get(TakeLine."Activity Type"::"Put-away", PutAwayNo, PlanTakeLineNos.Get(Index));
                PlaceLine.TestField("Qty. Handled", 0);
                TakeLine.TestField("Qty. Handled", 0);
                OriginalPlaceLine := PlaceLine;
                OriginalTakeLine := TakeLine;
                PlaceRemaining := PlaceLine.Quantity;
                TakeRemaining := TakeLine.Quantity;
                PairOpen := true;

                ApplyPutAwayLpQuantity(PlaceLine, LpNo, PlaceQty);
                PlaceLine.Modify(true);
                ApplyPutAwayLpQuantity(TakeLine, LpNo, TakeQty);
                TakeLine.Modify(true);
            end else begin
                InsertPutAwayLpLine(OriginalPlaceLine, LpNo, PlaceQty, NewLine);
                InsertPutAwayLpLine(OriginalTakeLine, LpNo, TakeQty, NewLine);
            end;
            PlaceRemaining -= PlaceQty;
            TakeRemaining -= TakeQty;
            LpLineCount += 2;
        end;
        if PairOpen then
            InsertBinLpRemainderPair(OriginalPlaceLine, OriginalTakeLine, PlaceRemaining, TakeRemaining);

        AssignBinLpsToPutAway(PutAwayNo, PlanLpNos);
    end;

    /// <summary>
    /// Quantity not covered by an LP stays on a blank-LP pair at the end of the
    /// document, so the split never creates or loses quantity.
    /// </summary>
    local procedure InsertBinLpRemainderPair(OriginalPlaceLine: Record "Warehouse Activity Line"; OriginalTakeLine: Record "Warehouse Activity Line"; PlaceRemaining: Decimal; TakeRemaining: Decimal)
    var
        NewLine: Record "Warehouse Activity Line";
    begin
        if (PlaceRemaining < -0.00001) or (TakeRemaining < -0.00001) then
            Error(
                '%1 yerleştirmesinin %2 satırı için LP miktarları satır miktarını aşıyor. Hiçbir satır değiştirilmedi.',
                OriginalPlaceLine."No.", OriginalPlaceLine."Line No.");
        if (PlaceRemaining <= 0.00001) and (TakeRemaining <= 0.00001) then
            exit;
        if (PlaceRemaining <= 0.00001) or (TakeRemaining <= 0.00001) then
            Error(
                '%1 yerleştirmesinin %2 satırında Al/Koy kalan miktarları dengesiz. Hiçbir satır değiştirilmedi.',
                OriginalPlaceLine."No.", OriginalPlaceLine."Line No.");
        InsertPutAwayLpLine(OriginalPlaceLine, '', PlaceRemaining, NewLine);
        InsertPutAwayLpLine(OriginalTakeLine, '', TakeRemaining, NewLine);
    end;

    /// <summary>
    /// The LPs now belong to this put-away: FinalizePutAwayLp releases them after the
    /// register only when they are assigned to it. A stale assignment (deleted
    /// document or the posted receipt) is released first so the LP ledger shows both
    /// steps.
    /// </summary>
    local procedure AssignBinLpsToPutAway(PutAwayNo: Code[20]; LpNos: List of [Code[20]])
    var
        LP: Record "DOPSWHS LP Header";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LpNo: Code[20];
    begin
        foreach LpNo in LpNos do begin
            LP.Get(LpNo);
            if not ((LP.Status = LP.Status::Assigned) and
                    (LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePutaway) and
                    (LP."Assigned Document No." = PutAwayNo))
            then begin
                if LP.Status = LP.Status::Assigned then
                    LPMgt.Release(LP);
                LPMgt.Assign(LP, Enum::"DOPSWHS Assigned Doc Type"::WhsePutaway, PutAwayNo);
            end;
        end;
    end;

    local procedure ResolvePutAwayLineLp(PostedReceiptNo: Code[20]; WhseActivityLine: Record "Warehouse Activity Line"): Code[20]
    var
        PostedReceiptLine: Record "Posted Whse. Receipt Line";
        CandidateLpNo: Code[20];
    begin
        // Normal path: the activity line points to the posted receipt line.
        // BADE (14 Eki 2026): a multi-LP line (Palet LP / karma palet) keeps a blank
        // LP on its posted line; its split put-away lines already carry their own
        // LPs. Falling back to the item search then stamped another line's single
        // LP over them. The fallback is only for renumbered activity lines.
        if PostedReceiptLine.Get(PostedReceiptNo, WhseActivityLine."Whse. Document Line No.") then
            if (PostedReceiptLine."Item No." = WhseActivityLine."Item No.") and
               (PostedReceiptLine."Variant Code" = WhseActivityLine."Variant Code")
            then
                exit(PostedReceiptLine."LP No.");

        // Tenant customizations can renumber activity document lines. Fall back
        // to the tracking identity, but only when it resolves to one physical LP.
        CandidateLpNo := ResolveUniquePostedReceiptLp(PostedReceiptNo, WhseActivityLine, true);
        if CandidateLpNo <> '' then
            exit(CandidateLpNo);
        exit(ResolveUniquePostedReceiptLp(PostedReceiptNo, WhseActivityLine, false));
    end;

    local procedure ResolveUniquePostedReceiptLp(PostedReceiptNo: Code[20]; WhseActivityLine: Record "Warehouse Activity Line"; MatchTracking: Boolean): Code[20]
    var
        PostedReceiptLine: Record "Posted Whse. Receipt Line";
        CandidateLpNo: Code[20];
    begin
        PostedReceiptLine.Reset();
        PostedReceiptLine.SetRange("No.", PostedReceiptNo);
        PostedReceiptLine.SetRange("Item No.", WhseActivityLine."Item No.");
        PostedReceiptLine.SetRange("Variant Code", WhseActivityLine."Variant Code");
        if MatchTracking then begin
            PostedReceiptLine.SetRange("Lot No.", WhseActivityLine."Lot No.");
            PostedReceiptLine.SetRange("Serial No.", WhseActivityLine."Serial No.");
        end;
        PostedReceiptLine.SetFilter("LP No.", '<>%1', '');
        if PostedReceiptLine.FindSet() then
            repeat
                if CandidateLpNo = '' then
                    CandidateLpNo := PostedReceiptLine."LP No."
                else
                    if CandidateLpNo <> PostedReceiptLine."LP No." then
                        exit('');
            until PostedReceiptLine.Next() = 0;
        exit(CandidateLpNo);
    end;

    local procedure EnsureRequiredSupplierLots(WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        LotNo: Code[50];
        SerialNo: Code[50];
        ExpiryDate: Date;
        SupplierLotNo: Code[50];
    begin
        WhseReceiptLine.SetRange("No.", WhseReceiptHeader."No.");
        WhseReceiptLine.SetFilter("Qty. to Receive", '>0');
        if WhseReceiptLine.FindSet() then
            repeat
                if ReceiptLineRequiresSupplierLot(WhseReceiptLine) then begin
                    GetItemTracking(WhseReceiptLine, LotNo, SerialNo, ExpiryDate);
                    GetSupplierLot(WhseReceiptLine, LotNo, SupplierLotNo);
                    if SupplierLotNo = '' then
                        Error(
                            'Mal kabul kaydedilemez. %1 ürününün %2 satırında tedarikçi lotu eksik.',
                            WhseReceiptLine."Item No.", WhseReceiptLine."Line No.");
                end;
            until WhseReceiptLine.Next() = 0;
    end;

    [TryFunction]
    local procedure QueuePostedReceiptPrint(PostedReceiptNo: Code[20]; PrinterId: Code[50])
    var
        PostedReceipt: Record "Posted Whse. Receipt Header";
        ReportSelection: Record "DOPSWHS IWX Report Selection";
        PrintDispatcher: Codeunit "DOPSWHS Print Dispatcher";
        SourceRecord: RecordRef;
    begin
        if PostedReceiptNo = '' then
            Error('The posted warehouse receipt could not be found for printing.');
        ReportSelection.SetCurrentKey(Usage, Sequence);
        ReportSelection.SetRange(Usage, ReportSelection.Usage::Receipt);
        ReportSelection.SetFilter("Report ID", '<>0');
        if not ReportSelection.FindFirst() then
            Error('No report is configured for Receipt printing.');
        PostedReceipt.Get(PostedReceiptNo);
        PostedReceipt.SetRecFilter();
        SourceRecord.GetTable(PostedReceipt);
        PrintDispatcher.PrintReport(PostedReceiptNo, ReportSelection."Report ID", PrinterId, 1, ReportSelection.Usage, SourceRecord);
    end;

    local procedure EnsureReceiptReportConfigured()
    var
        ReportSelection: Record "DOPSWHS IWX Report Selection";
    begin
        ReportSelection.SetCurrentKey(Usage, Sequence);
        ReportSelection.SetRange(Usage, ReportSelection.Usage::Receipt);
        ReportSelection.SetFilter("Report ID", '<>0');
        if not ReportSelection.FindFirst() then
            Error('No report is configured for Receipt printing.');
    end;

    /// <summary>Geriye dönük imza: atamayı yapan kimlik bilinmiyor.</summary>
    procedure AssignUser(var WhseReceiptHeader: Record "Warehouse Receipt Header"; AssignedUserId: Code[50])
    begin
        AssignUser(WhseReceiptHeader, AssignedUserId, '');
    end;

    /// <summary>
    /// Belgeyi bir operatöre atar. PerformedByUserId = atamayı YAPAN kimlik
    /// (masadan başkası atayabilir); boşsa oturumun BC hesabına düşülür.
    /// Atanan kullanıcı log mesajına yazılır ki devir zinciri okunabilsin.
    /// </summary>
    procedure AssignUser(var WhseReceiptHeader: Record "Warehouse Receipt Header"; AssignedUserId: Code[50]; PerformedByUserId: Code[50])
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        Log('Receipt.AssignUser', StrSubstNo(AssignLogTxt, WhseReceiptHeader."No.", OperatorOrNone(AssignedUserId)), PerformedByUserId);
        // WMS employees have their own identity, independent of the shared BC connection.
        if (StrLen(AssignedUserId) <= MaxStrLen(LocalUser.Username)) and
           LocalUser.Get(CopyStr(AssignedUserId, 1, MaxStrLen(LocalUser.Username))) then begin
            LocalUser.TestField(Disabled, false);
            WhseReceiptHeader."Assigned User ID" := AssignedUserId;
        end else
            WhseReceiptHeader.Validate("Assigned User ID", AssignedUserId);
        WhseReceiptHeader.Modify(true);
    end;

    procedure StartLP(var WhseReceiptHeader: Record "Warehouse Receipt Header"; TemplateCode: Code[20]): Code[20]
    var
        LP: Record "DOPSWHS LP Header";
        SeriesLine: Record "Warehouse Receipt Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        EffectiveTemplateCode: Code[20];
        ReceiptBinCode: Code[20];
        SeriesCode: Code[20];
        SeriesSeen: Boolean;
    begin
        // LP açan operatör: belgeye atanmış kullanıcı (uç nokta ayrı kimlik taşımıyor).
        Log('Receipt.StartLP', WhseReceiptHeader."No.", WhseReceiptHeader."Assigned User ID");
        // Ağ gecikmesi/tekrar dokunma aynı belge için sahipsiz ikinci bir LP
        // üretmesin. Başlıkta halen açık LP varsa idempotent olarak onu dön.
        if (WhseReceiptHeader."DOPSWHS LP No." <> '') and
           LP.Get(WhseReceiptHeader."DOPSWHS LP No.")
        then begin
            // BADE (14 Eki 2026): Palet LP / karma palet taslağı açık durumda
            // bekler ama ürün eklenemez. Onu aktif LP diye geri vermek "LP
            // Başlat"ı kilitliyordu; böyle bir başlıkta yeni LP açılır.
            if (LP.Status = LP.Status::Open) and not LP."Receipt Tracking Staged" then
                exit(LP."No.");
            // Built means the pallet was physically closed. Starting again in
            // the same receipt must create the next pallet, not reopen and mix
            // the new lot/quantity into the previous LP.
        end;

        EffectiveTemplateCode := TemplateCode;
        if EffectiveTemplateCode = '' then
            EffectiveTemplateCode := 'PALLET-EUR';

        ReceiptBinCode := GetSingleReceiptBin(WhseReceiptHeader."No.");
        // LP boş açılır, ürün sonra eklenir: belgedeki bütün ürünler aynı kategori serisine
        // bağlıysa (ör. hepsi yarı mamul) o seri, değilse şirketin LP No. Series'i.
        SeriesLine.SetRange("No.", WhseReceiptHeader."No.");
        SeriesLine.SetFilter("Item No.", '<>%1', '');
        if SeriesLine.FindSet() then
            repeat
                LPSeriesSetup.MergeItemLpNoSeries(SeriesLine."Item No.", SeriesCode, SeriesSeen);
            until SeriesLine.Next() = 0;
        LPMgt.Build(EffectiveTemplateCode, WhseReceiptHeader."Location Code", ReceiptBinCode, SeriesCode, LP);
        // Aktif LP yalnız Android belleğinde kalırsa ekran yenilenince
        // "LP Başlat" geri gelir ve ConfirmLine ürünü LP'siz kaydeder.
        WhseReceiptHeader."DOPSWHS LP No." := LP."No.";
        WhseReceiptHeader.Modify(true);
        exit(LP."No.");
    end;

    procedure StopLP(var WhseReceiptHeader: Record "Warehouse Receipt Header"; LpNo: Code[20]; PrintLabel: Boolean)
    begin
        StopLP(WhseReceiptHeader, LpNo, PrintLabel, '');
    end;

    procedure StopLP(var WhseReceiptHeader: Record "Warehouse Receipt Header"; LpNo: Code[20]; PrintLabel: Boolean; PrinterId: Code[50])
    var
        LP: Record "DOPSWHS LP Header";
        EmptyLPLine: Record "DOPSWHS LP Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        Telemetry: Codeunit "DOPSWHS Telemetry";
    begin
        Log('Receipt.StopLP', WhseReceiptHeader."No.", WhseReceiptHeader."Assigned User ID");
        LP.Get(LpNo);
        if LP."Pending Receipt No." <> '' then begin
            // BADE (8 Eki 2026): "LP Kapat" ile "Deftere Naklet" ayrı adımlar.
            // Taslak palet kapanır, içerik ve etiket belge nakledilince oluşur.
            if (LP."Pending Receipt No." = WhseReceiptHeader."No.") and ConvertToMultiLineDraft(LP) then begin
                if LP.Status = LP.Status::Open then begin
                    LP.Status := LP.Status::Built;
                    LP.Modify(true);
                end;
                exit;
            end;
            Error('LP içeriği henüz kaydedilmedi. LP''yi kapatmak için Mal Kabulü Kaydet düğmesini kullanın.');
        end;
        // Boş palet kapatılmaz: satırlar sonra bu LP'ye bağlanamaz ve stok LP'siz girer.
        EmptyLPLine.SetRange("LP No.", LP."No.");
        if EmptyLPLine.IsEmpty() then
            Error('%1 LP''si boş, kapatılamaz. Önce satırları bu LP''ye ekleyin.', LP."No.");
        // Closing the LP is the warehouse transaction; the combined MTE/LP label
        // is best-effort output and must not reopen the LP when a printer is
        // unavailable. No mobile/API contract changes are required.
        LPMgt.Stop(LP, false, PrinterId);
        if PrintLabel then begin
            ClearLastError();
            if not TryPrintCombinedMteLabel(LP, PrinterId, '') then
                Telemetry.LogWarning(
                    'Print.ReceiptLpLabelsFailed',
                    CopyStr(
                        StrSubstNo(
                            'Receipt LP %1 completed, but its combined MTE/LP label could not be printed: %2',
                            LP."No.", GetLastErrorText()),
                        1, 250),
                    WhseReceiptHeader."Assigned User ID");
        end;
    end;

    /// <summary>
    /// Distributes one receipt-line quantity over multiple newly generated LP numbers. The LPs
    /// remain empty drafts until receipt posting succeeds; item/lot/quantity is materialized in
    /// the same transaction as the warehouse receipt.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure CreateBulkLPDistribution(var WhseReceiptHeader: Record "Warehouse Receipt Header"; LineNo: Integer; ExpectedQty: Decimal; DistributionJson: Text; TemplateCode: Code[20]; PrintLabels: Boolean; PrinterId: Code[50]): Text
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        ExistingLPLine: Record "DOPSWHS LP Line";
        LP: Record "DOPSWHS LP Header";
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        LotSerialGen: Codeunit "DOPSWHS Lot Serial Generator";
        Rows: JsonArray;
        CreatedLPsJson: JsonArray;
        Response: JsonObject;
        RowToken: JsonToken;
        RowObject: JsonObject;
        QuantityToken: JsonToken;
        CreatedLPObject: JsonObject;
        RowQuantities: Dictionary of [Integer, Decimal];
        EffectiveTemplateCode: Code[20];
        LotNo: Code[50];
        GroupId: Text;
        GroupLots: Dictionary of [Text, Code[50]];
        GroupSupplierLots: Dictionary of [Text, Code[50]];
        GroupExpiryDates: Dictionary of [Text, Date];
        RowLots: Dictionary of [Integer, Code[50]];
        RowExpiryDates: Dictionary of [Integer, Date];
        TempAllocation: Record "DOPSWHS LP Line" temporary;
        SupplierLotNo: Code[50];
        ExistingSupplierLotNo: Code[50];
        GroupSupplierLotNo: Code[50];
        ExpiryDateText: Text;
        ExpiryDate: Date;
        GroupExpiryDate: Date;
        GroupLotNo: Code[50];
        RowQuantity: Decimal;
        DistributionTotal: Decimal;
        OutstandingQty: Decimal;
        RowIndex: Integer;
        LotRequired: Boolean;
        ExpiryRequired: Boolean;
        CreatedLPNo: Code[20];
        ResponseText: Text;
        OriginalLineNo: Integer;
    begin
        OriginalLineNo := LineNo;
        // Serialize distribution creation for the same receipt source line.
        WhseReceiptLine.LockTable();
        if not WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo) then
            Error('%1 mal kabul belgesinde %2 satırı bulunamadı.', WhseReceiptHeader."No.", LineNo);
        if ExpectedQty <= 0 then
            Error('Toplam kabul miktarı sıfırdan büyük olmalıdır.');
        if DistributionJson = '' then
            Error('LP dağıtım listesi boş olamaz.');
        Rows.ReadFrom(DistributionJson);
        if Rows.Count = 0 then
            Error('En az bir LP miktarı girilmelidir.');
        if Rows.Count > 200 then
            Error('Tek işlemde en fazla 200 LP oluşturulabilir.');

        OutstandingQty := WhseReceiptLine.Quantity - WhseReceiptLine."Qty. Received";
        if ExpectedQty > (OutstandingQty + 0.00001) then
            Error(
                'Toplam kabul miktarı satırın kalan miktarını aşamaz. Kalan: %1, girilen: %2.',
                OutstandingQty, ExpectedQty);

        LP.SetRange("Pending Receipt No.", WhseReceiptHeader."No.");
        LP.SetRange("Pending Receipt Line No.", LineNo);
        if not LP.IsEmpty() then
            Error(
                '%1 satırı için daha önce palet hazırlanmış. Çift LP oluşmaması için mevcut LP''leri kontrol edin.',
                LineNo);
        if LineHasMixedAllocation(WhseReceiptHeader."No.", LineNo) then
            Error('%1 satırı bir karma palet planında. Önce o dağıtımı iptal edin.', LineNo);
        LP.Reset();
        ExistingLPLine.SetRange("Source Document Type", ExistingLPLine."Source Document Type"::WhseReceipt);
        ExistingLPLine.SetRange("Source Document No.", WhseReceiptHeader."No.");
        ExistingLPLine.SetRange("Source Document Line No.", LineNo);
        ExistingLPLine.SetFilter(Quantity, '>0');
        if (not ExistingLPLine.IsEmpty()) and (WhseReceiptLine."Qty. Received" = 0) then
            Error(
                '%1 satırı için daha önce LP dağıtımı yapılmış. Çift LP oluşmaması için mevcut LP''leri kontrol edin.',
                LineNo);

        Item.Get(WhseReceiptLine."Item No.");
        if Item."Item Tracking Code" <> '' then begin
            ItemTrackingCode.Get(Item."Item Tracking Code");
            LotRequired := RequiresLotTracking(ItemTrackingCode);
            ExpiryRequired := ItemTrackingCode."Man. Expir. Date Entry Reqd.";
            if RequiresSerialTracking(ItemTrackingCode) then
                Error(
                    '%1 ürünü seri takipli olduğu için toplu LP dağıtımı kullanılamaz; seri numaralarını tek tek okutun.',
                    WhseReceiptLine."Item No.");
        end;

        RowIndex := 0;
        foreach RowToken in Rows do begin
            RowIndex += 1;
            RowObject := RowToken.AsObject();
            if not RowObject.Get('quantity', QuantityToken) then
                Error('%1. LP satırında miktar bulunamadı.', RowIndex);
            RowQuantity := QuantityToken.AsValue().AsDecimal();
            if RowQuantity <= 0 then
                Error('%1. LP satırının miktarı sıfırdan büyük olmalıdır.', RowIndex);

            if (StrLen(BulkJsonText(RowObject, 'lotNo')) > MaxStrLen(LotNo)) or
               (StrLen(BulkJsonText(RowObject, 'supplierLotNo')) > MaxStrLen(SupplierLotNo))
            then
                Error('%1. LP satırında lot numaraları en fazla 50 karakter olabilir.', RowIndex);
            LotNo := CopyStr(BulkJsonText(RowObject, 'lotNo'), 1, MaxStrLen(LotNo));
            SupplierLotNo := CopyStr(BulkJsonText(RowObject, 'supplierLotNo'), 1, MaxStrLen(SupplierLotNo));
            ExpiryDateText := BulkJsonText(RowObject, 'expiryDate');
            Clear(ExpiryDate);
            if ExpiryDateText <> '' then
                if not Evaluate(ExpiryDate, ExpiryDateText, 9) then
                    Error('%1. LP satırının SKT değeri geçersizdir: %2.', RowIndex, ExpiryDateText);

            if not LotRequired then begin
                LotNo := '';
                SupplierLotNo := '';
            end;
            GroupId := BulkJsonText(RowObject, 'groupId');
            if GroupId = '' then
                GroupId := 'RECEIPT'; // Existing clients send one common group.
            if GroupLots.ContainsKey(GroupId) then begin
                GroupLots.Get(GroupId, GroupLotNo);
                GroupSupplierLots.Get(GroupId, GroupSupplierLotNo);
                GroupExpiryDates.Get(GroupId, GroupExpiryDate);
                if LotNo = '' then
                    LotNo := GroupLotNo;
                if SupplierLotNo = '' then
                    SupplierLotNo := GroupSupplierLotNo;
                if ExpiryDate = 0D then
                    ExpiryDate := GroupExpiryDate;
                if (LotNo <> GroupLotNo) or (SupplierLotNo <> GroupSupplierLotNo) or
                   (ExpiryDate <> GroupExpiryDate)
                then
                    Error('%1 lot grubundaki LP''lerin lot, tedarikçi lotu ve SKT bilgileri aynı olmalıdır.', GroupId);
            end else begin
                if LotRequired then begin
                    // An explicitly reserved lot belongs to the first group only.
                    // Further groups get their own number when left blank.
                    if RowIndex = 1 then begin
                        if LotNo = '' then
                            LotNo := WhseReceiptLine."DOPSWHS Pending Lot No.";
                        EnsurePendingLotUnchanged(WhseReceiptLine, LotNo);
                    end;
                    if LotNo = '' then begin
                        LotNo := LotSerialGen.GenerateLotNoForItem(WhseReceiptLine."Item No.");
                        if LotNo = '' then
                            Error('%1 ürünü için iç lot numara serisi tanımlı değil.', WhseReceiptLine."Item No.");
                    end;
                end else begin
                    LotNo := '';
                    SupplierLotNo := '';
                end;
                GroupLots.Add(GroupId, LotNo);
                GroupSupplierLots.Add(GroupId, SupplierLotNo);
                GroupExpiryDates.Add(GroupId, ExpiryDate);
            end;

            if ExpiryRequired and (ExpiryDate = 0D) then
                Error('%1. LP satırında son kullanma tarihi zorunludur.', RowIndex);
            if (ExpiryDate <> 0D) and (ExpiryDate < Today) then
                Error('%1. LP satırında geçmiş son kullanma tarihi kullanılamaz: %2.', RowIndex, ExpiryDate);
            if (SupplierLotNo <> '') and (LotNo = '') then
                Error('%1. LP satırında tedarikçi lotu için iç lot zorunludur.', RowIndex);

            // PersistSupplierLot rejects assigning two suppliers to one internal lot.
            if SupplierLotNo <> '' then begin
                GetSupplierLot(WhseReceiptLine, LotNo, ExistingSupplierLotNo);
                if (ExistingSupplierLotNo <> '') and (ExistingSupplierLotNo <> SupplierLotNo) then
                    Error('%1 iç lotu daha önce %2 tedarikçi lotuyla eşleştirilmiş. Girilen değer: %3.',
                        LotNo, ExistingSupplierLotNo, SupplierLotNo);
                PersistSupplierLot(WhseReceiptLine."Item No.", WhseReceiptLine."Variant Code", LotNo, SupplierLotNo);
            end;
            AddReceiptTrackingAllocation(TempAllocation, LotNo, '', ExpiryDate, RowQuantity);
            RowLots.Add(RowIndex, LotNo);
            RowExpiryDates.Add(RowIndex, ExpiryDate);
            RowQuantities.Add(RowIndex, RowQuantity);
            DistributionTotal += RowQuantity;
        end;

        if Abs(DistributionTotal - ExpectedQty) > 0.00001 then
            Error(
                'LP miktarları toplam kabul miktarına eşit olmalıdır. Kabul: %1, LP toplamı: %2, fark: %3.',
                ExpectedQty, DistributionTotal, ExpectedQty - DistributionTotal);

        EffectiveTemplateCode := TemplateCode;
        if EffectiveTemplateCode = '' then
            EffectiveTemplateCode := 'PALLET-EUR';

        // Bu adım yalnız boş LP numaralarını ve planlanan dağılımı hazırlar.
        // Ürün/lot/miktar satırı Mal Kabulü Kaydet başarılı olana kadar LP
        // içine yazılmaz; böylece taslak veya silinen belge stoklu LP bırakmaz.
        for RowIndex := 1 to Rows.Count do begin
            RowQuantities.Get(RowIndex, RowQuantity);
            RowLots.Get(RowIndex, LotNo);
            RowExpiryDates.Get(RowIndex, ExpiryDate);
            Clear(LP);
            LPMgt.Build(
                EffectiveTemplateCode, WhseReceiptHeader."Location Code",
                WhseReceiptLine."Bin Code", LPSeriesSetup.ItemLpNoSeries(WhseReceiptLine."Item No."), LP);
            LP."Pending Receipt No." := WhseReceiptLine."No.";
            LP."Pending Receipt Line No." := WhseReceiptLine."Line No.";
            LP."Planned Quantity" := RowQuantity;
            LP."Pending Receipt Lot No." := LotNo;
            LP."Pending Receipt Expiry" := ExpiryDate;
            LP."Receipt Tracking Staged" := true;
            LP.Modify(true);

            CreatedLPNo := LP."No.";
            Clear(CreatedLPObject);
            CreatedLPObject.Add('lpNo', CreatedLPNo);
            CreatedLPObject.Add('quantity', RowQuantity);
            CreatedLPObject.Add('lotNo', LotNo);
            CreatedLPsJson.Add(CreatedLPObject);
            if WhseReceiptHeader."DOPSWHS LP No." = '' then
                WhseReceiptHeader."DOPSWHS LP No." := CreatedLPNo;
        end;

        // Keep one purchase/receipt line. Allocate tracking quantities by lot;
        // physical LPs retain their own quantities and staged tracking.
        WhseReceiptLine.Validate("Qty. to Receive", ExpectedQty);
        Clear(WhseReceiptLine."DOPSWHS LP No.");
        Clear(WhseReceiptLine."DOPSWHS Pending Lot No.");
        WhseReceiptLine.Modify(true);
        PersistReceiptTrackingAllocations(WhseReceiptLine, TempAllocation);

        WhseReceiptHeader.Modify(true);

        Log(
            'Receipt.BulkLPDistribution',
            StrSubstNo('%1 line=%2 lpCount=%3 qty=%4', WhseReceiptHeader."No.", OriginalLineNo, Rows.Count, ExpectedQty),
            WhseReceiptHeader."Assigned User ID");
        Response.Add('count', Rows.Count);
        Response.Add('totalQty', ExpectedQty);
        Response.Add('lpNos', CreatedLPsJson);
        Response.WriteTo(ResponseText);
        exit(ResponseText);
    end;

    /// <summary>
    /// BADE (14 Eki 2026): karma palet dağıtımı. Birden çok mal kabul satırı N
    /// fiziksel palete bölünür ve her palet birden çok ürün taşır (ör. AB.02316 +
    /// AB.02317, 4 palet, her ürün kendi lotuyla). Paletler boş taslak LP olarak
    /// açılır; palet × satır × miktar × lot planı "Receipt Mixed Alloc." tablosunda
    /// tutulur ve Mal Kabulü Kaydet transaction'ında LP satırlarına yazılır.
    /// distributionJson:
    /// {"lines":[{"lineNo":10000,"expectedQty":20020,"lotNo":"","supplierLotNo":"","expiryDate":""}],
    ///  "pallets":[{"items":[{"lineNo":10000,"quantity":5005},{"lineNo":20000,"quantity":5005}]}]}
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure CreateMixedLPDistribution(var WhseReceiptHeader: Record "Warehouse Receipt Header"; DistributionJson: Text; TemplateCode: Code[20]): Text
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
        LP: Record "DOPSWHS LP Header";
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
        TempAllocation: Record "DOPSWHS LP Line" temporary;
        LPMgt: Codeunit "DOPSWHS LP Management";
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        PalletSeriesCode: Code[20];
        PalletSeriesSeen: Boolean;
        LotSerialGen: Codeunit "DOPSWHS Lot Serial Generator";
        Root: JsonObject;
        LinesArray: JsonArray;
        PalletsArray: JsonArray;
        ItemsArray: JsonArray;
        Token: JsonToken;
        ItemToken: JsonToken;
        Value: JsonToken;
        LineObject: JsonObject;
        ItemObject: JsonObject;
        PalletObject: JsonObject;
        Response: JsonObject;
        CreatedLPs: JsonArray;
        CreatedLP: JsonObject;
        LineLots: Dictionary of [Integer, Code[50]];
        LineExpiry: Dictionary of [Integer, Date];
        LineExpected: Dictionary of [Integer, Decimal];
        LineAllocated: Dictionary of [Integer, Decimal];
        PalletLines: Dictionary of [Integer, Boolean];
        LineNos: List of [Integer];
        DistributionId: Guid;
        LotNo: Code[50];
        SupplierLotNo: Code[50];
        ExistingSupplierLotNo: Code[50];
        EffectiveTemplateCode: Code[20];
        PalletBinCode: Code[20];
        ExpiryDateText: Text;
        ResponseText: Text;
        ExpiryDate: Date;
        LineNo: Integer;
        PalletIndex: Integer;
        ExpectedQty: Decimal;
        OutstandingQty: Decimal;
        Qty: Decimal;
        Allocated: Decimal;
        PalletTotal: Decimal;
        LotRequired: Boolean;
        ExpiryRequired: Boolean;
    begin
        if DistributionJson = '' then
            Error('Karma palet planı boş olamaz.');
        if not Root.ReadFrom(DistributionJson) then
            Error('Karma palet planı okunamadı.');
        if not Root.Get('lines', Token) then
            Error('Karma palet planında ürün satırı yok.');
        LinesArray := Token.AsArray();
        if not Root.Get('pallets', Token) then
            Error('Karma palet planında palet yok.');
        PalletsArray := Token.AsArray();
        if LinesArray.Count() = 0 then
            Error('Karma palet için en az bir mal kabul satırı seçin.');
        if PalletsArray.Count() = 0 then
            Error('Karma palet için en az bir palet girin.');
        if PalletsArray.Count() > 200 then
            Error('Tek işlemde en fazla 200 LP oluşturulabilir.');

        // Aynı belgenin satırları için dağıtımları sıraya koy.
        WhseReceiptLine.LockTable();
        foreach Token in LinesArray do begin
            LineObject := Token.AsObject();
            if not LineObject.Get('lineNo', Value) then
                Error('Karma palet planında satır numarası eksik.');
            LineNo := Value.AsValue().AsInteger();
            if LineNos.Contains(LineNo) then
                Error('%1 satırı karma palet planında birden fazla kez seçilmiş.', LineNo);
            if not WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo) then
                Error('%1 mal kabul belgesinde %2 satırı bulunamadı.', WhseReceiptHeader."No.", LineNo);
            EnsureLineFreeForDistribution(WhseReceiptLine);
            if not LineObject.Get('expectedQty', Value) then
                Error('%1 ürünü için kabul miktarı eksik.', WhseReceiptLine."Item No.");
            ExpectedQty := Value.AsValue().AsDecimal();
            if ExpectedQty <= 0 then
                Error('%1 ürününün kabul miktarı sıfırdan büyük olmalıdır.', WhseReceiptLine."Item No.");
            OutstandingQty := WhseReceiptLine.Quantity - WhseReceiptLine."Qty. Received";
            if ExpectedQty > (OutstandingQty + 0.00001) then
                Error(
                    '%1 ürününün kabul miktarı satırın kalan miktarını aşamaz. Kalan: %2, girilen: %3.',
                    WhseReceiptLine."Item No.", OutstandingQty, ExpectedQty);
            if LineNos.Count() = 0 then
                PalletBinCode := WhseReceiptLine."Bin Code"
            else
                if WhseReceiptLine."Bin Code" <> PalletBinCode then
                    Error(
                        'Karma paletteki ürünler aynı mal kabul gözünde olmalıdır (%1: %2, diğerleri: %3).',
                        WhseReceiptLine."Item No.", WhseReceiptLine."Bin Code", PalletBinCode);

            LotRequired := false;
            ExpiryRequired := false;
            Item.Get(WhseReceiptLine."Item No.");
            if Item."Item Tracking Code" <> '' then begin
                ItemTrackingCode.Get(Item."Item Tracking Code");
                LotRequired := RequiresLotTracking(ItemTrackingCode);
                ExpiryRequired := ItemTrackingCode."Man. Expir. Date Entry Reqd.";
                if RequiresSerialTracking(ItemTrackingCode) then
                    Error(
                        '%1 ürünü seri takipli olduğu için karma palet dağıtımı kullanılamaz; seri numaralarını tek tek okutun.',
                        WhseReceiptLine."Item No.");
            end;
            if (StrLen(BulkJsonText(LineObject, 'lotNo')) > MaxStrLen(LotNo)) or
               (StrLen(BulkJsonText(LineObject, 'supplierLotNo')) > MaxStrLen(SupplierLotNo))
            then
                Error('%1 ürününde lot numaraları en fazla 50 karakter olabilir.', WhseReceiptLine."Item No.");
            LotNo := CopyStr(BulkJsonText(LineObject, 'lotNo'), 1, MaxStrLen(LotNo));
            SupplierLotNo := CopyStr(BulkJsonText(LineObject, 'supplierLotNo'), 1, MaxStrLen(SupplierLotNo));
            ExpiryDateText := BulkJsonText(LineObject, 'expiryDate');
            Clear(ExpiryDate);
            if ExpiryDateText <> '' then
                if not Evaluate(ExpiryDate, ExpiryDateText, 9) then
                    Error('%1 ürününün SKT değeri geçersizdir: %2.', WhseReceiptLine."Item No.", ExpiryDateText);
            if LotRequired then begin
                if LotNo = '' then
                    LotNo := WhseReceiptLine."DOPSWHS Pending Lot No.";
                EnsurePendingLotUnchanged(WhseReceiptLine, LotNo);
                if LotNo = '' then begin
                    LotNo := LotSerialGen.GenerateLotNoForItem(WhseReceiptLine."Item No.");
                    if LotNo = '' then
                        Error('%1 ürünü için iç lot numara serisi tanımlı değil.', WhseReceiptLine."Item No.");
                end;
            end else begin
                LotNo := '';
                SupplierLotNo := '';
            end;
            if ExpiryRequired and (ExpiryDate = 0D) then
                Error('%1 ürünü için son kullanma tarihi zorunludur.', WhseReceiptLine."Item No.");
            if (ExpiryDate <> 0D) and (ExpiryDate < Today) then
                Error('%1 ürününde geçmiş son kullanma tarihi kullanılamaz: %2.', WhseReceiptLine."Item No.", ExpiryDate);
            if SupplierLotNo <> '' then begin
                GetSupplierLot(WhseReceiptLine, LotNo, ExistingSupplierLotNo);
                if (ExistingSupplierLotNo <> '') and (ExistingSupplierLotNo <> SupplierLotNo) then
                    Error('%1 iç lotu daha önce %2 tedarikçi lotuyla eşleştirilmiş. Girilen değer: %3.',
                        LotNo, ExistingSupplierLotNo, SupplierLotNo);
                PersistSupplierLot(WhseReceiptLine."Item No.", WhseReceiptLine."Variant Code", LotNo, SupplierLotNo);
            end;
            LineNos.Add(LineNo);
            LineLots.Add(LineNo, LotNo);
            LineExpiry.Add(LineNo, ExpiryDate);
            LineExpected.Add(LineNo, ExpectedQty);
            LineAllocated.Add(LineNo, 0);
        end;

        PalletIndex := 0;
        foreach Token in PalletsArray do begin
            PalletIndex += 1;
            PalletObject := Token.AsObject();
            if not PalletObject.Get('items', Value) then
                Error('%1. paletin ürünleri eksik.', PalletIndex);
            ItemsArray := Value.AsArray();
            Clear(PalletLines);
            PalletTotal := 0;
            foreach ItemToken in ItemsArray do begin
                ItemObject := ItemToken.AsObject();
                if not ItemObject.Get('lineNo', Value) then
                    Error('%1. palette satır numarası eksik.', PalletIndex);
                LineNo := Value.AsValue().AsInteger();
                if not LineNos.Contains(LineNo) then
                    Error('%1. palette seçilmemiş bir satır var: %2.', PalletIndex, LineNo);
                if PalletLines.ContainsKey(LineNo) then
                    Error('%1. palette aynı satır iki kez girilmiş: %2.', PalletIndex, LineNo);
                PalletLines.Add(LineNo, true);
                if not ItemObject.Get('quantity', Value) then
                    Error('%1. palette miktar eksik.', PalletIndex);
                Qty := Value.AsValue().AsDecimal();
                if (Qty < 0) or (Round(Qty, 0.00001) <> Qty) then
                    Error('%1. paletteki miktar geçersizdir: %2.', PalletIndex, Qty);
                LineAllocated.Get(LineNo, Allocated);
                LineAllocated.Set(LineNo, Allocated + Qty);
                PalletTotal += Qty;
            end;
            if PalletTotal <= 0 then
                Error('%1. palet boş. Her palete en az bir ürün miktarı girin.', PalletIndex);
        end;

        foreach LineNo in LineNos do begin
            LineExpected.Get(LineNo, ExpectedQty);
            LineAllocated.Get(LineNo, Allocated);
            if Abs(Allocated - ExpectedQty) > 0.00001 then begin
                WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo);
                Error(
                    '%1 ürününün paletlere dağıtılan toplamı (%2) kabul miktarına (%3) eşit değil.',
                    WhseReceiptLine."Item No.", Allocated, ExpectedQty);
            end;
        end;

        EffectiveTemplateCode := TemplateCode;
        if EffectiveTemplateCode = '' then
            EffectiveTemplateCode := 'PALLET-EUR';
        DistributionId := CreateGuid();

        // Yalnız boş LP numaraları ve plan hazırlanır. Ürün satırları Mal Kabulü
        // Kaydet başarılı olana kadar LP'ye yazılmaz (Palet LP ile aynı kural).
        PalletIndex := 0;
        foreach Token in PalletsArray do begin
            PalletIndex += 1;
            Token.AsObject().Get('items', Value);
            ItemsArray := Value.AsArray();
            PalletTotal := 0;
            foreach ItemToken in ItemsArray do begin
                ItemToken.AsObject().Get('quantity', Value);
                PalletTotal += Value.AsValue().AsDecimal();
            end;
            // Karma palet: paletteki bütün ürünler aynı kategori serisine bağlıysa o seri.
            Clear(PalletSeriesCode);
            Clear(PalletSeriesSeen);
            foreach ItemToken in ItemsArray do begin
                ItemToken.AsObject().Get('lineNo', Value);
                WhseReceiptLine.Get(WhseReceiptHeader."No.", Value.AsValue().AsInteger());
                LPSeriesSetup.MergeItemLpNoSeries(WhseReceiptLine."Item No.", PalletSeriesCode, PalletSeriesSeen);
            end;
            Clear(LP);
            LPMgt.Build(EffectiveTemplateCode, WhseReceiptHeader."Location Code", PalletBinCode, PalletSeriesCode, LP);
            LP."Pending Receipt No." := WhseReceiptHeader."No.";
            LP."Pending Receipt Line No." := 0;
            LP."Planned Quantity" := PalletTotal;
            // Staged: LP Başlat bu taslağı aktif LP olarak geri vermez, satır eklenmez.
            LP."Receipt Tracking Staged" := true;
            LP.Modify(true);
            foreach ItemToken in ItemsArray do begin
                ItemObject := ItemToken.AsObject();
                ItemObject.Get('lineNo', Value);
                LineNo := Value.AsValue().AsInteger();
                ItemObject.Get('quantity', Value);
                Qty := Value.AsValue().AsDecimal();
                if Qty > 0 then begin
                    WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo);
                    LineLots.Get(LineNo, LotNo);
                    LineExpiry.Get(LineNo, ExpiryDate);
                    Allocation.Init();
                    Allocation."LP No." := LP."No.";
                    Allocation."Receipt Line No." := LineNo;
                    Allocation."Receipt No." := WhseReceiptHeader."No.";
                    Allocation."Item No." := WhseReceiptLine."Item No.";
                    Allocation."Variant Code" := WhseReceiptLine."Variant Code";
                    Allocation."Unit of Measure Code" := WhseReceiptLine."Unit of Measure Code";
                    Allocation.Quantity := Qty;
                    Allocation."Lot No." := LotNo;
                    Allocation."Expiration Date" := ExpiryDate;
                    Allocation."Distribution ID" := DistributionId;
                    Allocation."Pallet No." := PalletIndex;
                    Allocation.Insert(true);
                end;
            end;
            Clear(CreatedLP);
            CreatedLP.Add('lpNo', LP."No.");
            CreatedLP.Add('palletNo', PalletIndex);
            CreatedLP.Add('quantity', PalletTotal);
            CreatedLPs.Add(CreatedLP);
            if WhseReceiptHeader."DOPSWHS LP No." = '' then
                WhseReceiptHeader."DOPSWHS LP No." := LP."No.";
        end;

        // Satır başına tek mal kabul satırı korunur; lot/SKT izleme kaydı satırın
        // bütün paletleri için bir kez yazılır.
        foreach LineNo in LineNos do begin
            WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo);
            LineExpected.Get(LineNo, ExpectedQty);
            LineLots.Get(LineNo, LotNo);
            LineExpiry.Get(LineNo, ExpiryDate);
            WhseReceiptLine.Validate("Qty. to Receive", ExpectedQty);
            Clear(WhseReceiptLine."DOPSWHS LP No.");
            Clear(WhseReceiptLine."DOPSWHS Pending Lot No.");
            WhseReceiptLine.Modify(true);
            TempAllocation.Reset();
            TempAllocation.DeleteAll();
            AddReceiptTrackingAllocation(TempAllocation, LotNo, '', ExpiryDate, ExpectedQty);
            PersistReceiptTrackingAllocations(WhseReceiptLine, TempAllocation);
        end;
        WhseReceiptHeader.Modify(true);

        Log(
            'Receipt.MixedLPDistribution',
            StrSubstNo('%1 lines=%2 pallets=%3', WhseReceiptHeader."No.", LineNos.Count(), PalletsArray.Count()),
            WhseReceiptHeader."Assigned User ID");
        Response.Add('count', PalletsArray.Count());
        Response.Add('lineCount', LineNos.Count());
        Response.Add('lpNos', CreatedLPs);
        Response.WriteTo(ResponseText);
        exit(ResponseText);
    end;

    /// <summary>
    /// BADE (14 Eki 2026): hazırlanmış Palet LP ya da karma palet dağıtımını geri
    /// alır. Taslak LP'ler boştur (ürün satırı yalnız kayıtta yazılır), bu yüzden
    /// bozulur; satırın lot ayırması temizlenir ve kabul miktarı sıfırlanır.
    /// Karma dağıtımda aynı işlemle açılmış bütün paletler ve satırlar birlikte
    /// geri alınır.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure CancelLPDistribution(var WhseReceiptHeader: Record "Warehouse Receipt Header"; LineNo: Integer): Text
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
        GroupAllocation: Record "DOPSWHS Receipt Mixed Alloc.";
        LP: Record "DOPSWHS LP Header";
        RemainingLP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        LpNos: List of [Code[20]];
        AffectedLines: List of [Integer];
        Response: JsonObject;
        CancelledLps: JsonArray;
        CancelledLines: JsonArray;
        LpNo: Code[20];
        AffectedLineNo: Integer;
        ResponseText: Text;
    begin
        if not WhseReceiptLine.Get(WhseReceiptHeader."No.", LineNo) then
            Error('%1 mal kabul belgesinde %2 satırı bulunamadı.', WhseReceiptHeader."No.", LineNo);
        Allocation.SetRange("Receipt No.", WhseReceiptHeader."No.");
        Allocation.SetRange("Receipt Line No.", LineNo);
        if Allocation.FindFirst() then begin
            GroupAllocation.SetRange("Distribution ID", Allocation."Distribution ID");
            if GroupAllocation.FindSet() then
                repeat
                    if not LpNos.Contains(GroupAllocation."LP No.") then
                        LpNos.Add(GroupAllocation."LP No.");
                    if not AffectedLines.Contains(GroupAllocation."Receipt Line No.") then
                        AffectedLines.Add(GroupAllocation."Receipt Line No.");
                until GroupAllocation.Next() = 0;
        end else begin
            LP.SetRange("Pending Receipt No.", WhseReceiptHeader."No.");
            LP.SetRange("Pending Receipt Line No.", LineNo);
            LP.SetRange("Receipt Tracking Staged", true);
            if LP.FindSet() then
                repeat
                    LpNos.Add(LP."No.");
                until LP.Next() = 0;
            if LpNos.Count() > 0 then
                AffectedLines.Add(LineNo);
        end;
        if LpNos.Count() = 0 then
            Error('%1 satırı için hazırlanmış palet dağıtımı bulunamadı.', LineNo);

        foreach LpNo in LpNos do begin
            LP.Get(LpNo);
            LPLine.SetRange("LP No.", LpNo);
            if not LPLine.IsEmpty() then
                Error('%1 LP''sinde ürün bulunuyor; dağıtım geri alınamaz.', LpNo);
            if not (LP.Status in [LP.Status::Open, LP.Status::Built]) then
                Error('%1 LP''si %2 durumunda; dağıtım geri alınamaz.', LpNo, Format(LP.Status));
        end;

        if not IsNullGuid(Allocation."Distribution ID") then begin
            GroupAllocation.SetRange("Distribution ID", Allocation."Distribution ID");
            GroupAllocation.DeleteAll(true);
        end;

        foreach LpNo in LpNos do begin
            LP.Get(LpNo);
            Clear(LP."Pending Receipt No.");
            LP."Pending Receipt Line No." := 0;
            LP."Planned Quantity" := 0;
            ClearPendingReceiptTracking(LP);
            LP.Modify(true);
            LPMgt.Unbuild(LP);
            CancelledLps.Add(LpNo);
        end;

        foreach AffectedLineNo in AffectedLines do
            // Plandaki bir satır BC'den silinmiş olabilir; kalan satırlar yine temizlenir.
            if WhseReceiptLine.Get(WhseReceiptHeader."No.", AffectedLineNo) then begin
                DeleteSourceReservationTracking(WhseReceiptLine);
                DeleteWarehouseItemTracking(WhseReceiptLine);
                WhseReceiptLine.Get(WhseReceiptHeader."No.", AffectedLineNo);
                ExcludeLineFromPost(WhseReceiptLine);
                CancelledLines.Add(AffectedLineNo);
            end;

        // Başlık iptal edilen bir taslağı gösteriyorsa belgede kalan bir taslağa
        // taşınır; LP'li belge kuralı (EnsureReceiptLinesHaveLp) korunur.
        WhseReceiptHeader.Get(WhseReceiptHeader."No.");
        if LpNos.Contains(WhseReceiptHeader."DOPSWHS LP No.") then begin
            Clear(WhseReceiptHeader."DOPSWHS LP No.");
            RemainingLP.SetRange("Pending Receipt No.", WhseReceiptHeader."No.");
            if RemainingLP.FindFirst() then
                WhseReceiptHeader."DOPSWHS LP No." := RemainingLP."No.";
            WhseReceiptHeader.Modify(true);
        end;

        Log(
            'Receipt.CancelLPDistribution',
            StrSubstNo('%1 line=%2 lpCount=%3', WhseReceiptHeader."No.", LineNo, LpNos.Count()),
            WhseReceiptHeader."Assigned User ID");
        Response.Add('lpNos', CancelledLps);
        Response.Add('lineNos', CancelledLines);
        Response.WriteTo(ResponseText);
        exit(ResponseText);
    end;

    /// <summary>
    /// Kayıt transaction'ında karma paletin planı LP satırlarına yazılır. Paletin
    /// ürünleri ya hep birlikte bu kayda girer ya da hep birlikte sonraki dalgayı
    /// bekler; bir kısmı dışarıda kalırsa fiziksel palet ikiye bölünemeyeceği için
    /// kayıt durdurulur.
    /// </summary>
    local procedure MaterializeMixedReceiptLP(var LP: Record "DOPSWHS LP Header"; ReceiptNo: Code[20])
    var
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
        ReceiptLine: Record "Warehouse Receipt Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        IncludedCount: Integer;
        ExcludedCount: Integer;
        ExcludedItems: Text;
    begin
        Allocation.SetRange("LP No.", LP."No.");
        if not Allocation.FindSet() then
            exit;
        repeat
            if not ReceiptLine.Get(ReceiptNo, Allocation."Receipt Line No.") then
                Error('%1 karma paletinin %2 mal kabul satırı bulunamadı.', LP."No.", Allocation."Receipt Line No.");
            if ReceiptLine."Qty. to Receive" > 0 then
                IncludedCount += 1
            else begin
                ExcludedCount += 1;
                if ExcludedItems <> '' then
                    ExcludedItems += ', ';
                ExcludedItems += ReceiptLine."Item No.";
            end;
        until Allocation.Next() = 0;
        if IncludedCount = 0 then
            exit;
        if ExcludedCount > 0 then
            Error(
                '%1 karma paletindeki %2 bu kayda dahil değil. Karma paletin bütün ürünleri birlikte kaydedilmelidir.',
                LP."No.", ExcludedItems);
        if LP.Status = LP.Status::Built then
            LPMgt.Reopen(LP);
        if LP.Status <> LP.Status::Open then
            Error('%1 LP''si mal kabul kaydı için açık durumda değil.', LP."No.");
        Allocation.FindSet();
        repeat
            ReceiptLine.Get(ReceiptNo, Allocation."Receipt Line No.");
            LPMgt.AddLine(
                LP, ReceiptLine."Item No.", ReceiptLine."Unit of Measure Code",
                Allocation.Quantity, Allocation."Lot No.", '', Allocation."Expiration Date");
            StampReceiptSourceOnLastLpLine(LP."No.", ReceiptLine);
        until Allocation.Next() = 0;
        Allocation.DeleteAll(true);
        LP.Get(LP."No.");
        ReleaseReceiptDraft(LP);
    end;

    local procedure MixedAllocationExists(LpNo: Code[20]): Boolean
    var
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
    begin
        if LpNo = '' then
            exit(false);
        Allocation.SetRange("LP No.", LpNo);
        exit(not Allocation.IsEmpty());
    end;

    local procedure LineHasMixedAllocation(ReceiptNo: Code[20]; LineNo: Integer): Boolean
    var
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
    begin
        Allocation.SetRange("Receipt No.", ReceiptNo);
        Allocation.SetRange("Receipt Line No.", LineNo);
        exit(not Allocation.IsEmpty());
    end;

    /// <summary>Bir satır aynı anda yalnız tek bir palet planında olabilir.</summary>
    local procedure EnsureLineFreeForDistribution(WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        PendingLP: Record "DOPSWHS LP Header";
        BoundLP: Record "DOPSWHS LP Header";
        ExistingLPLine: Record "DOPSWHS LP Line";
    begin
        PendingLP.SetRange("Pending Receipt No.", WhseReceiptLine."No.");
        PendingLP.SetRange("Pending Receipt Line No.", WhseReceiptLine."Line No.");
        if not PendingLP.IsEmpty() then
            Error('%1 ürünü için Palet LP dağıtımı zaten hazırlanmış. Önce o dağıtımı iptal edin.', WhseReceiptLine."Item No.");
        if LineHasMixedAllocation(WhseReceiptLine."No.", WhseReceiptLine."Line No.") then
            Error('%1 ürünü zaten bir karma palet planında. Önce o dağıtımı iptal edin.', WhseReceiptLine."Item No.");
        // Miktarı sıfırlanmış satırın eski LP bağı karma plan hazırlanırken temizlenir.
        if (WhseReceiptLine."DOPSWHS LP No." <> '') and (WhseReceiptLine."Qty. to Receive" > 0) then
            if BoundLP.Get(WhseReceiptLine."DOPSWHS LP No.") then
                if (BoundLP."Pending Receipt No." = WhseReceiptLine."No.") or
                   (BoundLP.Status = BoundLP.Status::Open)
                then
                    Error(
                        '%1 ürünü %2 LP''sine %3 miktarla bağlı. Karma palet için önce bu ürünün miktarını sıfırlayın.',
                        WhseReceiptLine."Item No.", WhseReceiptLine."DOPSWHS LP No.", WhseReceiptLine."Qty. to Receive");
        ExistingLPLine.SetRange("Source Document Type", ExistingLPLine."Source Document Type"::WhseReceipt);
        ExistingLPLine.SetRange("Source Document No.", WhseReceiptLine."No.");
        ExistingLPLine.SetRange("Source Document Line No.", WhseReceiptLine."Line No.");
        ExistingLPLine.SetFilter(Quantity, '>0');
        if (not ExistingLPLine.IsEmpty()) and (WhseReceiptLine."Qty. Received" = 0) then
            Error('%1 ürünü için daha önce LP içeriği oluşmuş. Çift LP oluşmaması için mevcut LP''leri kontrol edin.', WhseReceiptLine."Item No.");
    end;

    /// <summary>
    /// Karma palet planındaki satırın terminalden yeniden onaylanması. Plan
    /// bozulmaz: miktar ve lot planla aynı olmalıdır; değişiklik için dağıtım
    /// iptal edilip yeniden hazırlanır.
    /// </summary>
    local procedure ConfirmMixedReceiptLine(var ReceiptLine: Record "Warehouse Receipt Line"; QtyToReceive: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; BinCode: Code[20]; SupplierLotNo: Code[50]): Boolean
    var
        Allocation: Record "DOPSWHS Receipt Mixed Alloc.";
        StoredLine: Record "Warehouse Receipt Line";
        ExistingSupplierLotNo: Code[50];
    begin
        Allocation.SetRange("Receipt No.", ReceiptLine."No.");
        Allocation.SetRange("Receipt Line No.", ReceiptLine."Line No.");
        if Allocation.IsEmpty() then
            exit(false);
        Allocation.CalcSums(Quantity);
        if Abs(Allocation.Quantity - QtyToReceive) > 0.00001 then
            Error(
                'Bu satır karma paletlere toplam %1 olarak dağıtıldı. Miktarı değiştirmek için önce dağıtımı iptal edin.',
                Allocation.Quantity);
        Allocation.FindFirst();
        GetSupplierLot(ReceiptLine, Allocation."Lot No.", ExistingSupplierLotNo);
        if ((LotNo <> '') and (LotNo <> Allocation."Lot No.")) or
           (SerialNo <> '') or
           ((SupplierLotNo <> '') and (SupplierLotNo <> ExistingSupplierLotNo)) or
           ((ExpiryDate <> 0D) and (ExpiryDate <> Allocation."Expiration Date"))
        then
            Error('Karma palet dağıtımı hazırlanmış. Lot bilgileri tek satır onayıyla değiştirilemez; önce dağıtımı iptal edin.');
        // API, gelen gözü Rec'e yazıp gönderir: karşılaştırma veritabanındaki satırla.
        if StoredLine.Get(ReceiptLine."No.", ReceiptLine."Line No.") then
            if ((BinCode <> '') and (BinCode <> StoredLine."Bin Code")) or (ReceiptLine."Bin Code" <> StoredLine."Bin Code") then
                Error('Karma palet dağıtımı yapılmış satırın mal kabul gözü değiştirilemez; önce dağıtımı iptal edin.');
        ReceiptLine.Validate("Qty. to Receive", QtyToReceive);
        Clear(ReceiptLine."DOPSWHS LP No.");
        ReceiptLine.Modify(true);
        exit(true);
    end;

    /// <summary>Geriye dönük imza: operatör kimliği belgenin atamasından okunur.</summary>
    procedure ConfirmLine(var WhseReceiptLine: Record "Warehouse Receipt Line"; QtyToReceive: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; LicensePlateNo: Code[20]; BinCode: Code[20])
    begin
        ConfirmLine(WhseReceiptLine, QtyToReceive, LotNo, SerialNo, ExpiryDate, LicensePlateNo, BinCode, '', '');
    end;

    /// <summary>
    /// Satır onayı (okutma). OperatorUserId = okutmayı yapan WMS operatörü;
    /// boşsa belgeye atanmış kullanıcıya düşülür.
    /// </summary>
    procedure ConfirmLine(var WhseReceiptLine: Record "Warehouse Receipt Line"; QtyToReceive: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; LicensePlateNo: Code[20]; BinCode: Code[20]; OperatorUserId: Code[50])
    begin
        ConfirmLine(WhseReceiptLine, QtyToReceive, LotNo, SerialNo, ExpiryDate, LicensePlateNo, BinCode, '', OperatorUserId);
    end;

    /// <summary>
    /// Mal kabul satırını iç lot/seri ve isteğe bağlı tedarikçi lotuyla birlikte onaylar.
    /// Girilmişse tedarikçi lotu Lot No. Information kartına yazılır.
    /// </summary>
    procedure ConfirmLine(var WhseReceiptLine: Record "Warehouse Receipt Line"; QtyToReceive: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; LicensePlateNo: Code[20]; BinCode: Code[20]; SupplierLotNo: Code[50]; OperatorUserId: Code[50])
    var
        LP: Record "DOPSWHS LP Header";
        WhseReceiptHeader: Record "Warehouse Receipt Header";
        LotSerialGen: Codeunit "DOPSWHS Lot Serial Generator";
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
        ExistingLotNo: Code[50];
        ExistingSerialNo: Code[50];
        ExistingExpiryDate: Date;
        PendingLP: Record "DOPSWHS LP Header";
        StoredLine: Record "Warehouse Receipt Line";
    begin
        Log('Receipt.ConfirmLine', WhseReceiptLine."No.", EffectiveOperator(OperatorUserId, ReceiptOperator(WhseReceiptLine."No.")));
        // The header points at the first pallet even for a bulk 50 + 50 plan.
        // Reconfirming the 100-unit source row must not overwrite that first
        // pallet with 100 and leave a second 50-unit draft behind.
        PendingLP.LockTable();
        PendingLP.SetRange("Pending Receipt No.", WhseReceiptLine."No.");
        PendingLP.SetRange("Pending Receipt Line No.", WhseReceiptLine."Line No.");
        if ConfirmStagedReceiptLine(WhseReceiptLine, QtyToReceive, LotNo, SerialNo, ExpiryDate, BinCode, SupplierLotNo) then
            exit;
        if ConfirmMixedReceiptLine(WhseReceiptLine, QtyToReceive, LotNo, SerialNo, ExpiryDate, BinCode, SupplierLotNo) then
            exit;
        if PendingLP.Count() > 1 then begin
            PendingLP.CalcSums("Planned Quantity");
            if Abs(PendingLP."Planned Quantity" - QtyToReceive) > 0.00001 then
                Error('Bu satır için paletlere toplam %1 adet ayrıldı. Kabul miktarı palet toplamıyla aynı olmalıdır.', PendingLP."Planned Quantity");
            Clear(LicensePlateNo);
        end else
            // BADE (8 Eki 2026): "LP Kapat" ile kapatılan palet fizikseldir.
            // Satırının miktarı düzeltilirken terminal LP göndermeyebilir ya da
            // o anki aktif LP'yi gönderebilir; satır yine kendi paletinde kalır.
            // API, gelen LP'yi Rec'e yazıp buraya gönderir: eski LP veritabanından okunur.
            if StoredLine.Get(WhseReceiptLine."No.", WhseReceiptLine."Line No.") then
                if KeepsClosedDraftLp(StoredLine."DOPSWHS LP No.", WhseReceiptLine."No.", LicensePlateNo) then
                    LicensePlateNo := StoredLine."DOPSWHS LP No.";
        Item.Get(WhseReceiptLine."Item No.");
        EnsurePendingLotUnchanged(WhseReceiptLine, LotNo);
        // Mevcut BC takip bilgisi korunur. İç lot yalnız terminaldeki açık
        // "Lot No Ata" komutuyla üretilir; ConfirmLine boş lotu tamamlamaz.
        // Seri numarası için mevcut geriye uyumlu otomatik üretim korunur.
        if Item."Item Tracking Code" <> '' then begin
            GetItemTracking(WhseReceiptLine, ExistingLotNo, ExistingSerialNo, ExistingExpiryDate);
            if LotNo = '' then
                LotNo := ExistingLotNo;
            if SerialNo = '' then
                SerialNo := ExistingSerialNo;
            if ExpiryDate = 0D then
                ExpiryDate := ExistingExpiryDate;

            if not ItemTrackingCode.Get(Item."Item Tracking Code") then
                Error('%1 takip kodu bulunamadı.', Item."Item Tracking Code");
            if RequiresLotTracking(ItemTrackingCode) then begin
                if LotNo = '' then
                    Error(
                        'İç lot numarası zorunludur. %1 ürünü için el terminalinde Lot No Ata düğmesine basın.',
                        WhseReceiptLine."Item No.");
            end else
                LotNo := '';
            if ItemTrackingCode."Man. Expir. Date Entry Reqd." and (ExpiryDate = 0D) then
                Error(
                    'Son kullanma tarihi zorunludur. %1 ürünü için el terminalinden son kullanma tarihini girin.',
                    WhseReceiptLine."Item No.");
            if (ExpiryDate <> 0D) and (ExpiryDate < Today) then
                Error(
                    'Geçmiş son kullanma tarihli ürün mal kabul edilemez. Ürün: %1, SKT: %2.',
                    WhseReceiptLine."Item No.", ExpiryDate);
            if RequiresSerialTracking(ItemTrackingCode) then begin
                if SerialNo = '' then
                    SerialNo := LotSerialGen.GenerateSerialNo();
            end else
                SerialNo := '';

        end else begin
            LotNo := '';
            SerialNo := '';
        end;
        if BinCode <> '' then
            WhseReceiptLine.Validate("Bin Code", BinCode);
        WhseReceiptLine.Validate("Qty. to Receive", QtyToReceive);
        WhseReceiptLine."DOPSWHS LP No." := LicensePlateNo;
        WhseReceiptLine.Modify(true);
        // Mobilden girilen lot/seri, BC'nin Item Tracking
        // Lines mekanizmasının okuduğu Reservation Entry kayıtlarına yazılmazsa post
        // sırasında sessizce kaybolur — bu yüzden burada gerçek kalıcılığı sağlıyoruz.
        if Item."Item Tracking Code" <> '' then
            PersistItemTracking(WhseReceiptLine, LotNo, SerialNo, ExpiryDate, SupplierLotNo);
        if SupplierLotNo <> '' then
            PersistSupplierLot(
                WhseReceiptLine."Item No.", WhseReceiptLine."Variant Code", LotNo, SupplierLotNo);

        if LicensePlateNo <> '' then begin
            LP.Get(LicensePlateNo);
            BindLpToReceiptBin(LP, WhseReceiptLine);
            EnsureReceiptLpIdentity(LP, WhseReceiptLine, LotNo, SerialNo);
            StageReceiptLP(LP, WhseReceiptLine, QtyToReceive);

            // Stamp the Whse Receipt Header with this LP so downstream posting can carry it
            // onto Posted Whse Receipt + Item Ledger Entry. Idempotent — only first LP wins.
            if WhseReceiptHeader.Get(WhseReceiptLine."No.") then
                if WhseReceiptHeader."DOPSWHS LP No." = '' then begin
                    WhseReceiptHeader."DOPSWHS LP No." := LicensePlateNo;
                    WhseReceiptHeader.Modify(true);
                end;
        end;

        // "Lot No Ata" ile ayrılan numara, mal kabul satırının takip kaydı ve
        // boş LP taslağı başarıyla hazırlandıktan sonra artık bekleyen değildir.
        // Bu noktadan önce oluşacak herhangi bir Error tüm transaction'ı geri
        // alır; böylece aynı lot tekrar açılan miktar ekranında korunur.
        if WhseReceiptLine."DOPSWHS Pending Lot No." <> '' then begin
            Clear(WhseReceiptLine."DOPSWHS Pending Lot No.");
            WhseReceiptLine.Modify(true);
        end;
    end;

    local procedure StampReceiptSourceOnLastLpLine(LpNo: Code[20]; WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        LPLine.SetRange("LP No.", LpNo);
        if not LPLine.FindLast() then
            Error('%1 LP satırı oluşturulamadı.', LpNo);
        LPLine."Source Document Type" := LPLine."Source Document Type"::WhseReceipt;
        LPLine."Source Document No." := WhseReceiptLine."No.";
        LPLine."Source Document Line No." := WhseReceiptLine."Line No.";
        LPLine."Source Bin Code" := WhseReceiptLine."Bin Code";
        LPLine."Variant Code" := WhseReceiptLine."Variant Code";
        // Quantity is the original receipt-line total (for example 500), while
        // LP Line.Quantity remains this pallet's amount (for example 250).
        LPLine."Source Document Quantity" := WhseReceiptLine.Quantity;
        LPLine.Modify(true);
    end;

    local procedure GetSingleReceiptBin(ReceiptNo: Code[20]): Code[20]
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        CandidateBin: Code[20];
    begin
        WhseReceiptLine.SetRange("No.", ReceiptNo);
        WhseReceiptLine.SetFilter("Bin Code", '<>%1', '');
        if WhseReceiptLine.FindSet() then
            repeat
                if CandidateBin = '' then
                    CandidateBin := WhseReceiptLine."Bin Code"
                else
                    if CandidateBin <> WhseReceiptLine."Bin Code" then
                        exit('');
            until WhseReceiptLine.Next() = 0;
        exit(CandidateBin);
    end;

    local procedure BindLpToReceiptBin(var LP: Record "DOPSWHS LP Header"; WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        Location: Record Location;
    begin
        if LP."Location Code" <> WhseReceiptLine."Location Code" then
            Error(
                '%1 LP''si %2 lokasyonundadır; %3 lokasyonundaki mal kabul satırına eklenemez.',
                LP."No.", LP."Location Code", WhseReceiptLine."Location Code");

        if WhseReceiptLine."Bin Code" = '' then begin
            if Location.Get(WhseReceiptLine."Location Code") and Location."Bin Mandatory" then
                Error(
                    '%1 LP''sini mal kabulde kullanmak için önce depo gözünü okutun veya satırdaki Depo Gözü alanını doldurun.',
                    LP."No.");
            exit;
        end;

        if LP."Bin Code" = '' then begin
            LP.Validate("Bin Code", WhseReceiptLine."Bin Code");
            LP.Modify(true);
            exit;
        end;

        if LP."Bin Code" <> WhseReceiptLine."Bin Code" then
            Error(
                '%1 LP''si %2 gözündedir; %3 gözündeki mal kabul satırı aynı LP''ye eklenemez.',
                LP."No.", LP."Bin Code", WhseReceiptLine."Bin Code");
    end;

    /// <summary>
    /// Mal kabul paleti tek ürün + varyant + lot/seri kimliği taşır. Böylece
    /// farklı ürün veya lotlar aynı aktif LP'ye sessizce karışmaz; operatör
    /// mevcut LP'yi kapatıp sonraki fiziksel paleti başlatır.
    /// </summary>
    local procedure EnsureReceiptLpIdentity(LP: Record "DOPSWHS LP Header"; WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50]; SerialNo: Code[50])
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                // The current source row is an edit/retry and may legitimately change quantity or
                // tracking while the LP is open. Other rows still enforce the single identity rule.
                if not ((LPLine."Source Document Type" = LPLine."Source Document Type"::WhseReceipt) and
                        (LPLine."Source Document No." = WhseReceiptLine."No.") and
                        (LPLine."Source Document Line No." = WhseReceiptLine."Line No."))
                then
                    if (LPLine."Item No." <> WhseReceiptLine."Item No.") or
                       (LPLine."Variant Code" <> WhseReceiptLine."Variant Code") or
                       (LPLine."Lot No." <> LotNo) or
                       (LPLine."Serial No." <> SerialNo)
                    then
                        Error(
                            '%1 LP''si %2 ürünü / %3 lotu için açılmıştır. Farklı ürün veya lot için LP''yi kapatıp yeni LP başlatın.',
                            LP."No.", LPLine."Item No.", LPLine."Lot No.");
            until LPLine.Next() = 0;
    end;

    local procedure EnsureReceiptExpirationDatesNotPast(WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        LotNo: Code[50];
        SerialNo: Code[50];
        ExpiryDate: Date;
    begin
        WhseReceiptLine.SetRange("No.", WhseReceiptHeader."No.");
        WhseReceiptLine.SetFilter("Qty. to Receive", '>0');
        if WhseReceiptLine.FindSet() then
            repeat
                if ReceiptLineUsesExpirationDates(WhseReceiptLine) then begin
                    GetItemTracking(WhseReceiptLine, LotNo, SerialNo, ExpiryDate);
                    if (ExpiryDate <> 0D) and (ExpiryDate < Today) then
                        Error(
                            'Mal kabul kaydedilemez. %1 ürününün %2 lotu geçmiş son kullanma tarihlidir: %3.',
                            WhseReceiptLine."Item No.", LotNo, ExpiryDate);
                end;
            until WhseReceiptLine.Next() = 0;
    end;

    [TryFunction]
    local procedure TryPrintCombinedMteLabel(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; OptionsJson: Text)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintPalletItemLabelsWithOptions(LP, PrinterId, 1, OptionsJson);
    end;

    /// <summary>
    /// Operatörün açık "Lot No Ata" komutuyla Item kartındaki Lot Nos.
    /// serisinden yeni bir iç lot üretir. Satırı okumak veya miktarı açmak bu
    /// metodu çağırmaz. Var olan BC item-tracking lotu varsa aynen döndürülür.
    /// Takip kaydı miktar/SKT/tedarikçi lotu birlikte onaylanana kadar yazılmaz.
    /// Üretilen numara ise satırda bekleyen lot olarak tutulur; ekran kapanır
    /// veya sonraki işlem hata verirse aynı numara yeniden döndürülür.
    /// </summary>
    /// <summary>
    /// BADE (16 Eyl 2026): the number reserved with "Lot No Ata" is the lot of
    /// this receipt line. A different lot sent by the terminal (edited field,
    /// lookup selection, older app) is refused so the auto-assigned lot cannot be
    /// overwritten by hand.
    /// </summary>
    procedure EnsurePendingLotUnchanged(WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50])
    begin
        if WhseReceiptLine."DOPSWHS Pending Lot No." = '' then
            exit;
        if (LotNo <> '') and (LotNo <> WhseReceiptLine."DOPSWHS Pending Lot No.") then
            Error(PendingLotLockedErr, WhseReceiptLine."DOPSWHS Pending Lot No.", LotNo, WhseReceiptLine."Line No.");
    end;

    procedure AssignInboundLotNo(WhseReceiptLine: Record "Warehouse Receipt Line"): Text
    var
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
        LotSerialGen: Codeunit "DOPSWHS Lot Serial Generator";
        LotNo: Code[50];
        SerialNo: Code[50];
        ExpiryDate: Date;
    begin
        GetItemTracking(WhseReceiptLine, LotNo, SerialNo, ExpiryDate);
        if LotNo <> '' then
            exit(LotNo);

        Item.Get(WhseReceiptLine."Item No.");
        if (Item."Item Tracking Code" = '') or
           (not ItemTrackingCode.Get(Item."Item Tracking Code")) or
           (not RequiresLotTracking(ItemTrackingCode))
        then
            Error('%1 ürünü lot takipli değildir.', WhseReceiptLine."Item No.");

        LotNo := LotSerialGen.GenerateLotNoForItem(WhseReceiptLine."Item No.");
        if LotNo = '' then
            Error(
                '%1 ürünü için Lot Nos. numara serisi tanımlı değildir. Ürün kartındaki Lot Nos. alanını kontrol edin.',
                WhseReceiptLine."Item No.");
        WhseReceiptLine."DOPSWHS Pending Lot No." := LotNo;
        WhseReceiptLine.Modify(true);
        exit(LotNo);
    end;

    /// <summary>Tedarikçi lotu isteğe bağlıdır; girilmişse iç lotla ilişkilendirilir.</summary>
    procedure ReceiptLineRequiresSupplierLot(WhseReceiptLine: Record "Warehouse Receipt Line"): Boolean
    begin
        exit(false);
    end;

    /// <summary>Satırdaki ürünün lot takibi gerektirip gerektirmediğini döndürür.</summary>
    procedure ReceiptLineRequiresLot(WhseReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
    begin
        if not GetReceiptLineTrackingCode(WhseReceiptLine, Item, ItemTrackingCode) then
            exit(false);
        exit(RequiresLotTracking(ItemTrackingCode));
    end;

    /// <summary>Satırdaki ürünün seri takibi gerektirip gerektirmediğini döndürür.</summary>
    procedure ReceiptLineRequiresSerial(WhseReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
    begin
        if not GetReceiptLineTrackingCode(WhseReceiptLine, Item, ItemTrackingCode) then
            exit(false);
        exit(RequiresSerialTracking(ItemTrackingCode));
    end;

    /// <summary>Satırdaki takip kodunda son kullanma tarihinin kullanıldığını döndürür.</summary>
    procedure ReceiptLineUsesExpirationDates(WhseReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
    begin
        if not GetReceiptLineTrackingCode(WhseReceiptLine, Item, ItemTrackingCode) then
            exit(false);
        exit(ItemTrackingCode."Use Expiration Dates");
    end;

    /// <summary>Satırdaki takip kodunda SKT girişinin zorunlu olduğunu döndürür.</summary>
    procedure ReceiptLineRequiresExpirationDate(WhseReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        Item: Record Item;
        ItemTrackingCode: Record "Item Tracking Code";
    begin
        if not GetReceiptLineTrackingCode(WhseReceiptLine, Item, ItemTrackingCode) then
            exit(false);
        exit(ItemTrackingCode."Man. Expir. Date Entry Reqd.");
    end;

    /// <summary>
    /// İç lot numarasına bağlı tedarikçi lotunu Lot No. Information
    /// Description alanından okur. BadeProduction mevcut Tedarikçi Lotu alanı
    /// olarak bu standart alanı kullanır; mobil istemci de aynı kaynağı kullanmalıdır.
    /// </summary>
    procedure GetSupplierLot(WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50]; var SupplierLotNo: Code[50])
    var
        LotNoInformation: Record "Lot No. Information";
    begin
        Clear(SupplierLotNo);
        if LotNo = '' then
            exit;
        // BADE'nin Madde İzleme Satırlarındaki Tedarikçi Lotu kolonu
        // Reservation Entry uzantısından beslenir. İki ekranın aynı
        // değeri göstermesi için önce gerçek takip kaydını oku.
        GetSupplierLotFromReservation(WhseReceiptLine, LotNo, SupplierLotNo);
        if SupplierLotNo <> '' then
            exit;
        if LotNoInformation.Get(WhseReceiptLine."Item No.", WhseReceiptLine."Variant Code", LotNo) then
            SupplierLotNo := CopyStr(LotNoInformation.Description, 1, MaxStrLen(SupplierLotNo));
    end;

    local procedure GetSupplierLotFromReservation(WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50]; var SupplierLotNo: Code[50])
    var
        ReservationEntry: Record "Reservation Entry";
        ReservationRef: RecordRef;
        CandidateField: FieldRef;
        FieldIndex: Integer;
    begin
        SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
        ReservationEntry.SetRange("Lot No.", LotNo);
        if not ReservationEntry.FindFirst() then
            exit;

        ReservationRef.GetTable(ReservationEntry);
        for FieldIndex := 1 to ReservationRef.FieldCount do begin
            CandidateField := ReservationRef.FieldIndex(FieldIndex);
            if IsSupplierLotField(CandidateField) then begin
                SupplierLotNo := CopyStr(Format(CandidateField.Value), 1, MaxStrLen(SupplierLotNo));
                exit;
            end;
        end;
    end;

    local procedure PersistSupplierLot(ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; SupplierLotNo: Code[50])
    var
        LotNoInformation: Record "Lot No. Information";
    begin
        if LotNo = '' then
            Error('Tedarikçi lotu %1 kaydedilemedi; iç lot numarası boş.', SupplierLotNo);

        if not LotNoInformation.Get(ItemNo, VariantCode, LotNo) then begin
            LotNoInformation.Init();
            LotNoInformation."Item No." := ItemNo;
            LotNoInformation."Variant Code" := VariantCode;
            LotNoInformation."Lot No." := LotNo;
            LotNoInformation.Insert(true);
        end;

        if (LotNoInformation.Description <> '') and
           (LotNoInformation.Description <> SupplierLotNo)
        then
            Error(
                '%1 iç lotu daha önce %2 tedarikçi lotuyla eşleştirilmiş. Girilen değer: %3.',
                LotNo, LotNoInformation.Description, SupplierLotNo);

        if LotNoInformation.Description <> SupplierLotNo then begin
            LotNoInformation.Validate(Description, SupplierLotNo);
            LotNoInformation.Modify(true);
        end;
    end;

    /// <summary>
    /// Warehouse Receipt Line'ın lot/seri/SKT bilgisini BC'nin Item Tracking
    /// mekanizmasına yazar. Warehouse Receipt satırında Lot No. alanı yoktur;
    /// BC'nin Item Tracking Lines ekranı kaynak Purchase Line'ın Reservation
    /// Entry kayıtlarını gösterir. Idempotent: aynı kaynak satırın önceki
    /// takip kayıtları silinip yeniden yazılır.
    /// </summary>
    local procedure PersistItemTracking(WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; SupplierLotNo: Code[50])
    var
        CreateReservEntry: Codeunit "Create Reserv. Entry";
        ReservationEntry: Record "Reservation Entry";
        SourceSubtype: Integer;
    begin
        DeleteSourceReservationTracking(WhseReceiptLine);
        DeleteWarehouseItemTracking(WhseReceiptLine);

        if (LotNo = '') and (SerialNo = '') then
            exit;
        if WhseReceiptLine."Qty. to Receive" = 0 then
            exit;

        SourceSubtype := WhseReceiptLine."Source Subtype";
        ReservationEntry.Init();
        ReservationEntry."Lot No." := LotNo;
        ReservationEntry."Serial No." := SerialNo;
        CreateReservEntry.SetDates(0D, ExpiryDate);
        CreateReservEntry.SetQtyToHandleAndInvoice(WhseReceiptLine."Qty. to Receive (Base)", WhseReceiptLine."Qty. to Receive (Base)");
        CreateReservEntry.CreateReservEntryFor(
            WhseReceiptLine."Source Type",
            SourceSubtype,
            WhseReceiptLine."Source No.",
            '',
            0,
            WhseReceiptLine."Source Line No.",
            WhseReceiptLine."Qty. per Unit of Measure",
            WhseReceiptLine."Qty. to Receive",
            WhseReceiptLine."Qty. to Receive (Base)",
            ReservationEntry);
        CreateReservEntry.CreateEntry(
            WhseReceiptLine."Item No.",
            WhseReceiptLine."Variant Code",
            WhseReceiptLine."Location Code",
            WhseReceiptLine.Description,
            WhseReceiptLine."Due Date",
            0D,
            0,
            Enum::"Reservation Status"::Surplus);

        if SupplierLotNo <> '' then
            PersistSupplierLotOnReservation(WhseReceiptLine, LotNo, SerialNo, SupplierLotNo);
    end;

    /// <summary>Adds one purchase-source tracking allocation without deleting the other lots.</summary>
    local procedure PersistItemTrackingEntry(WhseReceiptLine: Record "Warehouse Receipt Line"; Quantity: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; SupplierLotNo: Code[50])
    var
        CreateReservEntry: Codeunit "Create Reserv. Entry";
        ReservationEntry: Record "Reservation Entry";
        QuantityBase: Decimal;
        SourceSubtype: Integer;
    begin
        if (LotNo = '') and (SerialNo = '') then
            exit;
        QuantityBase := Round(Quantity * WhseReceiptLine."Qty. per Unit of Measure", 0.00001);
        SourceSubtype := WhseReceiptLine."Source Subtype";
        ReservationEntry.Init();
        ReservationEntry."Lot No." := LotNo;
        ReservationEntry."Serial No." := SerialNo;
        CreateReservEntry.SetDates(0D, ExpiryDate);
        CreateReservEntry.SetQtyToHandleAndInvoice(QuantityBase, QuantityBase);
        CreateReservEntry.CreateReservEntryFor(
            WhseReceiptLine."Source Type",
            SourceSubtype,
            WhseReceiptLine."Source No.",
            '',
            0,
            WhseReceiptLine."Source Line No.",
            WhseReceiptLine."Qty. per Unit of Measure",
            Quantity,
            QuantityBase,
            ReservationEntry);
        CreateReservEntry.CreateEntry(
            WhseReceiptLine."Item No.",
            WhseReceiptLine."Variant Code",
            WhseReceiptLine."Location Code",
            WhseReceiptLine.Description,
            WhseReceiptLine."Due Date",
            0D,
            0,
            Enum::"Reservation Status"::Surplus);

        if SupplierLotNo <> '' then
            PersistSupplierLotOnReservation(WhseReceiptLine, LotNo, SerialNo, SupplierLotNo);
    end;

    /// <summary>
    /// Rebuilds receipt tracking from LP metadata before posting. Many physical
    /// LPs on one source line are aggregated per lot, keeping a single purchase
    /// and receipt line while preserving each lot's tracking quantity.
    /// </summary>
    local procedure PrepareLpReceiptTracking(ReceiptNo: Code[20])
    var
        ReceiptLine: Record "Warehouse Receipt Line";
        LPLine: Record "DOPSWHS LP Line";
        SupplierLotNo: Code[50];
    begin
        ReceiptLine.SetRange("No.", ReceiptNo);
        ReceiptLine.SetFilter("Qty. to Receive", '>0');
        if ReceiptLine.FindSet() then
            repeat
                if not PrepareBulkLpReceiptTracking(ReceiptLine) then
                    if ReceiptLine."DOPSWHS LP No." <> '' then begin
                        DeleteSourceReservationTracking(ReceiptLine);
                        LPLine.Reset();
                        LPLine.SetRange("LP No.", ReceiptLine."DOPSWHS LP No.");
                        LPLine.SetRange("Item No.", ReceiptLine."Item No.");
                        LPLine.SetRange("Variant Code", ReceiptLine."Variant Code");
                        LPLine.SetFilter(Quantity, '>0');
                        // Karma palette aynı ürün iki satırla gelebilir: önce bu satırın kendi LP satırı.
                        LPLine.SetRange("Source Document Type", LPLine."Source Document Type"::WhseReceipt);
                        LPLine.SetRange("Source Document No.", ReceiptLine."No.");
                        LPLine.SetRange("Source Document Line No.", ReceiptLine."Line No.");
                        if LPLine.IsEmpty() then begin
                            LPLine.SetRange("Source Document Type");
                            LPLine.SetRange("Source Document No.");
                            LPLine.SetRange("Source Document Line No.");
                        end;
                        if not LPLine.FindFirst() then
                            Error(
                                '%1 LP''sinde %2 ürünü için kabul miktarı bulunamadı.',
                                ReceiptLine."DOPSWHS LP No.", ReceiptLine."Item No.");
                        if Abs(LPLine.Quantity - ReceiptLine."Qty. to Receive") > 0.00001 then
                            Error(
                                '%1 LP miktarı (%2), mal kabul satırı miktarına (%3) eşit değil.',
                                ReceiptLine."DOPSWHS LP No.", LPLine.Quantity, ReceiptLine."Qty. to Receive");
                        GetSupplierLot(ReceiptLine, LPLine."Lot No.", SupplierLotNo);
                        PersistItemTrackingEntry(
                            ReceiptLine, ReceiptLine."Qty. to Receive", LPLine."Lot No.",
                            LPLine."Serial No.", LPLine."Expiration Date", SupplierLotNo);
                    end;
            until ReceiptLine.Next() = 0;
    end;

    local procedure PrepareBulkLpReceiptTracking(var ReceiptLine: Record "Warehouse Receipt Line"): Boolean
    var
        LPLine: Record "DOPSWHS LP Line";
        LPHeader: Record "DOPSWHS LP Header";
        TempAllocation: Record "DOPSWHS LP Line" temporary;
        TotalQuantity: Decimal;
    begin
        LPLine.SetRange("Source Document Type", LPLine."Source Document Type"::WhseReceipt);
        LPLine.SetRange("Source Document No.", ReceiptLine."No.");
        LPLine.SetRange("Source Document Line No.", ReceiptLine."Line No.");
        LPLine.SetRange("Item No.", ReceiptLine."Item No.");
        LPLine.SetRange("Variant Code", ReceiptLine."Variant Code");
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                // BADE (14 Eki 2026): bu kayıtta dolan LP'ler açık durumdadır. Önceki
                // dalganın, yerleştirmesi bitip tekrar Built olan LP'leri aynı satırı
                // gösterse de bu dalganın miktarına sayılmaz.
                if LPHeader.Get(LPLine."LP No.") and (LPHeader.Status = LPHeader.Status::Open) then begin
                    if (LPLine."Unit of Measure" <> '') and
                       (LPLine."Unit of Measure" <> ReceiptLine."Unit of Measure Code")
                    then
                        Error('%1 LP''sinin ölçü birimi mal kabul satırıyla aynı değil. İşlem durduruldu.', LPLine."LP No.");
                    AddReceiptTrackingAllocation(
                        TempAllocation, LPLine."Lot No.", LPLine."Serial No.", LPLine."Expiration Date", LPLine.Quantity);
                    TotalQuantity += LPLine.Quantity;
                end;
            until LPLine.Next() = 0;

        if TotalQuantity = 0 then
            exit(false);
        if Abs(TotalQuantity - ReceiptLine."Qty. to Receive") > 0.00001 then
            Error('Paletlerin toplam miktarı (%1), kabul miktarına (%2) eşit değil. İşlem durduruldu.',
                TotalQuantity, ReceiptLine."Qty. to Receive");
        PersistReceiptTrackingAllocations(ReceiptLine, TempAllocation);
        exit(true);
    end;

    local procedure AddReceiptTrackingAllocation(var TempAllocation: Record "DOPSWHS LP Line" temporary; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; Quantity: Decimal)
    var
        NextLineNo: Integer;
    begin
        TempAllocation.Reset();
        TempAllocation.SetRange("Lot No.", LotNo);
        TempAllocation.SetRange("Serial No.", SerialNo);
        if TempAllocation.FindFirst() then begin
            if TempAllocation."Expiration Date" <> ExpiryDate then
                Error('%1 lotu için farklı son kullanma tarihleri girilemez.', LotNo);
            TempAllocation.Quantity += Quantity;
            TempAllocation.Modify();
        end else begin
            TempAllocation.Reset();
            if TempAllocation.FindLast() then
                NextLineNo := TempAllocation."Line No.";
            TempAllocation.Init();
            TempAllocation."Line No." := NextLineNo + 10000;
            TempAllocation."Lot No." := LotNo;
            TempAllocation."Serial No." := SerialNo;
            TempAllocation."Expiration Date" := ExpiryDate;
            TempAllocation.Quantity := Quantity;
            TempAllocation.Insert();
        end;
        TempAllocation.Reset();
    end;

    local procedure PersistReceiptTrackingAllocations(ReceiptLine: Record "Warehouse Receipt Line"; var TempAllocation: Record "DOPSWHS LP Line" temporary)
    var
        Item: Record Item;
        SupplierLotNo: Code[50];
        SupplierLots: Dictionary of [Code[50], Code[50]];
    begin
        // Capture supplier values before replacing reservations, including values
        // entered directly in BC by legacy clients.
        TempAllocation.Reset();
        if TempAllocation.FindSet() then
            repeat
                GetSupplierLot(ReceiptLine, TempAllocation."Lot No.", SupplierLotNo);
                if not SupplierLots.ContainsKey(TempAllocation."Lot No.") then
                    SupplierLots.Add(TempAllocation."Lot No.", SupplierLotNo);
            until TempAllocation.Next() = 0;
        DeleteSourceReservationTracking(ReceiptLine);
        DeleteWarehouseItemTracking(ReceiptLine);
        if not Item.Get(ReceiptLine."Item No.") or (Item."Item Tracking Code" = '') then
            exit;
        if TempAllocation.FindSet() then
            repeat
                SupplierLots.Get(TempAllocation."Lot No.", SupplierLotNo);
                PersistItemTrackingEntry(ReceiptLine, TempAllocation.Quantity, TempAllocation."Lot No.",
                    TempAllocation."Serial No.", TempAllocation."Expiration Date", SupplierLotNo);
            until TempAllocation.Next() = 0;
    end;

    local procedure ConfirmStagedReceiptLine(var ReceiptLine: Record "Warehouse Receipt Line"; QtyToReceive: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date; BinCode: Code[20]; SupplierLotNo: Code[50]): Boolean
    var
        LP: Record "DOPSWHS LP Header";
        ExistingLotNo: Code[50];
        ExistingSerialNo: Code[50];
        ExistingSupplierLotNo: Code[50];
        ExistingExpiryDate: Date;
    begin
        LP.SetRange("Pending Receipt No.", ReceiptLine."No.");
        LP.SetRange("Pending Receipt Line No.", ReceiptLine."Line No.");
        LP.SetRange("Receipt Tracking Staged", true);
        if LP.IsEmpty() then
            exit(false);
        LP.CalcSums("Planned Quantity");
        if Abs(LP."Planned Quantity" - QtyToReceive) > 0.00001 then
            Error('Bu satır için paletlere toplam %1 adet ayrıldı. Kabul miktarı palet toplamıyla aynı olmalıdır.', LP."Planned Quantity");
        GetItemTracking(ReceiptLine, ExistingLotNo, ExistingSerialNo, ExistingExpiryDate);
        GetSupplierLot(ReceiptLine, ExistingLotNo, ExistingSupplierLotNo);
        if ((LotNo <> '') and (LotNo <> ExistingLotNo)) or
           ((SerialNo <> '') and (SerialNo <> ExistingSerialNo)) or
           ((SupplierLotNo <> '') and (SupplierLotNo <> ExistingSupplierLotNo)) or
           ((ExpiryDate <> 0D) and (ExpiryDate <> ExistingExpiryDate))
        then
            Error('LP lot dağılımı hazırlanmış. Lot bilgileri tek satır onayıyla değiştirilemez.');
        if BinCode <> '' then
            ReceiptLine.Validate("Bin Code", BinCode);
        ReceiptLine.Validate("Qty. to Receive", QtyToReceive);
        Clear(ReceiptLine."DOPSWHS LP No.");
        ReceiptLine.Modify(true);
        if LP.FindSet(true) then
            repeat
                BindLpToReceiptBin(LP, ReceiptLine);
            until LP.Next() = 0;
        // A retry of an old single-lot PATCH must never collapse the plan to
        // the first lot returned by the backward-compatible scalar API fields.
        exit(true);
    end;

    procedure ReceiptLpAllocations(ReceiptLine: Record "Warehouse Receipt Line"): Text
    var
        LP: Record "DOPSWHS LP Header";
        Mixed: Record "DOPSWHS Receipt Mixed Alloc.";
        PalletMate: Record "DOPSWHS Receipt Mixed Alloc.";
        OtherItems: Text;
        Allocations: JsonArray;
        Allocation: JsonObject;
        ResultText: Text;
        LotNo: Code[50];
        SupplierLotNo: Code[50];
        ExpiryDate: Date;
    begin
        LP.SetRange("Pending Receipt No.", ReceiptLine."No.");
        LP.SetRange("Pending Receipt Line No.", ReceiptLine."Line No.");
        LP.SetRange("Receipt Tracking Staged", true);
        if LP.FindSet() then
            repeat
                LotNo := LP."Pending Receipt Lot No.";
                ExpiryDate := LP."Pending Receipt Expiry";
                GetSupplierLot(ReceiptLine, LotNo, SupplierLotNo);
                Clear(Allocation);
                Allocation.Add('lpNo', LP."No.");
                Allocation.Add('quantity', LP."Planned Quantity");
                Allocation.Add('lotNo', LotNo);
                Allocation.Add('supplierLotNo', SupplierLotNo);
                if ExpiryDate <> 0D then
                    Allocation.Add('expiryDate', Format(ExpiryDate, 0, 9))
                else
                    Allocation.Add('expiryDate', '');
                Allocations.Add(Allocation);
            until LP.Next() = 0;
        // Karma palet planı: aynı alanlarla, paletteki diğer ürünlerle birlikte.
        Mixed.SetRange("Receipt No.", ReceiptLine."No.");
        Mixed.SetRange("Receipt Line No.", ReceiptLine."Line No.");
        if Mixed.FindSet() then
            repeat
                GetSupplierLot(ReceiptLine, Mixed."Lot No.", SupplierLotNo);
                Clear(OtherItems);
                PalletMate.SetRange("LP No.", Mixed."LP No.");
                PalletMate.SetFilter("Receipt Line No.", '<>%1', Mixed."Receipt Line No.");
                if PalletMate.FindSet() then
                    repeat
                        if OtherItems <> '' then
                            OtherItems += ', ';
                        OtherItems += PalletMate."Item No.";
                    until PalletMate.Next() = 0;
                Clear(Allocation);
                Allocation.Add('lpNo', Mixed."LP No.");
                Allocation.Add('quantity', Mixed.Quantity);
                Allocation.Add('lotNo', Mixed."Lot No.");
                Allocation.Add('supplierLotNo', SupplierLotNo);
                if Mixed."Expiration Date" <> 0D then
                    Allocation.Add('expiryDate', Format(Mixed."Expiration Date", 0, 9))
                else
                    Allocation.Add('expiryDate', '');
                Allocation.Add('mixed', true);
                Allocation.Add('palletNo', Mixed."Pallet No.");
                Allocation.Add('otherItems', OtherItems);
                Allocations.Add(Allocation);
            until Mixed.Next() = 0;
        Allocations.WriteTo(ResultText);
        exit(ResultText);
    end;

    local procedure BulkJsonText(RowObject: JsonObject; PropertyName: Text): Text
    var
        ValueToken: JsonToken;
    begin
        if not RowObject.Get(PropertyName, ValueToken) then
            exit('');
        if ValueToken.AsValue().IsNull() then
            exit('');
        exit(ValueToken.AsValue().AsText());
    end;

    procedure BulkLpCountForReceiptLine(ReceiptLine: Record "Warehouse Receipt Line"): Integer
    var
        LPLine: Record "DOPSWHS LP Line";
        LPHeader: Record "DOPSWHS LP Header";
        Mixed: Record "DOPSWHS Receipt Mixed Alloc.";
        LpNos: Dictionary of [Code[20], Boolean];
    begin
        Mixed.SetRange("Receipt No.", ReceiptLine."No.");
        Mixed.SetRange("Receipt Line No.", ReceiptLine."Line No.");
        if Mixed.FindSet() then
            repeat
                if not LpNos.ContainsKey(Mixed."LP No.") then
                    LpNos.Add(Mixed."LP No.", true);
            until Mixed.Next() = 0;
        LPHeader.SetRange("Pending Receipt No.", ReceiptLine."No.");
        LPHeader.SetRange("Pending Receipt Line No.", ReceiptLine."Line No.");
        if LPHeader.FindSet() then
            repeat
                if (LPHeader.Status in [LPHeader.Status::Open, LPHeader.Status::Built]) and
                   (not LpNos.ContainsKey(LPHeader."No."))
                then
                    LpNos.Add(LPHeader."No.", true);
            until LPHeader.Next() = 0;

        LPLine.SetRange("Source Document Type", LPLine."Source Document Type"::WhseReceipt);
        LPLine.SetRange("Source Document No.", ReceiptLine."No.");
        LPLine.SetRange("Source Document Line No.", ReceiptLine."Line No.");
        LPLine.SetRange("Item No.", ReceiptLine."Item No.");
        LPLine.SetRange("Variant Code", ReceiptLine."Variant Code");
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                // BADE (14 Eki 2026): yalnız henüz nakledilmemiş (açık) LP içeriği.
                // Önceki dalganın Built LP'leri satırı "hazır" gösterip terminalde
                // otomatik dokunulmuş sayıyordu.
                if LPHeader.Get(LPLine."LP No.") and (LPHeader.Status = LPHeader.Status::Open) then
                    if not LpNos.ContainsKey(LPLine."LP No.") then
                        LpNos.Add(LPLine."LP No.", true);
            until LPLine.Next() = 0;
        exit(LpNos.Count());
    end;

    local procedure PersistSupplierLotOnReservation(WhseReceiptLine: Record "Warehouse Receipt Line"; LotNo: Code[50]; SerialNo: Code[50]; SupplierLotNo: Code[50])
    var
        ReservationEntry: Record "Reservation Entry";
    begin
        SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
        if LotNo <> '' then
            ReservationEntry.SetRange("Lot No.", LotNo);
        if SerialNo <> '' then
            ReservationEntry.SetRange("Serial No.", SerialNo);
        if ReservationEntry.FindSet(true) then
            repeat
                SetSupplierLotField(ReservationEntry, SupplierLotNo);
            until ReservationEntry.Next() = 0;
    end;

    local procedure SyncSupplierLotsToReservations(WhseReceiptHeader: Record "Warehouse Receipt Header")
    var
        WhseReceiptLine: Record "Warehouse Receipt Line";
        ReservationEntry: Record "Reservation Entry";
        SupplierLotNo: Code[50];
    begin
        WhseReceiptLine.SetRange("No.", WhseReceiptHeader."No.");
        WhseReceiptLine.SetFilter("Qty. to Receive", '>0');
        if WhseReceiptLine.FindSet() then
            repeat
                ReservationEntry.Reset();
                SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
                ReservationEntry.SetFilter("Lot No.", '<>%1', '');
                if ReservationEntry.FindSet(true) then
                    repeat
                        GetSupplierLot(WhseReceiptLine, ReservationEntry."Lot No.", SupplierLotNo);
                        if SupplierLotNo <> '' then
                            SetSupplierLotField(ReservationEntry, SupplierLotNo);
                    until ReservationEntry.Next() = 0;
            until WhseReceiptLine.Next() = 0;
    end;

    local procedure SetSupplierLotField(var ReservationEntry: Record "Reservation Entry"; SupplierLotNo: Code[50])
    var
        ReservationRef: RecordRef;
        CandidateField: FieldRef;
        ExistingValue: Text;
        FieldIndex: Integer;
    begin
        ReservationRef.GetTable(ReservationEntry);
        for FieldIndex := 1 to ReservationRef.FieldCount do begin
            CandidateField := ReservationRef.FieldIndex(FieldIndex);
            if IsSupplierLotField(CandidateField) then begin
                ExistingValue := Format(CandidateField.Value);
                if (ExistingValue <> '') and (ExistingValue <> SupplierLotNo) then
                    Error(
                        'Tedarikçi lotu takip satırında zaten %1 olarak kayıtlı. Girilen değer: %2.',
                        ExistingValue, SupplierLotNo);
                if ExistingValue = '' then begin
                    CandidateField.Validate(CopyStr(SupplierLotNo, 1, CandidateField.Length));
                    ReservationRef.Modify(true);
                    ReservationRef.SetTable(ReservationEntry);
                end;
                exit;
            end;
        end;
    end;

    local procedure IsSupplierLotField(CandidateField: FieldRef): Boolean
    begin
        if not (CandidateField.Type in [FieldType::Code, FieldType::Text]) then
            exit(false);
        exit(
            (CandidateField.Name = 'Tedarikçi Lotu') or
            (CandidateField.Caption = 'Tedarikçi Lotu') or
            (CandidateField.Name = 'Tedarikci Lotu') or
            (CandidateField.Caption = 'Tedarikci Lotu') or
            (CandidateField.Name = 'Supplier Lot') or
            (CandidateField.Caption = 'Supplier Lot') or
            (CandidateField.Name = 'Supplier Lot No.') or
            (CandidateField.Caption = 'Supplier Lot No.') or
            (CandidateField.Name = 'Vendor Lot No.') or
            (CandidateField.Caption = 'Vendor Lot No.'));
    end;

    /// <summary>
    /// BC UI'dan (veya önceki bir mobil kayıttan) satıra zaten atanmış lot/seri/SKT
    /// varsa okur — mobil GET çağrısında bu bilgi boş dönmesin diye.
    /// </summary>
    procedure GetItemTracking(WhseReceiptLine: Record "Warehouse Receipt Line"; var LotNo: Code[50]; var SerialNo: Code[50]; var ExpiryDate: Date)
    var
        ReservationEntry: Record "Reservation Entry";
        WhseItemTrkgLine: Record "Whse. Item Tracking Line";
    begin
        Clear(LotNo);
        Clear(SerialNo);
        Clear(ExpiryDate);

        SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
        ReservationEntry.SetFilter("Lot No.", '<>%1', '');
        if ReservationEntry.FindFirst() then begin
            LotNo := ReservationEntry."Lot No.";
            SerialNo := ReservationEntry."Serial No.";
            ExpiryDate := ReservationEntry."Expiration Date";
        end else begin
            ReservationEntry.Reset();
            SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
            ReservationEntry.SetFilter("Serial No.", '<>%1', '');
            if ReservationEntry.FindFirst() then begin
                LotNo := ReservationEntry."Lot No.";
                SerialNo := ReservationEntry."Serial No.";
                ExpiryDate := ReservationEntry."Expiration Date";
            end else begin
                WhseItemTrkgLine.SetRange("Source Type", Database::"Warehouse Receipt Line");
                WhseItemTrkgLine.SetRange("Source ID", WhseReceiptLine."No.");
                WhseItemTrkgLine.SetRange("Source Ref. No.", WhseReceiptLine."Line No.");
                if WhseItemTrkgLine.FindFirst() then begin
                    LotNo := WhseItemTrkgLine."Lot No.";
                    SerialNo := WhseItemTrkgLine."Serial No.";
                    ExpiryDate := WhseItemTrkgLine."Expiration Date";
                end;
            end;
        end;

        // Gerçek takip kaydı henüz oluşmadıysa, operatörün daha önce ayırdığı
        // lotu döndür. Bu sayede miktar penceresini kapatıp açmak veya başarısız
        // bir kayıttan sonra tekrar "Lot No Ata" demek yeni seri tüketmez.
        if LotNo = '' then
            LotNo := WhseReceiptLine."DOPSWHS Pending Lot No.";
    end;

    local procedure DeleteSourceReservationTracking(WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        ReservationEntry: Record "Reservation Entry";
    begin
        SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
        ReservationEntry.SetFilter("Lot No.", '<>%1', '');
        ReservationEntry.DeleteAll(true);

        ReservationEntry.Reset();
        SetSourceReservationFilters(ReservationEntry, WhseReceiptLine);
        ReservationEntry.SetFilter("Serial No.", '<>%1', '');
        ReservationEntry.DeleteAll(true);
    end;

    local procedure SetSourceReservationFilters(var ReservationEntry: Record "Reservation Entry"; WhseReceiptLine: Record "Warehouse Receipt Line")
    begin
        ReservationEntry.SetRange("Source Type", WhseReceiptLine."Source Type");
        ReservationEntry.SetRange("Source Subtype", WhseReceiptLine."Source Subtype");
        ReservationEntry.SetRange("Source ID", WhseReceiptLine."Source No.");
        ReservationEntry.SetRange("Source Ref. No.", WhseReceiptLine."Source Line No.");
        ReservationEntry.SetRange("Item No.", WhseReceiptLine."Item No.");
    end;

    local procedure DeleteWarehouseItemTracking(WhseReceiptLine: Record "Warehouse Receipt Line")
    var
        WhseItemTrkgLine: Record "Whse. Item Tracking Line";
    begin
        WhseItemTrkgLine.SetRange("Source Type", Database::"Warehouse Receipt Line");
        WhseItemTrkgLine.SetRange("Source ID", WhseReceiptLine."No.");
        WhseItemTrkgLine.SetRange("Source Ref. No.", WhseReceiptLine."Line No.");
        WhseItemTrkgLine.DeleteAll(true);
    end;

    local procedure RequiresLotTracking(ItemTrackingCode: Record "Item Tracking Code"): Boolean
    begin
        exit(ItemTrackingCode."Lot Specific Tracking" or ItemTrackingCode."Lot Warehouse Tracking" or ItemTrackingCode."Lot Purchase Inbound Tracking");
    end;

    local procedure RequiresSerialTracking(ItemTrackingCode: Record "Item Tracking Code"): Boolean
    begin
        exit(ItemTrackingCode."SN Specific Tracking" or ItemTrackingCode."SN Warehouse Tracking" or ItemTrackingCode."SN Purchase Inbound Tracking");
    end;

    local procedure GetReceiptLineTrackingCode(WhseReceiptLine: Record "Warehouse Receipt Line"; var Item: Record Item; var ItemTrackingCode: Record "Item Tracking Code"): Boolean
    begin
        if not Item.Get(WhseReceiptLine."Item No.") then
            exit(false);
        if Item."Item Tracking Code" = '' then
            exit(false);
        exit(ItemTrackingCode.Get(Item."Item Tracking Code"));
    end;

    local procedure AssignReceiptLPs(ReceiptNo: Code[20]; PostedReceiptNo: Code[20]; HeaderLpNo: Code[20]; DocType: Enum "DOPSWHS Assigned Doc Type"; DocNo: Code[20])
    var
        PostedReceiptLine: Record "Posted Whse. Receipt Line";
        ReceiptLPLine: Record "DOPSWHS LP Line";
        AssignedLPs: Dictionary of [Code[20], Boolean];
    begin
        // Source metadata is the authoritative many-LP relation. A posted receipt line has
        // only one LP field and cannot represent ten pallets of the same item/lot.
        ReceiptLPLine.SetRange("Source Document Type", ReceiptLPLine."Source Document Type"::WhseReceipt);
        ReceiptLPLine.SetRange("Source Document No.", ReceiptNo);
        ReceiptLPLine.SetFilter(Quantity, '>0');
        if ReceiptLPLine.FindSet() then
            repeat
                if not AssignedLPs.ContainsKey(ReceiptLPLine."LP No.") then begin
                    AssignLP(ReceiptLPLine."LP No.", DocType, DocNo);
                    AssignedLPs.Add(ReceiptLPLine."LP No.", true);
                end;
            until ReceiptLPLine.Next() = 0;

        PostedReceiptLine.SetRange("No.", PostedReceiptNo);
        PostedReceiptLine.SetFilter("LP No.", '<>%1', '');
        if PostedReceiptLine.FindSet() then
            repeat
                // Repeated LP numbers are harmless: AssignLP acts only while
                // the pallet is Built, so the first matching line wins.
                if not AssignedLPs.ContainsKey(PostedReceiptLine."LP No.") then begin
                    AssignLP(PostedReceiptLine."LP No.", DocType, DocNo);
                    AssignedLPs.Add(PostedReceiptLine."LP No.", true);
                end;
            until PostedReceiptLine.Next() = 0;

        // Legacy receipts without line-level LP metadata still retain the
        // active header LP and follow the previous single-pallet behavior.
        if HeaderLpNo <> '' then
            AssignLP(HeaderLpNo, DocType, DocNo);
    end;

    local procedure AssignLP(LpNo: Code[20]; DocType: Enum "DOPSWHS Assigned Doc Type"; DocNo: Code[20])
    var
        LP: Record "DOPSWHS LP Header";
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        if not LP.Get(LpNo) then
            exit;
        if LP.Status = LP.Status::Built then
            LPMgt.Assign(LP, DocType, DocNo);
    end;

    /// <summary>
    /// İşlemi yapan operatörü belirler: çağıran kimliğini AÇIKÇA bildirdiyse o,
    /// aksi halde belgeye atanmış kullanıcı. NEDEN: paylaşımlı BC hesabı yüzünden
    /// UserId() operatörü göstermiyor; atama tek güvenilir kaynak.
    /// </summary>
    local procedure EffectiveOperator(OperatorUserId: Code[50]; AssignedUserId: Code[50]): Code[50]
    begin
        if OperatorUserId <> '' then
            exit(OperatorUserId);
        exit(AssignedUserId);
    end;

    /// <summary>Belgeye atanmış operatör — satırdan başlığa GÜNCEL okunur.</summary>
    local procedure ReceiptOperator(ReceiptNo: Code[20]): Code[50]
    var
        WhseReceiptHeader: Record "Warehouse Receipt Header";
    begin
        if ReceiptNo = '' then
            exit('');
        if not WhseReceiptHeader.Get(ReceiptNo) then
            exit('');
        exit(WhseReceiptHeader."Assigned User ID");
    end;

    local procedure OperatorOrNone(UserIdValue: Code[50]): Text
    begin
        if UserIdValue = '' then
            exit(NoOperatorTxt);
        exit(UserIdValue);
    end;

    /// <summary>
    /// İşlemi YAPAN operatörle birlikte loglar. Operatör parametresi BİLEREK
    /// zorunlu: her çağrı yeri "kim yaptı" sorusuna cevap vermek zorunda kalsın.
    /// Bilinmiyorsa açıkça '' geçilir (telemetri 'actorSource=BC' yazar).
    /// </summary>
    local procedure Log(Category: Text; Message: Text; OperatorUserId: Code[50])
    var
        Telemetry: Codeunit "DOPSWHS Telemetry";
    begin
        Telemetry.LogInfo(Category, Message, OperatorUserId);
    end;

    var
        // Telemetri mesajları çevrilmez (Locked): log sorguları dile göre değişmemeli.
        AssignLogTxt: Label '%1 -> %2', Locked = true;
        PendingLotLockedErr: Label '"Lot No Ata" ile atanan %1 lot numarası değiştirilemez (gönderilen: %2, satır %3). Otomatik lot numarasıyla kaydedin.', Comment = '%1 = atanan lot, %2 = gönderilen lot, %3 = satır no';
        NoOperatorTxt: Label '(none)', Locked = true;
        VehicleInfoLogTxt: Label '%1 plate=%2 driver=%3', Locked = true;
        VehiclePlateFieldTok: Label 'Vehicle Plate No', Locked = true;
        DriverCodeFieldTok: Label 'Driver Code', Locked = true;
        VendorShipmentFieldTok: Label 'Vendor Shipment No.', Locked = true;
        VehicleDriverTableTok: Label 'BADE Vehicle Driver', Locked = true;
        PlateTxt: Label 'plaka';
        DriverTxt: Label 'sürücü';
        AndTxt: Label 've';
        VehicleInfoMissingErr: Label 'Araç bilgileri eksik (%1). Terminalde "Araç / Sürücü" kartından girip tekrar kaydedin.', Comment = '%1 = eksik alanlar';
        VehicleInfoUnsupportedErr: Label 'Bu şirkette mal kabul başlığında araç alanları tanımlı değil.';
}
