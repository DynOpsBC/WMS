page 72088 "DOPSWHS LP API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'licensePlate';
    EntitySetName = 'licensePlates';
    SourceTable = "DOPSWHS LP Header";
    DelayedInsert = true;
    DeleteAllowed = true;
    ODataKeyFields = "No.";
    Permissions = tabledata Employee = R;

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field(no; Rec."No.") { Caption = 'no'; }
                field(locationCode; Rec."Location Code") { Caption = 'locationCode'; }
                field(binCode; Rec."Bin Code") { Caption = 'binCode'; }
                field(status; Rec.Status) { Caption = 'status'; }
                field(parentLpNo; Rec."Parent LP No.") { Caption = 'parentLpNo'; }
                field(templateCode; Rec."LP Template Code") { Caption = 'templateCode'; }
                field(reusable; Reusable) { Caption = 'reusable'; Editable = false; }
                field(sscc; Rec.SSCC) { Caption = 'sscc'; }
                field(assignedDocumentType; Rec."Assigned Document Type") { Caption = 'assignedDocumentType'; }
                field(assignedDocumentNo; Rec."Assigned Document No.") { Caption = 'assignedDocumentNo'; }
                field(weightKg; Rec."Weight kg") { Caption = 'weightKg'; }
                field(lengthCm; Rec."Length cm") { Caption = 'lengthCm'; }
                field(widthCm; Rec."Width cm") { Caption = 'widthCm'; }
                field(heightCm; Rec."Height cm") { Caption = 'heightCm'; }
                field(notes; Rec.Notes) { Caption = 'notes'; }
                field(lineCount; Rec."Line Count") { Caption = 'lineCount'; Editable = false; }
                field(totalQuantity; Rec."Total Quantity") { Caption = 'totalQuantity'; Editable = false; }
                field(plannedQuantity; Rec."Planned Quantity") { Caption = 'plannedQuantity'; }
                field(pendingReceiptNo; Rec."Pending Receipt No.") { Caption = 'pendingReceiptNo'; Editable = false; }
                field(pendingReceiptLineNo; Rec."Pending Receipt Line No.") { Caption = 'pendingReceiptLineNo'; Editable = false; }
            }
            part(lines; "DOPSWHS LP Line API")
            {
                Caption = 'lines';
                EntityName = 'licensePlateLine';
                EntitySetName = 'licensePlateLines';
                SubPageLink = "LP No." = field("No.");
            }
        }
    }

    trigger OnOpenPage()
    var
        FilterMgmt: Codeunit "DOPSWHS App Role Filter Mgmt";
        RecRef: RecordRef;
    begin
        RecRef.GetTable(Rec);
        FilterMgmt.ApplyForCurrentUser(RecRef, Enum::"DOPSWHS App Filter Entity"::LicensePlate);
        RecRef.SetTable(Rec);
    end;

    trigger OnInsertRecord(BelowxRec: Boolean): Boolean
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        CreatedLP: Record "DOPSWHS LP Header";
    begin
        // API POST doğrudan tablo insert'i yaparsa şablon ölçüleri ve Built
        // hareket kaydı atlanır. Tüm LP oluşturma kanallarını tek iş kuralına bağla.
        LPMgt.Build(Rec."LP Template Code", Rec."Location Code", Rec."Bin Code", CreatedLP);
        Rec := CreatedLP;
        exit(false);
    end;

    trigger OnAfterGetRecord()
    var
        Template: Record "DOPSWHS LP Template";
    begin
        Rec.CalcFields("Line Count", "Total Quantity");
        Reusable := false;
        if (Rec."LP Template Code" <> '') and Template.Get(Rec."LP Template Code") then
            Reusable := Template.Reusable;
    end;

    trigger OnModifyRecord(): Boolean
    var
        StoredLP: Record "DOPSWHS LP Header";
        LPLine: Record "DOPSWHS LP Line";
    begin
        if Rec."Pending Receipt No." <> '' then
            Error('%1 LP''si %2 mal kabulünü bekliyor. Değişiklikleri Mal Kabul ekranından yapın.', Rec."No.", Rec."Pending Receipt No.");
        // BADE (24 Eyl 2026): a PATCH of binCode/locationCode moves no stock.
        // For an LP with content only the recorded LP move actions may change
        // its bin; the first bin of an empty LP can still be set here.
        if StoredLP.Get(Rec."No.") then
            if (StoredLP."Bin Code" <> Rec."Bin Code") or (StoredLP."Location Code" <> Rec."Location Code") then begin
                LPLine.SetRange("LP No.", Rec."No.");
                if not LPLine.IsEmpty() then
                    Error('%1 LP''sinin içinde ürün var. Gözü doğrudan değiştirilemez; LP taşıma işlemini (terminal ad-hoc taşıma) kullanın.', Rec."No.");
            end;
        exit(true);
    end;

    var
        Reusable: Boolean;

    [ServiceEnabled]
    procedure release()
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.Release(Rec);
    end;

    [ServiceEnabled]
    procedure assign(docType: Enum "DOPSWHS Assigned Doc Type"; docNo: Code[20])
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.Assign(Rec, docType, docNo);
    end;

    [ServiceEnabled]
    procedure unbuild()
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.Unbuild(Rec);
    end;

    [ServiceEnabled]
    procedure transfer(targetLpNo: Code[20]; linesJson: Text)
    var
        TargetLP: Record "DOPSWHS LP Header";
        SourceLine: Record "DOPSWHS LP Line";
        LPMgt: Codeunit "DOPSWHS LP Management";
        Lines: List of [Integer];
        Quantities: Dictionary of [Integer, Decimal];
    begin
        // A typo in the target LP surfaced as the English "record does not
        // exist" text, which the terminal masks to a REF code (BADE 16 Eyl 2026).
        if not TargetLP.Get(targetLpNo) then
            Error(TargetLpMissingErr, targetLpNo);
        ParseLines(linesJson, Lines, Quantities);
        // Boş linesJson = "tüm içerik": önceden sessizce hiçbir satır
        // taşınmıyordu (boş liste boş döngü) — tüm satırlarla doldur.
        if Lines.Count() = 0 then begin
            SourceLine.SetRange("LP No.", Rec."No.");
            if SourceLine.FindSet() then
                repeat
                    Lines.Add(SourceLine."Line No.");
                until SourceLine.Next() = 0;
        end;
        LPMgt.Transfer(Rec, TargetLP, Lines, Quantities);
    end;

    [ServiceEnabled]
    procedure usePartial(action: Text; qty: Decimal; lineNo: Integer)
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        PartialAction: Enum "DOPSWHS Partial Use Action";
    begin
        case UpperCase(DelChr(action, '=', ' _-')) of
            'CREATENEWLP':
                PartialAction := PartialAction::CreateNewLP;
            'REMOVEEXCESS':
                PartialAction := PartialAction::RemoveExcess;
            'REMOVEUSEDPORTION':
                PartialAction := PartialAction::RemoveUsedPortion;
            'UNBUILD':
                PartialAction := PartialAction::Unbuild;
            else
                Error('Geçersiz kısmi kullanım işlemi: %1.', action);
        end;
        LPMgt.SplitForPartialUse(Rec, PartialAction, qty, lineNo);
    end;

    [ServiceEnabled]
    procedure printLabel(printerId: Code[50]; copies: Integer)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintLPLabel(Rec, printerId, copies);
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): printLabel with the LP label design chosen on the
    /// terminal (labelLayouts, kind LP). Blank layoutCode = printLabel.
    /// </summary>
    [ServiceEnabled]
    procedure printLabelWithLayout(printerId: Code[50]; copies: Integer; layoutCode: Code[20])
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintLPLabelWithLayout(Rec, printerId, copies, layoutCode);
    end;

    /// <summary>
    /// Kitoko (22 Eki 2026): lot labels of the LP, one per item + lot (kind Lot
    /// layouts). Blank layoutCode = active lot layout, else LOT. Errors when the LP
    /// has no lot lines, so the terminal never reports a print that sent nothing.
    /// </summary>
    [ServiceEnabled]
    procedure printLotLabels(printerId: Code[50]; copies: Integer; layoutCode: Code[20]): Integer
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
        Printed: Integer;
    begin
        Printed := Dispatcher.PrintLotLabels(Rec, printerId, copies, layoutCode);
        if Printed = 0 then
            Error('%1 LP''sinde lot numaralı satır yok; lot etiketi basılmadı.', Rec."No.");
        exit(Printed);
    end;

    [ServiceEnabled]
    procedure printPalletLabels(printerId: Code[50]; copies: Integer)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintPalletItemLabels(Rec, printerId, copies);
    end;

    [ServiceEnabled]
    procedure printDocument(printerId: Code[50]; copies: Integer): Integer
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        exit(Dispatcher.PrintLPDocument(Rec, printerId, copies));
    end;

    [ServiceEnabled]
    procedure nest(parentLpNo: Code[20])
    var
        ParentLP: Record "DOPSWHS LP Header";
        NestManager: Codeunit "DOPSWHS LP Nest Manager";
    begin
        if not ParentLP.Get(parentLpNo) then
            Error(TargetLpMissingErr, parentLpNo);
        NestManager.Nest(Rec, ParentLP);
    end;

    [ServiceEnabled]
    procedure unnest()
    var
        NestManager: Codeunit "DOPSWHS LP Nest Manager";
    begin
        NestManager.Unnest(Rec);
    end;

    [ServiceEnabled]
    procedure start(templateCode: Code[20]; locationCode: Code[10]; binCode: Code[20])
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        NewLP: Record "DOPSWHS LP Header";
    begin
        LPMgt.Build(templateCode, locationCode, binCode, NewLP);
        Rec.Get(NewLP."No.");
    end;

    [ServiceEnabled]
    procedure addLineFromBin(itemNo: Code[20]; unitOfMeasure: Code[10]; quantity: Decimal; lotNo: Code[50]; serialNo: Code[50]; sourceBinCode: Code[20]; userId: Code[50])
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.AddLineFromBin(Rec, itemNo, unitOfMeasure, quantity, lotNo, serialNo, sourceBinCode, userId);
    end;

    [ServiceEnabled]
    procedure addLineFromBinWithSource(itemNo: Code[20]; unitOfMeasure: Code[10]; quantity: Decimal; lotNo: Code[50]; serialNo: Code[50]; sourceBinCode: Code[20]; userId: Code[50]; sourceItemLedgerEntryNo: Integer)
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        SourceEntry: Record "Item Ledger Entry";
    begin
        if sourceItemLedgerEntryNo <= 0 then
            Error('Kaynak madde defteri girişini seçin.');
        SourceEntry.Get(sourceItemLedgerEntryNo);
        SourceEntry.TestField("Document No.");
        LPMgt.AddLineFromBin(Rec, itemNo, unitOfMeasure, quantity, lotNo, serialNo, sourceBinCode, userId, sourceItemLedgerEntryNo);
    end;

    [ServiceEnabled]
    procedure linkStockSource(lineNo: Integer; sourceItemLedgerEntryNo: Integer)
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        if sourceItemLedgerEntryNo <= 0 then
            Error('Kaynak madde defteri girişini seçin.');
        LPMgt.LinkStockLineSource(Rec, lineNo, sourceItemLedgerEntryNo);
    end;

    [ServiceEnabled]
    procedure moveToBin(targetBinCode: Code[20]; userId: Code[50])
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        OutputPallet: Codeunit "DOPSWHS Output Pallet Mgmt";
    begin
        // Palet (DKC'den, 11 Ara 2026): içinde kutu LP'leri olan LP taşınırken kutuların
        // açık yerleştirmeleri hedef rafa kaydedilir (Commit içeren standart kayıt), kutular
        // ve palet birlikte taşınır. Terminal bu desteği resolveCurrent "palletPutAway"
        // alanından öğrenir (bkz. App Profile Mgmt).
        if OutputPallet.HasChildren(Rec."No.") then begin
            OutputPallet.MovePalletChecked(Rec, targetBinCode, userId);
            Rec.Get(Rec."No.");
            exit;
        end;
        LPMgt.MoveToBin(Rec, targetBinCode, userId);
        Rec.Get(Rec."No.");
    end;

    /// <summary>
    /// Element4 (17 Kas 2026): LP'yi rafa taşır ve içeriğini PROJE boyutuyla işaretler (tek işlem).
    /// </summary>
    [ServiceEnabled]
    procedure moveToBinProject(targetBinCode: Code[20]; userId: Code[50]; projectCode: Code[20])
    var
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
    begin
        MovementMgmt.CheckMoveProject(projectCode);
        MoveToBinWithReference(targetBinCode, userId, projectCode, '');
    end;

    [ServiceEnabled]
    [CommitBehavior(CommitBehavior::Error)]
    procedure moveToBinSalesOrder(targetBinCode: Code[20]; userId: Code[50]; salesOrderNo: Code[20])
    var
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
    begin
        MovementMgmt.CheckMoveSalesOrder(salesOrderNo);
        MoveToBinWithReference(targetBinCode, userId, '', salesOrderNo);
    end;

    local procedure MoveToBinWithReference(TargetBinCode: Code[20]; UserId: Code[50]; ProjectCode: Code[20]; SalesOrderNo: Code[20])
    var
        LPLine: Record "DOPSWHS LP Line";
        TempLPLine: Record "DOPSWHS LP Line" temporary;
        Item: Record Item;
        ItemUoM: Record "Item Unit of Measure";
        LPMgt: Codeunit "DOPSWHS LP Management";
        MovementMgmt: Codeunit "DOPSWHS Movement Mgmt";
        LocationCode: Code[10];
        FromBinCode: Code[20];
        QtyBase: Decimal;
    begin
        // Keep the source bin and contents used for the history consistent with MoveToBin.
        Rec.LockTable();
        Rec.Get(Rec."No.");
        LocationCode := Rec."Location Code";
        FromBinCode := Rec."Bin Code";
        LPLine.SetRange("LP No.", Rec."No.");
        LPLine.SetFilter("Item No.", '<>%1', '');
        if LPLine.FindSet() then
            repeat
                TempLPLine := LPLine;
                TempLPLine.Insert();
            until LPLine.Next() = 0;
        if (SalesOrderNo <> '') and TempLPLine.IsEmpty() then
            Error('%1 LP numarasında satış siparişine bağlanacak stok yok.', Rec."No.");
        LPMgt.MoveToBin(Rec, targetBinCode, userId);
        if TempLPLine.FindSet() then
            repeat
                QtyBase := TempLPLine.Quantity;
                if (TempLPLine."Unit of Measure" <> '') and Item.Get(TempLPLine."Item No.") and
                   (TempLPLine."Unit of Measure" <> Item."Base Unit of Measure") and
                   ItemUoM.Get(TempLPLine."Item No.", TempLPLine."Unit of Measure")
                then
                    QtyBase := TempLPLine.Quantity * ItemUoM."Qty. per Unit of Measure";
                if SalesOrderNo <> '' then
                    MovementMgmt.LogSalesOrderMove(LocationCode, FromBinCode, TargetBinCode, TempLPLine."Item No.", TempLPLine."Variant Code",
                        TempLPLine."Lot No.", TempLPLine."Serial No.", QtyBase, SalesOrderNo, UserId, Rec."No.")
                else begin
                    MovementMgmt.TagMovedStockWithProject(LocationCode, TargetBinCode, TempLPLine."Item No.", TempLPLine."Variant Code",
                        TempLPLine."Lot No.", TempLPLine."Serial No.", QtyBase, ProjectCode, UserId);
                    MovementMgmt.LogProjectMove(LocationCode, FromBinCode, TargetBinCode, TempLPLine."Item No.", TempLPLine."Variant Code",
                        TempLPLine."Lot No.", TempLPLine."Serial No.", QtyBase, ProjectCode, UserId, Rec."No.");
                end;
            until TempLPLine.Next() = 0;
        Rec.Get(Rec."No.");
    end;

    /// <summary>
    /// Kitoko (22 Eki 2026): belgesiz lokasyonlar arası LP taşıma (yönlendirilmemiş
    /// depolar). İçerik madde yeniden sınıflandırmasıyla kaydedilir; tek işlem.
    /// </summary>
    [ServiceEnabled]
    procedure moveToLocation(newLocationCode: Code[10]; newBinCode: Code[20]; userId: Code[50])
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.MoveToLocation(Rec, newLocationCode, newBinCode, userId);
        Rec.Get(Rec."No.");
    end;

    [ServiceEnabled]
    procedure stop(printLabel: Boolean)
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
    begin
        LPMgt.Stop(Rec, printLabel);
    end;

    [ServiceEnabled]
    procedure stopToPrinter(printLabel: Boolean; printerId: Code[50])
    begin
        stopToPrinterWithMte(printLabel, printerId, '');
    end;

    [ServiceEnabled]
    procedure stopToPrinterWithMte(printLabel: Boolean; printerId: Code[50]; optionsJson: Text)
    var
        LPMgt: Codeunit "DOPSWHS LP Management";
        Telemetry: Codeunit "DOPSWHS Telemetry";
    begin
        // LP completion is the primary warehouse transaction. Printing is
        // best-effort and must not roll the LP back to Open when a printer is
        // missing/offline or the print channel is temporarily unavailable.
        LPMgt.Stop(Rec, false);
        if printLabel then begin
            ClearLastError();
            if not TryPrintLabels(Rec, printerId, optionsJson) then
                Telemetry.LogWarning(
                    'Print.LPLabelFailed',
                    CopyStr(
                        StrSubstNo(
                            'LP %1 completed, but its combined MTE/LP label could not be printed: %2',
                            Rec."No.", GetLastErrorText()),
                        1, 250),
                    '');
        end;
    end;

    [TryFunction]
    local procedure TryPrintLabels(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; OptionsJson: Text)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintPalletItemLabelsWithOptions(LP, PrinterId, 1, OptionsJson);
    end;

    /// <summary>BADE: MTE with the operator's extra fields (Giriş Yapan, tedarikçi lotu, KK onayı, doküman/revizyon).</summary>
    [ServiceEnabled]
    procedure printMte(printerId: Code[50]; copies: Integer; optionsJson: Text)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintPalletItemLabelsWithOptions(Rec, printerId, copies, optionsJson);
    end;

    // Distinct endpoint: older BC packages must reject rather than ignore operatorDisplayName.
    [ServiceEnabled]
    procedure printMteForOperator(printerId: Code[50]; copies: Integer; optionsJson: Text)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintPalletItemLabelsWithOptions(Rec, printerId, copies, optionsJson);
    end;

    /// <summary>JSON [{no,name}] of active employees for the MTE extra-field pickers.</summary>
    [ServiceEnabled]
    procedure listEmployees(): Text
    var
        Employee: Record Employee;
        Result: JsonArray;
        Entry: JsonObject;
        ResultText: Text;
        NameText: Text;
    begin
        Employee.SetRange(Status, Employee.Status::Active);
        if Employee.FindSet() then
            repeat
                Clear(Entry);
                NameText := (Employee."First Name" + ' ' + Employee."Last Name").Trim();
                if NameText = '' then
                    NameText := Employee."Search Name";
                Entry.Add('no', Employee."No.");
                Entry.Add('name', NameText);
                Result.Add(Entry);
            until Employee.Next() = 0;
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    var
        TargetLpMissingErr: Label '%1 numaralı LP bulunamadı. LP numarasını kontrol edip tekrar deneyin.', Comment = '%1 LP no';

    local procedure ParseLines(LinesJson: Text; var Lines: List of [Integer]; var Quantities: Dictionary of [Integer, Decimal])
    var
        JsonArray: JsonArray;
        JsonToken: JsonToken;
        JsonObject: JsonObject;
        LineToken: JsonToken;
        QtyToken: JsonToken;
        LineNo: Integer;
        Qty: Decimal;
    begin
        if LinesJson = '' then
            exit;
        JsonArray.ReadFrom(LinesJson);
        foreach JsonToken in JsonArray do begin
            JsonObject := JsonToken.AsObject();
            JsonObject.Get('lineNo', LineToken);
            Evaluate(LineNo, Format(LineToken.AsValue()));
            Lines.Add(LineNo);
            if JsonObject.Get('qty', QtyToken) then begin
                Evaluate(Qty, Format(QtyToken.AsValue()));
                Quantities.Add(LineNo, Qty);
            end;
        end;
    end;
}
