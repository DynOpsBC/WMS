codeunit 72040 "DOPSWHS LP Management"
{
    Access = Public;
    Permissions =
        tabledata Item = R,
        tabledata "Item Unit of Measure" = R,
        tabledata "Item Tracking Code" = R,
        tabledata "Item Ledger Entry" = RM,
        tabledata Location = R,
        tabledata Bin = R,
        tabledata "Bin Content" = R,
        tabledata "Warehouse Entry" = R,
        tabledata "DOPSWHS LP Bulk Request" = RIM,
        tabledata "DOPSWHS LP Header" = RM,
        tabledata "DOPSWHS LP Line" = RMD,
        tabledata "DOPSWHS LP Movement Ledger" = RI;

    procedure Build(TemplateCode: Code[20]; LocationCode: Code[10]; BinCode: Code[20]; var LP: Record "DOPSWHS LP Header")
    begin
        Build(TemplateCode, LocationCode, BinCode, '', LP);
    end;

    /// <summary>NoSeriesCode boşsa şirketin LP No. Series'i, doluysa o seri kullanılır.</summary>
    procedure Build(TemplateCode: Code[20]; LocationCode: Code[10]; BinCode: Code[20]; NoSeriesCode: Code[20]; var LP: Record "DOPSWHS LP Header")
    var
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        Template: Record "DOPSWHS LP Template";
        Location: Record Location;
        Bin: Record Bin;
    begin
        OnBeforeBuild(TemplateCode, LocationCode, BinCode, LP);
        if TemplateCode = '' then
            Error('LP şablon kodu zorunludur.');
        if not Template.Get(TemplateCode) then
            Error('%1 LP şablonu bulunamadı.', TemplateCode);
        if LocationCode = '' then
            Error('LP oluşturmak için lokasyon kodu zorunludur.');
        if not Location.Get(LocationCode) then
            Error('%1 lokasyonu bulunamadı.', LocationCode);
        if (BinCode <> '') and (not Bin.Get(LocationCode, BinCode)) then
            Error('%1 rafı %2 lokasyonunda bulunamadı.', BinCode, LocationCode);

        LogMutation('LP.Build');
        // Record.Init() deliberately keeps primary-key fields in AL. StartLP
        // may have used this same variable to inspect a previously assigned LP;
        // without Clear(), the old No. survives Init() and Insert attempts to
        // create that LP again instead of requesting a new number-series value.
        Clear(LP);
        LP.Init();
        if NoSeriesCode <> '' then
            LP."No." := LPSeriesSetup.NextFreeLpNo(NoSeriesCode);
        LP."LP Template Code" := TemplateCode;
        LP."Location Code" := LocationCode;
        LP."Bin Code" := BinCode;
        LP.Status := LP.Status::Open;
        LP."Length cm" := Template."Default Length cm";
        LP."Width cm" := Template."Default Width cm";
        LP."Height cm" := Template."Default Height cm";
        LP.Insert(true);
        WriteToLedger(LP, LPActionBuilt(), '', BinCode, 0, '', '', '');
        OnAfterBuild(LP);
    end;

    /// <summary>
    /// BADE (20 Eki 2026): üretim BC'de nakledilip LP stoktan açılsa da (Stoktan
    /// LP Oluştur) üretim çıkışı serisi kullanılır. Kaynak giriş üretim/montaj
    /// çıkışı değilse '' (şirketin LP No. Series'i).
    /// 2 Ara 2026: maddenin kategorisinde LP No. Serisi tanımlıysa giriş türüne bakılmadan o seri.
    /// </summary>
    local procedure SourceEntryLpNoSeries(ItemLedgerEntry: Record "Item Ledger Entry"): Code[20]
    var
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        SeriesCode: Code[20];
    begin
        SeriesCode := LPSeriesSetup.ItemLpNoSeries(ItemLedgerEntry."Item No.");
        if SeriesCode <> '' then
            exit(SeriesCode);
        if ItemLedgerEntry."Entry Type" in [ItemLedgerEntry."Entry Type"::Output, ItemLedgerEntry."Entry Type"::"Assembly Output"] then
            exit(LPSeriesSetup.ProdOutputLpNoSeries());
        exit('');
    end;

    procedure Stop(var LP: Record "DOPSWHS LP Header"; PrintLabel: Boolean)
    begin
        Stop(LP, PrintLabel, '');
    end;

    procedure Stop(var LP: Record "DOPSWHS LP Header"; PrintLabel: Boolean; PrinterId: Code[50])
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
        Generator: Codeunit "DOPSWHS SSCC Generator";
    begin
        EnsureNotPendingReceipt(LP);
        OnBeforeStop(LP, PrintLabel);
        RequireStatus(LP, LP.Status::Open);
        LogMutation('LP.Stop');
        LP.Status := LP.Status::Built;
        if LP.SSCC = '' then
            LP.SSCC := Generator.Generate();
        LP.Modify(true);
        WriteToLedger(LP, LPActionBuilt(), LP."Bin Code", LP."Bin Code", 0, '', '', '');
        if PrintLabel then
            Dispatcher.PrintLPLabel(LP, PrinterId, 1);
        OnAfterStop(LP);
    end;

    procedure Reopen(var LP: Record "DOPSWHS LP Header")
    begin
        OnBeforeReopen(LP);
        RequireStatus(LP, LP.Status::Built);
        LogMutation('LP.Reopen');
        LP.Status := LP.Status::Open;
        LP.Modify(true);
        OnAfterReopen(LP);
    end;

    procedure AddLine(var LP: Record "DOPSWHS LP Header"; ItemNo: Code[20]; UoM: Code[10]; Qty: Decimal; LotNo: Code[50]; SerialNo: Code[50]; ExpiryDate: Date)
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        OnBeforeAddLine(LP, ItemNo, UoM, Qty);
        RequireStatus(LP, LP.Status::Open);
        LogMutation('LP.AddLine');
        LPLine.Init();
        LPLine."LP No." := LP."No.";
        LPLine.Validate("Item No.", ItemNo);
        LPLine."Unit of Measure" := UoM;
        LPLine.Validate(Quantity, Qty);
        LPLine."Lot No." := LotNo;
        LPLine."Serial No." := SerialNo;
        LPLine."Expiration Date" := ExpiryDate;
        LPLine.Insert(true);
        WriteToLedger(LP, LPActionItemAdded(), '', LP."Bin Code", Qty, ItemNo, LotNo + SerialNo, '');
        OnAfterAddLine(LP, LPLine);
    end;

    /// <summary>
    /// Creates multiple physical LPs from one existing Item Ledger Entry.
    /// The ledger entry remains one unchanged row; each LP line only keeps its
    /// Entry No. as a source reference.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure BuildManyFromItemLedgerEntry(ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; var CreatedLpNos: List of [Code[20]])
    var
        EmptyRequestId: Guid;
        Replayed: Boolean;
    begin
        BuildManyFromItemLedgerEntryCore(
            ItemLedgerEntryNo, TemplateCode, BinCode, LpCount, QuantityPerLp, 0,
            EmptyRequestId, false, CreatedLpNos, Replayed);
    end;

    /// <summary>
    /// Retry-safe variant used by terminals. Replaying the same RequestId
    /// returns the original LP numbers and never allocates the stock twice.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure BuildManyFromItemLedgerEntryIdempotent(ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; RequestId: Guid; var CreatedLpNos: List of [Code[20]]; var Replayed: Boolean)
    begin
        if IsNullGuid(RequestId) then
            Error('Toplu LP işlem kimliği zorunludur.');
        BuildManyFromItemLedgerEntryCore(
            ItemLedgerEntryNo, TemplateCode, BinCode, LpCount, QuantityPerLp, 0,
            RequestId, true, CreatedLpNos, Replayed);
    end;

    /// <summary>
    /// Tam paletler + tek artık palet. "10.350 adet / 1.000 palet kapasitesi"
    /// isteği 10x1.000 + 1x350 olarak TEK işlemde ve tek idempotency kimliğiyle
    /// üretilir; iki ayrı çağrının yarısı yazılıp yarısı kopmaz.
    /// QuantityLastLp = 0 ise davranış BuildManyFromItemLedgerEntryIdempotent
    /// ile birebir aynıdır.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure BuildManyFromItemLedgerEntryPlanIdempotent(ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; QuantityLastLp: Decimal; RequestId: Guid; var CreatedLpNos: List of [Code[20]]; var Replayed: Boolean)
    begin
        if IsNullGuid(RequestId) then
            Error('Toplu LP işlem kimliği zorunludur.');
        BuildManyFromItemLedgerEntryCore(
            ItemLedgerEntryNo, TemplateCode, BinCode, LpCount, QuantityPerLp, QuantityLastLp,
            RequestId, true, CreatedLpNos, Replayed);
    end;

    /// <summary>
    /// Builds one physical LP from several positive Item Ledger Entries. Every
    /// LP line keeps its exact source Entry No.; the entries themselves remain
    /// unchanged. Item, variant, serial and location must match; distinct lots
    /// retain their own source, quantity and expiration date on separate lines.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure BuildSingleFromItemLedgerEntriesIdempotent(BoundItemLedgerEntryNo: Integer; SourcePlanJson: Text; TemplateCode: Code[20]; BinCode: Code[20]; RequestId: Guid; var CreatedLpNos: List of [Code[20]]; var SourceEntryNos: List of [Integer]; var Replayed: Boolean)
    var
        ItemLedgerEntry: Record "Item Ledger Entry";
        FirstEntry: Record "Item Ledger Entry";
        Item: Record Item;
        Bin: Record Bin;
        WarehouseEntry: Record "Warehouse Entry";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        Quantities: Dictionary of [Integer, Decimal];
        LotQuantities: Dictionary of [Code[50], Decimal];
        LotNo: Code[50];
        LotQuantity: Decimal;
        CheckedBinCodes: List of [Code[20]];
        EntryNo: Integer;
        RequestedQuantity: Decimal;
        TotalQuantity: Decimal;
        NormalizedPlan: Text;
        TargetBinCode: Code[20];
    begin
        if IsNullGuid(RequestId) then
            Error('Tekli LP işlem kimliği zorunludur.');
        ParseSingleLpSourcePlan(SourcePlanJson, SourceEntryNos, Quantities, NormalizedPlan, TotalQuantity);
        if SourceEntryNos.Get(1) <> BoundItemLedgerEntryNo then
            Error('Bağlı stok girişi kaynak planının ilk satırı olmalıdır.');

        ItemLedgerEntry.LockTable();
        LPHeader.LockTable();
        LPLine.LockTable();
        WarehouseEntry.LockTable();

        if LoadExistingSingleLpRequest(
            RequestId, BoundItemLedgerEntryNo, TemplateCode, BinCode, NormalizedPlan,
            SourceEntryNos, Quantities, CreatedLpNos)
        then begin
            foreach EntryNo in SourceEntryNos do
                RefreshItemLedgerEntryLpReferences(EntryNo);
            Replayed := true;
            exit;
        end;

        foreach EntryNo in SourceEntryNos do begin
            ItemLedgerEntry.Get(EntryNo);
            RequestedQuantity := Quantities.Get(EntryNo);
            ValidateSingleLpSourceEntry(ItemLedgerEntry, FirstEntry, RequestedQuantity);
            if LotQuantities.Get(ItemLedgerEntry."Lot No.", LotQuantity) then
                LotQuantities.Set(ItemLedgerEntry."Lot No.", LotQuantity + RequestedQuantity)
            else
                LotQuantities.Add(ItemLedgerEntry."Lot No.", RequestedQuantity);
            if ItemLedgerEntry."Remaining Quantity" - AllocatedQuantityForItemLedgerEntry(EntryNo) < RequestedQuantity then
                Error(
                    '%1 numaralı Madde Defter Girişinde LP''ye ayrılabilir miktar %2, istenen miktar %3''tür.',
                    EntryNo,
                    ItemLedgerEntry."Remaining Quantity" - AllocatedQuantityForItemLedgerEntry(EntryNo),
                    RequestedQuantity);
        end;
        if FirstEntry."Serial No." <> '' then
            if (SourceEntryNos.Count() <> 1) or (TotalQuantity <> 1) then
                Error('Seri takipli %1 maddesi yalnız tek kaynaktan 1 adetlik LP olarak oluşturulabilir.', FirstEntry."Item No.");

        Item.Get(FirstEntry."Item No.");
        // Stock of another lot cannot cover a shortage. Aggregate same-lot
        // ledger entries before checking physical stock to avoid double use.
        foreach LotNo in LotQuantities.Keys() do begin
            LotQuantity := LotQuantities.Get(LotNo);
            if BinCode <> '' then
                EnsureLooseStockAvailable(
                    FirstEntry."Location Code", BinCode, FirstEntry."Item No.",
                    LotNo, FirstEntry."Serial No.", LotQuantity)
            else
                if TotalLooseStockAvailable(
                    FirstEntry."Location Code", FirstEntry."Item No.",
                    LotNo, FirstEntry."Serial No.") < LotQuantity
                then
                    Error('%1 ürününün %2 lotunda LP''ye atanmamış raf stoku seçilen %3 miktarını karşılamıyor.', FirstEntry."Item No.", LotNo, LotQuantity);
        end;
        if BinCode <> '' then begin
            TargetBinCode := BinCode;
        end else begin
            Bin.SetRange("Location Code", FirstEntry."Location Code");
            if Bin.FindSet() then
                repeat
                    if LooseStockAvailableInBin(
                        FirstEntry."Location Code", Bin.Code, FirstEntry."Item No.",
                        FirstEntry."Lot No.", FirstEntry."Serial No.") > 0
                    then
                        TargetBinCode := Bin.Code;
                until (Bin.Next() = 0) or (TargetBinCode <> '');
        end;
        if TargetBinCode = '' then
            Error('%1 ürünü için LP''ye atanabilecek raf stoku bulunamadı.', FirstEntry."Item No.");

        InsertSingleLpBuildRequest(
            RequestId, BoundItemLedgerEntryNo, TemplateCode, FirstEntry."Location Code",
            BinCode, TotalQuantity, NormalizedPlan);
        EnsureBinReadyForStockLp(FirstEntry."Location Code", TargetBinCode, CheckedBinCodes);
        Build(TemplateCode, FirstEntry."Location Code", TargetBinCode, SourceEntryLpNoSeries(FirstEntry), LPHeader);
        LPHeader."Bulk Build Request ID" := RequestId;
        LPHeader."Bulk Source ILE No." := BoundItemLedgerEntryNo;
        LPHeader."Bulk Source Bin Code" := TargetBinCode;
        LPHeader.Modify(true);

        foreach EntryNo in SourceEntryNos do begin
            ItemLedgerEntry.Get(EntryNo);
            AddSingleLpSourceEntry(
                LPHeader, ItemLedgerEntry, Item, BinCode, Quantities.Get(EntryNo), CheckedBinCodes);
        end;

        LPHeader."Planned Quantity" := TotalQuantity;
        LPHeader.Modify(true);
        Stop(LPHeader, false);
        CreatedLpNos.Add(LPHeader."No.");
        CompleteBulkBuildRequest(RequestId);
        Replayed := false;
    end;

    local procedure ParseSingleLpSourcePlan(SourcePlanJson: Text; var SourceEntryNos: List of [Integer]; var Quantities: Dictionary of [Integer, Decimal]; var NormalizedPlan: Text; var TotalQuantity: Decimal)
    var
        Plan: JsonArray;
        Normalized: JsonArray;
        RowToken: JsonToken;
        ValueToken: JsonToken;
        Row: JsonObject;
        NormalizedRow: JsonObject;
        EntryNo: Integer;
        Quantity: Decimal;
    begin
        Clear(SourceEntryNos);
        Clear(Quantities);
        Clear(TotalQuantity);
        if not Plan.ReadFrom(SourcePlanJson) then
            Error('Stok giriş planı geçerli JSON değildir.');
        if (Plan.Count() < 1) or (Plan.Count() > 50) then
            Error('Tek LP için 1 ile 50 arasında stok girişi seçebilirsiniz.');
        foreach RowToken in Plan do begin
            Row := RowToken.AsObject();
            if not Row.Get('entryNo', ValueToken) then
                Error('Stok giriş planında kayıt numarası eksiktir.');
            Evaluate(EntryNo, Format(ValueToken.AsValue()));
            if not Row.Get('quantity', ValueToken) then
                Error('%1 stok girişinin miktarı eksiktir.', EntryNo);
            Evaluate(Quantity, Format(ValueToken.AsValue()));
            if EntryNo <= 0 then
                Error('Stok giriş numarası sıfırdan büyük olmalıdır.');
            if Quantity <= 0 then
                Error('%1 stok girişinin LP miktarı sıfırdan büyük olmalıdır.', EntryNo);
            if Quantities.ContainsKey(EntryNo) then
                Error('%1 stok girişi kaynak planında birden fazla kez seçilemez.', EntryNo);
            SourceEntryNos.Add(EntryNo);
            Quantities.Add(EntryNo, Quantity);
            TotalQuantity += Quantity;
            Clear(NormalizedRow);
            NormalizedRow.Add('entryNo', EntryNo);
            NormalizedRow.Add('quantity', Quantity);
            Normalized.Add(NormalizedRow);
        end;
        Normalized.WriteTo(NormalizedPlan);
        if StrLen(NormalizedPlan) > 2048 then
            Error('Stok giriş planı çok uzundur. Daha az kayıt seçin.');
    end;

    local procedure ValidateSingleLpSourceEntry(ItemLedgerEntry: Record "Item Ledger Entry"; var FirstEntry: Record "Item Ledger Entry"; RequestedQuantity: Decimal)
    begin
        if ItemLedgerEntry.Quantity <= 0 then
            Error('%1 stok girişi pozitif bir giriş değildir.', ItemLedgerEntry."Entry No.");
        if ItemLedgerEntry."Remaining Quantity" <= 0 then
            Error('%1 stok girişinde kullanılabilir miktar yoktur.', ItemLedgerEntry."Entry No.");
        if ItemLedgerEntry."Location Code" = '' then
            Error('%1 stok girişinde lokasyon kodu yoktur.', ItemLedgerEntry."Entry No.");
        if ItemLedgerEntry."Variant Code" <> '' then
            Error('%1 stok girişi %2 varyantını içeriyor. Varyantlı stok için LP oluşturma desteklenmiyor.', ItemLedgerEntry."Entry No.", ItemLedgerEntry."Variant Code");
        if RequestedQuantity <= 0 then
            Error('%1 stok girişinin miktarı sıfırdan büyük olmalıdır.', ItemLedgerEntry."Entry No.");

        if FirstEntry."Entry No." = 0 then begin
            FirstEntry := ItemLedgerEntry;
            exit;
        end;
        if (ItemLedgerEntry."Item No." <> FirstEntry."Item No.") or
           (ItemLedgerEntry."Variant Code" <> FirstEntry."Variant Code") or
           (ItemLedgerEntry."Serial No." <> FirstEntry."Serial No.") or
           (ItemLedgerEntry."Location Code" <> FirstEntry."Location Code")
        then
            Error('Tek LP''deki stok girişlerinin ürün, varyant, seri ve lokasyonu aynı olmalıdır. Farklı lotlar ayrı satırlarda korunur. %1 kaydı diğer seçimlerle uyuşmuyor.', ItemLedgerEntry."Entry No.");
    end;

    local procedure AddSingleLpSourceEntry(var LPHeader: Record "DOPSWHS LP Header"; ItemLedgerEntry: Record "Item Ledger Entry"; Item: Record Item; ExplicitBinCode: Code[20]; RequestedQuantity: Decimal; var CheckedBinCodes: List of [Code[20]])
    var
        Bin: Record Bin;
        SourceBinCode: Code[20];
        AvailableInBin: Decimal;
        QuantityFromBin: Decimal;
        RemainingToFill: Decimal;
    begin
        if ExplicitBinCode <> '' then begin
            EnsureBinReadyForStockLp(ItemLedgerEntry."Location Code", ExplicitBinCode, CheckedBinCodes);
            AddItemLedgerEntryPartToLp(LPHeader, ItemLedgerEntry, Item, ExplicitBinCode, RequestedQuantity);
            exit;
        end;

        RemainingToFill := RequestedQuantity;
        Bin.SetRange("Location Code", ItemLedgerEntry."Location Code");
        if Bin.FindSet() then
            repeat
                SourceBinCode := Bin.Code;
                AvailableInBin := LooseStockAvailableInBin(
                    ItemLedgerEntry."Location Code", SourceBinCode, ItemLedgerEntry."Item No.",
                    ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.");
                if AvailableInBin > 0 then begin
                    QuantityFromBin := AvailableInBin;
                    if QuantityFromBin > RemainingToFill then
                        QuantityFromBin := RemainingToFill;
                    EnsureBinReadyForStockLp(ItemLedgerEntry."Location Code", SourceBinCode, CheckedBinCodes);
                    AddItemLedgerEntryPartToLp(LPHeader, ItemLedgerEntry, Item, SourceBinCode, QuantityFromBin);
                    RemainingToFill -= QuantityFromBin;
                end;
            until (Bin.Next() = 0) or (RemainingToFill <= 0.00001);
        if RemainingToFill > 0.00001 then
            Error('%1 stok girişinden LP''ye eklenecek miktarın %2 kadarı raflarda karşılanamadı.', ItemLedgerEntry."Entry No.", RemainingToFill);
    end;

    local procedure LoadExistingSingleLpRequest(RequestId: Guid; BoundItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; NormalizedPlan: Text; SourceEntryNos: List of [Integer]; Quantities: Dictionary of [Integer, Decimal]; var CreatedLpNos: List of [Code[20]]): Boolean
    var
        BulkRequest: Record "DOPSWHS LP Bulk Request";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        EntryNo: Integer;
        LinkedQuantity: Decimal;
    begin
        Clear(CreatedLpNos);
        BulkRequest.LockTable();
        if not BulkRequest.Get(RequestId) then
            exit(false);
        if (BulkRequest."Source ILE No." <> BoundItemLedgerEntryNo) or
           (BulkRequest."Template Code" <> TemplateCode) or
           (BulkRequest."Bin Code" <> BinCode) or
           (BulkRequest."LP Count" <> 1) or
           (BulkRequest."Source Plan" <> NormalizedPlan)
        then
            Error('%1 tekli LP işlem kimliği farklı bir kaynak planı için daha önce kullanılmıştır.', Format(RequestId));
        if not BulkRequest.Completed then
            Error('%1 tekli LP işlemi tamamlanmamış görünüyor. İkinci LP oluşturulmadı; kayıtları kontrol edin.', Format(RequestId));

        LPHeader.SetCurrentKey("Bulk Build Request ID");
        LPHeader.SetRange("Bulk Build Request ID", RequestId);
        if not LPHeader.FindFirst() then
            Error('%1 tekli LP işlemi tamamlanmış ancak LP kaydı bulunamadı.', Format(RequestId));
        CreatedLpNos.Add(LPHeader."No.");
        if LPHeader.Next() <> 0 then
            Error('%1 tekli LP işlemi için birden fazla LP bulundu.', Format(RequestId));

        foreach EntryNo in SourceEntryNos do begin
            Clear(LinkedQuantity);
            LPLine.Reset();
            LPLine.SetRange("LP No.", LPHeader."No.");
            LPLine.SetRange("Source Item Ledger Entry No.", EntryNo);
            if LPLine.FindSet() then
                repeat
                    LinkedQuantity += StockLineBaseQuantity(LPLine);
                until LPLine.Next() = 0;
            if Abs(LinkedQuantity - Quantities.Get(EntryNo)) > 0.00001 then
                Error('%1 tekli LP işleminin %2 kaynak giriş miktarı tutarsızdır.', Format(RequestId), EntryNo);
        end;
        exit(true);
    end;

    local procedure InsertSingleLpBuildRequest(RequestId: Guid; BoundItemLedgerEntryNo: Integer; TemplateCode: Code[20]; LocationCode: Code[10]; BinCode: Code[20]; TotalQuantity: Decimal; NormalizedPlan: Text)
    var
        BulkRequest: Record "DOPSWHS LP Bulk Request";
    begin
        BulkRequest.Init();
        BulkRequest."Request ID" := RequestId;
        BulkRequest."Source ILE No." := BoundItemLedgerEntryNo;
        BulkRequest."Template Code" := TemplateCode;
        BulkRequest."Location Code" := LocationCode;
        BulkRequest."Bin Code" := BinCode;
        BulkRequest."LP Count" := 1;
        BulkRequest."Quantity per LP" := TotalQuantity;
        BulkRequest."Source Plan" := CopyStr(NormalizedPlan, 1, MaxStrLen(BulkRequest."Source Plan"));
        BulkRequest.Insert(true);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure BuildManyFromItemLedgerEntryCore(ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; QuantityLastLp: Decimal; RequestId: Guid; UseIdempotency: Boolean; var CreatedLpNos: List of [Code[20]]; var Replayed: Boolean)
    var
        ItemLedgerEntry: Record "Item Ledger Entry";
        Item: Record Item;
        WarehouseEntry: Record "Warehouse Entry";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        AllocatedQuantity: Decimal;
        RequestedQuantity: Decimal;
        AvailableQuantity: Decimal;
        SourceBinCode: Code[20];
        CheckedBinCodes: List of [Code[20]];
        Index: Integer;
        TotalLpCount: Integer;
    begin
        Clear(CreatedLpNos);
        Replayed := false;
        if QuantityLastLp < 0 then
            Error('Artık paletin miktarı negatif olamaz.');
        // Yalnız artık palet istendiyse (örn. 350 adet / 1.000 kapasite) bunu
        // "1 tam palet" olarak normalleştir. İşlem kaydı her zaman pozitif bir
        // "LP başına miktar" taşır ve tek bir plan biçimi saklanır.
        if (LpCount <= 0) and (QuantityLastLp > 0) then begin
            LpCount := 1;
            QuantityPerLp := QuantityLastLp;
            QuantityLastLp := 0;
        end;
        TotalLpCount := LpCount;
        if QuantityLastLp > 0 then
            TotalLpCount += 1;
        if TotalLpCount <= 0 then
            Error('Oluşturulacak LP adedi sıfırdan büyük olmalıdır.');
        if TotalLpCount > 100 then
            Error('Tek işlemde en fazla 100 LP oluşturulabilir.');
        if QuantityPerLp <= 0 then
            Error('LP başına miktar sıfırdan büyük olmalıdır.');

        // Keep the source balance stable until the complete LP set exists. A
        // shipment/consumption posting must not reduce Remaining Quantity
        // between validation and the last LP line being linked.
        ItemLedgerEntry.LockTable();
        ItemLedgerEntry.Get(ItemLedgerEntryNo);
        if ItemLedgerEntry."Location Code" = '' then
            Error('%1 numaralı Madde Defter Girişinde lokasyon kodu yoktur.', ItemLedgerEntryNo);
        if ItemLedgerEntry."Variant Code" <> '' then
            Error(
                '%1 numaralı Madde Defter Girişi %2 varyantını içeriyor. Varyantlı stok için toplu LP oluşturma desteklenmiyor.',
                ItemLedgerEntryNo, ItemLedgerEntry."Variant Code");

        // Both tables stay locked until every LP line is inserted. Two
        // terminals therefore cannot allocate the same loose quantity.
        LPHeader.LockTable();
        // LP satırları da işlem sonuna kadar kilitli kalır; aynı stok iki
        // terminal tarafından aynı anda LP'lere ayrılamaz.
        LPLine.LockTable();
        if UseIdempotency then
            if LoadExistingBulkBuildRequest(
                RequestId, ItemLedgerEntryNo, TemplateCode, BinCode, LpCount,
                QuantityPerLp, QuantityLastLp, TotalLpCount, CreatedLpNos)
            then begin
                // A request created by an older package may already have the
                // exact LP-line source link but no visible ILE LP reference.
                RefreshItemLedgerEntryLpReferences(ItemLedgerEntryNo);
                Replayed := true;
                exit;
            end;

        if ItemLedgerEntry."Remaining Quantity" <= 0 then
            Error('%1 numaralı Madde Defter Girişinde kullanılabilir miktar yoktur.', ItemLedgerEntryNo);
        Item.Get(ItemLedgerEntry."Item No.");
        if (ItemLedgerEntry."Serial No." <> '') and ((TotalLpCount <> 1) or (QuantityPerLp <> 1)) then
            Error('Seri takipli %1 maddesi yalnız 1 adetlik tek LP olarak oluşturulabilir.', ItemLedgerEntry."Item No.");

        AllocatedQuantity := AllocatedQuantityForItemLedgerEntry(ItemLedgerEntryNo);
        AvailableQuantity := ItemLedgerEntry."Remaining Quantity" - AllocatedQuantity;
        RequestedQuantity := LpCount * QuantityPerLp + QuantityLastLp;
        if RequestedQuantity > AvailableQuantity then
            Error(
                '%1 numaralı Madde Defter Girişinde LP''ye ayrılabilir miktar %2, istenen miktar %3''tür.',
                ItemLedgerEntryNo, AvailableQuantity, RequestedQuantity);

        // Raf seçildiyse tüm miktar o raftan gelmelidir. Raf boş bırakıldıysa
        // aynı ürün/lotun serbest miktarı bütün raflardan birlikte kullanılır.
        // Bir LP birkaç raftan dolarsa ürünler gerçek ambar hareketleriyle o
        // LP'nin seçilen hedef rafında birleştirilir.
        WarehouseEntry.LockTable();
        if BinCode <> '' then begin
            EnsureLooseStockAvailable(
                ItemLedgerEntry."Location Code", BinCode, ItemLedgerEntry."Item No.",
                ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.", RequestedQuantity);
        end else begin
            AvailableQuantity := TotalLooseStockAvailable(
                ItemLedgerEntry."Location Code", ItemLedgerEntry."Item No.",
                ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.");
            if AvailableQuantity < RequestedQuantity then
                Error(
                    '%1 ürününün raflardaki LP''ye atanmamış toplam stoku %2, istenen miktar %3''tür.',
                    ItemLedgerEntry."Item No.", AvailableQuantity, RequestedQuantity);
        end;

        if UseIdempotency then
            InsertBulkBuildRequest(
                RequestId, ItemLedgerEntryNo, TemplateCode,
                ItemLedgerEntry."Location Code", BinCode, LpCount, QuantityPerLp, QuantityLastLp);

        for Index := 1 to LpCount do begin
            BuildOneFromItemLedgerEntry(
                ItemLedgerEntry, Item, TemplateCode, BinCode, QuantityPerLp,
                RequestId, UseIdempotency, CheckedBinCodes, LPHeader);
            CreatedLpNos.Add(LPHeader."No.");
        end;

        // Artık palet en sona konur: operatörün ekranda gördüğü "10x1.000 +
        // 1x350" sırası LP numaralarına da aynen yansısın.
        if QuantityLastLp > 0 then begin
            BuildOneFromItemLedgerEntry(
                ItemLedgerEntry, Item, TemplateCode, BinCode, QuantityLastLp,
                RequestId, UseIdempotency, CheckedBinCodes, LPHeader);
            CreatedLpNos.Add(LPHeader."No.");
        end;

        // A pure bin movement can change Warehouse Entry without changing the
        // source ILE. Take an update lock for the final balance read and prove
        // that all active LP allocations still fit the current bin stock. A
        // concurrent move that consumed too much loose stock rolls this entire
        // LP batch back; later app-mediated moves see the committed LPs and are
        // rejected by the same loose-stock rule.
        foreach SourceBinCode in CheckedBinCodes do
            EnsureLooseStockAvailable(
                ItemLedgerEntry."Location Code", SourceBinCode, ItemLedgerEntry."Item No.",
                ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.", 0);

        // Keep the standard Item Ledger Entry as exactly one unchanged stock
        // movement.  Only our reference fields are refreshed: one active LP
        // is shown in "LP No."; several LPs are shown in "LP No.leri".
        RefreshItemLedgerEntryLpReferences(ItemLedgerEntryNo);

        if UseIdempotency then
            CompleteBulkBuildRequest(RequestId);
    end;

    local procedure BuildOneFromItemLedgerEntry(var ItemLedgerEntry: Record "Item Ledger Entry"; Item: Record Item; TemplateCode: Code[20]; ExplicitBinCode: Code[20]; QuantityPerLp: Decimal; RequestId: Guid; UseIdempotency: Boolean; var CheckedBinCodes: List of [Code[20]]; var LPHeader: Record "DOPSWHS LP Header")
    var
        Bin: Record Bin;
        TargetBinCode: Code[20];
        SourceBinCode: Code[20];
        AvailableInBin: Decimal;
        QuantityFromBin: Decimal;
        RemainingToFill: Decimal;
    begin
        TargetBinCode := ExplicitBinCode;
        if TargetBinCode = '' then begin
            Bin.SetRange("Location Code", ItemLedgerEntry."Location Code");
            if Bin.FindSet() then
                repeat
                    if LooseStockAvailableInBin(
                        ItemLedgerEntry."Location Code", Bin.Code, ItemLedgerEntry."Item No.",
                        ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.") > 0
                    then
                        TargetBinCode := Bin.Code;
                until (Bin.Next() = 0) or (TargetBinCode <> '');
        end;
        if TargetBinCode = '' then
            Error('%1 ürünü için LP''ye atanabilecek raf stoku bulunamadı.', ItemLedgerEntry."Item No.");

        EnsureBinReadyForStockLp(ItemLedgerEntry."Location Code", TargetBinCode, CheckedBinCodes);
        Build(TemplateCode, ItemLedgerEntry."Location Code", TargetBinCode, SourceEntryLpNoSeries(ItemLedgerEntry), LPHeader);
        if UseIdempotency then
            LPHeader."Bulk Build Request ID" := RequestId;
        LPHeader."Bulk Source ILE No." := ItemLedgerEntry."Entry No.";
        LPHeader."Bulk Source Bin Code" := TargetBinCode;
        LPHeader.Modify(true);

        if ExplicitBinCode <> '' then begin
            AddItemLedgerEntryPartToLp(
                LPHeader, ItemLedgerEntry, Item, ExplicitBinCode, QuantityPerLp);
        end else begin
            RemainingToFill := QuantityPerLp;
            Bin.Reset();
            Bin.SetRange("Location Code", ItemLedgerEntry."Location Code");
            if Bin.FindSet() then
                repeat
                    SourceBinCode := Bin.Code;
                    AvailableInBin := LooseStockAvailableInBin(
                        ItemLedgerEntry."Location Code", SourceBinCode, ItemLedgerEntry."Item No.",
                        ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.");
                    if AvailableInBin > 0 then begin
                        QuantityFromBin := AvailableInBin;
                        if QuantityFromBin > RemainingToFill then
                            QuantityFromBin := RemainingToFill;
                        EnsureBinReadyForStockLp(
                            ItemLedgerEntry."Location Code", SourceBinCode, CheckedBinCodes);
                        AddItemLedgerEntryPartToLp(
                            LPHeader, ItemLedgerEntry, Item, SourceBinCode, QuantityFromBin);
                        RemainingToFill -= QuantityFromBin;
                    end;
                until (Bin.Next() = 0) or (RemainingToFill <= 0.00001);
            if RemainingToFill > 0.00001 then
                Error(
                    '%1 LP''si doldurulamadı. Eksik miktar: %2.',
                    LPHeader."No.", RemainingToFill);
        end;

        LPHeader."Planned Quantity" := QuantityPerLp;
        LPHeader.Modify(true);
        Stop(LPHeader, false);
    end;

    local procedure AddItemLedgerEntryPartToLp(var LPHeader: Record "DOPSWHS LP Header"; ItemLedgerEntry: Record "Item Ledger Entry"; Item: Record Item; SourceBinCode: Code[20]; Quantity: Decimal)
    begin
        AddLineFromBin(
            LPHeader, ItemLedgerEntry."Item No.", Item."Base Unit of Measure", Quantity,
            ItemLedgerEntry."Lot No.", ItemLedgerEntry."Serial No.", SourceBinCode,
            CopyStr(UserId(), 1, 50), ItemLedgerEntry."Entry No.");
    end;

    local procedure EnsureBinReadyForStockLp(LocationCode: Code[10]; BinCode: Code[20]; var CheckedBinCodes: List of [Code[20]])
    begin
        if CheckedBinCodes.Contains(BinCode) then
            exit;
        EnsureNoUnresolvedPlannedLPs(LocationCode, BinCode);
        CheckedBinCodes.Add(BinCode);
    end;

    /// <summary>
    /// Adds an item to an open LP and, when the source bin differs from the LP bin, posts the real
    /// Business Central bin-to-bin movement first. This keeps Bin Content and LP contents aligned.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure AddLineFromBin(var LP: Record "DOPSWHS LP Header"; ItemNo: Code[20]; UoM: Code[10]; Qty: Decimal; LotNo: Code[50]; SerialNo: Code[50]; SourceBinCode: Code[20]; OperatorUserId: Code[50])
    begin
        AddLineFromBin(LP, ItemNo, UoM, Qty, LotNo, SerialNo, SourceBinCode, OperatorUserId, 0);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    procedure AddLineFromBin(var LP: Record "DOPSWHS LP Header"; ItemNo: Code[20]; UoM: Code[10]; Qty: Decimal; LotNo: Code[50]; SerialNo: Code[50]; SourceBinCode: Code[20]; OperatorUserId: Code[50]; SourceEntryNo: Integer)
    var
        LPLine: Record "DOPSWHS LP Line";
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        ItemTrackingCode: Record "Item Tracking Code";
        SourceBin: Record Bin;
        SourceBinInOtherLocation: Record Bin;
        TargetBin: Record Bin;
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
        EffectiveUoM: Code[10];
        MovementQty: Decimal;
        SourceEntry: Record "Item Ledger Entry";
    begin
        // Same lock order as bulk creation: source stock, headers, then lines.
        SourceEntry.LockTable();
        if SourceEntryNo > 0 then
            SourceEntry.Get(SourceEntryNo);
        LP.LockTable();
        LPLine.LockTable();
        LP.Get(LP."No.");
        EnsureNotPendingReceipt(LP);
        OnBeforeAddLine(LP, ItemNo, UoM, Qty);
        RequireLineAppendStatus(LP);
        if ItemNo = '' then
            Error('Madde numarası zorunludur.');
        if Qty <= 0 then
            Error('Miktar sıfırdan büyük olmalıdır.');
        LP.TestField("Location Code");
        LP.TestField("Bin Code");
        if SourceBinCode = '' then
            Error('Kaynak raf zorunludur.');

        Item.Get(ItemNo);
        if (Item."Item Tracking Code" <> '') and ItemTrackingCode.Get(Item."Item Tracking Code") then begin
            if (ItemTrackingCode."Lot Specific Tracking" or ItemTrackingCode."Lot Warehouse Tracking") and (LotNo = '') then
                Error('%1 lot takipli maddesi için lot numarası zorunludur. Stoktaki lotlardan birini seçin.', ItemNo);
            if (ItemTrackingCode."SN Specific Tracking" or ItemTrackingCode."SN Warehouse Tracking") and (SerialNo = '') then
                Error('%1 seri takipli maddesi için seri numarası zorunludur. Stoktaki seri numarasını okutun.', ItemNo);
        end;
        EffectiveUoM := UoM;
        if EffectiveUoM = '' then
            EffectiveUoM := Item."Base Unit of Measure";
        MovementQty := Qty;
        if EffectiveUoM <> Item."Base Unit of Measure" then begin
            ItemUoM.Get(ItemNo, EffectiveUoM);
            if ItemUoM."Qty. per Unit of Measure" <= 0 then
                Error('%1 maddesinin %2 birimi için birim başına miktar sıfırdan büyük olmalıdır.', ItemNo, EffectiveUoM);
            MovementQty := Qty * ItemUoM."Qty. per Unit of Measure";
        end;
        if (SerialNo <> '') and (MovementQty <> 1) then
            Error('%1 seri numarası tek bir temel birimi temsil eder; miktar 1 olmalıdır.', SerialNo);

        if not SourceBin.Get(LP."Location Code", SourceBinCode) then begin
            SourceBinInOtherLocation.SetRange(Code, SourceBinCode);
            if SourceBinInOtherLocation.FindFirst() then
                Error(
                    'Source bin %1 belongs to location %2 but LP %3 belongs to location %4. Cross-location LP line assignment is not allowed.',
                    SourceBinCode, SourceBinInOtherLocation."Location Code", LP."No.", LP."Location Code");
            Error('%1 kaynak rafı %2 lokasyonunda bulunamadı.', SourceBinCode, LP."Location Code");
        end;
        if not TargetBin.Get(LP."Location Code", LP."Bin Code") then
            Error('%1 LP hedef rafı %2 lokasyonunda bulunamadı.', LP."Bin Code", LP."Location Code");

        EnsureLooseStockAvailable(LP."Location Code", SourceBinCode, ItemNo, LotNo, SerialNo, MovementQty);

        LPLine.Init();
        LPLine."LP No." := LP."No.";
        LPLine.Validate("Item No.", ItemNo);
        LPLine."Unit of Measure" := EffectiveUoM;
        LPLine.Validate(Quantity, Qty);
        LPLine."Lot No." := LotNo;
        LPLine."Serial No." := SerialNo;
        LPLine."Source Bin Code" := SourceBinCode;
        // Old API callers keep their source-optional contract. The new API
        // and bulk entry-based creation always supply an exact source.
        if SourceEntryNo > 0 then begin
            SetStockLineSource(LP, LPLine, SourceEntryNo);
            LPLine."Expiration Date" := SourceEntry."Expiration Date";
        end;

        LogMutation('LP.AddLineFromBin');
        if SourceBinCode <> LP."Bin Code" then
            MovementMgmt.AdHocMoveTrackedAtLocation(
                LP."Location Code", SourceBinCode, LP."Bin Code", ItemNo, LP."No.",
                MovementQty, OperatorUserId, LotNo, SerialNo);

        LPLine.Insert(true);
        WriteToLedger(LP, LPActionItemAdded(), SourceBinCode, LP."Bin Code", Qty, ItemNo, LotNo + SerialNo, '');
        OnAfterAddLine(LP, LPLine);
        if LPLine."Source Item Ledger Entry No." <> 0 then
            RefreshItemLedgerEntryLpReferences(LPLine."Source Item Ledger Entry No.");
    end;

    /// <summary>
    /// Moves every item line carried by an LP to another bin and updates the LP header in the same
    /// server transaction. The mobile client must never post one movement per HTTP request and then
    /// patch the header: a later failure would leave Bin Content and the LP card out of sync.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure MoveToBin(var LP: Record "DOPSWHS LP Header"; TargetBinCode: Code[20]; OperatorUserId: Code[50])
    var
        LPLine: Record "DOPSWHS LP Line";
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        SourceBin: Record Bin;
        TargetBin: Record Bin;
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
        SourceBinCode: Code[20];
        EffectiveUoM: Code[10];
        MovementQty: Decimal;
        TotalQty: Decimal;
    begin
        LP.LockTable();
        LP.Get(LP."No.");

        EnsureNotPendingReceipt(LP);
        if OperatorUserId = '' then
            Error('%1 LP numarasını taşımak için operatör kullanıcı kimliği zorunludur.', LP."No.");
        if not (LP.Status in [LP.Status::Open, LP.Status::Built]) then
            Error('%1 LP numarası %2 durumundayken taşınamaz. Önce belge atamasını kaldırın.', LP."No.", LP.Status);
        LP.TestField("Location Code");
        if TargetBinCode = '' then
            Error('%1 LP numarasını taşımak için hedef raf zorunludur.', LP."No.");

        // Toplu üretimde LP fiziksel bir rafa yerleştirilmeden hazırlanabilir.
        // İlk raf atamasında taşınacak stok bulunmadığı için depo hareketi
        // üretme; yalnız boş LP başlığını ve hareket izini atomik güncelle.
        if LP."Bin Code" = '' then begin
            if not TargetBin.Get(LP."Location Code", TargetBinCode) then
                Error('%1 hedef rafı %2 lokasyonunda bulunamadı.', TargetBinCode, LP."Location Code");
            LPLine.SetRange("LP No.", LP."No.");
            if not LPLine.IsEmpty() then
                Error('%1 LP numarasında satır bulunduğu için ilk raf ataması yapılamaz.', LP."No.");

            LogMutation('LP.AssignInitialBin');
            LP.Validate("Bin Code", TargetBinCode);
            LP.Modify(true);
            WriteToLedger(LP, LPActionTransferOut(), '', TargetBinCode, 0, '', '', 'BIN-ASSIGN');
            exit;
        end;

        SourceBinCode := LP."Bin Code";
        if SourceBinCode = TargetBinCode then
            Error('%1 LP numarası zaten %2 rafındadır.', LP."No.", TargetBinCode);
        if not SourceBin.Get(LP."Location Code", SourceBinCode) then
            Error('%1 kaynak rafı %2 lokasyonunda bulunamadı.', SourceBinCode, LP."Location Code");
        if not TargetBin.Get(LP."Location Code", TargetBinCode) then
            Error('%1 hedef rafı %2 lokasyonunda bulunamadı.', TargetBinCode, LP."Location Code");

        LPLine.SetRange("LP No.", LP."No.");
        if LPLine.FindSet() then
            repeat
                if LPLine."Child LP No." <> '' then
                    Error('%1 LP numarası iç içe %2 LP numarasını içeriyor. Ana LP taşınmadan önce bağlantıyı kaldırın.', LP."No.", LPLine."Child LP No.");
                if LPLine."Item No." = '' then
                    Error('%1 LP numarasının %2 satırında madde bulunmadığı için taşınamaz.', LP."No.", LPLine."Line No.");
                if LPLine."Variant Code" <> '' then
                    Error('%1 maddesinin %2 varyantı için LP hareketi desteklenmiyor. Standart depo hareketini kullanın.', LPLine."Item No.", LPLine."Variant Code");
                if LPLine.Quantity <= 0 then
                    Error('%1 LP numarasının %2 satırındaki miktar sıfırdan büyük olmalıdır.', LP."No.", LPLine."Line No.");

                Item.Get(LPLine."Item No.");
                EffectiveUoM := LPLine."Unit of Measure";
                if EffectiveUoM = '' then
                    EffectiveUoM := Item."Base Unit of Measure";
                MovementQty := LPLine.Quantity;
                if EffectiveUoM <> Item."Base Unit of Measure" then begin
                    ItemUoM.Get(LPLine."Item No.", EffectiveUoM);
                    if ItemUoM."Qty. per Unit of Measure" <= 0 then
                        Error('%1 maddesinin %2 birimi için birim başına miktar sıfırdan büyük olmalıdır.', LPLine."Item No.", EffectiveUoM);
                    MovementQty := LPLine.Quantity * ItemUoM."Qty. per Unit of Measure";
                end;
                if (LPLine."Serial No." <> '') and (MovementQty <> 1) then
                    Error('%1 seri numarası tek bir temel birimi temsil eder; miktar 1 olmalıdır.', LPLine."Serial No.");

                MovementMgmt.AdHocMoveTrackedAtLocation(
                    LP."Location Code", SourceBinCode, TargetBinCode, LPLine."Item No.", LP."No.",
                    MovementQty, OperatorUserId, LPLine."Lot No.", LPLine."Serial No.");
                TotalQty += LPLine.Quantity;
            until LPLine.Next() = 0;

        LogMutation('LP.MoveToBin');
        LP.Validate("Bin Code", TargetBinCode);
        LP.Modify(true);
        WriteToLedger(LP, LPActionTransferOut(), SourceBinCode, TargetBinCode, TotalQty, '', '', 'BIN-MOVE');
    end;

    procedure RemoveLine(var LPLine: Record "DOPSWHS LP Line")
    var
        LP: Record "DOPSWHS LP Header";
    begin
        LP.Get(LPLine."LP No.");
        OnBeforeRemoveLine(LPLine);
        RequireStatus(LP, LP.Status::Open);
        LogMutation('LP.RemoveLine');
        WriteToLedger(LP, LPActionItemRemoved(), LP."Bin Code", '', LPLine.Quantity, LPLine."Item No.", LPLine."Lot No." + LPLine."Serial No.", '');
        LPLine.Delete(true);
        OnAfterRemoveLine(LP);
    end;

    procedure Assign(var LP: Record "DOPSWHS LP Header"; DocType: Enum "DOPSWHS Assigned Doc Type"; DocNo: Code[20])
    begin
        EnsureNotPendingReceipt(LP);
        OnBeforeAssign(LP, DocType, DocNo);
        RequireStatus(LP, LP.Status::Built);
        LogMutation('LP.Assign');
        LP.Status := LP.Status::Assigned;
        LP."Assigned Document Type" := DocType;
        LP."Assigned Document No." := DocNo;
        LP.Modify(true);
        WriteToLedger(LP, LPActionAssigned(), LP."Bin Code", LP."Bin Code", 0, '', '', Format(DocType) + ':' + DocNo);
        OnAfterAssign(LP);
    end;

    procedure Release(var LP: Record "DOPSWHS LP Header")
    begin
        OnBeforeRelease(LP);
        RequireStatus(LP, LP.Status::Assigned);
        LogMutation('LP.Release');
        LP.Status := LP.Status::Built;
        Clear(LP."Assigned Document Type");
        LP."Assigned Document No." := '';
        LP.Modify(true);
        WriteToLedger(LP, LPActionReleased(), LP."Bin Code", LP."Bin Code", 0, '', '', '');
        OnAfterRelease(LP);
    end;

    procedure Transfer(var SourceLP: Record "DOPSWHS LP Header"; var TargetLP: Record "DOPSWHS LP Header"; LineSelections: List of [Integer]; QtyByLine: Dictionary of [Integer, Decimal])
    var
         RefreshedEntryNos: List of [Integer];
        RefreshEntryNo: Integer;
       SourceLine: Record "DOPSWHS LP Line";
        TargetLine: Record "DOPSWHS LP Line";
        ReceiptMgmt: Codeunit "DOPSWHS Receipt Mgmt";
        LineNo: Integer;
        TransferQty: Decimal;
    begin
        EnsureNotPendingReceipt(SourceLP);
        EnsureNotPendingReceipt(TargetLP);
        OnBeforeTransfer(SourceLP, TargetLP);
        if SourceLP."No." = TargetLP."No." then
            Error('Kaynak ve hedef LP aynı olamaz: %1.', SourceLP."No.");
        // BADE (19 Kas 2026): yerleştirme belgesine atanmış LP de bölünebilir; belge
        // SyncPutAwayAfterLpSplit ile aynı işlemde güncellenir (önce elle "serbest bırak" gerekmez).
        if not ((SourceLP.Status in [SourceLP.Status::Open, SourceLP.Status::Built]) or
                ((SourceLP.Status = SourceLP.Status::Assigned) and
                 (SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhsePutaway)))
        then
            Error('Kaynak LP %1 açık veya tamamlanmış durumda olmalıdır. Mevcut durum: %2.', SourceLP."No.", SourceLP.Status);
        if not (TargetLP.Status in [TargetLP.Status::Open, TargetLP.Status::Built]) then
            Error('Hedef LP %1 açık veya tamamlanmış durumda olmalıdır. Mevcut durum: %2.', TargetLP."No.", TargetLP.Status);
        SourceLP.TestField("Location Code");
        TargetLP.TestField("Location Code");
        if SourceLP."Location Code" <> TargetLP."Location Code" then
            Error(
                'LP transferi lokasyonlar arasında yapılamaz. Kaynak LP %1, %2; hedef LP %3, %4 lokasyonundadır.',
                SourceLP."No.", SourceLP."Location Code", TargetLP."No.", TargetLP."Location Code");
        if SourceLP."Bin Code" <> TargetLP."Bin Code" then
            Error(
                'LP içerik transferi için iki LP aynı rafta olmalıdır. Önce depo hareketiyle LP''yi taşıyın (%1 -> %2).',
                SourceLP."Bin Code", TargetLP."Bin Code");
        LogMutation('LP.Transfer');
        foreach LineNo in LineSelections do begin
            SourceLine.Get(SourceLP."No.", LineNo);
            if not QtyByLine.Get(LineNo, TransferQty) then
                TransferQty := SourceLine.Quantity;
            if (TransferQty <= 0) or (TransferQty > SourceLine.Quantity) then
                Error('%1 satırı için transfer miktarı geçersizdir.', LineNo);

            // Init() keeps the primary key: without Clear the second line of a
            // multi-line transfer reused the first "Line No." and the whole
            // transfer rolled back with "record already exists" (16 Eyl 2026).
            Clear(TargetLine);
            TargetLine.Init();
            TargetLine."LP No." := TargetLP."No.";
            TargetLine.Validate("Item No.", SourceLine."Item No.");
            TargetLine."Variant Code" := SourceLine."Variant Code";
            TargetLine."Unit of Measure" := SourceLine."Unit of Measure";
            TargetLine.Validate(Quantity, TransferQty);
            TargetLine."Lot No." := SourceLine."Lot No.";
            TargetLine."Serial No." := SourceLine."Serial No.";
            TargetLine."Package No." := SourceLine."Package No.";
            TargetLine."Expiration Date" := SourceLine."Expiration Date";
            TargetLine."Source Bin Code" := SourceLine."Source Bin Code";
            TargetLine."Source Document Type" := SourceLine."Source Document Type";
            TargetLine."Source Document No." := SourceLine."Source Document No.";
            TargetLine."Source Document Line No." := SourceLine."Source Document Line No.";
            TargetLine."Source Document Quantity" := SourceLine."Source Document Quantity";
            TargetLine."Source Item Ledger Entry No." := SourceLine."Source Item Ledger Entry No.";
            TargetLine."Source LP No." := SourceLP."No.";
            TargetLine.Insert(true);
            // BADE (19 Kas 2026): LP bir yerleştirme belgesindeyse belge de güncellenir —
            // kaynak LP satırı kalan miktara iner, hedef LP aynı belgede ayrı satır olur.
            if ReceiptMgmt.SyncPutAwayAfterLpSplit(SourceLP."No.", TargetLP."No.", TargetLine) then begin
                // Eşitleme hedef LP'yi belgeye atamış olabilir; bayat kayıtla Modify hata verir.
                SourceLP.Get(SourceLP."No.");
                TargetLP.Get(TargetLP."No.");
            end;

            SourceLine.Validate(Quantity, SourceLine.Quantity - TransferQty);
            if SourceLine.Quantity = 0 then
                SourceLine.Delete(true)
            else
                SourceLine.Modify(true);

            WriteTransferToLedger(SourceLP, LPActionTransferOut(), SourceLP."Bin Code", TargetLP."Bin Code", TransferQty, SourceLine."Item No.", SourceLine."Lot No.", TargetLP."No.", SourceLP."No.", TargetLP."No.");
            WriteTransferToLedger(TargetLP, LPActionTransferIn(), SourceLP."Bin Code", TargetLP."Bin Code", TransferQty, SourceLine."Item No.", SourceLine."Lot No.", SourceLP."No.", SourceLP."No.", TargetLP."No.");
            // BADE (21 Kas 2026): madde defteri girişinin "LP No.leri" alanı bölünen
            // yeni LP'yi de göstersin (Merve: LP002761 ilgili satıra gelmedi).
            if (TargetLine."Source Item Ledger Entry No." <> 0) and
               not RefreshedEntryNos.Contains(TargetLine."Source Item Ledger Entry No.")
            then
                RefreshedEntryNos.Add(TargetLine."Source Item Ledger Entry No.");
        end;
        // BADE (16 Eyl 2026): a pallet emptied by transfer is consumed, not a
        // reusable "Built" shell.
        MarkUsedIfEmptied(SourceLP);
        foreach RefreshEntryNo in RefreshedEntryNos do
            RefreshItemLedgerEntryLpReferences(RefreshEntryNo);
        OnAfterTransfer(SourceLP, TargetLP);
    end;

    /// <summary>
    /// Moves the quantity physically picked from a source LP into the shipping LP.
    /// The standard warehouse pick posts the real bin movement; this procedure only
    /// keeps the two LP contents in step with that movement, so it must run in the
    /// same transaction as pick registration.
    /// </summary>
    procedure TransferPickedQuantity(SourceLpNo: Code[20]; TargetLpNo: Code[20]; PickNo: Code[20]; PickLineNo: Integer; WhseDocumentNo: Code[20]; ItemNo: Code[20]; VariantCode: Code[10]; PickUom: Code[10]; PickQty: Decimal; PickQtyBase: Decimal; LotNo: Code[50]; SerialNo: Code[50]; SourceBinCode: Code[20]; TargetBinCode: Code[20])
    var
        SourceLP: Record "DOPSWHS LP Header";
        TargetLP: Record "DOPSWHS LP Header";
        SourceLine: Record "DOPSWHS LP Line";
        TargetLine: Record "DOPSWHS LP Line";
        TargetBin: Record Bin;
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        QtyPerUoM: Decimal;
        AvailableBaseQty: Decimal;
        TransferBaseQty: Decimal;
        TransferQty: Decimal;
        RemainingBaseQty: Decimal;
        RelatedDocument: Code[40];
    begin
        if TargetLpNo = '' then
            Error('Sevk LP numarası zorunludur.');
        if PickQtyBase <= 0 then
            exit;

        TargetLP.LockTable();
        TargetLP.Get(TargetLpNo);
        if not (TargetLP.Status in [TargetLP.Status::Open, TargetLP.Status::Built, TargetLP.Status::Assigned]) then
            Error('%1 sevk LP numarası aktif değildir. Mevcut durum: %2.', TargetLP."No.", TargetLP.Status);
        if (TargetLP.Status = TargetLP.Status::Assigned) and
           ((TargetLP."Assigned Document Type" <> TargetLP."Assigned Document Type"::WhsePick) or
            (TargetLP."Assigned Document No." <> PickNo))
        then
            Error('%1 sevk LP numarası başka bir belgeye atanmıştır.', TargetLP."No.");
        TargetLP.TestField("Location Code");
        if TargetBinCode = '' then
            Error('%1 sevk LP numarası için hedef raf bulunamadı.', TargetLP."No.");
        if not TargetBin.Get(TargetLP."Location Code", TargetBinCode) then
            Error('%1 hedef rafı %2 lokasyonunda bulunamadı.', TargetBinCode, TargetLP."Location Code");
        if TargetLP."Bin Code" = '' then begin
            TargetLP.Validate("Bin Code", TargetBinCode);
            TargetLP.Modify(true);
        end else
            if TargetLP."Bin Code" <> TargetBinCode then
                Error(
                    '%1 sevk LP numarası %2 rafındadır; aynı LP %3 rafına da yerleştirilemez.',
                    TargetLP."No.", TargetLP."Bin Code", TargetBinCode);

        RelatedDocument := CopyStr('PICK:' + PickNo + ':' + Format(PickLineNo), 1, MaxStrLen(RelatedDocument));

        // Loose stock has no source LP to split. It still has to be recorded in
        // the shipping LP so shipment posting consumes the container actually sent.
        if SourceLpNo = '' then begin
            // Init() keeps the primary key: without Clear the second line of a
            // multi-line transfer reused the first "Line No." and the whole
            // transfer rolled back with "record already exists" (16 Eyl 2026).
            Clear(TargetLine);
            TargetLine.Init();
            TargetLine."LP No." := TargetLP."No.";
            TargetLine.Validate("Item No.", ItemNo);
            TargetLine."Variant Code" := VariantCode;
            TargetLine."Unit of Measure" := PickUom;
            TargetLine.Validate(Quantity, PickQty);
            TargetLine."Lot No." := LotNo;
            TargetLine."Serial No." := SerialNo;
            TargetLine."Source Bin Code" := SourceBinCode;
            TargetLine."Source Document Type" := TargetLine."Source Document Type"::WhsePick;
            TargetLine."Source Document No." := PickNo;
            TargetLine."Source Document Line No." := PickLineNo;
            TargetLine."Source Document Quantity" := PickQty;
            TargetLine.Insert(true);
            WriteTransferToLedger(TargetLP, LPActionTransferIn(), SourceBinCode, TargetBinCode, PickQty, ItemNo, LotNo + SerialNo, RelatedDocument, '', TargetLP."No.");
            exit;
        end;

        if SourceLpNo = TargetLpNo then
            Error('Kaynak LP ile sevk LP aynı olamaz: %1.', SourceLpNo);
        SourceLP.Get(SourceLpNo);
        if not (SourceLP.Status in [SourceLP.Status::Open, SourceLP.Status::Built, SourceLP.Status::Assigned]) then
            Error('%1 kaynak LP numarası aktif değildir. Mevcut durum: %2.', SourceLP."No.", SourceLP.Status);
        if (SourceLP.Status = SourceLP.Status::Assigned) and
           not (((SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhsePick) and
                 (SourceLP."Assigned Document No." = PickNo)) or
                ((SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhseShipment) and
                 (SourceLP."Assigned Document No." = WhseDocumentNo)))
        then
            Error('%1 kaynak LP numarası başka bir belgeye atanmıştır.', SourceLP."No.");
        if SourceLP."Location Code" <> TargetLP."Location Code" then
            Error(
                'Kaynak LP %1 ile sevk LP %2 aynı lokasyonda olmalıdır.',
                SourceLP."No.", TargetLP."No.");
        if SourceLP."Bin Code" <> SourceBinCode then
            Error(
                '%1 kaynak LP numarası artık %2 rafındadır; pick satırındaki %3 rafından bölünemez.',
                SourceLP."No.", SourceLP."Bin Code", SourceBinCode);

        Item.Get(ItemNo);
        RemainingBaseQty := PickQtyBase;
        SourceLine.SetRange("LP No.", SourceLP."No.");
        SourceLine.SetRange("Item No.", ItemNo);
        SourceLine.SetRange("Variant Code", VariantCode);
        SourceLine.SetRange("Lot No.", LotNo);
        SourceLine.SetRange("Serial No.", SerialNo);
        SourceLine.SetFilter(Quantity, '>0');
        if SourceLine.FindSet(true) then
            repeat
                QtyPerUoM := 1;
                if (SourceLine."Unit of Measure" <> '') and
                   (SourceLine."Unit of Measure" <> Item."Base Unit of Measure")
                then begin
                    if not ItemUoM.Get(ItemNo, SourceLine."Unit of Measure") then
                        Error('%1 maddesinin %2 ölçü birimi bulunamadı.', ItemNo, SourceLine."Unit of Measure");
                    QtyPerUoM := ItemUoM."Qty. per Unit of Measure";
                    if QtyPerUoM <= 0 then
                        Error('%1 maddesinin %2 ölçü birimi dönüşümü geçersizdir.', ItemNo, SourceLine."Unit of Measure");
                end;

                AvailableBaseQty := Round(SourceLine.Quantity * QtyPerUoM, 0.00001);
                TransferBaseQty := AvailableBaseQty;
                if TransferBaseQty > RemainingBaseQty then
                    TransferBaseQty := RemainingBaseQty;
                TransferQty := Round(TransferBaseQty / QtyPerUoM, 0.00001);
                if TransferQty > 0 then begin
                    Clear(TargetLine);
                    TargetLine.Init();
                    TargetLine."LP No." := TargetLP."No.";
                    TargetLine.Validate("Item No.", SourceLine."Item No.");
                    TargetLine."Variant Code" := SourceLine."Variant Code";
                    TargetLine."Unit of Measure" := SourceLine."Unit of Measure";
                    TargetLine.Validate(Quantity, TransferQty);
                    TargetLine."Lot No." := SourceLine."Lot No.";
                    TargetLine."Serial No." := SourceLine."Serial No.";
                    TargetLine."Package No." := SourceLine."Package No.";
                    TargetLine."Expiration Date" := SourceLine."Expiration Date";
                    TargetLine."Source Bin Code" := SourceLP."Bin Code";
                    TargetLine."Source Document Type" := TargetLine."Source Document Type"::WhsePick;
                        TargetLine."Source Document No." := PickNo;
                        TargetLine."Source Document Line No." := PickLineNo;
                        TargetLine."Source Document Quantity" := TransferQty;
                        TargetLine."Source Item Ledger Entry No." := SourceLine."Source Item Ledger Entry No.";
                        TargetLine."Source LP No." := SourceLP."No.";
                        TargetLine.Insert(true);

                    SourceLine.Validate(Quantity, Round(SourceLine.Quantity - TransferQty, 0.00001));
                    if SourceLine.Quantity = 0 then
                        SourceLine.Delete(true)
                    else
                        SourceLine.Modify(true);

                    WriteTransferToLedger(SourceLP, LPActionTransferOut(), SourceBinCode, TargetBinCode, TransferQty, ItemNo, LotNo + SerialNo, RelatedDocument, SourceLP."No.", TargetLP."No.");
                    WriteTransferToLedger(TargetLP, LPActionTransferIn(), SourceBinCode, TargetBinCode, TransferQty, ItemNo, LotNo + SerialNo, RelatedDocument, SourceLP."No.", TargetLP."No.");
                    RemainingBaseQty := Round(RemainingBaseQty - TransferBaseQty, 0.00001);
                end;
            until (SourceLine.Next() = 0) or (RemainingBaseQty <= 0.00001);

        if RemainingBaseQty > 0.00001 then
            Error(
                '%1 kaynak LP numarasında %2 ürünü ve lot %3 için toplanan %4 miktar bulunamadı.',
                SourceLP."No.", ItemNo, LotNo, PickQty);

        // BADE (16 Eyl 2026): a pallet whose whole content was picked is consumed.
        // Leaving it "Built" with zero lines made the empty pallet scannable as a
        // new target and the operator could not tell it from a live one.
        if MarkUsedIfEmptied(SourceLP) then
            exit;
        // The shipment now owns the newly created shipping LP. Any remainder on
        // the source pallet must be free for the next operation instead of
        // staying reserved to the pick/shipment that already removed its share.
        if SourceLP.Status = SourceLP.Status::Assigned then
            Release(SourceLP);
    end;

    /// <summary>
    /// Splits one handled warehouse-pick quantity across every eligible source
    /// LP in the Take bin. A scanned/preferred LP is consumed first; the
    /// remainder follows LP number order inside that bin. Quantity not represented
    /// by an active LP is recorded as loose stock in the shipping LP.
    ///
    /// The standard Warehouse Activity lines are deliberately left untouched:
    /// this is only the LP-content side of the same atomic pick registration.
    /// </summary>
    procedure TransferPickedQuantityFromAvailableLps(PreferredSourceLpNo: Code[20]; TargetLpNo: Code[20]; PickNo: Code[20]; PickLineNo: Integer; WhseDocumentNo: Code[20]; ItemNo: Code[20]; VariantCode: Code[10]; PickUom: Code[10]; PickQtyBase: Decimal; LotNo: Code[50]; SerialNo: Code[50]; SourceBinCode: Code[20]; TargetBinCode: Code[20]) SourceLpCount: Integer
    var
        SourceLP: Record "DOPSWHS LP Header";
        TargetLP: Record "DOPSWHS LP Header";
        AvailableBaseQty: Decimal;
        TransferBaseQty: Decimal;
        RemainingBaseQty: Decimal;
        PickQtyPerUom: Decimal;
        LooseAvailableBaseQty: Decimal;
    begin
        if PickQtyBase <= QtyTolerance() then
            exit(0);
        if TargetLpNo = '' then
            Error('Sevk LP numarası zorunludur.');
        TargetLP.Get(TargetLpNo);
        PickQtyPerUom := QtyPerUnitOfMeasure(ItemNo, PickUom);
        RemainingBaseQty := PickQtyBase;
        // Snapshot before LP metadata is moved. Otherwise the just-transferred
        // source quantity would temporarily look loose until standard BC posts
        // the warehouse activity in the same transaction.
        LooseAvailableBaseQty := LoosePickBaseQtyAvailable(
            TargetLP."Location Code", SourceBinCode, ItemNo, VariantCode, LotNo, SerialNo,
            TargetLpNo, PickNo);

        // An explicitly scanned LP is a starting preference, not a promise that
        // one pallet can satisfy the whole sales quantity.
        if PreferredSourceLpNo <> '' then begin
            AvailableBaseQty := AvailablePickBaseQtyInLp(
                PreferredSourceLpNo, ItemNo, VariantCode, LotNo, SerialNo);
            if AvailableBaseQty <= QtyTolerance() then
                Error(
                    '%1 kaynak LP numarasında %2 ürünü ve lot %3 için toplanabilir miktar bulunamadı.',
                    PreferredSourceLpNo, ItemNo, LotNo);
            TransferBaseQty := MinimumDecimal(AvailableBaseQty, RemainingBaseQty);
            TransferPickedQuantity(
                PreferredSourceLpNo, TargetLpNo, PickNo, PickLineNo, WhseDocumentNo,
                ItemNo, VariantCode, PickUom,
                Round(TransferBaseQty / PickQtyPerUom, 0.00001), TransferBaseQty,
                LotNo, SerialNo, SourceBinCode, TargetBinCode);
            RemainingBaseQty := Round(RemainingBaseQty - TransferBaseQty, 0.00001);
            SourceLpCount += 1;
        end;

        // The Take line already fixes the physical source bin. LP No. order is
        // deterministic inside that bin; the pick lines themselves are produced
        // and displayed in Shelf/Bin (warehouse walking) order.
        SourceLP.SetRange("Location Code", TargetLP."Location Code");
        SourceLP.SetRange("Bin Code", SourceBinCode);
        SourceLP.SetFilter(Status, '%1|%2|%3', SourceLP.Status::Open, SourceLP.Status::Built, SourceLP.Status::Assigned);
        if SourceLP.FindSet() then
            repeat
                if (RemainingBaseQty > QtyTolerance()) and
                   (SourceLP."No." <> TargetLpNo) and
                   (SourceLP."No." <> PreferredSourceLpNo) and
                   SourceLpMaySupplyPick(SourceLP, PickNo, WhseDocumentNo)
                then begin
                    AvailableBaseQty := AvailablePickBaseQtyInLp(
                        SourceLP."No.", ItemNo, VariantCode, LotNo, SerialNo);
                    if AvailableBaseQty > QtyTolerance() then begin
                        TransferBaseQty := MinimumDecimal(AvailableBaseQty, RemainingBaseQty);
                        TransferPickedQuantity(
                            SourceLP."No.", TargetLpNo, PickNo, PickLineNo, WhseDocumentNo,
                            ItemNo, VariantCode, PickUom,
                            Round(TransferBaseQty / PickQtyPerUom, 0.00001), TransferBaseQty,
                            LotNo, SerialNo, SourceBinCode, TargetBinCode);
                        RemainingBaseQty := Round(RemainingBaseQty - TransferBaseQty, 0.00001);
                        SourceLpCount += 1;
                    end;
                end;
            until (SourceLP.Next() = 0) or (RemainingBaseQty <= QtyTolerance());

        // A warehouse bin may legitimately contain stock that has never been put
        // in an LP. Keep that residual in the shipping LP as loose stock; never
        // invent a source pallet for it.
        if RemainingBaseQty > LooseAvailableBaseQty + QtyTolerance() then
            Error(
                '%1 ürününün %2 rafındaki uygun kaynak LP ve serbest stok toplamı yetersizdir. Eksik taban miktar: %3. Başka belgeye ayrılmış LP miktarı kullanılmadı.',
                ItemNo, SourceBinCode, RemainingBaseQty - LooseAvailableBaseQty);
        if RemainingBaseQty > QtyTolerance() then
            TransferPickedQuantity(
                '', TargetLpNo, PickNo, PickLineNo, WhseDocumentNo,
                ItemNo, VariantCode, PickUom,
                Round(RemainingBaseQty / PickQtyPerUom, 0.00001), RemainingBaseQty,
                LotNo, SerialNo, SourceBinCode, TargetBinCode);
    end;

    local procedure AvailablePickBaseQtyInLp(LpNo: Code[20]; ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; SerialNo: Code[50]) AvailableBaseQty: Decimal
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        LPLine.SetRange("LP No.", LpNo);
        LPLine.SetRange("Item No.", ItemNo);
        LPLine.SetRange("Variant Code", VariantCode);
        LPLine.SetRange("Lot No.", LotNo);
        LPLine.SetRange("Serial No.", SerialNo);
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                AvailableBaseQty += Round(
                    LPLine.Quantity * QtyPerUnitOfMeasure(ItemNo, LPLine."Unit of Measure"),
                    0.00001);
            until LPLine.Next() = 0;
    end;

    local procedure QtyPerUnitOfMeasure(ItemNo: Code[20]; UomCode: Code[10]): Decimal
    var
        Item: Record Item;
        ItemUom: Record "Item Unit of Measure";
    begin
        Item.Get(ItemNo);
        if (UomCode = '') or (UomCode = Item."Base Unit of Measure") then
            exit(1);
        if not ItemUom.Get(ItemNo, UomCode) then
            Error('%1 maddesinin %2 ölçü birimi bulunamadı.', ItemNo, UomCode);
        if ItemUom."Qty. per Unit of Measure" <= 0 then
            Error('%1 maddesinin %2 ölçü birimi dönüşümü geçersizdir.', ItemNo, UomCode);
        exit(ItemUom."Qty. per Unit of Measure");
    end;

    local procedure LoosePickBaseQtyAvailable(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; SerialNo: Code[50]; TargetLpNo: Code[20]; PickNo: Code[20]) LooseBaseQty: Decimal
    var
        BinContent: Record "Bin Content";
        WarehouseEntry: Record "Warehouse Entry";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        TargetLP: Record "DOPSWHS LP Header";
        TargetLine: Record "DOPSWHS LP Line";
        PhysicalBaseQty: Decimal;
        AllocatedBaseQty: Decimal;
        PendingPickBaseQty: Decimal;
    begin
        if (LotNo <> '') or (SerialNo <> '') then begin
            WarehouseEntry.SetRange("Location Code", LocationCode);
            WarehouseEntry.SetRange("Bin Code", BinCode);
            WarehouseEntry.SetRange("Item No.", ItemNo);
            WarehouseEntry.SetRange("Variant Code", VariantCode);
            if LotNo <> '' then
                WarehouseEntry.SetRange("Lot No.", LotNo);
            if SerialNo <> '' then
                WarehouseEntry.SetRange("Serial No.", SerialNo);
            if WarehouseEntry.FindSet() then
                repeat
                    PhysicalBaseQty += WarehouseEntry."Qty. (Base)";
                until WarehouseEntry.Next() = 0;
        end else begin
            BinContent.SetRange("Location Code", LocationCode);
            BinContent.SetRange("Bin Code", BinCode);
            BinContent.SetRange("Item No.", ItemNo);
            BinContent.SetRange("Variant Code", VariantCode);
            if BinContent.FindSet() then
                repeat
                    BinContent.CalcFields("Quantity (Base)");
                    PhysicalBaseQty += BinContent."Quantity (Base)";
                until BinContent.Next() = 0;
        end;

        // Every active LP is subtracted, including LPs assigned to other
        // documents. Their quantity can therefore never masquerade as loose
        // stock for the current shipment.
        LPHeader.SetRange("Location Code", LocationCode);
        LPHeader.SetRange("Bin Code", BinCode);
        LPHeader.SetFilter(Status, '%1|%2|%3', LPHeader.Status::Open, LPHeader.Status::Built, LPHeader.Status::Assigned);
        if LPHeader.FindSet() then
            repeat
                LPLine.Reset();
                LPLine.SetRange("LP No.", LPHeader."No.");
                LPLine.SetRange("Item No.", ItemNo);
                LPLine.SetRange("Variant Code", VariantCode);
                if LotNo <> '' then
                    LPLine.SetRange("Lot No.", LotNo);
                if SerialNo <> '' then
                    LPLine.SetRange("Serial No.", SerialNo);
                LPLine.SetFilter(Quantity, '>0');
                if LPLine.FindSet() then
                    repeat
                        AllocatedBaseQty += Round(
                            LPLine.Quantity * QtyPerUnitOfMeasure(ItemNo, LPLine."Unit of Measure"),
                            0.00001);
                    until LPLine.Next() = 0;
            until LPHeader.Next() = 0;

        // Earlier Take lines of the same not-yet-registered pick have already
        // moved LP metadata to the shipping LP, while Warehouse Entry still
        // shows their quantity in the source bin. Subtract those staged lines
        // as well so they cannot be counted a second time as loose stock.
        if TargetLP.Get(TargetLpNo) and (TargetLP."Bin Code" <> BinCode) then begin
            TargetLine.SetRange("LP No.", TargetLpNo);
            TargetLine.SetRange("Item No.", ItemNo);
            TargetLine.SetRange("Variant Code", VariantCode);
            TargetLine.SetRange("Source Bin Code", BinCode);
            TargetLine.SetRange("Source Document Type", TargetLine."Source Document Type"::WhsePick);
            TargetLine.SetRange("Source Document No.", PickNo);
            if LotNo <> '' then
                TargetLine.SetRange("Lot No.", LotNo);
            if SerialNo <> '' then
                TargetLine.SetRange("Serial No.", SerialNo);
            TargetLine.SetFilter(Quantity, '>0');
            if TargetLine.FindSet() then
                repeat
                    PendingPickBaseQty += Round(
                        TargetLine.Quantity * QtyPerUnitOfMeasure(ItemNo, TargetLine."Unit of Measure"),
                        0.00001);
                until TargetLine.Next() = 0;
        end;

        LooseBaseQty := PhysicalBaseQty - AllocatedBaseQty - PendingPickBaseQty;
        if LooseBaseQty < 0 then
            LooseBaseQty := 0;
    end;

    local procedure SourceLpMaySupplyPick(SourceLP: Record "DOPSWHS LP Header"; PickNo: Code[20]; WhseDocumentNo: Code[20]): Boolean
    begin
        if SourceLP.Status <> SourceLP.Status::Assigned then
            exit(true);
        exit(
            ((SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhsePick) and
             (SourceLP."Assigned Document No." = PickNo)) or
            ((SourceLP."Assigned Document Type" = SourceLP."Assigned Document Type"::WhseShipment) and
             (SourceLP."Assigned Document No." = WhseDocumentNo)));
    end;

    local procedure MinimumDecimal(LeftValue: Decimal; RightValue: Decimal): Decimal
    begin
        if LeftValue < RightValue then
            exit(LeftValue);
        exit(RightValue);
    end;

    local procedure QtyTolerance(): Decimal
    begin
        exit(0.00001);
    end;

    procedure Unbuild(var LP: Record "DOPSWHS LP Header")
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        EnsureNotPendingReceipt(LP);
        OnBeforeUnbuild(LP);
        if not (LP.Status in [LP.Status::Built, LP.Status::Open]) then
            Error('Yalnız açık veya tamamlanmış LP bozulabilir.');
        LogMutation('LP.Unbuild');
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.DeleteAll(true);
        WriteToLedger(LP, LPActionUnbuilt(), LP."Bin Code", '', 0, '', '', '');
        LP.Status := LP.Status::Unbuilt;
        LP.Modify(true);
        OnAfterUnbuild(LP);
    end;

    procedure SplitForPartialUse(var LP: Record "DOPSWHS LP Header"; Action: Enum "DOPSWHS Partial Use Action"; Qty: Decimal; LineNo: Integer)
    var
        LPLine: Record "DOPSWHS LP Line";
        NewLP: Record "DOPSWHS LP Header";
        LPSeriesSetup: Codeunit "DOPSWHS LP Series Setup";
        Lines: List of [Integer];
        Quantities: Dictionary of [Integer, Decimal];
        ExcessQty: Decimal;
    begin
        OnBeforeSplitForPartialUse(LP, Action, Qty, LineNo);
        LogMutation('LP.PartialUse');
        LPLine.Get(LP."No.", LineNo);
        if (Qty < 0) or (Qty > LPLine.Quantity) or
           ((Qty = 0) and (Action <> Action::CreateNewLP)) then
            Error('Kısmi kullanım miktarı geçersizdir.');

        case Action of
            Action::CreateNewLP:
                begin
                    ExcessQty := LPLine.Quantity - Qty;
                    if ExcessQty > 0 then begin
                        // Kalan miktar için açılan LP de maddenin kategori serisinden numara alır.
                        Build(LP."LP Template Code", LP."Location Code", LP."Bin Code", LPSeriesSetup.ItemLpNoSeries(LPLine."Item No."), NewLP);
                        Stop(NewLP, false);
                        Lines.Add(LineNo);
                        Quantities.Add(LineNo, ExcessQty);
                        Transfer(LP, NewLP, Lines, Quantities);
                        NewLP."Planned Quantity" := ExcessQty;
                        NewLP.Modify(true);
                    end;
                    // Transfer deletes the source line when all of it moves.
                    if Qty > 0 then begin
                        LPLine.Get(LP."No.", LineNo);
                        LPLine.Validate(Quantity, Qty);
                        LPLine.Modify(true);
                    end;
                    LP."Planned Quantity" := Qty;
                    LP.Modify(true);
                end;
            Action::RemoveExcess:
                begin
                    LPLine.Validate(Quantity, Qty);
                    LPLine.Modify(true);
                    LP."Planned Quantity" := Qty;
                    LP.Modify(true);
                end;
            Action::RemoveUsedPortion:
                begin
                    LPLine.Validate(Quantity, LPLine.Quantity - Qty);
                    if LPLine.Quantity = 0 then
                        LPLine.Delete(true)
                    else
                        LPLine.Modify(true);
                    LP."Planned Quantity" := LPLine.Quantity;
                    LP.Modify(true);
                    MarkUsedIfEmptied(LP);
                end;
            Action::Unbuild:
                Unbuild(LP);
        end;
        OnAfterSplitForPartialUse(LP);
    end;

    /// <summary>
    /// Backwards-compatible entry point retained for callers compiled against older versions.
    /// </summary>
    procedure ConsumeLineForPostedSale(LpNo: Code[20]; LineNo: Integer; BaseQty: Decimal; PostedShipmentNo: Code[40])
    begin
        ConsumeLineForShipment(LpNo, LineNo, BaseQty, PostedShipmentNo);
    end;

    /// <summary>
    /// BADE (14 Eki 2026): alış irsaliyesi geri alınınca (Undo Purchase Receipt)
    /// stok düşüyor ama LP dolu kalıyordu. Geri alma, orijinal mal kabul kaydına
    /// uygulanan negatif bir Purchase kaydı (Correction) atar; aynı miktar o kayıttan
    /// gelen LP satırlarından düşülür. Aktif olmayan LP'ye dokunulmaz; geri alma
    /// hiçbir durumda bu yüzden durdurulmaz.
    /// BADE (21 Eki 2026): BC geri alma kaydını Item Jnl.-Post Line
    /// UndoQuantityPosting ile atar; PostItem çalışmadığından
    /// OnAfterInsertItemLedgEntry hiç tetiklenmiyordu (109433 / 90 LP dolu kaldı).
    /// Artık OnAfterUndoQuantityPosting'ten çağrılır ve koruma kaydın kendisine bakar.
    /// </summary>
    procedure DebitUndoneReceiptLp(ItemJournalLine: Record "Item Journal Line"; ItemLedgerEntry: Record "Item Ledger Entry")
    begin
        DebitUndoneReceiptEntryLp(
            ItemLedgerEntry, ItemJournalLine."Applies-to Entry", ItemJournalLine.Correction, ItemJournalLine."Bin Code");
    end;

    /// <summary>
    /// Kalem günlüğü satırı olmadan çağrılabilen çekirdek. AppliesToEntryNo ve
    /// BinCode boş olabilir; orijinal mal kabul girişi kayıttan bulunur.
    /// Döndürür: düşülen LP satırı sayısı.
    /// </summary>
    procedure DebitUndoneReceiptEntryLp(UndoEntry: Record "Item Ledger Entry"; AppliesToEntryNo: Integer; JournalCorrection: Boolean; BinCode: Code[20]): Integer
    var
        OriginalEntry: Record "Item Ledger Entry";
        LPLine: Record "DOPSWHS LP Line";
        LpFilter: Text;
    begin
        // Yalnız geri alma: negatif, düzeltme işaretli ve belge türü Alış İrsaliyesi.
        // Alış iadesi (Purchase Return Shipment) depo toplamasıyla LP'den zaten düşer.
        if not IsUndoneReceiptEntry(UndoEntry, JournalCorrection) then
            exit(0);
        if not FindUndoneReceiptOriginalEntry(UndoEntry, AppliesToEntryNo, OriginalEntry) then
            exit(0);
        // Aynı geri alma kaydı ikinci kez işlenmez (kayıt anı tek seferliktir;
        // sonradan kalan eksik Onarım ile miktar sınırıyla tamamlanır).
        if UndoReceiptAlreadyDebited(UndoEntry."Entry No.") then
            exit(0);
        // Önce mal kabul kaydının kendisinden gelen LP satırı; çok lotlu
        // satırlarda kaynak giriş no lotlar arasında karışabildiği için
        // bulunamazsa kaydın LP numarası (madde/lot eşleşmesiyle) denenir.
        FilterUndoneReceiptLpLines(LPLine, UndoEntry);
        LPLine.SetRange("Source Item Ledger Entry No.", OriginalEntry."Entry No.");
        if LPLine.IsEmpty() then begin
            LpFilter := OriginalEntry."DOPSWHS LP No.";
            if LpFilter = '' then
                LpFilter := DelChr(ConvertStr(OriginalEntry."DOPSWHS LP Nos.", ',', '|'), '=', ' ');
            if LpFilter = '' then
                exit(0);
            LPLine.SetRange("Source Item Ledger Entry No.");
            LPLine.SetFilter("LP No.", LpFilter);
        end;
        // BC geri almaya yalnız stok mal kabul gözündeyken izin verir; o gözdeki
        // paletler adaydır (rafa kaldırılmış eski dalga paletleri değil).
        exit(DebitUndoneReceiptLpLines(LPLine, UndoEntry."Entry No.", -UndoEntry.Quantity, BinCode, true));
    end;

    /// <summary>
    /// BADE (21 Eki 2026): 1.14.1.147 öncesi geri alınan mal kabullerin LP'leri
    /// dolu kaldı. Geri alma kaydının orijinal girişine kesin bağlı (Source Item
    /// Ledger Entry No.) aktif LP satırlarını boşaltır; en çok geri alınan miktar
    /// kadar ve yalnız orijinal girişin kalan miktarı bağlı aktif LP miktarından
    /// azken. Gerçek stokla desteklenen LP boşaltılamaz; tekrar çalıştırmak
    /// bir şey değiştirmez. Döndürür: boşaltılan LP satırı sayısı.
    /// </summary>
    procedure RepairUndoneReceiptLps(UndoEntryNo: Integer): Integer
    begin
        exit(RunUndoneReceiptLpRepair(UndoEntryNo, true));
    end;

    /// <summary>RepairUndoneReceiptLps'in değişiklik yapmayan ön izlemesi.</summary>
    procedure PreviewUndoneReceiptLpRepair(UndoEntryNo: Integer): Integer
    begin
        exit(RunUndoneReceiptLpRepair(UndoEntryNo, false));
    end;

    /// <summary>
    /// Seçilen giriş geri alma kaydıysa onu, geri alınmış bir mal kabul
    /// kaydıysa onu geri alan düzeltme kayıtlarını listeye (tekrarsız) ekler.
    /// </summary>
    procedure CollectUndoneReceiptEntries(EntryNo: Integer; var UndoEntryNos: List of [Integer])
    var
        Entry: Record "Item Ledger Entry";
        UndoEntry: Record "Item Ledger Entry";
        OriginalEntry: Record "Item Ledger Entry";
    begin
        if not Entry.Get(EntryNo) then
            exit;
        if IsUndoneReceiptEntry(Entry, false) then begin
            if not UndoEntryNos.Contains(Entry."Entry No.") then
                UndoEntryNos.Add(Entry."Entry No.");
            exit;
        end;
        if (Entry."Entry Type" <> Entry."Entry Type"::Purchase) or (Entry.Quantity <= 0) or Entry.Correction then
            exit;
        UndoEntry.SetRange("Document No.", Entry."Document No.");
        UndoEntry.SetRange("Document Type", UndoEntry."Document Type"::"Purchase Receipt");
        UndoEntry.SetRange("Entry Type", UndoEntry."Entry Type"::Purchase);
        UndoEntry.SetRange("Item No.", Entry."Item No.");
        UndoEntry.SetRange("Variant Code", Entry."Variant Code");
        UndoEntry.SetRange("Lot No.", Entry."Lot No.");
        UndoEntry.SetRange("Serial No.", Entry."Serial No.");
        UndoEntry.SetRange(Correction, true);
        UndoEntry.SetFilter(Quantity, '<0');
        UndoEntry.SetFilter("Entry No.", '>%1', Entry."Entry No.");
        if UndoEntry.FindSet() then
            repeat
                if FindUndoneReceiptOriginalEntry(UndoEntry, 0, OriginalEntry) then
                    if (OriginalEntry."Entry No." = Entry."Entry No.") and not UndoEntryNos.Contains(UndoEntry."Entry No.") then
                        UndoEntryNos.Add(UndoEntry."Entry No.");
            until UndoEntry.Next() = 0;
    end;

    local procedure RunUndoneReceiptLpRepair(UndoEntryNo: Integer; ApplyChanges: Boolean): Integer
    var
        UndoEntry: Record "Item Ledger Entry";
        OriginalEntry: Record "Item Ledger Entry";
        LPLine: Record "DOPSWHS LP Line";
        Verification: Codeunit "DOPSWHS LP Verification";
        UndoneLpNo: Code[20];
        UndoneLpNos: Text[250];
        ExcessQty: Decimal;
        RepairQty: Decimal;
        LineCount: Integer;
    begin
        if not UndoEntry.Get(UndoEntryNo) then
            exit(0);
        if not IsUndoneReceiptEntry(UndoEntry, false) then
            exit(0);
        if not FindUndoneReceiptOriginalEntry(UndoEntry, 0, OriginalEntry) then
            exit(0);
        // Kesin bağ: yalnız orijinal girişe bağlı, ürün/varyant/lot/seri tutan satırlar.
        FilterUndoneReceiptLpLines(LPLine, OriginalEntry);
        LPLine.SetRange("Source Item Ledger Entry No.", OriginalEntry."Entry No.");
        ExcessQty := ActiveUndoLpBaseQuantity(LPLine) - OriginalEntry."Remaining Quantity";
        RepairQty := -UndoEntry.Quantity;
        if ExcessQty < RepairQty then
            RepairQty := ExcessQty;
        if RepairQty <= Verification.QtyTolerance() then
            exit(0);
        if ApplyChanges then begin
            // Boşaltmadan önce girişe yalnız kendi LP'lerini yaz (satırın bütün
            // LP listesi yerine); geri alma kaydı da boşalttığı LP'leri gösterir.
            RefreshItemLedgerEntryLpReferences(OriginalEntry."Entry No.", false);
            OriginalEntry.Get(OriginalEntry."Entry No.");
            UndoneLpNo := OriginalEntry."DOPSWHS LP No.";
            UndoneLpNos := OriginalEntry."DOPSWHS LP Nos.";
        end;
        LineCount := DebitUndoneReceiptLpLines(LPLine, UndoEntry."Entry No.", RepairQty, '', ApplyChanges);
        if ApplyChanges and (LineCount > 0) then begin
            RefreshItemLedgerEntryLpReferences(OriginalEntry."Entry No.", false);
            UndoEntry.Get(UndoEntry."Entry No.");
            if (UndoEntry."DOPSWHS LP No." <> UndoneLpNo) or (UndoEntry."DOPSWHS LP Nos." <> UndoneLpNos) then begin
                UndoEntry."DOPSWHS LP No." := UndoneLpNo;
                UndoEntry."DOPSWHS LP Nos." := UndoneLpNos;
                UndoEntry.Modify(false);
            end;
        end;
        exit(LineCount);
    end;

    local procedure IsUndoneReceiptEntry(Entry: Record "Item Ledger Entry"; JournalCorrection: Boolean): Boolean
    begin
        exit(
            (Entry."Entry Type" = Entry."Entry Type"::Purchase) and (Entry.Quantity < 0) and
            (Entry."Document Type" = Entry."Document Type"::"Purchase Receipt") and
            (Entry.Correction or JournalCorrection));
    end;

    /// <summary>
    /// Geri alınan mal kabul girişi: önce günlükteki Applies-to Entry, sonra
    /// kaydın kendi Applies-to Entry'si (BC düzeltme kaydına orijinali yazar),
    /// en son aynı irsaliye + ürün/varyant/lot/seri + aynı miktardaki pozitif
    /// mal kabul kaydı. Belge satır no eşleştirilmez: geri alma kaydı yeni
    /// düzeltme satır numarasını taşır (ör. 10000 yerine 20000).
    /// </summary>
    local procedure FindUndoneReceiptOriginalEntry(UndoEntry: Record "Item Ledger Entry"; AppliesToEntryNo: Integer; var OriginalEntry: Record "Item Ledger Entry"): Boolean
    var
        Candidate: Record "Item Ledger Entry";
    begin
        if IsUndoneReceiptOriginal(UndoEntry, AppliesToEntryNo, OriginalEntry) then
            exit(true);
        if IsUndoneReceiptOriginal(UndoEntry, UndoEntry."Applies-to Entry", OriginalEntry) then
            exit(true);
        if UndoEntry."Document No." = '' then
            exit(false);
        Candidate.SetRange("Document No.", UndoEntry."Document No.");
        Candidate.SetRange("Document Type", Candidate."Document Type"::"Purchase Receipt");
        Candidate.SetRange("Entry Type", Candidate."Entry Type"::Purchase);
        Candidate.SetRange("Item No.", UndoEntry."Item No.");
        Candidate.SetRange("Variant Code", UndoEntry."Variant Code");
        Candidate.SetRange("Lot No.", UndoEntry."Lot No.");
        Candidate.SetRange("Serial No.", UndoEntry."Serial No.");
        Candidate.SetRange("Location Code", UndoEntry."Location Code");
        Candidate.SetRange(Quantity, -UndoEntry.Quantity);
        Candidate.SetRange(Correction, false);
        Candidate.SetFilter("Entry No.", '<%1', UndoEntry."Entry No.");
        if not Candidate.FindLast() then
            exit(false);
        OriginalEntry := Candidate;
        exit(true);
    end;

    local procedure IsUndoneReceiptOriginal(UndoEntry: Record "Item Ledger Entry"; EntryNo: Integer; var OriginalEntry: Record "Item Ledger Entry"): Boolean
    begin
        if (EntryNo = 0) or (EntryNo = UndoEntry."Entry No.") then
            exit(false);
        if not OriginalEntry.Get(EntryNo) then
            exit(false);
        exit(
            (OriginalEntry."Entry Type" = OriginalEntry."Entry Type"::Purchase) and (OriginalEntry.Quantity > 0) and
            (OriginalEntry."Item No." = UndoEntry."Item No.") and (OriginalEntry."Variant Code" = UndoEntry."Variant Code") and
            (OriginalEntry."Lot No." = UndoEntry."Lot No.") and (OriginalEntry."Serial No." = UndoEntry."Serial No."));
    end;

    local procedure DebitUndoneReceiptLpLines(var LPLine: Record "DOPSWHS LP Line"; UndoEntryNo: Integer; UndoneQty: Decimal; BinCode: Code[20]; ApplyChanges: Boolean) DebitedLines: Integer
    var
        LP: Record "DOPSWHS LP Header";
        Verification: Codeunit "DOPSWHS LP Verification";
        Reference: Code[40];
        Remaining: Decimal;
        Take: Decimal;
    begin
        Remaining := UndoneQty;
        if Remaining <= Verification.QtyTolerance() then
            exit(0);
        if not LPLine.FindSet() then
            exit(0);
        repeat
            if LP.Get(LPLine."LP No.") and (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) and
               ((BinCode = '') or (LP."Bin Code" = BinCode)) and
               UndoLineUnitKnown(LPLine)
            then begin
                Reference := CopyStr(StrSubstNo('UNDO-RCPT:%1:%2', UndoEntryNo, LPLine."Line No."), 1, MaxStrLen(Reference));
                // Bu geri alma bu satırı zaten düştüyse ikinci kez sayılmaz.
                if not UndoReceiptLineDebited(LPLine."LP No.", Reference) then begin
                    Take := Verification.LineBaseQuantity(LPLine);
                    if Take > Remaining then
                        Take := Remaining;
                    if Take > Verification.QtyTolerance() then begin
                        if ApplyChanges then
                            ConsumeLineForShipment(LPLine."LP No.", LPLine."Line No.", Take, Reference);
                        DebitedLines += 1;
                        Remaining -= Take;
                    end;
                end;
            end;
        until (LPLine.Next() = 0) or (Remaining <= Verification.QtyTolerance());
    end;

    local procedure ActiveUndoLpBaseQuantity(var LPLine: Record "DOPSWHS LP Line") Total: Decimal
    var
        LP: Record "DOPSWHS LP Header";
        Verification: Codeunit "DOPSWHS LP Verification";
    begin
        if LPLine.FindSet() then
            repeat
                if LP.Get(LPLine."LP No.") and (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) and
                   UndoLineUnitKnown(LPLine)
                then
                    Total += Verification.LineBaseQuantity(LPLine);
            until LPLine.Next() = 0;
    end;

    local procedure UndoReceiptLineDebited(LpNo: Code[20]; Reference: Code[40]): Boolean
    var
        MovementLedger: Record "DOPSWHS LP Movement Ledger";
    begin
        MovementLedger.SetRange("LP No.", LpNo);
        MovementLedger.SetRange(Action, MovementLedger.Action::ItemRemoved);
        MovementLedger.SetRange("Related Document", Reference);
        exit(not MovementLedger.IsEmpty());
    end;

    local procedure UndoReceiptAlreadyDebited(UndoEntryNo: Integer): Boolean
    var
        MovementLedger: Record "DOPSWHS LP Movement Ledger";
    begin
        MovementLedger.SetRange(Action, MovementLedger.Action::ItemRemoved);
        // BİLİNEN DURUM (1.14.1.186'da bilerek değiştirilmedi): SetFilter metne gömülü %1'i
        // değiştirmez; bu süzgeç hiçbir kaydı bulmaz ve bu koruma bugüne dek hep "false"
        // dönmüştür. Etkinleştirmek mal kabul geri alma düşümünün davranışını değiştirir;
        // ayrı bir işte, geri alma senaryolarıyla test edilerek ele alınacak.
        MovementLedger.SetFilter("Related Document", 'UNDO-RCPT:%1:*', Format(UndoEntryNo));
        exit(not MovementLedger.IsEmpty());
    end;

    local procedure FilterUndoneReceiptLpLines(var LPLine: Record "DOPSWHS LP Line"; ItemLedgerEntry: Record "Item Ledger Entry")
    begin
        LPLine.Reset();
        LPLine.SetRange("Item No.", ItemLedgerEntry."Item No.");
        LPLine.SetRange("Variant Code", ItemLedgerEntry."Variant Code");
        if ItemLedgerEntry."Lot No." <> '' then
            LPLine.SetRange("Lot No.", ItemLedgerEntry."Lot No.");
        if ItemLedgerEntry."Serial No." <> '' then
            LPLine.SetRange("Serial No.", ItemLedgerEntry."Serial No.");
        LPLine.SetFilter(Quantity, '>0');
    end;

    local procedure UndoLineUnitKnown(LPLine: Record "DOPSWHS LP Line"): Boolean
    var
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
    begin
        // ConsumeLineForShipment birimi bulamazsa hata verir; geri almayı
        // durdurmamak için böyle bir LP satırı atlanır.
        if not Item.Get(LPLine."Item No.") then
            exit(false);
        if (LPLine."Unit of Measure" = '') or (LPLine."Unit of Measure" = Item."Base Unit of Measure") then
            exit(true);
        exit(ItemUoM.Get(LPLine."Item No.", LPLine."Unit of Measure") and (ItemUoM."Qty. per Unit of Measure" > 0));
    end;

    /// <summary>
    /// A directed warehouse movement can take part of an LP and place that
    /// quantity as loose stock in the target bin. Reuse the same exact-line,
    /// base-UOM and idempotency rules as shipment consumption; the standard
    /// warehouse activity remains the sole writer of Warehouse Entries.
    /// </summary>
    procedure ConsumeLineForWarehouseMovement(LpNo: Code[20]; LineNo: Integer; BaseQty: Decimal; MovementReference: Code[40])
    begin
        ConsumeLineForShipment(LpNo, LineNo, BaseQty, MovementReference);
    end;

    /// <summary>
    /// Reduces one exact LP line after a posted sales shipment. The quantity received
    /// from the item ledger is always in the item's base unit; the LP line may use another UOM.
    /// Works for both direct sales posting and warehouse shipment posting.
    /// PostedShipmentNo is the movement-ledger reference (Code[40] like "Related
    /// Document"): LP Propagation passes "&lt;posted shipment no.&gt;#&lt;entry no.&gt;"
    /// plus a per-LP line ordinal, which exceeds 20 characters; a narrower
    /// parameter raised an English runtime error inside Sales-Post.
    /// </summary>
    procedure ConsumeLineForShipment(LpNo: Code[20]; LineNo: Integer; BaseQty: Decimal; PostedShipmentNo: Code[40])
    var
        LP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        RemainingLPLine: Record "DOPSWHS LP Line";
        MovementLedger: Record "DOPSWHS LP Movement Ledger";
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        QtyPerUoM: Decimal;
        QtyInLineUoM: Decimal;
        RemainingQty: Decimal;
        ItemNo: Code[20];
        LotSerial: Code[50];
    begin
        if BaseQty <= 0 then
            Error('LP kullanım miktarı sıfırdan büyük olmalıdır.');

        LPLine.LockTable();
        LP.Get(LpNo);
        if not (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) then
            Error('%1 LP numarası sevkiyatta kullanılamaz. Güncel durum: %2.', LpNo, LP.Status);
        LPLine.Get(LpNo, LineNo);

        // Reconciliation runs both from Sales-Post events and from the durable
        // posted warehouse shipment relation. The ILE-qualified reference
        // makes those two paths idempotent without suppressing two legitimate
        // ledger entries from the same posted shipment.
        if PostedShipmentNo <> '' then begin
            MovementLedger.SetRange("LP No.", LpNo);
            MovementLedger.SetRange(Action, MovementLedger.Action::ItemRemoved);
            MovementLedger.SetRange("Related Document", PostedShipmentNo);
            if not MovementLedger.IsEmpty() then
                exit;
        end;

        Item.Get(LPLine."Item No.");
        QtyPerUoM := 1;
        if (LPLine."Unit of Measure" <> '') and
           (LPLine."Unit of Measure" <> Item."Base Unit of Measure")
        then begin
            if not ItemUoM.Get(LPLine."Item No.", LPLine."Unit of Measure") then
                Error('%1 maddesinin %2 ölçü birimi bulunamadı.', LPLine."Item No.", LPLine."Unit of Measure");
            QtyPerUoM := ItemUoM."Qty. per Unit of Measure";
            if QtyPerUoM <= 0 then
                Error('%1 maddesinin %2 ölçü birimi dönüşümü geçersizdir.', LPLine."Item No.", LPLine."Unit of Measure");
        end;

        QtyInLineUoM := Round(BaseQty / QtyPerUoM, 0.00001);
        if QtyInLineUoM > (LPLine.Quantity + 0.00001) then
            Error(
                '%1 LP satırında yeterli miktar yoktur. Mevcut: %2 %3, sevk edilen: %4 %3.',
                LpNo, LPLine.Quantity, LPLine."Unit of Measure", QtyInLineUoM);

        ItemNo := LPLine."Item No.";
        LotSerial := CopyStr(LPLine."Lot No." + LPLine."Serial No.", 1, MaxStrLen(LotSerial));
        RemainingQty := Round(LPLine.Quantity - QtyInLineUoM, 0.00001);
        if Abs(RemainingQty) < 0.00001 then
            RemainingQty := 0;

        if RemainingQty = 0 then
            LPLine.Delete(true)
        else begin
            LPLine.Validate(Quantity, RemainingQty);
            LPLine.Modify(true);
        end;

        WriteToLedger(
            LP, LPActionItemRemoved(), LP."Bin Code", '', QtyInLineUoM,
            ItemNo, LotSerial, CopyStr(PostedShipmentNo, 1, 40));

        RemainingLPLine.SetRange("LP No.", LpNo);
        if RemainingLPLine.IsEmpty() then begin
            LP.Status := LP.Status::Used;
            Clear(LP."Assigned Document Type");
            LP."Assigned Document No." := '';
            LP.Modify(true);
        end else
            // A posted shipment no longer has a live document to which the
            // remaining physical LP can stay assigned. Release the remainder
            // for the next movement instead of leaving a stale assignment.
            if LP.Status = LP.Status::Assigned then begin
                LP.Status := LP.Status::Built;
                Clear(LP."Assigned Document Type");
                LP."Assigned Document No." := '';
                LP.Modify(true);
            end;
    end;

    /// <summary>
    /// A registered production Take has already moved this quantity to the
    /// component bin. Remove the same base quantity from the source LP only;
    /// never create another warehouse movement here.
    /// </summary>
    procedure DebitProductionPickLp(RegisteredLine: Record "Registered Whse. Activity Line"; BaseQty: Decimal)
    var
        RelatedDocument: Code[40];
    begin
        RelatedDocument := CopyStr(
            'PP:' + RegisteredLine."No." + ':' + Format(RegisteredLine."Line No."),
            1, MaxStrLen(RelatedDocument));
        DebitProductionLpContent(RegisteredLine, BaseQty, RelatedDocument);
    end;

    /// <summary>
    /// The intact LP follows the registered production pick into the component
    /// bin. Debit its contents only when consumption is actually posted from
    /// that bin. Partial source LPs were already debited by the pick itself.
    /// </summary>
    procedure DebitPostedProductionConsumptionLp(ItemJournalLine: Record "Item Journal Line"; ItemLedgerEntry: Record "Item Ledger Entry")
    var
        LP: Record "DOPSWHS LP Header";
        StageLedger: Record "DOPSWHS LP Movement Ledger";
        DebitLine: Record "Registered Whse. Activity Line" temporary;
        RelatedDocument: Code[40];
    begin
        if (ItemLedgerEntry."Entry Type" <> ItemLedgerEntry."Entry Type"::Consumption) or
           (ItemJournalLine."DOPSWHS LP No." = '') or (ItemJournalLine."Order No." = '') or
           (ItemJournalLine."Bin Code" = '') or (ItemLedgerEntry.Quantity >= 0)
        then
            exit;
        if not LP.Get(ItemJournalLine."DOPSWHS LP No.") then
            Error('%1 LP numarası bulunamadı.', ItemJournalLine."DOPSWHS LP No.");
        LP.TestField("Location Code", ItemJournalLine."Location Code");
        // An LP left in the Take bin represents its unpicked remainder. Its
        // number may be carried on the journal for traceability, but the
        // consumption is from loose stock in the component bin.
        if LP."Bin Code" <> ItemJournalLine."Bin Code" then
            exit;
        if (LP.Status <> LP.Status::Assigned) or
           (LP."Assigned Document Type" <> LP."Assigned Document Type"::ProdConsumption) or
           (LP."Assigned Document No." <> ItemJournalLine."Order No.")
        then
            Error('%1 LP numarası %2 üretim emrine bu gözde atanmış değil.', LP."No.", ItemJournalLine."Order No.");
        StageLedger.SetRange("LP No.", LP."No.");
        StageLedger.SetRange(Action, StageLedger.Action::Assigned);
        // 1.14.1.186: gömülü %1 değiştirilmediği için çekiş izi hiç bulunamıyordu.
        StageLedger.SetFilter("Related Document", '%1', 'PROD:' + ItemJournalLine."Order No." + '/PICK:*');
        if StageLedger.IsEmpty() then
            Error('%1 LP numarasının %2 üretim emrine kayıtlı çekiş izi bulunamadı; sarfiyat kaydedilmedi.',
                LP."No.", ItemJournalLine."Order No.");
        DebitLine."LP No." := LP."No.";
        DebitLine."Location Code" := ItemJournalLine."Location Code";
        DebitLine."Bin Code" := ItemJournalLine."Bin Code";
        DebitLine."Item No." := ItemLedgerEntry."Item No.";
        DebitLine."Variant Code" := ItemLedgerEntry."Variant Code";
        DebitLine."Lot No." := ItemLedgerEntry."Lot No.";
        DebitLine."Serial No." := ItemLedgerEntry."Serial No.";
        DebitLine."Source No." := ItemJournalLine."Order No.";
        RelatedDocument := CopyStr('PC:' + Format(ItemLedgerEntry."Entry No."), 1, MaxStrLen(RelatedDocument));
        DebitProductionLpContent(DebitLine, -ItemLedgerEntry.Quantity, RelatedDocument);
    end;

    local procedure DebitProductionLpContent(RegisteredLine: Record "Registered Whse. Activity Line"; BaseQty: Decimal; RelatedDocument: Code[40])
    var
        LP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        RemainingLine: Record "DOPSWHS LP Line";
        MovementLedger: Record "DOPSWHS LP Movement Ledger";
        Verification: Codeunit "DOPSWHS LP Verification";
        LotNo: Code[50];
        SerialNo: Code[50];
        AvailableBaseQty: Decimal;
        RemainingBaseQty: Decimal;
        LineBaseQty: Decimal;
        DebitBaseQty: Decimal;
        DebitLineQty: Decimal;
        QtyPerUoM: Decimal;
        FirstLine: Boolean;
    begin
        if BaseQty <= 0 then
            exit;
        LP.LockTable();
        LPLine.LockTable();
        MovementLedger.LockTable();
        MovementLedger.SetRange("LP No.", RegisteredLine."LP No.");
        MovementLedger.SetRange(Action, MovementLedger.Action::ItemRemoved);
        MovementLedger.SetRange("Related Document", RelatedDocument);
        if not MovementLedger.IsEmpty() then
            exit;

        LP.Get(RegisteredLine."LP No.");
        // An Open LP (built on the terminal but not closed) is a pallet all the
        // same; its content leaves with the pick like any other.
        if not (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) then
            Error('%1 LP numarası üretim çekmesinde kullanılamaz.', LP."No.");
        LP.TestField("Location Code", RegisteredLine."Location Code");
        LP.TestField("Bin Code", RegisteredLine."Bin Code");
        if LP.Status = LP.Status::Assigned then
            if not (((LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick) and
                     (LP."Assigned Document No." = RegisteredLine."Whse. Activity No.")) or
                    ((LP."Assigned Document Type" = LP."Assigned Document Type"::ProdConsumption) and
                     (LP."Assigned Document No." = RegisteredLine."Source No.")))
            then
                Error('%1 LP numarası bu üretim çekmesine atanmış değil.', LP."No.");

        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetRange("Item No.", RegisteredLine."Item No.");
        LPLine.SetRange("Variant Code", RegisteredLine."Variant Code");
        LPLine.SetFilter(Quantity, '>0');
        if RegisteredLine."Lot No." <> '' then
            LPLine.SetRange("Lot No.", RegisteredLine."Lot No.");
        if RegisteredLine."Serial No." <> '' then
            LPLine.SetRange("Serial No.", RegisteredLine."Serial No.");
        if not LPLine.FindSet() then
            Error('%1 LP numarasında çekilen %2 ürünü bulunamadı.', LP."No.", RegisteredLine."Item No.");
        repeat
            if not FirstLine then begin
                LotNo := LPLine."Lot No.";
                SerialNo := LPLine."Serial No.";
                FirstLine := true;
            end else
                if (LotNo <> LPLine."Lot No.") or (SerialNo <> LPLine."Serial No.") then
                    Error('%1 LP numarasında birden fazla lot/seri var; çekme satırında lot ve seriyi seçin.', LP."No.");
            AvailableBaseQty += Verification.LineBaseQuantity(LPLine);
        until LPLine.Next() = 0;
        if AvailableBaseQty + Verification.QtyTolerance() < BaseQty then
            Error('%1 LP numarasında çekilen miktar yok. LP: %2, çekilen: %3.', LP."No.", AvailableBaseQty, BaseQty);
        if (SerialNo <> '') and (Abs(BaseQty - 1) > Verification.QtyTolerance()) then
            Error('%1 seri numarası yalnız bir temel birim olarak çekilebilir.', SerialNo);

        RemainingBaseQty := BaseQty;
        LPLine.FindSet(true);
        repeat
            QtyPerUoM := QtyPerUnitOfMeasure(LPLine."Item No.", LPLine."Unit of Measure");
            LineBaseQty := Verification.LineBaseQuantity(LPLine);
            DebitBaseQty := LineBaseQty;
            if DebitBaseQty > RemainingBaseQty then
                DebitBaseQty := RemainingBaseQty;
            DebitLineQty := Round(DebitBaseQty / QtyPerUoM, 0.00001);
            if DebitLineQty > LPLine.Quantity then
                DebitLineQty := LPLine.Quantity;
            if DebitLineQty > 0 then begin
                // Count the base quantity actually requested for this line; the
                // 5-decimal rounding of a non-base unit (e.g. 5 / 24) must not
                // leave a residue that fails the final check and rolls back.
                if DebitLineQty >= LPLine.Quantity then
                    DebitBaseQty := LineBaseQty;
                LPLine.Validate(Quantity, Round(LPLine.Quantity - DebitLineQty, 0.00001));
                if LPLine.Quantity = 0 then
                    LPLine.Delete(true)
                else
                    LPLine.Modify(true);
                RemainingBaseQty := Round(RemainingBaseQty - DebitBaseQty, 0.00001);
            end;
        until (LPLine.Next() = 0) or (RemainingBaseQty <= Verification.QtyTolerance());
        // BADE (28 Eyl 2026): a rounding residue of a non-base unit must never
        // roll back the BC posting; the availability was checked above. Log
        // the quantity actually debited.
        if RemainingBaseQty < 0 then
            RemainingBaseQty := 0;

        WriteToLedger(LP, LPActionItemRemoved(), LP."Bin Code", '', BaseQty - RemainingBaseQty,
            RegisteredLine."Item No.", CopyStr(LotNo + SerialNo, 1, 50), RelatedDocument);
        RemainingLine.SetRange("LP No.", LP."No.");
        if RemainingLine.IsEmpty() then begin
            LP.Status := LP.Status::Used;
            Clear(LP."Assigned Document Type");
            LP."Assigned Document No." := '';
            LP.Modify(true);
        end else
            if (LP.Status = LP.Status::Assigned) and
               (LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick)
            then begin
                // The source remainder must not remain attached to a pick
                // that BC has just registered and may now delete.
                LP.Status := LP.Status::Built;
                Clear(LP."Assigned Document Type");
                LP."Assigned Document No." := '';
                LP.Modify(true);
            end;
    end;

    /// <summary>
    /// Repairs one historical production Take selected for an exact source LP.
    /// The old Take may have no LP field. Only two unambiguous stock snapshots
    /// are accepted: the pick is already in the component bin, or a later
    /// manual move returned exactly that quantity to the source bin.
    /// </summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure RepairHistoricalProductionPickLp(LpNo: Code[20]; RegisteredPickNo: Code[20]; RegisteredLineNo: Integer; ApplyChanges: Boolean): Text
    var
        LP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        RegisteredTake: Record "Registered Whse. Activity Line";
        TakeGroup: Record "Registered Whse. Activity Line";
        DebitTake: Record "Registered Whse. Activity Line";
        RegisteredPlace: Record "Registered Whse. Activity Line";
        WarehouseEntry: Record "Warehouse Entry";
        MovementLedger: Record "DOPSWHS LP Movement Ledger";
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
        Verification: Codeunit "DOPSWHS LP Verification";
        TargetBinCode: Code[20];
        LotNo: Code[50];
        SerialNo: Code[50];
        RelatedDocument: Code[40];
        LpBaseQty: Decimal;
        SourceBaseQty: Decimal;
        TargetBaseQty: Decimal;
        PickBaseQty: Decimal;
        AfterSourceBaseQty: Decimal;
        AfterTargetBaseQty: Decimal;
        Mode: Text;
        ResultText: Text;
        RestoreStock: Boolean;
        FirstLine: Boolean;
        LineTargetFound: Boolean;
        GroupLineCount: Integer;
        DebitedLineCount: Integer;
    begin
        if ApplyChanges then begin
            WarehouseEntry.LockTable();
            LP.LockTable();
            LPLine.LockTable();
            MovementLedger.LockTable();
        end;
        RegisteredTake.Get(RegisteredTake."Activity Type"::Pick, RegisteredPickNo, RegisteredLineNo);
        RegisteredTake.TestField("Action Type", RegisteredTake."Action Type"::Take);
        RegisteredTake.TestField("Source Type", Database::"Prod. Order Component");
        RegisteredTake.TestField("Source Subtype", Enum::"Production Order Status"::Released.AsInteger());
        if RegisteredTake."Qty. (Base)" <= 0 then
            Error('%1 kayıtlı çekme satırının miktarı pozitif değil.', RegisteredLineNo);
        if (RegisteredTake."LP No." <> '') and (RegisteredTake."LP No." <> LpNo) then
            Error('%1 kayıtlı çekme satırı %2 LP numarasını taşıyor; %3 için kullanılamaz.', RegisteredLineNo, RegisteredTake."LP No.", LpNo);

        // A production pick may split one LP quantity over several Take lines.
        // Repair that complete item/lot/source-bin group in one transaction.
        TakeGroup.SetRange("Activity Type", TakeGroup."Activity Type"::Pick);
        TakeGroup.SetRange("No.", RegisteredPickNo);
        TakeGroup.SetRange("Action Type", TakeGroup."Action Type"::Take);
        TakeGroup.SetRange("Source Type", RegisteredTake."Source Type");
        TakeGroup.SetRange("Source Subtype", RegisteredTake."Source Subtype");
        TakeGroup.SetRange("Source No.", RegisteredTake."Source No.");
        TakeGroup.SetRange("Item No.", RegisteredTake."Item No.");
        TakeGroup.SetRange("Variant Code", RegisteredTake."Variant Code");
        TakeGroup.SetRange("Location Code", RegisteredTake."Location Code");
        TakeGroup.SetRange("Bin Code", RegisteredTake."Bin Code");
        TakeGroup.SetRange("Lot No.", RegisteredTake."Lot No.");
        TakeGroup.SetRange("Serial No.", RegisteredTake."Serial No.");
        TakeGroup.SetFilter("Qty. (Base)", '>0');
        if not TakeGroup.FindSet() then
            Error('%1 çekmesi için onarılacak Al satırı bulunamadı.', RegisteredPickNo);
        repeat
            if (TakeGroup."LP No." <> '') and (TakeGroup."LP No." <> LpNo) then
                Error('%1 çekmesinin aynı ürün/lot grubunda başka LP var; otomatik onarım yapılamaz.', RegisteredPickNo);
            PickBaseQty += TakeGroup."Qty. (Base)";
            GroupLineCount += 1;
            RelatedDocument := CopyStr('PP:' + RegisteredPickNo + ':' + Format(TakeGroup."Line No."), 1, MaxStrLen(RelatedDocument));
            MovementLedger.Reset();
            MovementLedger.SetRange(Action, MovementLedger.Action::ItemRemoved);
            MovementLedger.SetRange("Related Document", RelatedDocument);
            if MovementLedger.FindFirst() then begin
                if MovementLedger."LP No." <> LpNo then
                    Error('%1 çekme satırı %2 LP numarası için zaten onarılmış; başka LP''ye bağlanamaz.', TakeGroup."Line No.", MovementLedger."LP No.");
                DebitedLineCount += 1;
            end;

            RegisteredPlace.Reset();
            RegisteredPlace.SetRange("Activity Type", RegisteredPlace."Activity Type"::Pick);
            RegisteredPlace.SetRange("No.", RegisteredPickNo);
            RegisteredPlace.SetRange("Action Type", RegisteredPlace."Action Type"::Place);
            RegisteredPlace.SetRange("Source Type", TakeGroup."Source Type");
            RegisteredPlace.SetRange("Source Subtype", TakeGroup."Source Subtype");
            RegisteredPlace.SetRange("Source No.", TakeGroup."Source No.");
            RegisteredPlace.SetRange("Source Line No.", TakeGroup."Source Line No.");
            RegisteredPlace.SetRange("Source Subline No.", TakeGroup."Source Subline No.");
            RegisteredPlace.SetRange("Item No.", TakeGroup."Item No.");
            RegisteredPlace.SetRange("Variant Code", TakeGroup."Variant Code");
            RegisteredPlace.SetRange("Location Code", TakeGroup."Location Code");
            if TakeGroup."Lot No." <> '' then
                RegisteredPlace.SetRange("Lot No.", TakeGroup."Lot No.");
            if TakeGroup."Serial No." <> '' then
                RegisteredPlace.SetRange("Serial No.", TakeGroup."Serial No.");
            LineTargetFound := false;
            if RegisteredPlace.FindSet() then
                repeat
                    if RegisteredPlace."Bin Code" <> TakeGroup."Bin Code" then begin
                        if (TargetBinCode <> '') and (TargetBinCode <> RegisteredPlace."Bin Code") then
                            Error('%1 çekmesi birden fazla hedef göze gidiyor; otomatik onarım yapılamaz.', RegisteredPickNo);
                        TargetBinCode := RegisteredPlace."Bin Code";
                        LineTargetFound := true;
                    end;
                until RegisteredPlace.Next() = 0;
            if not LineTargetFound then
                Error('%1 çekmesinin %2 Al satırında kaynak gözden farklı hedef gözü bulunamadı.', RegisteredPickNo, TakeGroup."Line No.");
        until TakeGroup.Next() = 0;
        if DebitedLineCount = GroupLineCount then
            exit(StrSubstNo('%1 LP için %2 çekmesinin %3 satırı zaten onarılmış; ikinci işlem yapılmadı.', LpNo, RegisteredPickNo, GroupLineCount));
        if DebitedLineCount > 0 then
            Error('%1 çekmesindeki LP düşümü yalnız bazı satırlara uygulanmış. Stok hareketlerini elle inceleyin.', RegisteredPickNo);

        LP.Get(LpNo);
        LP.TestField("Location Code", RegisteredTake."Location Code");
        LP.TestField("Bin Code", RegisteredTake."Bin Code");
        if not (LP.Status in [LP.Status::Built, LP.Status::Assigned]) then
            Error('%1 LP numarası artık aktif değil.', LpNo);
        if (LP.Status = LP.Status::Assigned) and
           not (((LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick) and
                 (LP."Assigned Document No." = RegisteredTake."Whse. Activity No.")) or
                ((LP."Assigned Document Type" = LP."Assigned Document Type"::ProdConsumption) and
                 (LP."Assigned Document No." = RegisteredTake."Source No.")))
        then
            Error('%1 LP başka bir belgeye atanmış.', LpNo);

        LPLine.SetRange("LP No.", LpNo);
        LPLine.SetRange("Item No.", RegisteredTake."Item No.");
        LPLine.SetRange("Variant Code", RegisteredTake."Variant Code");
        LPLine.SetFilter(Quantity, '>0');
        if RegisteredTake."Lot No." <> '' then
            LPLine.SetRange("Lot No.", RegisteredTake."Lot No.");
        if RegisteredTake."Serial No." <> '' then
            LPLine.SetRange("Serial No.", RegisteredTake."Serial No.");
        if not LPLine.FindSet() then
            Error('%1 LP içinde çekme satırındaki ürün bulunamadı.', LpNo);
        repeat
            if not FirstLine then begin
                LotNo := LPLine."Lot No.";
                SerialNo := LPLine."Serial No.";
                FirstLine := true;
            end else
                if (LotNo <> LPLine."Lot No.") or (SerialNo <> LPLine."Serial No.") then
                    Error('%1 LP içinde birden fazla lot/seri var; eski çekme kesin olarak eşlenemiyor.', LpNo);
            LpBaseQty += Verification.LineBaseQuantity(LPLine);
        until LPLine.Next() = 0;
        if LpBaseQty + Verification.QtyTolerance() < PickBaseQty then
            Error('%1 LP miktarı %2 çekme miktarından az.', LpNo, PickBaseQty);

        SourceBaseQty := WarehouseBaseQuantity(
            LP."Location Code", LP."Bin Code", RegisteredTake."Item No.",
            RegisteredTake."Variant Code", LotNo, SerialNo);
        TargetBaseQty := WarehouseBaseQuantity(
            LP."Location Code", TargetBinCode, RegisteredTake."Item No.",
            RegisteredTake."Variant Code", LotNo, SerialNo);
        if (Abs(SourceBaseQty - LpBaseQty) <= Verification.QtyTolerance()) and
           (Abs(TargetBaseQty) <= Verification.QtyTolerance())
        then begin
            RestoreStock := true;
            Mode := 'Geri taşınan stoku hedef göze yeniden taşı + LP miktarını düşür'
        end else
            if (Abs(SourceBaseQty + PickBaseQty - LpBaseQty) <= Verification.QtyTolerance()) and
               (Abs(TargetBaseQty - PickBaseQty) <= Verification.QtyTolerance())
            then
                Mode := 'Stok zaten hedef gözde; yalnız LP miktarını düşür'
            else
                Error(
                    '%1 LP/ambar miktarları tek bir onarıma izin vermiyor. LP: %2, %3 gözü: %4, %5 gözü: %6, çekme: %7. Hareketleri elle inceleyin.',
                    LpNo, LpBaseQty, LP."Bin Code", SourceBaseQty, TargetBinCode, TargetBaseQty, PickBaseQty);

        AfterSourceBaseQty := SourceBaseQty;
        AfterTargetBaseQty := TargetBaseQty;
        if RestoreStock then begin
            if RegisteredTake."Variant Code" <> '' then
                Error('Varyantlı stokun geri taşıma onarımı bu işlemde desteklenmiyor; ambar hareketlerini elle inceleyin.');
            // A full source bin and an empty target can also mean an unrelated
            // pick was consumed. Require a recorded LP stock-completion move
            // from this exact target bin back to the source before reversing it.
            MovementLedger.Reset();
            MovementLedger.SetRange("LP No.", LpNo);
            MovementLedger.SetRange(Action, MovementLedger.Action::Moved);
            MovementLedger.SetRange("From Bin", TargetBinCode);
            MovementLedger.SetRange("To Bin", LP."Bin Code");
            MovementLedger.SetFilter(DateTime, '>=%1', RegisteredTake.SystemCreatedAt);
            MovementLedger.SetFilter("Related Document", 'LP-STOK-TAMAMLA*');
            if MovementLedger.IsEmpty() then
                Error('%1 LP için %2 gözünden %3 gözüne çekmeden sonra yapılmış stok tamamlama hareketi yok. Stok yeniden taşınamaz; hareketleri elle inceleyin.', LpNo, TargetBinCode, LP."Bin Code");
            AfterSourceBaseQty -= PickBaseQty;
            AfterTargetBaseQty += PickBaseQty;
        end;
        if ApplyChanges then begin
            if RestoreStock then begin
                MovementMgmt.AdHocMoveTrackedAtLocation(
                    LP."Location Code", LP."Bin Code", TargetBinCode,
                    RegisteredTake."Item No.", LpNo, PickBaseQty,
                    CopyStr(UserId(), 1, 50), LotNo, SerialNo);
                if (Abs(WarehouseBaseQuantity(
                    LP."Location Code", LP."Bin Code", RegisteredTake."Item No.",
                    RegisteredTake."Variant Code", LotNo, SerialNo) - AfterSourceBaseQty) > Verification.QtyTolerance()) or
                   (Abs(WarehouseBaseQuantity(
                    LP."Location Code", TargetBinCode, RegisteredTake."Item No.",
                    RegisteredTake."Variant Code", LotNo, SerialNo) - AfterTargetBaseQty) > Verification.QtyTolerance())
                then
                    Error('Onarım hareketi sonrası göz miktarları beklenen değerlere gelmedi; işlem geri alındı.');
            end;
            TakeGroup.FindSet();
            repeat
                DebitTake := TakeGroup;
                DebitTake."LP No." := LpNo;
                DebitProductionPickLp(DebitTake, DebitTake."Qty. (Base)");
            until TakeGroup.Next() = 0;
        end;
        ResultText := StrSubstNo(
            '%1 | %2 Al satırı | LP %3: %4 -> %5 | %6: %7 -> %8',
            Mode, GroupLineCount, LpNo, LpBaseQty, LpBaseQty - PickBaseQty,
            LP."Bin Code", SourceBaseQty, AfterSourceBaseQty);
        ResultText += StrSubstNo(
            ' | %1: %2 -> %3 | çekme %4',
            TargetBinCode, TargetBaseQty, AfterTargetBaseQty, PickBaseQty);
        exit(ResultText);
    end;

    local procedure WarehouseBaseQuantity(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; SerialNo: Code[50]): Decimal
    var
        Entry: Record "Warehouse Entry";
    begin
        Entry.SetCurrentKey("Item No.", "Bin Code", "Location Code", "Variant Code");
        Entry.SetRange("Location Code", LocationCode);
        Entry.SetRange("Bin Code", BinCode);
        Entry.SetRange("Item No.", ItemNo);
        Entry.SetRange("Variant Code", VariantCode);
        Entry.SetRange("Lot No.", LotNo);
        Entry.SetRange("Serial No.", SerialNo);
        Entry.CalcSums("Qty. (Base)");
        exit(Entry."Qty. (Base)");
    end;

    procedure WriteToLedger(var LP: Record "DOPSWHS LP Header"; Action: Enum "DOPSWHS LP Action"; FromBin: Code[20]; ToBin: Code[20]; Quantity: Decimal; ItemNo: Code[20]; LotSerial: Code[50]; RelatedDocument: Code[40])
    begin
        WriteTransferToLedger(LP, Action, FromBin, ToBin, Quantity, ItemNo, LotSerial, RelatedDocument, '', '');
    end;

    /// <summary>
    /// Ledger row that also names the pallets on both sides of a transfer, so the
    /// shipping LP's history shows which source pallet each quantity came from
    /// (BADE, 16 Eyl 2026).
    /// </summary>
    procedure WriteTransferToLedger(var LP: Record "DOPSWHS LP Header"; Action: Enum "DOPSWHS LP Action"; FromBin: Code[20]; ToBin: Code[20]; Quantity: Decimal; ItemNo: Code[20]; LotSerial: Code[50]; RelatedDocument: Code[40]; SourceLpNo: Code[20]; TargetLpNo: Code[20])
    var
        Ledger: Record "DOPSWHS LP Movement Ledger";
    begin
        Ledger.Init();
        Ledger."Source LP No." := SourceLpNo;
        Ledger."Target LP No." := TargetLpNo;
        Ledger."LP No." := LP."No.";
        Ledger.Action := Action;
        Ledger."From Bin" := FromBin;
        Ledger."To Bin" := ToBin;
        Ledger.Quantity := Quantity;
        Ledger."Item No." := ItemNo;
        Ledger."Lot Serial" := LotSerial;
        Ledger."User ID" := CopyStr(UserId(), 1, MaxStrLen(Ledger."User ID"));
        Ledger.DateTime := CurrentDateTime();
        Ledger."Related Document" := RelatedDocument;
        Ledger.Insert(true);
    end;

    /// <summary>
    /// BADE (16 Eyl 2026): an LP whose last line has just been removed is
    /// consumed. Status Used blocks every reuse path (pick target, main basket,
    /// transfer, receiving); the empty pallet can no longer be scanned as new.
    /// Returns true when the status was changed.
    /// </summary>
    procedure MarkUsedIfEmptied(var LP: Record "DOPSWHS LP Header"): Boolean
    var
        LPLine: Record "DOPSWHS LP Line";
    begin
        if not (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) then
            exit(false);
        LPLine.SetRange("LP No.", LP."No.");
        if not LPLine.IsEmpty() then
            exit(false);
        LogMutation('LP.UsedWhenEmptied');
        LP.Status := LP.Status::Used;
        Clear(LP."Assigned Document Type");
        LP."Assigned Document No." := '';
        LP.Modify(true);
        WriteToLedger(LP, LPActionItemRemoved(), LP."Bin Code", '', 0, '', '', 'EMPTIED');
        exit(true);
    end;

    /// <summary>Whole content of an LP in base units (all items, all lines).</summary>
    procedure TotalBaseQuantity(LpNo: Code[20]) TotalBaseQty: Decimal
    var
        LPLine: Record "DOPSWHS LP Line";
        Item: Record Item;
        QtyPerUoM: Decimal;
    begin
        LPLine.SetRange("LP No.", LpNo);
        LPLine.SetFilter("Item No.", '<>%1', '');
        if LPLine.FindSet() then
            repeat
                QtyPerUoM := 1;
                if Item.Get(LPLine."Item No.") and (LPLine."Unit of Measure" <> '') and (LPLine."Unit of Measure" <> Item."Base Unit of Measure") then
                    QtyPerUoM := QtyPerUnitOfMeasure(LPLine."Item No.", LPLine."Unit of Measure");
                TotalBaseQty += Round(LPLine.Quantity * QtyPerUoM, 0.00001);
            until LPLine.Next() = 0;
    end;

    /// <summary>
    /// BADE (16 Eyl 2026): a pallet picked in full travels as the shipping LP
    /// itself. No content is split; the pallet is assigned to the pick and moved
    /// to the Place bin, so shipment posting consumes it like a built ship LP.
    /// </summary>
    procedure ShipLpDirectly(var LP: Record "DOPSWHS LP Header"; PickNo: Code[20]; WhseDocumentNo: Code[20]; SourceBinCode: Code[20]; TargetBinCode: Code[20])
    var
        TargetBin: Record Bin;
        RelatedDocument: Code[40];
    begin
        EnsureNotPendingReceipt(LP);
        if not (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) then
            Error('%1 paleti aktif değildir. Mevcut durum: %2.', LP."No.", LP.Status);
        if (LP.Status = LP.Status::Assigned) and
           not (((LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick) and (LP."Assigned Document No." = PickNo)) or
                ((LP."Assigned Document Type" = LP."Assigned Document Type"::WhseShipment) and (LP."Assigned Document No." = WhseDocumentNo)))
        then
            Error('%1 paleti başka bir belgeye atanmıştır.', LP."No.");
        LP.TestField("Location Code");
        if LP."Bin Code" <> SourceBinCode then
            Error('%1 paleti artık %2 rafındadır; toplama satırındaki %3 rafından sevk edilemez.', LP."No.", LP."Bin Code", SourceBinCode);
        if TargetBinCode = '' then
            Error('%1 paleti için sevk rafı bulunamadı.', LP."No.");
        if not TargetBin.Get(LP."Location Code", TargetBinCode) then
            Error('%1 hedef rafı %2 lokasyonunda bulunamadı.', TargetBinCode, LP."Location Code");
        LogMutation('LP.ShipDirect');
        RelatedDocument := CopyStr('PICK:' + PickNo, 1, MaxStrLen(RelatedDocument));
        if LP."Bin Code" <> TargetBinCode then begin
            LP.Validate("Bin Code", TargetBinCode);
            LP.Modify(true);
            WriteToLedger(LP, LPActionMoved(), SourceBinCode, TargetBinCode, 0, '', '', RelatedDocument);
        end;
        if not ((LP.Status = LP.Status::Assigned) and (LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick) and (LP."Assigned Document No." = PickNo)) then begin
            LP.Status := LP.Status::Assigned;
            LP."Assigned Document Type" := LP."Assigned Document Type"::WhsePick;
            LP."Assigned Document No." := PickNo;
            LP.Modify(true);
            WriteToLedger(LP, LPActionAssigned(), TargetBinCode, TargetBinCode, 0, '', '', RelatedDocument);
        end;
    end;

    /// <summary>
    /// Called only after the complete production pallet plan is validated, inside
    /// warehouse registration's transaction. BC registers stock; this maintains
    /// the intact LP identity and its production-order assignment.
    /// </summary>
    procedure StageProductionPickLp(var LP: Record "DOPSWHS LP Header"; PickNo: Code[20]; ProdOrderNo: Code[20]; SourceBinCode: Code[20]; TargetBinCode: Code[20])
    var
        TargetBin: Record Bin;
        RelatedDocument: Code[40];
    begin
        EnsureNotPendingReceipt(LP);
        if not (LP.Status in [LP.Status::Built, LP.Status::Assigned]) then
            Error('%1 LP''si üretime taşımaya hazır değil.', LP."No.");
        if ((LP.Status = LP.Status::Assigned) or (LP."Assigned Document Type" <> LP."Assigned Document Type"::None) or (LP."Assigned Document No." <> '')) and
           not (((LP."Assigned Document Type" = LP."Assigned Document Type"::WhsePick) and (LP."Assigned Document No." = PickNo)) or
                ((LP."Assigned Document Type" = LP."Assigned Document Type"::ProdConsumption) and (LP."Assigned Document No." = ProdOrderNo)))
        then
            Error('%1 LP''si başka bir belgeye atanmıştır.', LP."No.");
        LP.TestField("Location Code");
        LP.TestField("Bin Code", SourceBinCode);
        if (ProdOrderNo = '') or (TargetBinCode = '') then
            Error('Üretim emri ve hedef üretim rafı zorunludur.');
        TargetBin.Get(LP."Location Code", TargetBinCode);
        RelatedDocument := CopyStr('PROD:' + ProdOrderNo + '/PICK:' + PickNo, 1, MaxStrLen(RelatedDocument));
        LogMutation('LP.ProductionPick');
        if LP."Bin Code" <> TargetBinCode then begin
            LP.Validate("Bin Code", TargetBinCode);
            LP.Modify(true);
            WriteToLedger(LP, LPActionMoved(), SourceBinCode, TargetBinCode, 0, '', '', RelatedDocument);
        end;
        if (LP.Status <> LP.Status::Assigned) or
           (LP."Assigned Document Type" <> LP."Assigned Document Type"::ProdConsumption) or
           (LP."Assigned Document No." <> ProdOrderNo)
        then begin
            LP.Status := LP.Status::Assigned;
            LP."Assigned Document Type" := LP."Assigned Document Type"::ProdConsumption;
            LP."Assigned Document No." := ProdOrderNo;
            LP.Modify(true);
            WriteToLedger(LP, LPActionAssigned(), TargetBinCode, TargetBinCode, 0, '', '', RelatedDocument);
        end;
    end;

    /// <summary>
    /// Verifies that a quantity belongs to loose bin stock rather than an active LP.
    /// Product-based ad-hoc moves call this before posting so an unspecified pallet
    /// can never be split implicitly. Explicit LP moves use MoveToBin instead.
    /// </summary>
    procedure EnsureLooseStockAvailable(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; LotNo: Code[50]; SerialNo: Code[50]; RequiredBaseQty: Decimal)
    var
        BinQtyBase: Decimal;
        AllocatedQtyBase: Decimal;
        AllocatedTrackedQtyBase: Decimal;
        TrackedQtyBase: Decimal;
    begin
        CalculateLooseStockInBin(
            LocationCode, BinCode, ItemNo, LotNo, SerialNo,
            BinQtyBase, AllocatedQtyBase, TrackedQtyBase, AllocatedTrackedQtyBase);

        if ((LotNo <> '') or (SerialNo <> '')) and
           ((TrackedQtyBase - AllocatedTrackedQtyBase) < RequiredBaseQty)
        then
            Error(
                '%1 ürününün %2 rafındaki izlemeli serbest stoku yetersizdir (lot %3, seri %4). İzlemeli stok: %5, aktif LP miktarı: %6, istenen: %7. LP içindeki stok kendiliğinden bölünemez; ilgili LP''yi açıkça seçin.',
                ItemNo, BinCode, LotNo, SerialNo, TrackedQtyBase, AllocatedTrackedQtyBase, RequiredBaseQty);

        if BinQtyBase - AllocatedQtyBase < RequiredBaseQty then
            Error(
                '%1 ürününün %2 rafındaki LP''ye atanmamış serbest stoku yetersizdir. Raf stoku: %3, aktif LP miktarı: %4, istenen: %5. LP içindeki stok kendiliğinden bölünemez; terminalde "LP ile" modunu kullanıp taşınacak LP''yi seçin.',
                ItemNo, BinCode, BinQtyBase, AllocatedQtyBase, RequiredBaseQty);
    end;

    local procedure CalculateLooseStockInBin(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; LotNo: Code[50]; SerialNo: Code[50]; var BinQtyBase: Decimal; var AllocatedQtyBase: Decimal; var TrackedQtyBase: Decimal; var AllocatedTrackedQtyBase: Decimal)
    var
        BinContent: Record "Bin Content";
        WarehouseEntry: Record "Warehouse Entry";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        LineQtyBase: Decimal;
    begin
        Clear(BinQtyBase);
        Clear(AllocatedQtyBase);
        Clear(TrackedQtyBase);
        Clear(AllocatedTrackedQtyBase);
        BinContent.SetRange("Location Code", LocationCode);
        BinContent.SetRange("Bin Code", BinCode);
        BinContent.SetRange("Item No.", ItemNo);
        BinContent.SetRange("Variant Code", '');
        if BinContent.FindSet() then
            repeat
                BinContent.CalcFields("Quantity (Base)");
                BinQtyBase += BinContent."Quantity (Base)";
            until BinContent.Next() = 0;

        if (LotNo <> '') or (SerialNo <> '') then begin
            WarehouseEntry.SetRange("Location Code", LocationCode);
            WarehouseEntry.SetRange("Bin Code", BinCode);
            WarehouseEntry.SetRange("Item No.", ItemNo);
            WarehouseEntry.SetRange("Variant Code", '');
            if LotNo <> '' then
                WarehouseEntry.SetRange("Lot No.", LotNo);
            if SerialNo <> '' then
                WarehouseEntry.SetRange("Serial No.", SerialNo);
            if WarehouseEntry.FindSet() then
                repeat
                    TrackedQtyBase += WarehouseEntry."Qty. (Base)";
                until WarehouseEntry.Next() = 0;
        end;

        Item.Get(ItemNo);
        LPHeader.SetRange("Location Code", LocationCode);
        LPHeader.SetRange("Bin Code", BinCode);
        LPHeader.SetFilter(Status, '%1|%2|%3', LPHeader.Status::Open, LPHeader.Status::Built, LPHeader.Status::Assigned);
        if LPHeader.FindSet() then
            repeat
                LPLine.Reset();
                LPLine.SetRange("LP No.", LPHeader."No.");
                LPLine.SetRange("Item No.", ItemNo);
                LPLine.SetRange("Variant Code", '');
                if LPLine.FindSet() then
                    repeat
                        LineQtyBase := LPLine.Quantity;
                        if (LPLine."Unit of Measure" <> '') and
                           (LPLine."Unit of Measure" <> Item."Base Unit of Measure") and
                           ItemUoM.Get(ItemNo, LPLine."Unit of Measure")
                        then
                            LineQtyBase *= ItemUoM."Qty. per Unit of Measure";
                        AllocatedQtyBase += LineQtyBase;
                        if ((LotNo = '') or (LPLine."Lot No." = LotNo)) and
                           ((SerialNo = '') or (LPLine."Serial No." = SerialNo))
                        then
                            AllocatedTrackedQtyBase += LineQtyBase;
                    until LPLine.Next() = 0;
            until LPHeader.Next() = 0;

    end;

    /// <summary>Loose (non-LP, non-allocated) base quantity of an item/lot in a bin.</summary>
    procedure LooseBaseQtyAvailable(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; LotNo: Code[50]; SerialNo: Code[50]): Decimal
    begin
        exit(LooseStockAvailableInBin(LocationCode, BinCode, ItemNo, LotNo, SerialNo));
    end;

    local procedure LooseStockAvailableInBin(LocationCode: Code[10]; BinCode: Code[20]; ItemNo: Code[20]; LotNo: Code[50]; SerialNo: Code[50]): Decimal
    var
        BinQtyBase: Decimal;
        AllocatedQtyBase: Decimal;
        TrackedQtyBase: Decimal;
        AllocatedTrackedQtyBase: Decimal;
        AvailableQtyBase: Decimal;
        TrackedAvailableQtyBase: Decimal;
    begin
        CalculateLooseStockInBin(
            LocationCode, BinCode, ItemNo, LotNo, SerialNo,
            BinQtyBase, AllocatedQtyBase, TrackedQtyBase, AllocatedTrackedQtyBase);
        AvailableQtyBase := BinQtyBase - AllocatedQtyBase;
        if (LotNo <> '') or (SerialNo <> '') then begin
            TrackedAvailableQtyBase := TrackedQtyBase - AllocatedTrackedQtyBase;
            if TrackedAvailableQtyBase < AvailableQtyBase then
                AvailableQtyBase := TrackedAvailableQtyBase;
        end;
        if AvailableQtyBase < 0 then
            exit(0);
        exit(AvailableQtyBase);
    end;

    local procedure TotalLooseStockAvailable(LocationCode: Code[10]; ItemNo: Code[20]; LotNo: Code[50]; SerialNo: Code[50]): Decimal
    var
        Bin: Record Bin;
        TotalAvailableQty: Decimal;
    begin
        Bin.SetRange("Location Code", LocationCode);
        if Bin.FindSet() then
            repeat
                TotalAvailableQty += LooseStockAvailableInBin(
                    LocationCode, Bin.Code, ItemNo, LotNo, SerialNo);
            until Bin.Next() = 0;
        exit(TotalAvailableQty);
    end;

    procedure AllocatedQuantityForItemLedgerEntry(ItemLedgerEntryNo: Integer): Decimal
    var
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        AllocatedQuantity: Decimal;
    begin
        LPLine.SetRange("Source Item Ledger Entry No.", ItemLedgerEntryNo);
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                if LPHeader.Get(LPLine."LP No.") then
                    if LPHeader.Status in [LPHeader.Status::Open, LPHeader.Status::Built, LPHeader.Status::Assigned] then
                        AllocatedQuantity += StockLineBaseQuantity(LPLine);
            until LPLine.Next() = 0;
        exit(AllocatedQuantity);
    end;

    procedure AllocatableQuantityForItemLedgerEntry(ItemLedgerEntryNo: Integer): Decimal
    var
        ItemLedgerEntry: Record "Item Ledger Entry";
        AllocatableQuantity: Decimal;
    begin
        if not ItemLedgerEntry.Get(ItemLedgerEntryNo) then
            exit(0);
        AllocatableQuantity :=
            ItemLedgerEntry."Remaining Quantity" - AllocatedQuantityForItemLedgerEntry(ItemLedgerEntryNo);
        if AllocatableQuantity < 0 then
            exit(0);
        exit(AllocatableQuantity);
    end;

    procedure RefreshItemLedgerEntryLpReferences(ItemLedgerEntryNo: Integer)
    begin
        RefreshItemLedgerEntryLpReferences(ItemLedgerEntryNo, true);
    end;

    procedure RefreshItemLedgerEntryLpReferences(ItemLedgerEntryNo: Integer; ClearWhenEmpty: Boolean)
    var
        ItemLedgerEntry: Record "Item Ledger Entry";
        LPHeader: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
        SeenLpNos: Dictionary of [Code[20], Boolean];
        LpNo: Code[20];
        LpNosText: Text;
        NewLpNo: Code[20];
        NewLpNos: Text[250];
    begin
        ItemLedgerEntry.Get(ItemLedgerEntryNo);
        LPLine.SetRange("Source Item Ledger Entry No.", ItemLedgerEntryNo);
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                if LPHeader.Get(LPLine."LP No.") then
                    if LPHeader.Status in [LPHeader.Status::Open, LPHeader.Status::Built, LPHeader.Status::Assigned] then
                        if not SeenLpNos.ContainsKey(LPHeader."No.") then
                            SeenLpNos.Add(LPHeader."No.", true);
            until LPLine.Next() = 0;

        // Backfill must preserve historical posted/consumed references when
        // there are no longer any active LP lines for this stock entry.
        if (SeenLpNos.Count() = 0) and not ClearWhenEmpty then
            exit;
        if SeenLpNos.Count() = 1 then
            foreach LpNo in SeenLpNos.Keys() do
                NewLpNo := LpNo
        else
            if SeenLpNos.Count() > 1 then begin
                foreach LpNo in SeenLpNos.Keys() do begin
                    if LpNosText <> '' then
                        LpNosText += ', ';
                    LpNosText += LpNo;
                end;
                NewLpNos := CopyStr(LpNosText, 1, MaxStrLen(NewLpNos));
            end;

        if (ItemLedgerEntry."DOPSWHS LP No." = NewLpNo) and
           (ItemLedgerEntry."DOPSWHS LP Nos." = NewLpNos)
        then
            exit;
        ItemLedgerEntry."DOPSWHS LP No." := NewLpNo;
        ItemLedgerEntry."DOPSWHS LP Nos." := NewLpNos;
        ItemLedgerEntry.Modify(false);
    end;

    local procedure StockLineBaseQuantity(LPLine: Record "DOPSWHS LP Line"): Decimal
    var
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
    begin
        Item.Get(LPLine."Item No.");
        if (LPLine."Unit of Measure" = '') or (LPLine."Unit of Measure" = Item."Base Unit of Measure") then
            exit(LPLine.Quantity);
        ItemUoM.Get(LPLine."Item No.", LPLine."Unit of Measure");
        if ItemUoM."Qty. per Unit of Measure" <= 0 then
            Error('%1 / %2 birim dönüşümü geçersiz.', LPLine."Item No.", LPLine."Unit of Measure");
        exit(LPLine.Quantity * ItemUoM."Qty. per Unit of Measure");
    end;

    local procedure SetStockLineSource(LP: Record "DOPSWHS LP Header"; var LPLine: Record "DOPSWHS LP Line"; SourceEntryNo: Integer)
    var
        Entry: Record "Item Ledger Entry";
        AvailableQty: Decimal;
        RequiredQty: Decimal;
    begin
        LPLine.TestField("Item No.");
        if LPLine.Quantity <= 0 then
            Error('Kaynak bağlantısı için LP satır miktarı sıfırdan büyük olmalıdır.');
        if LPLine."Source Document Type" <> LPLine."Source Document Type"::None then
            Error('Bu satır bir depo belgesine bağlıdır. Kaynak bağlantısını ilgili belge üzerinden kontrol edin.');
        if SourceEntryNo <= 0 then
            Error('Kaynak stok girişini açıkça seçin.');
        Entry.Get(SourceEntryNo);
        if (Entry."Item No." <> LPLine."Item No.") or
           (Entry."Variant Code" <> LPLine."Variant Code") or
           (Entry."Lot No." <> LPLine."Lot No.") or
           (Entry."Serial No." <> LPLine."Serial No.") or
           (Entry."Location Code" <> LP."Location Code") or (Entry.Quantity <= 0)
        then
            Error('%1 kaynak girişi LP satırının ürün, varyant, lot, seri veya lokasyonuyla uyuşmuyor.', SourceEntryNo);
        if LPLine."Source Item Ledger Entry No." <> 0 then begin
            if LPLine."Source Item Ledger Entry No." = SourceEntryNo then
                exit;
            Error('Satır zaten %1 girişine bağlı; mevcut kaynak değiştirilemez.', LPLine."Source Item Ledger Entry No.");
        end;
        if (LPLine."Source Document No." <> '') and (LPLine."Source Document No." <> Entry."Document No.") then
            Error('Seçilen giriş, satırın kayıtlı kaynak belgesiyle uyuşmuyor.');
        if (LPLine."Expiration Date" <> 0D) and (Entry."Expiration Date" <> 0D) and
           (LPLine."Expiration Date" <> Entry."Expiration Date")
        then
            Error('LP satırının son kullanma tarihi seçilen kaynak girişle uyuşmuyor. Mevcut tarih değiştirilmedi.');
        RequiredQty := StockLineBaseQuantity(LPLine);
        AvailableQty := Entry."Remaining Quantity" - AllocatedQuantityForItemLedgerEntry(SourceEntryNo);
        if AvailableQty < RequiredQty then
            Error('%1 kaynak girişinde LP''ye ayrılabilir miktar %2; gerekli temel miktar %3.', SourceEntryNo, AvailableQty, RequiredQty);
        LPLine."Source Item Ledger Entry No." := SourceEntryNo;
        LPLine."Source Document No." := Entry."Document No.";
        LPLine."Source Document Line No." := Entry."Entry No.";
        LPLine."Source Document Quantity" := Entry.Quantity;
    end;

    [CommitBehavior(CommitBehavior::Error)]
    procedure LinkStockLineSource(var LP: Record "DOPSWHS LP Header"; LineNo: Integer; SourceEntryNo: Integer)
    var
        Entry: Record "Item Ledger Entry";
        LPLine: Record "DOPSWHS LP Line";
    begin
        if SourceEntryNo <= 0 then
            Error('Kaynak madde defteri girişini seçin.');
        Entry.LockTable();
        Entry.Get(SourceEntryNo);
        Entry.TestField("Document No.");
        LP.LockTable();
        LPLine.LockTable();
        LP.Get(LP."No.");
        EnsureNotPendingReceipt(LP);
        if not (LP.Status in [LP.Status::Open, LP.Status::Built, LP.Status::Assigned]) then
            Error('Yalnız aktif LP satırlarının kaynak bağlantısı kurulabilir.');
        LPLine.Get(LP."No.", LineNo);
        SetStockLineSource(LP, LPLine, SourceEntryNo);
        if LPLine."Source Item Ledger Entry No." = 0 then
            Error('Kaynak giriş seçilmedi.');
        // Repeated requests must not add stock or duplicate the audit entry.
        Entry.Get(LPLine."Source Item Ledger Entry No.");
        if not StockLineAlreadyLinked(LP, LineNo, Entry."Entry No.") then begin
            LPLine.Modify(true);
            WriteToLedger(LP, Enum::"DOPSWHS LP Action"::SourceLinked, LP."Bin Code", LP."Bin Code", 0,
                LPLine."Item No.", LPLine."Lot No.", CopyStr(StrSubstNo('ILE:%1 LINE:%2', Entry."Entry No.", LineNo), 1, 40));
        end;
        RefreshItemLedgerEntryLpReferences(Entry."Entry No.");
    end;

    /// <summary>Batch repair for active legacy stock lines. Never guess among entries.</summary>
    [CommitBehavior(CommitBehavior::Error)]
    procedure RepairMissingStockSources(var LPFilter: Record "DOPSWHS LP Header"; ApplyChanges: Boolean): Text
    var
        LP: Record "DOPSWHS LP Header";
        Line: Record "DOPSWHS LP Line";
        Entry: Record "Item Ledger Entry";
        Item: Record Item;
        Uom: Record "Item Unit of Measure";
        Remaining: Dictionary of [Integer, Decimal];
        Rows: JsonArray;
        Row: JsonObject;
        Result: JsonObject;
        ResultText: Text;
        Reason: Text;
        CandidateNo: Integer;
        CandidateCount: Integer;
        EligibleCount: Integer;
        SkippedCount: Integer;
        Needed: Decimal;
        Available: Decimal;
    begin
        // Match the explicit-link lock order. Apply is one transaction, including
        // the source-link ledger and ILE references; no warehouse stock is posted.
        if ApplyChanges then begin
            Entry.LockTable();
            LP.LockTable();
            Line.LockTable();
        end;
        LP.CopyFilters(LPFilter);
        LP.SetFilter(Status, '%1|%2|%3', LP.Status::Open, LP.Status::Built, LP.Status::Assigned);
        if LP.FindSet() then repeat
            Line.Reset();
            Line.SetRange("LP No.", LP."No.");
            Line.SetRange("Source Item Ledger Entry No.", 0);
            Line.SetFilter(Quantity, '>0');
            if Line.FindSet() then repeat
                Clear(Reason);
                CandidateNo := 0;
                CandidateCount := 0;
                Needed := Line.Quantity;
                if (LP."Pending Receipt No." <> '') or
                   (Line."Source Document Type" <> Line."Source Document Type"::None) or
                   (Line."Child LP No." <> '') then
                    Reason := 'Belgeye bağlı/bekleyen satır'
                else if not Item.Get(Line."Item No.") then
                    Reason := 'Ürün bulunamadı'
                else begin
                    if (Line."Unit of Measure" <> '') and (Line."Unit of Measure" <> Item."Base Unit of Measure") then
                        if not Uom.Get(Line."Item No.", Line."Unit of Measure") then
                            Reason := 'Birim dönüşümü bulunamadı'
                        else if Uom."Qty. per Unit of Measure" <= 0 then
                            Reason := 'Birim dönüşümü geçersiz'
                        else
                            Needed *= Uom."Qty. per Unit of Measure";
                    if Reason = '' then begin
                        Entry.Reset();
                        Entry.SetRange("Item No.", Line."Item No.");
                        Entry.SetRange("Variant Code", Line."Variant Code");
                        Entry.SetRange("Location Code", LP."Location Code");
                        Entry.SetRange("Lot No.", Line."Lot No.");
                        Entry.SetRange("Serial No.", Line."Serial No.");
                        Entry.SetFilter(Quantity, '>0');
                        Entry.SetFilter("Remaining Quantity", '>0');
                        if Line."Source Document No." <> '' then
                            Entry.SetRange("Document No.", Line."Source Document No.");
                        if Entry.FindSet() then repeat
                            // Count identities before checking capacity: an entry
                            // with more free stock is not proof of provenance.
                            if (Line."Expiration Date" = 0D) or (Entry."Expiration Date" = 0D) or
                               (Line."Expiration Date" = Entry."Expiration Date") then begin
                                CandidateCount += 1;
                                CandidateNo := Entry."Entry No.";
                            end;
                        until (Entry.Next() = 0) or (CandidateCount > 1);
                        case CandidateCount of
                            0: Reason := 'Eşleşen açık kaynak girişi yok';
                            1: begin
                                Entry.Get(CandidateNo);
                                if (CandidateNo <= 0) or (Entry."Document No." = '') then
                                    Reason := 'Kaynak giriş/belge bilgisi eksik'
                                else begin
                                    if not Remaining.Get(CandidateNo, Available) then
                                        Available := AllocatableQuantityForItemLedgerEntry(CandidateNo);
                                    if Available < Needed then
                                        Reason := 'Kaynak girişte ayrılabilir miktar yetersiz'
                                    else begin
                                        if ApplyChanges then
                                            LinkStockLineSource(LP, Line."Line No.", CandidateNo);
                                        Remaining.Set(CandidateNo, Available - Needed);
                                    end;
                                end;
                            end;
                            else Reason := 'Birden fazla kaynak girişi var; elle seçim gerekli';
                        end;
                    end;
                end;
                Clear(Row);
                Row.Add('lpNo', LP."No.");
                Row.Add('lineNo', Line."Line No.");
                Row.Add('itemNo', Line."Item No.");
                Row.Add('lotNo', Line."Lot No.");
                Row.Add('sourceEntryNo', CandidateNo);
                Row.Add('baseQuantity', Needed);
                Row.Add('reason', Reason);
                Row.Add('eligible', Reason = '');
                Rows.Add(Row);
                if Reason = '' then EligibleCount += 1 else SkippedCount += 1;
            until Line.Next() = 0;
        until LP.Next() = 0;
        Result.Add('applied', ApplyChanges);
        Result.Add('eligible', EligibleCount);
        Result.Add('skipped', SkippedCount);
        Result.Add('rows', Rows);
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    local procedure StockLineAlreadyLinked(LP: Record "DOPSWHS LP Header"; LineNo: Integer; EntryNo: Integer): Boolean
    var
        ExistingLine: Record "DOPSWHS LP Line";
    begin
        ExistingLine.Get(LP."No.", LineNo);
        exit(ExistingLine."Source Item Ledger Entry No." = EntryNo);
    end;

    local procedure LoadExistingBulkBuildRequest(RequestId: Guid; ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; QuantityLastLp: Decimal; ExpectedLpCount: Integer; var CreatedLpNos: List of [Code[20]]): Boolean
    var
        BulkRequest: Record "DOPSWHS LP Bulk Request";
        LPHeader: Record "DOPSWHS LP Header";
        ExistingCount: Integer;
    begin
        BulkRequest.LockTable();
        if not BulkRequest.Get(RequestId) then
            exit(false);

        if (BulkRequest."Source ILE No." <> ItemLedgerEntryNo) or
           (BulkRequest."Template Code" <> TemplateCode) or
           (BulkRequest."Bin Code" <> BinCode) or
           (BulkRequest."LP Count" <> LpCount) or
           (BulkRequest."Quantity per LP" <> QuantityPerLp) or
           (BulkRequest."Quantity Last LP" <> QuantityLastLp)
        then
            Error(
                '%1 toplu LP işlem kimliği farklı bir plan için daha önce kullanılmıştır. LP listesini yenileyin.',
                Format(RequestId));
        if not BulkRequest.Completed then
            Error(
                '%1 toplu LP işlemi tamamlanmamış görünüyor. İkinci bir LP seti oluşturulmadı; kayıtları kontrol edin.',
                Format(RequestId));

        LPHeader.SetCurrentKey("Bulk Build Request ID");
        LPHeader.SetRange("Bulk Build Request ID", RequestId);
        if not LPHeader.FindSet() then
            Error(
                '%1 toplu LP işlemi tamamlanmış ancak LP kayıtları bulunamadı. İkinci bir LP seti oluşturulmadı; kayıtları kontrol edin.',
                Format(RequestId));

        repeat
            if (LPHeader."Bulk Source ILE No." <> ItemLedgerEntryNo) or
               (LPHeader."Bulk Source Bin Code" = '') or
               ((BinCode <> '') and (LPHeader."Bulk Source Bin Code" <> BinCode))
            then
                Error(
                    '%1 toplu LP işleminin LP kaynak bilgileri tutarsızdır. Yeniden oluşturmayın; kayıtları kontrol edin.',
                    Format(RequestId));
            ExistingCount += 1;
            CreatedLpNos.Add(LPHeader."No.");
        until LPHeader.Next() = 0;

        if ExistingCount <> ExpectedLpCount then
            Error(
                '%1 toplu LP işlemi %2 LP istemiştir ancak %3 kayıt bulundu. Yeniden oluşturmayın; kayıtları kontrol edin.',
                Format(RequestId), ExpectedLpCount, ExistingCount);
        exit(true);
    end;

    local procedure InsertBulkBuildRequest(RequestId: Guid; ItemLedgerEntryNo: Integer; TemplateCode: Code[20]; LocationCode: Code[10]; BinCode: Code[20]; LpCount: Integer; QuantityPerLp: Decimal; QuantityLastLp: Decimal)
    var
        BulkRequest: Record "DOPSWHS LP Bulk Request";
    begin
        BulkRequest.Init();
        BulkRequest."Request ID" := RequestId;
        BulkRequest."Source ILE No." := ItemLedgerEntryNo;
        BulkRequest."Template Code" := TemplateCode;
        BulkRequest."Location Code" := LocationCode;
        BulkRequest."Bin Code" := BinCode;
        BulkRequest."LP Count" := LpCount;
        BulkRequest."Quantity per LP" := QuantityPerLp;
        BulkRequest."Quantity Last LP" := QuantityLastLp;
        BulkRequest.Insert(true);
    end;

    local procedure CompleteBulkBuildRequest(RequestId: Guid)
    var
        BulkRequest: Record "DOPSWHS LP Bulk Request";
    begin
        BulkRequest.Get(RequestId);
        if BulkRequest.Completed then
            Error('%1 toplu LP işlem kaydı zaten tamamlanmıştır.', Format(RequestId));
        BulkRequest.Completed := true;
        // Bu alan yalnız yönetim codeunit'i tarafından false -> true yapılır.
        // Tablo OnModify koruması bazı BC çalışma zamanlarında aynı transaction
        // içindeki eski değeri göremediği için geçerli işlemi reddediyordu.
        BulkRequest.Modify(false);
    end;

    local procedure EnsureNoUnresolvedPlannedLPs(LocationCode: Code[10]; BinCode: Code[20])
    var
        LPHeader: Record "DOPSWHS LP Header";
        WhseReceiptHeader: Record "Warehouse Receipt Header";
    begin
        LPHeader.SetRange("Location Code", LocationCode);
        LPHeader.SetRange("Bin Code", BinCode);
        LPHeader.SetFilter(Status, '%1|%2|%3', LPHeader.Status::Open, LPHeader.Status::Built, LPHeader.Status::Assigned);
        LPHeader.SetFilter("Planned Quantity", '>%1', 0);
        if LPHeader.FindSet() then
            repeat
                LPHeader.CalcFields("Line Count");
                if LPHeader."Line Count" = 0 then begin
                    if LPHeader."Pending Receipt No." <> '' then
                        if not WhseReceiptHeader.Get(LPHeader."Pending Receipt No.") then
                            Error(
                                '%1 rafında, artık bulunmayan %2 mal kabulüne bağlı boş taslak %3 LP kaydı bulundu (miktar %4). LP Listesi > "Yetim taslak LP''leri temizle" ile temizleyin.',
                                BinCode, LPHeader."Pending Receipt No.", LPHeader."No.", LPHeader."Planned Quantity");
                    Error(
                        '%1 rafında miktarı %2 olan eski/boş %3 LP kaydı bulundu. Aynı stoka ikinci LP etiketi üretmemek için önce bu LP''yi doğrulayın, içeriğini tamamlayın veya kontrollü olarak kaldırın.',
                        BinCode, LPHeader."Planned Quantity", LPHeader."No.");
                end;
            until LPHeader.Next() = 0;
    end;

    /// <summary>
    /// BADE (21 Eki 2026): true when the LP is Assigned but the document it is
    /// assigned to no longer exists (e.g. a put-away deleted in BC). Deleting a
    /// document never releases its LPs, and such an LP blocks every later flow.
    /// Conservative: a document that still exists in any form (open, registered or
    /// posted) or an unknown document type is never treated as orphaned.
    /// </summary>
    procedure IsAssignmentOrphaned(LP: Record "DOPSWHS LP Header"): Boolean
    var
        ActivityHeader: Record "Warehouse Activity Header";
        RegisteredActivityHeader: Record "Registered Whse. Activity Hdr.";
        WhseReceiptHeader: Record "Warehouse Receipt Header";
        PostedWhseReceiptHeader: Record "Posted Whse. Receipt Header";
        WhseShipmentHeader: Record "Warehouse Shipment Header";
        PostedWhseShipmentHeader: Record "Posted Whse. Shipment Header";
        ProductionOrder: Record "Production Order";
        AssemblyHeader: Record "Assembly Header";
        PostedAssemblyHeader: Record "Posted Assembly Header";
        DocNo: Code[20];
    begin
        if LP.Status <> LP.Status::Assigned then
            exit(false);
        if LP."Pending Receipt No." <> '' then
            exit(false);
        DocNo := LP."Assigned Document No.";
        if DocNo = '' then
            exit(true);
        case LP."Assigned Document Type" of
            LP."Assigned Document Type"::WhsePutaway:
                exit(not ActivityHeader.Get(ActivityHeader.Type::"Put-away", DocNo));
            LP."Assigned Document Type"::WhseMovement:
                exit(not ActivityHeader.Get(ActivityHeader.Type::Movement, DocNo));
            LP."Assigned Document Type"::WhsePick:
                begin
                    // A registered pick keeps its LPs assigned until the shipment
                    // posts (ShipLpDirectly); only a pick that vanished unregistered
                    // is orphaned.
                    if ActivityHeader.Get(ActivityHeader.Type::Pick, DocNo) then
                        exit(false);
                    RegisteredActivityHeader.SetRange(Type, RegisteredActivityHeader.Type::Pick);
                    RegisteredActivityHeader.SetRange("Whse. Activity No.", DocNo);
                    exit(RegisteredActivityHeader.IsEmpty());
                end;
            LP."Assigned Document Type"::WhseReceipt:
                begin
                    // Receipt posting assigns to the posted receipt number.
                    if WhseReceiptHeader.Get(DocNo) or PostedWhseReceiptHeader.Get(DocNo) then
                        exit(false);
                    PostedWhseReceiptHeader.SetRange("Whse. Receipt No.", DocNo);
                    exit(PostedWhseReceiptHeader.IsEmpty());
                end;
            LP."Assigned Document Type"::WhseShipment:
                begin
                    if WhseShipmentHeader.Get(DocNo) then
                        exit(false);
                    PostedWhseShipmentHeader.SetRange("Whse. Shipment No.", DocNo);
                    exit(PostedWhseShipmentHeader.IsEmpty());
                end;
            LP."Assigned Document Type"::ProdConsumption,
            LP."Assigned Document Type"::ProdOutput:
                begin
                    ProductionOrder.SetRange("No.", DocNo);
                    exit(ProductionOrder.IsEmpty());
                end;
            LP."Assigned Document Type"::Assembly:
                begin
                    if AssemblyHeader.Get(AssemblyHeader."Document Type"::Order, DocNo) then
                        exit(false);
                    PostedAssemblyHeader.SetRange("Order No.", DocNo);
                    exit(PostedAssemblyHeader.IsEmpty());
                end;
        end;
        exit(false);
    end;

    /// <summary>
    /// Releases (Assigned -> Built, with ledger entry) every LP within the Scope
    /// filters whose assigned document no longer exists. With ApplyRelease = false
    /// nothing changes and only the count is returned (for the confirmation).
    /// </summary>
    procedure ReleaseOrphanAssignments(var Scope: Record "DOPSWHS LP Header"; ApplyRelease: Boolean): Integer
    var
        LP: Record "DOPSWHS LP Header";
        OrphanLP: Record "DOPSWHS LP Header";
        OrphanLpNos: List of [Code[20]];
        LpNo: Code[20];
        ReleasedCount: Integer;
    begin
        LP.CopyFilters(Scope);
        LP.SetRange(Status, LP.Status::Assigned);
        if LP.FindSet() then
            repeat
                if IsAssignmentOrphaned(LP) then
                    OrphanLpNos.Add(LP."No.");
            until LP.Next() = 0;
        if not ApplyRelease then
            exit(OrphanLpNos.Count());

        foreach LpNo in OrphanLpNos do
            if OrphanLP.Get(LpNo) then
                if IsAssignmentOrphaned(OrphanLP) then begin
                    Release(OrphanLP);
                    ReleasedCount += 1;
                end;
        exit(ReleasedCount);
    end;

    local procedure EnsureNotPendingReceipt(LP: Record "DOPSWHS LP Header")
    begin
        if LP."Pending Receipt No." <> '' then
            Error('%1 LP''si %2 mal kabulünü bekliyor. Ürün ve miktar için Mal Kabul ekranındaki LP + Kaydet işlemini kullanın.', LP."No.", LP."Pending Receipt No.");
    end;

    local procedure RequireStatus(var LP: Record "DOPSWHS LP Header"; RequiredStatus: Enum "DOPSWHS LP Status")
    begin
        if LP.Status <> RequiredStatus then
            Error('%1 LP numarasının durumu %2 olmalıdır. Güncel durum: %3.', LP."No.", RequiredStatus, LP.Status);
    end;

    local procedure RequireLineAppendStatus(var LP: Record "DOPSWHS LP Header")
    begin
        if not (LP.Status in [LP.Status::Open, LP.Status::Built]) then
            Error(
                '%1 LP numarasına yalnız Açık veya Oluşturuldu durumundayken ürün/lot satırı eklenebilir. Güncel durum: %2.',
                LP."No.", LP.Status);
    end;

    local procedure LogMutation(EventName: Text)
    var
        Telemetry: Codeunit "DOPSWHS Telemetry";
    begin
        Telemetry.LogInfo(EventName, EventName);
    end;

    local procedure LPActionBuilt(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::Built); end;
    local procedure LPActionMoved(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::Moved); end;
    local procedure LPActionAssigned(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::Assigned); end;
    local procedure LPActionReleased(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::Released); end;
    local procedure LPActionTransferIn(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::TransferIn); end;
    local procedure LPActionTransferOut(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::TransferOut); end;
    local procedure LPActionUnbuilt(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::Unbuilt); end;
    local procedure LPActionItemAdded(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::ItemAdded); end;
    local procedure LPActionItemRemoved(): Enum "DOPSWHS LP Action" begin exit(Enum::"DOPSWHS LP Action"::ItemRemoved); end;

    [IntegrationEvent(false, false)] local procedure OnBeforeBuild(TemplateCode: Code[20]; LocationCode: Code[10]; BinCode: Code[20]; var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterBuild(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeStop(var LP: Record "DOPSWHS LP Header"; PrintLabel: Boolean) begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterStop(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeReopen(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterReopen(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeAddLine(var LP: Record "DOPSWHS LP Header"; ItemNo: Code[20]; UoM: Code[10]; Qty: Decimal) begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterAddLine(var LP: Record "DOPSWHS LP Header"; var LPLine: Record "DOPSWHS LP Line") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeRemoveLine(var LPLine: Record "DOPSWHS LP Line") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterRemoveLine(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeAssign(var LP: Record "DOPSWHS LP Header"; DocType: Enum "DOPSWHS Assigned Doc Type"; DocNo: Code[20]) begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterAssign(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeRelease(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterRelease(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeTransfer(var SourceLP: Record "DOPSWHS LP Header"; var TargetLP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterTransfer(var SourceLP: Record "DOPSWHS LP Header"; var TargetLP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeUnbuild(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterUnbuild(var LP: Record "DOPSWHS LP Header") begin end;
    [IntegrationEvent(false, false)] local procedure OnBeforeSplitForPartialUse(var LP: Record "DOPSWHS LP Header"; Action: Enum "DOPSWHS Partial Use Action"; Qty: Decimal; LineNo: Integer) begin end;
    [IntegrationEvent(false, false)] local procedure OnAfterSplitForPartialUse(var LP: Record "DOPSWHS LP Header") begin end;
}
