codeunit 72051 "DOPSWHS Print Dispatcher"
{
    Access = Public;
    Permissions = tabledata Employee = R;

    procedure PrintLPLabel(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer)
    begin
        PrintLPLabelWithLayout(LP, PrinterId, Copies, '');
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): LP etiketi terminalde seçilen LP tasarımıyla. Boş
    /// LayoutCode = PrintLPLabel ile aynı (aktif LP tasarımı, yoksa sabit 4x2").
    /// </summary>
    procedure PrintLPLabelWithLayout(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20])
    var
        Setup: Record "DOPSWHS Setup";
        Queue: Record "DOPSWHS Print Job Queue";
        LabelReport: Report "DOPSWHS LP Label";
        PrintNode: Codeunit "DOPSWHS PrintNode Client";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        TempBlob: Codeunit "Temp Blob";
        ZplInStream: InStream;
        OutStream: OutStream;
        Zpl: Text;
        ResolvedPrinter: Code[20];
        JobId: Integer;
    begin
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');
        PrintEnvironment.SyncCompany();
        Setup.Get('');
        Zpl := LabelReport.BuildZplWithLayout(LP, LayoutCode);

        if Setup."Print Channel" in [Setup."Print Channel"::SelfHosted, Setup."Print Channel"::AzureDirect] then begin
            GuardLicense().GuardFeature(Enum::"DOPSWHS License Feature"::PrintBridge);
            ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Enum::"DOPSWHS IWX Report Usage"::LpLabel, Copies);
            if ResolvedPrinter = '' then
                Error('No WMS bridge printer is mapped for LP label printing. Configure Device Printer Mapping or pass a Printer Code.');
            if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then begin
                TempBlob.CreateOutStream(OutStream, TextEncoding::UTF8);
                OutStream.WriteText(Zpl);
                TempBlob.CreateInStream(ZplInStream);
                JobId := SelfHosted.EnqueueStreamForImmediateDispatch(
                    LP."No.",
                    Report::"DOPSWHS LP Label",
                    ResolvedPrinter,
                    Enum::"DOPSWHS Print Format"::ZPL,
                    ZplInStream,
                    Copies,
                    '');
                // The LP button is an explicit operator action: persist the job,
                // dispatch it now, and leave the recurring worker as recovery.
                Commit();
                AzureBridge.DispatchJob(JobId);
                Commit();
                Queue.Get(JobId);
                if Queue.Status in [Queue.Status::Queued, Queue.Status::Failed] then
                    Error('The LP label job was saved but Azure dispatch failed: %1', Queue."Last Error");
            end else
                SelfHosted.Enqueue(LP."No.", ResolvedPrinter, Enum::"DOPSWHS Print Format"::ZPL, Zpl, Copies);
            exit;
        end;
        if Setup."Print Channel" = Setup."Print Channel"::BCNative then begin
            if not GuiAllowed() then
                Error('Business Central Native cannot deliver a terminal ZPL label. Configure Azure Direct, Self-Hosted or PrintNode.');
            // Kitoko (21 Eki 2026): BC Native raporu çalıştırır; seçilen tasarımı taşıyamaz.
            if LayoutCode <> '' then
                Error('Seçilen LP etiket tasarımı Business Central Native kanalıyla basılamaz. Azure Direct, Self-Hosted veya PrintNode kullanın.');
        end else
            if Setup."Print Channel" <> Setup."Print Channel"::PrintNode then
                Error('Print channel %1 is not supported for LP labels.', Setup."Print Channel");
        if Copies <= 0 then
            Copies := 1;

        Queue.Init();
        Queue."Source Doc" := LP."No.";
        Queue."Report ID" := Report::"DOPSWHS LP Label";
        Queue."Printer ID" := PrinterId;
        Queue.Channel := Setup."Print Channel";
        Queue."Format" := Enum::"DOPSWHS Print Format"::ZPL;
        Queue.Copies := Copies;
        Queue.Status := Queue.Status::Queued;
        Queue.Created := CurrentDateTime();
        Queue.ZPL.CreateOutStream(OutStream);
        OutStream.WriteText(Zpl);
        Queue.Insert(true);
        if Setup."Print Channel" = Setup."Print Channel"::PrintNode then
            PrintNode.SendPrintJob(Queue, Copies)
        else begin
            Report.Run(Report::"DOPSWHS LP Label", false, false, LP);
            Queue.Status := Queue.Status::Sent;
            Queue.Sent := CurrentDateTime();
            Queue.Modify(true);
        end;
    end;

    procedure PrintItemLabel(var Item: Record Item; PrinterId: Code[50]; Copies: Integer)
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if Printer.Get(PrinterId) then
            if Printer."Format" = Printer."Format"::PDF then begin
                PrintBarcodeDocument(PrinterId, Item."No.", Copies, Item."No.", 'URUN ETIKETI', Item.Description + ' | ' + Item."Base Unit of Measure");
                exit;
            end;
        EnqueueZpl(Item."No.", BuildItemZpl(Item), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Item, 'Item');
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): tek ürün etiketi terminalde seçilen ürün tasarımıyla.
    /// Boş LayoutCode = PrintItemLabel (aktif tasarım, yoksa sabit tasarım).
    /// </summary>
    procedure PrintItemLabelWithLayout(var Item: Record Item; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20])
    begin
        if LayoutCode = '' then begin
            PrintItemLabel(Item, PrinterId, Copies);
            exit;
        end;
        CheckZplLayout(LayoutCode, Enum::"DOPSWHS Label Kind"::Item, PrinterId);
        EnqueueZpl(Item."No.", BuildItemZplWithLayout(Item, LayoutCode), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Item, 'Item');
    end;

    /// <summary>
    /// Kitoko (19 Eki 2026): DKÇ/EMU toplu ürün etiketi (9 Eki 2026): item labels for many items at once (BC Item List
    /// selection). ZPL labels are sent in jobs of LabelsPerJob labels so 2,000
    /// items become ~40 queue jobs instead of 2,000. Returns the labels sent.
    /// </summary>
    procedure PrintItemLabels(var Item: Record Item; PrinterId: Code[50]; Copies: Integer): Integer
    begin
        exit(PrintItemLabelsWithLayout(Item, PrinterId, Copies, ''));
    end;

    /// <summary>Prints item labels with the requested saved ITEM layout; blank uses the active layout.</summary>
    procedure PrintItemLabelsWithLayout(var Item: Record Item; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        FirstItemNo: Code[20];
        InJob: Integer;
        Sent: Integer;
    begin
        if not Item.FindSet() then
            exit(0);
        if Printer.Get(PrinterId) and (Printer."Format" = Printer."Format"::PDF) then begin
            if LayoutCode <> '' then
                Error('Özel ürün etiketi tasarımları yalnızca ZPL etiket yazıcılarında kullanılabilir.');
            repeat
                PrintItemLabel(Item, PrinterId, Copies);
                Sent += 1;
            until Item.Next() = 0;
            exit(Sent);
        end;
        repeat
            if InJob = 0 then
                FirstItemNo := Item."No.";
            Zpl += BuildItemZplWithLayout(Item, LayoutCode);
            InJob += 1;
            Sent += 1;
            if InJob = LabelsPerJob() then begin
                EnqueueZpl(FirstItemNo, Zpl, PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Item, 'Item');
                Zpl := '';
                InJob := 0;
            end;
        until Item.Next() = 0;
        if InJob > 0 then
            EnqueueZpl(FirstItemNo, Zpl, PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Item, 'Item');
        exit(Sent);
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): item label ZPL of the requested ITEM layout; blank =
    /// BuildItemZpl (active layout, else built-in). A missing layout or another
    /// kind is an error.
    /// </summary>
    procedure BuildItemZplWithLayout(var Item: Record Item; LayoutCode: Code[20]): Text
    var
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
    begin
        if LayoutCode = '' then
            exit(BuildItemZpl(Item));
        LayoutEngine.CheckLayoutKind(LayoutCode, Enum::"DOPSWHS Label Kind"::Item);
        LayoutFields.ItemValues(Item, LayoutValues);
        exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
    end;

    /// <summary>Kitoko (21 Eki 2026): bin label ZPL of the requested BIN layout; blank = BuildBinZpl.</summary>
    procedure BuildBinZplWithLayout(var Bin: Record Bin; LayoutCode: Code[20]): Text
    var
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
    begin
        if LayoutCode = '' then
            exit(BuildBinZpl(Bin));
        LayoutEngine.CheckLayoutKind(LayoutCode, Enum::"DOPSWHS Label Kind"::Bin);
        LayoutFields.BinValues(Bin, LayoutValues);
        exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
    end;

    /// <summary>Kitoko (21 Eki 2026): zone label ZPL of the requested ZONE layout; blank = BuildZoneZpl.</summary>
    procedure BuildZoneZplWithLayout(var Zone: Record Zone; LayoutCode: Code[20]): Text
    var
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
    begin
        if LayoutCode = '' then
            exit(BuildZoneZpl(Zone));
        LayoutEngine.CheckLayoutKind(LayoutCode, Enum::"DOPSWHS Label Kind"::Zone);
        LayoutFields.ZoneValues(Zone, LayoutValues);
        exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): a chosen layout is ZPL; a PDF document printer would
    /// silently print the generic barcode page instead, so it is refused.
    /// </summary>
    local procedure CheckZplLayout(LayoutCode: Code[20]; Kind: Enum "DOPSWHS Label Kind"; PrinterId: Code[50])
    var
        Printer: Record "DOPSWHS Printer";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
    begin
        LayoutEngine.CheckLayoutKind(LayoutCode, Kind);
        if Printer.Get(PrinterId) and (Printer."Format" = Printer."Format"::PDF) then
            Error('%1 bir PDF yazıcıdır; seçilen etiket tasarımı yalnızca ZPL etiket yazıcısında basılabilir.', PrinterId);
        CheckPrinterResolution(PrinterId, LayoutCode);
    end;

    /// <summary>Kitoko (23 Eki 2026): CheckLayoutDpi for a saved layout (its effective dpi).</summary>
    local procedure CheckPrinterResolution(PrinterId: Code[50]; LayoutCode: Code[20])
    var
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        WidthMm: Decimal;
        HeightMm: Decimal;
        Dpi: Integer;
    begin
        if PrinterId = '' then
            exit;
        LayoutEngine.LayoutSize(LayoutCode, WidthMm, HeightMm, Dpi);
        CheckLayoutDpi(PrinterId, Dpi);
    end;

    /// <summary>
    /// Kitoko (23 Eki 2026): ZPL coordinates are printer dots, so a layout must use the
    /// printer's resolution: a 300 dpi layout on a 203 dpi printer prints 1.5 times too
    /// large and runs off the label. Only checked when the printer's "Resolution (dpi)"
    /// is filled in (0 = unknown, nothing to compare).
    /// </summary>
    procedure CheckLayoutDpi(PrinterId: Code[50]; LayoutDpi: Integer)
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if LayoutDpi <= 0 then
            LayoutDpi := 203;
        if not Printer.Get(PrinterId) then
            exit;
        if Printer."Resolution (dpi)" <= 0 then
            exit;
        if Printer."Resolution (dpi)" <> LayoutDpi then
            Error('%1 yazıcısı %2 dpi, etiket tasarımı %3 dpi. Tasarımcıda çözünürlüğü %2 dpi yapın; aksi halde etiket yanlış ölçüde basılır ve sığmaz.', Printer."Code", Printer."Resolution (dpi)", LayoutDpi);
    end;

    /// <summary>
    /// Kitoko (22 Eki 2026): one lot label per distinct item + variant + lot on the
    /// LP (quantity = that lot's total on the LP). LayoutCode blank = the active
    /// lot layout, else the default "LOT" layout (created when missing). ZPL label
    /// printers only. Returns the number of distinct lots (0 = no lot lines, nothing sent).
    /// </summary>
    procedure PrintLotLabels(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        LotCount: Integer;
    begin
        if Printer.Get(PrinterId) and (Printer."Format" = Printer."Format"::PDF) then
            Error('%1 bir PDF yazıcıdır; lot etiketi yalnızca ZPL etiket yazıcısında basılabilir.', PrinterId);
        Zpl := BuildLotZpl(LP, LayoutCode, LotCount);
        if LotCount = 0 then
            exit(0);
        EnqueueZpl(LP."No.", Zpl, PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::LpLabel, 'Lot');
        exit(LotCount);
    end;

    /// <summary>Lot label ZPL of all lots on the LP (one ^XA..^XZ per lot); LotCount = labels.</summary>
    procedure BuildLotZpl(var LP: Record "DOPSWHS LP Header"; LayoutCode: Code[20]; var LotCount: Integer): Text
    var
        LPLine: Record "DOPSWHS LP Line";
        GroupLine: Record "DOPSWHS LP Line";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
        Done: List of [Text];
        GroupKey: Text;
        SourceDocument: Text;
        ResolvedCode: Code[20];
        Quantity: Decimal;
        Expiration: Date;
        Zpl: Text;
    begin
        LotCount := 0;
        if not LayoutEngine.ResolveLayout(Enum::"DOPSWHS Label Kind"::Lot, LayoutCode, ResolvedCode) then begin
            LayoutEngine.EnsureLotLayout();
            ResolvedCode := LayoutEngine.DefaultCode(Enum::"DOPSWHS Label Kind"::Lot);
            LayoutEngine.CheckLayoutKind(ResolvedCode, Enum::"DOPSWHS Label Kind"::Lot);
        end;
        CheckZplLayout(ResolvedCode, Enum::"DOPSWHS Label Kind"::Lot, '');
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetFilter("Item No.", '<>%1', '');
        LPLine.SetFilter("Lot No.", '<>%1', '');
        if not LPLine.FindSet() then
            exit('');
        repeat
            GroupKey := LPLine."Item No." + '|' + LPLine."Variant Code" + '|' + LPLine."Lot No.";
            if not Done.Contains(GroupKey) then begin
                Done.Add(GroupKey);
                Quantity := 0;
                Expiration := 0D;
                GroupLine.SetRange("LP No.", LP."No.");
                GroupLine.SetRange("Item No.", LPLine."Item No.");
                GroupLine.SetRange("Variant Code", LPLine."Variant Code");
                GroupLine.SetRange("Lot No.", LPLine."Lot No.");
                GroupLine.SetRange("Unit of Measure", LPLine."Unit of Measure");
                if GroupLine.FindSet() then
                    repeat
                        Quantity += GroupLine.Quantity;
                        if (GroupLine."Expiration Date" <> 0D) and ((Expiration = 0D) or (GroupLine."Expiration Date" < Expiration)) then
                            Expiration := GroupLine."Expiration Date";
                    until GroupLine.Next() = 0;
                SourceDocument := '';
                if LPLine."Source Document No." <> '' then
                    SourceDocument := LayoutFields.DocumentText(LPLine."Source Document Type", LPLine."Source Document No.")
                else
                    if LP."Pending Receipt No." <> '' then
                        SourceDocument := LayoutFields.DocumentText(Enum::"DOPSWHS Assigned Doc Type"::WhseReceipt, LP."Pending Receipt No.");
                LayoutFields.LotValues(LPLine."Item No.", LPLine."Variant Code", LPLine."Lot No.", Expiration, Quantity,
                    LPLine."Unit of Measure", SourceDocument, LP."No.", LayoutValues);
                Zpl += LayoutEngine.BuildZpl(ResolvedCode, LayoutValues, 1);
                LotCount += 1;
            end;
        until LPLine.Next() = 0;
        exit(Zpl);
    end;

    procedure LabelsPerJob(): Integer
    begin
        exit(50);
    end;

    // Element 4 (3 Ara 2026, DKC'den uyarlandı): terminalin Üretim Çıktısı ekranından basılan
    // ürün etiketi. Satırlar terminalden gelir (ürün, lot, miktar metni, emir no, tarih, adet).
    // Element 4'ün etiket tuvaliyle çizilir; etiket Türkçedir (DKC'deki İngilizce düzen alınmadı).
    procedure PrintProductionItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        SourceDoc: Code[50];
        Count: Integer;
    begin
        if StrLen(PrinterId) <= MaxStrLen(Printer.Code) then
            if Printer.Get(PrinterId) then
                if Printer.Format <> Printer.Format::ZPL then
                    Error('Üretim etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildProductionItemLabels(RowsJson, Count, SourceDoc);
        EnqueueZpl(SourceDoc, Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Production item labels');
        exit(Count);
    end;

    procedure BuildProductionItemLabels(RowsJson: Text; var Count: Integer; var SourceDoc: Code[50]): Text
    var
        Item: Record Item;
        Rows: JsonArray;
        Token: JsonToken;
        Row: JsonObject;
        ItemNo: Text;
        LotNo: Text;
        QtyText: Text;
        OrderNo: Text;
        DateText: Text;
        Copies: Integer;
        RowNo: Integer;
        i: Integer;
        Label: Text;
        Zpl: Text;
    begin
        Count := 0;
        SourceDoc := 'ÜRETİM';
        if not Rows.ReadFrom(RowsJson) then
            Error('Etiket satırları okunamadı.');
        if Rows.Count() = 0 then
            Error('Yazdırılacak etiket yok.');
        foreach Token in Rows do begin
            RowNo += 1;
            if not Token.IsObject() then
                Error('Etiket satırı %1 geçersiz.', RowNo);
            Row := Token.AsObject();
            ItemNo := ProductionRowText(Row, 'itemNo', 20, RowNo, true);
            if not Item.Get(ItemNo) then
                Error('Etiket satırı %1: %2 ürünü bulunamadı.', RowNo, ItemNo);
            LotNo := ProductionRowText(Row, 'lotNo', 50, RowNo, false);
            QtyText := ProductionRowText(Row, 'quantityText', 30, RowNo, true);
            OrderNo := ProductionRowText(Row, 'receiptNo', 20, RowNo, false);
            DateText := ProductionRowText(Row, 'dateText', 20, RowNo, false);
            Copies := ProductionRowInteger(Row, 'copies', RowNo);
            if (Copies < 1) or (Copies > LabelsPerJob()) then
                Error('Etiket satırı %1: adet 1 ile %2 arasında olmalı.', RowNo, LabelsPerJob());
            if Count + Copies > LabelsPerJob() then
                Error('Tek seferde en fazla %1 etiket gönderilebilir.', LabelsPerJob());
            if (RowNo = 1) and (OrderNo <> '') then
                SourceDoc := CopyStr(OrderNo, 1, MaxStrLen(SourceDoc));
            Label := BuildProductionItemZpl(Item, LotNo, QtyText, OrderNo, DateText);
            for i := 1 to Copies do
                Zpl += Label;
            Count += Copies;
        end;
        exit(Zpl);
    end;

    local procedure BuildProductionItemZpl(var Item: Record Item; LotNo: Text; QtyText: Text; OrderNo: Text; DateText: Text): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Line: Text;
        QrData: Text;
        BarData: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        NoWidth: Integer;
    begin
        Canvas.Init();
        // Lotlu etiketin QR'ı lotu da taşır: terminal okutunca ürün ve lot birlikte dolar.
        QrData := Item."No.";
        if LotNo <> '' then
            QrData := 'MADDE KODU=' + Item."No." + '; LOT NO=' + LotNo;
        Zpl := Canvas.Frame('ÜRETİM', DateText, QrData, '', X, ColumnWidth, Y);
        NoFont := Canvas.FitFontMeasured(Item."No.", ColumnWidth, Canvas.ItemNoFont(), Canvas.SmallFont());
        NoWidth := Canvas.FitFontMeasured(Item."No.", ColumnWidth, NoFont, 10);
        Zpl += Canvas.WriteSized(X, Y, NoFont, NoWidth, ColumnWidth, Item."No.");
        Y += NoFont + 6;
        Canvas.WrapText(Item.Description, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont()), 1, Lines);
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, Line);
            Y += Canvas.NormalFont() + 6;
        end;
        if LotNo <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr('LOT: ' + LotNo, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
            Y += Canvas.NormalFont() + 6;
        end;
        Zpl += Canvas.Write(X, Y, Canvas.QtyFont(), ColumnWidth, CopyStr(QtyText, 1, Canvas.MaxChars(ColumnWidth, Canvas.QtyFont())));
        Y += Canvas.QtyFont() + 6;
        if OrderNo <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr('EMİR: ' + OrderNo, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
            Y += Canvas.SmallFont() + 6;
        end;
        BarData := LotNo;
        if BarData = '' then
            BarData := Item."No.";
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, true), BarData, ColumnWidth, true);
        exit(Zpl + Canvas.Finish());
    end;

    // Element 4 (11 Ara 2026, DKC'den uyarlandı): terminalde mal kabul kaydından sonra basılan
    // ürün etiketi. Satırlar terminalden gelir (ürün, lot, tedarikçi lotu, miktar metni, mal
    // kabul no, tarih, adet). Üretim etiketiyle aynı tuval; başlık MAL KABUL, etiket Türkçedir.
    // QR = ürün no (lot varsa ürün + lot), Code128 = lot no (lot yoksa ürün no).
    procedure PrintReceiptItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        SourceDoc: Code[50];
        Count: Integer;
    begin
        if StrLen(PrinterId) <= MaxStrLen(Printer.Code) then
            if Printer.Get(PrinterId) then
                if Printer.Format <> Printer.Format::ZPL then
                    Error('Mal kabul etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildReceiptItemLabels(RowsJson, Count, SourceDoc);
        EnqueueZpl(SourceDoc, Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Receipt item labels');
        exit(Count);
    end;

    procedure BuildReceiptItemLabels(RowsJson: Text; var Count: Integer; var SourceDoc: Code[50]): Text
    var
        Item: Record Item;
        Rows: JsonArray;
        Token: JsonToken;
        Row: JsonObject;
        ItemNo: Text;
        LotNo: Text;
        SupplierLotNo: Text;
        QtyText: Text;
        ReceiptNo: Text;
        DateText: Text;
        Copies: Integer;
        RowNo: Integer;
        i: Integer;
        Label: Text;
        Zpl: Text;
    begin
        Count := 0;
        SourceDoc := 'MAL KABUL';
        if not Rows.ReadFrom(RowsJson) then
            Error('Etiket satırları okunamadı.');
        if Rows.Count() = 0 then
            Error('Yazdırılacak etiket yok.');
        foreach Token in Rows do begin
            RowNo += 1;
            if not Token.IsObject() then
                Error('Etiket satırı %1 geçersiz.', RowNo);
            Row := Token.AsObject();
            ItemNo := ProductionRowText(Row, 'itemNo', 20, RowNo, true);
            if not Item.Get(ItemNo) then
                Error('Etiket satırı %1: %2 ürünü bulunamadı.', RowNo, ItemNo);
            LotNo := ProductionRowText(Row, 'lotNo', 50, RowNo, false);
            SupplierLotNo := ProductionRowText(Row, 'supplierLotNo', 50, RowNo, false);
            QtyText := ProductionRowText(Row, 'quantityText', 30, RowNo, true);
            ReceiptNo := ProductionRowText(Row, 'receiptNo', 20, RowNo, false);
            DateText := ProductionRowText(Row, 'dateText', 20, RowNo, false);
            Copies := ProductionRowInteger(Row, 'copies', RowNo);
            if (Copies < 1) or (Copies > LabelsPerJob()) then
                Error('Etiket satırı %1: adet 1 ile %2 arasında olmalı.', RowNo, LabelsPerJob());
            if Count + Copies > LabelsPerJob() then
                Error('Tek seferde en fazla %1 etiket gönderilebilir.', LabelsPerJob());
            if (RowNo = 1) and (ReceiptNo <> '') then
                SourceDoc := CopyStr(ReceiptNo, 1, MaxStrLen(SourceDoc));
            Label := BuildReceiptItemZpl(Item, LotNo, SupplierLotNo, QtyText, ReceiptNo, DateText);
            for i := 1 to Copies do
                Zpl += Label;
            Count += Copies;
        end;
        exit(Zpl);
    end;

    local procedure BuildReceiptItemZpl(var Item: Record Item; LotNo: Text; SupplierLotNo: Text; QtyText: Text; ReceiptNo: Text; DateText: Text): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Line: Text;
        QrData: Text;
        BarData: Text;
        Info: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        NoWidth: Integer;
    begin
        Canvas.Init();
        // Lotlu etiketin QR'ı lotu da taşır: terminal okutunca ürün ve lot birlikte dolar.
        QrData := Item."No.";
        if LotNo <> '' then
            QrData := 'MADDE KODU=' + Item."No." + '; LOT NO=' + LotNo;
        Zpl := Canvas.Frame('MAL KABUL', DateText, QrData, '', X, ColumnWidth, Y);
        NoFont := Canvas.FitFontMeasured(Item."No.", ColumnWidth, Canvas.ItemNoFont(), Canvas.SmallFont());
        NoWidth := Canvas.FitFontMeasured(Item."No.", ColumnWidth, NoFont, 10);
        Zpl += Canvas.WriteSized(X, Y, NoFont, NoWidth, ColumnWidth, Item."No.");
        Y += NoFont + 6;
        Canvas.WrapText(Item.Description, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont()), 1, Lines);
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, Line);
            Y += Canvas.NormalFont() + 6;
        end;
        if LotNo <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr('LOT: ' + LotNo, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
            Y += Canvas.NormalFont() + 6;
        end;
        Zpl += Canvas.Write(X, Y, Canvas.QtyFont(), ColumnWidth, CopyStr(QtyText, 1, Canvas.MaxChars(ColumnWidth, Canvas.QtyFont())));
        Y += Canvas.QtyFont() + 6;
        if ReceiptNo <> '' then
            Info := 'BELGE: ' + ReceiptNo;
        if SupplierLotNo <> '' then begin
            if Info <> '' then
                Info += '  ';
            Info += 'TED. LOT: ' + SupplierLotNo;
        end;
        if Info <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(Info, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
            Y += Canvas.SmallFont() + 6;
        end;
        BarData := LotNo;
        if BarData = '' then
            BarData := Item."No.";
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, true), BarData, ColumnWidth, true);
        exit(Zpl + Canvas.Finish());
    end;

    local procedure ProductionRowText(Row: JsonObject; Name: Text; MaxLength: Integer; RowNo: Integer; Required: Boolean): Text
    var
        Value: JsonToken;
        Result: Text;
    begin
        if Row.Get(Name, Value) then
            if Value.IsValue() then
                if not Value.AsValue().IsNull() then
                    Result := DelChr(Value.AsValue().AsText(), '<>', ' ');
        if Required and (Result = '') then
            Error('Etiket satırı %1: %2 eksik.', RowNo, Name);
        if StrLen(Result) > MaxLength then
            Error('Etiket satırı %1: %2 en fazla %3 karakter olabilir.', RowNo, Name, MaxLength);
        exit(Result);
    end;

    local procedure ProductionRowInteger(Row: JsonObject; Name: Text; RowNo: Integer): Integer
    var
        Value: JsonToken;
    begin
        if not Row.Get(Name, Value) then
            Error('Etiket satırı %1: %2 eksik.', RowNo, Name);
        if not Value.IsValue() then
            Error('Etiket satırı %1: %2 geçersiz.', RowNo, Name);
        exit(Value.AsValue().AsInteger());
    end;

    /// <summary>
    /// Prints the material-identification label(s) (MTE) of one LP. The printer
    /// decides the format: a ZPL label printer (the field's 4 x 2 inch stock)
    /// gets one ZPL MTE per item group, exactly as before 1.14.1.37; a PDF
    /// document printer gets the approved 10 x 8 cm RDLC report through the
    /// Windows driver route. A missing document printer therefore never blocks
    /// the label printer that the terminals already use.
    /// </summary>
    procedure PrintPalletItemLabels(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer)
    begin
        PrintPalletItemLabelsWithOptions(LP, PrinterId, Copies, '');
    end;

    /// <summary>
    /// OptionsJson (terminal "MTE Yazdır" ekranı): inspectorEmployeeNo,
    /// supplierLotNo, qcEmployeeNo, qcApprovalDate (yyyy-MM-dd), documentNo,
    /// revisionNo, revisionDate (yyyy-MM-dd), operatorDisplayName. The ZPL
    /// and PDF routes both receive the same operator identity.
    /// </summary>
    procedure PrintPalletItemLabelsWithOptions(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer; OptionsJson: Text)
    var
        TargetPrinter: Code[50];
    begin
        TargetPrinter := ResolvePalletItemLabelPrinter(PrinterId);
        if PrinterIsPdf(TargetPrinter) then
            PrintPalletItemReport(LP, TargetPrinter, Copies, OptionsJson)
        else
            PrintPalletItemZplLabels(LP, TargetPrinter, Copies, OptionsJson);
    end;

    /// <summary>
    /// Explicit printer wins. Without one, the device's label mapping is tried
    /// first, then its document mapping. Empty lets the ZPL route raise its
    /// own "no label printer mapped" error, which the terminal explains.
    /// </summary>
    local procedure ResolvePalletItemLabelPrinter(PrinterId: Code[50]): Code[50]
    var
        Setup: Record "DOPSWHS Setup";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        ResolvedCode: Code[20];
        EffectiveCopies: Integer;
    begin
        if PrinterId <> '' then
            exit(PrinterId);
        PrintEnvironment.SyncCompany();
        if not Setup.Get('') then
            exit('');
        if not (Setup."Print Channel" in [Setup."Print Channel"::SelfHosted, Setup."Print Channel"::AzureDirect]) then
            exit('');
        if SelfHosted.ResolvePrinterAndCopies(CopyStr(UserId(), 1, 50), Enum::"DOPSWHS IWX Report Usage"::LpLabel, 0, ResolvedCode, EffectiveCopies) then
            exit(ResolvedCode);
        if SelfHosted.ResolvePrinterAndCopies(CopyStr(UserId(), 1, 50), Enum::"DOPSWHS IWX Report Usage"::Receipt, 0, ResolvedCode, EffectiveCopies) then
            exit(ResolvedCode);
        exit('');
    end;

    local procedure PrinterIsPdf(PrinterId: Code[50]): Boolean
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if (PrinterId = '') or (StrLen(PrinterId) > MaxStrLen(Printer.Code)) then
            exit(false);
        if not Printer.Get(CopyStr(PrinterId, 1, MaxStrLen(Printer.Code))) then
            exit(false);
        exit(Printer."Format" = Printer."Format"::PDF);
    end;

    /// <summary>
    /// The approved 10 x 8 cm MTE RDLC (one page per LP) as a PDF document.
    /// </summary>
    local procedure PrintPalletItemReport(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer; OptionsJson: Text)
    var
        ReportLP: Record "DOPSWHS LP Header";
        SourceRecord: RecordRef;
        CustomerReportId: Integer;
    begin
        // The terminal LP label uses its own report. The customer's 60150
        // report and its selected BC layout remain reserved for BC users.
        if ResolveCustomerMteReport(CustomerReportId) then begin
            if not CollectLpSourceEntries(LP, SourceRecord) then
                Error(MteNoSourceEntryErr, LP."No.");
            PrintReportWithParameters(
                LP."No.",
                CustomerReportId,
                BuildMteParameters(CustomerReportId, LP, OptionsJson),
                PrinterId,
                Copies,
                Enum::"DOPSWHS IWX Report Usage"::Receipt,
                SourceRecord);
            exit;
        end;
        ReportLP := LP;
        ReportLP.SetRecFilter();
        SourceRecord.GetTable(ReportLP);
        PrintReportWithParameters(
            LP."No.",
            Report::"DOPSWHS MTE LP Report",
            '<ReportParameters id="' + Format(Report::"DOPSWHS MTE LP Report") + '"><Options>' +
                XmlField('InspectorName', ResolveMteInspectorName(OptionsJson)) +
                '</Options><DataItems></DataItems></ReportParameters>',
            PrinterId,
            Copies,
            Enum::"DOPSWHS IWX Report Usage"::Receipt,
            SourceRecord);
    end;

    local procedure ResolveCustomerMteReport(var ReportId: Integer): Boolean
    var
        Setup: Record "DOPSWHS Setup";
        AllObjWithCaption: Record AllObjWithCaption;
    begin
        Clear(ReportId);
        PrintEnvironment.SyncCompany();
        if not Setup.Get('') then
            exit(false);
        if Setup."MTE Report ID" = 0 then
            exit(false);
        if Setup."MTE Report ID" = 60150 then begin
            if not AllObjWithCaption.Get(AllObjWithCaption."Object Type"::Report, 60298) then
                Error('Terminal LP etiketi için BadeProduction 60298 raporu bulunamadı. Önce güncel BadeProduction paketini yükleyin. 60150 eski BC etiketine dokunulmadı.');
            ReportId := 60298;
            exit(true);
        end;
        if not AllObjWithCaption.Get(AllObjWithCaption."Object Type"::Report, Setup."MTE Report ID") then
            exit(false);
        ReportId := Setup."MTE Report ID";
        exit(true);
    end;

    /// <summary>
    /// The item ledger entries the pallet was received on: the LP lines' source
    /// entries, else the entries stamped with this LP number.
    /// </summary>
    local procedure CollectLpSourceEntries(var LP: Record "DOPSWHS LP Header"; var SourceRecord: RecordRef): Boolean
    var
        LPLine: Record "DOPSWHS LP Line";
        ItemLedgerEntry: Record "Item Ledger Entry";
        EntryNos: List of [Integer];
        EntryNo: Integer;
        FilterText: Text;
    begin
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetFilter("Source Item Ledger Entry No.", '<>0');
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                if not EntryNos.Contains(LPLine."Source Item Ledger Entry No.") then
                    EntryNos.Add(LPLine."Source Item Ledger Entry No.");
            until LPLine.Next() = 0;
        if EntryNos.Count() = 0 then begin
            ItemLedgerEntry.SetRange("DOPSWHS LP No.", LP."No.");
            if ItemLedgerEntry.FindSet() then
                repeat
                    EntryNos.Add(ItemLedgerEntry."Entry No.");
                until ItemLedgerEntry.Next() = 0;
        end;
        if EntryNos.Count() = 0 then
            exit(false);
        foreach EntryNo in EntryNos do begin
            if FilterText <> '' then
                FilterText += '|';
            FilterText += Format(EntryNo);
        end;
        ItemLedgerEntry.Reset();
        ItemLedgerEntry.SetFilter("Entry No.", FilterText);
        SourceRecord.GetTable(ItemLedgerEntry);
        exit(true);
    end;

    /// <summary>
    /// Request-page values for the customer report as BC's ReportParameters
    /// XML. Control names follow BadeProduction report 60150; dates use the XML
    /// (yyyy-MM-dd) format the request page stores.
    /// </summary>
    local procedure BuildMteParameters(ReportId: Integer; var LP: Record "DOPSWHS LP Header"; OptionsJson: Text): Text
    var
        Options: JsonObject;
        Xml: Text;
    begin
        if (OptionsJson <> '') and not Options.ReadFrom(OptionsJson) then
            Error(MteOptionsInvalidErr);
        Xml := '<?xml version="1.0" standalone="yes"?>' +
            '<ReportParameters id="' + Format(ReportId) + '"><Options>' +
            XmlField('LpNoFilterReq', LP."No.") +
            XmlField('InspectorEmployeeNo', ResolveMteInspectorEmployeeNo(OptionsJson)) +
            XmlField('TedarikciLotu', JsonText(Options, 'supplierLotNo')) +
            XmlField('QualityControlEmployeeNo', JsonText(Options, 'qcEmployeeNo')) +
            XmlField('QualityControlApprovalDate', JsonDateText(Options, 'qcApprovalDate')) +
            XmlField('DokumanNoReq', JsonText(Options, 'documentNo')) +
            XmlField('RevizyonNo', JsonText(Options, 'revisionNo')) +
            XmlField('RevizyonTarihi', JsonDateText(Options, 'revisionDate')) +
            '</Options><DataItems></DataItems></ReportParameters>';
        exit(Xml);
    end;

    // PDF report 60150 accepts an Employee No., never a literal operator name.
    // A missing/ambiguous mapping must not silently print the BC service account.
    procedure ResolveMteInspectorEmployeeNo(OptionsJson: Text): Text
    var
        Options: JsonObject;
        Employee: Record Employee;
        OperatorName: Text;
        NameText: Text;
        MatchNo: Code[20];
    begin
        if (OptionsJson <> '') and not Options.ReadFrom(OptionsJson) then
            Error(MteOptionsInvalidErr);
        if JsonText(Options, 'inspectorEmployeeNo') <> '' then
            exit(JsonText(Options, 'inspectorEmployeeNo'));
        OperatorName := JsonText(Options, 'operatorDisplayName').Trim();
        if OperatorName = '' then
            exit('');
        Employee.SetRange(Status, Employee.Status::Active);
        if Employee.FindSet() then
            repeat
                NameText := (Employee."First Name" + ' ' + Employee."Last Name").Trim();
                if NameText = '' then
                    NameText := Employee."Search Name";
                if UpperCase(NameText) = UpperCase(OperatorName) then begin
                    if MatchNo <> '' then
                        Error('PDF MTE için %1 adına birden fazla çalışan bulundu. MTE Yazdır ekranında Giriş Yapan seçin.', OperatorName);
                    MatchNo := Employee."No.";
                end;
            until Employee.Next() = 0;
        if MatchNo = '' then
            Error('PDF MTE için %1 adına çalışan bulunamadı. MTE Yazdır ekranında Giriş Yapan seçin.', OperatorName);
        exit(MatchNo);
    end;

    procedure ResolveMteInspectorName(OptionsJson: Text): Text
    var
        Options: JsonObject;
        Employee: Record Employee;
        Inspector: Text;
        NameText: Text;
    begin
        if (OptionsJson <> '') and not Options.ReadFrom(OptionsJson) then
            Error(MteOptionsInvalidErr);
        Inspector := JsonText(Options, 'inspectorEmployeeNo');
        if Inspector = '' then
            exit(JsonText(Options, 'operatorDisplayName'));
        if StrLen(Inspector) <= MaxStrLen(Employee."No.") then
            if Employee.Get(CopyStr(Inspector, 1, MaxStrLen(Employee."No."))) then begin
                NameText := (Employee."First Name" + ' ' + Employee."Last Name").Trim();
                if NameText = '' then
                    NameText := Employee."Search Name";
                if NameText <> '' then
                    exit(NameText);
            end;
        exit(Inspector);
    end;

    local procedure XmlField(Name: Text; Value: Text): Text
    begin
        if Value = '' then
            exit('');
        exit('<Field name="' + Name + '">' + XmlEscape(Value) + '</Field>');
    end;

    local procedure XmlEscape(Value: Text): Text
    begin
        Value := Value.Replace('&', '&amp;');
        Value := Value.Replace('<', '&lt;');
        Value := Value.Replace('>', '&gt;');
        Value := Value.Replace('"', '&quot;');
        exit(Value);
    end;

    local procedure JsonText(var Options: JsonObject; KeyName: Text): Text
    var
        Token: JsonToken;
    begin
        if not Options.Get(KeyName, Token) then
            exit('');
        if Token.AsValue().IsNull() then
            exit('');
        exit(Token.AsValue().AsText().Trim());
    end;

    /// <summary>Accepts yyyy-MM-dd or dd.MM.yyyy from the terminal; emits the XML date.</summary>
    local procedure JsonDateText(var Options: JsonObject; KeyName: Text): Text
    var
        Value: Text;
        DateValue: Date;
    begin
        Value := JsonText(Options, KeyName);
        if Value = '' then
            exit('');
        if Evaluate(DateValue, Value, 9) then
            exit(Format(DateValue, 0, 9));
        if Evaluate(DateValue, Value) then
            exit(Format(DateValue, 0, 9));
        Error(MteDateInvalidErr, Value);
    end;

    /// <summary>
    /// One ZPL material-identification label for every item group on the LP.
    /// This is the label the BADE terminals print on their ZPL label printer.
    /// </summary>
    local procedure PrintPalletItemZplLabels(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer; OptionsJson: Text)
    var
        LPLine: Record "DOPSWHS LP Line";
        LabelLine: Record "DOPSWHS LP Line";
        PrintedGroups: Dictionary of [Text, Boolean];
        GroupKey: Text;
    begin
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetFilter("Item No.", '<>%1', '');
        LPLine.SetFilter(Quantity, '>0');
        if LPLine.FindSet() then
            repeat
                GroupKey := PalletItemGroupKey(LPLine);
                if not PrintedGroups.ContainsKey(GroupKey) then begin
                    PrintedGroups.Add(GroupKey, true);
                    LabelLine := LPLine;
                    LabelLine.Quantity := PalletItemGroupQuantity(LPLine);
                    EnqueueZpl(
                        LP."No.",
                        BuildPalletItemZplWithOptions(LP, LabelLine, OptionsJson),
                        PrinterId,
                        Copies,
                        Enum::"DOPSWHS IWX Report Usage"::LpLabel,
                        'LP material identification');
                end;
            until LPLine.Next() = 0;
    end;

    local procedure PalletItemGroupKey(LPLine: Record "DOPSWHS LP Line"): Text
    begin
        exit(
            LPLine."Item No." + '|' + LPLine."Variant Code" + '|' + LPLine."Unit of Measure" + '|' +
            LPLine."Lot No." + '|' + LPLine."Serial No." + '|' + Format(LPLine."Source Document Type") + '|' +
            LPLine."Source Document No." + '|' + Format(LPLine."Source Document Line No."));
    end;

    local procedure PalletItemGroupQuantity(LPLine: Record "DOPSWHS LP Line"): Decimal
    var
        GroupLine: Record "DOPSWHS LP Line";
        GroupQuantity: Decimal;
    begin
        GroupLine.SetRange("LP No.", LPLine."LP No.");
        GroupLine.SetRange("Item No.", LPLine."Item No.");
        GroupLine.SetRange("Variant Code", LPLine."Variant Code");
        GroupLine.SetRange("Unit of Measure", LPLine."Unit of Measure");
        GroupLine.SetRange("Lot No.", LPLine."Lot No.");
        GroupLine.SetRange("Serial No.", LPLine."Serial No.");
        GroupLine.SetRange("Source Document Type", LPLine."Source Document Type");
        GroupLine.SetRange("Source Document No.", LPLine."Source Document No.");
        GroupLine.SetRange("Source Document Line No.", LPLine."Source Document Line No.");
        GroupLine.SetFilter(Quantity, '>0');
        if GroupLine.FindSet() then
            repeat
                GroupQuantity += GroupLine.Quantity;
            until GroupLine.Next() = 0;
        exit(GroupQuantity);
    end;

    /// <summary>
    /// BADE MTE as ZPL: the customer's report layout on the 10 x 8 cm Zebra
    /// stock (codeunit "DOPSWHS MTE Zpl Builder"). Kept for callers and tests.
    /// </summary>
    procedure BuildPalletItemZpl(var LP: Record "DOPSWHS LP Header"; var LPLine: Record "DOPSWHS LP Line"): Text
    begin
        exit(BuildPalletItemZplWithOptions(LP, LPLine, ''));
    end;

    procedure BuildPalletItemZplWithOptions(var LP: Record "DOPSWHS LP Header"; var LPLine: Record "DOPSWHS LP Line"; OptionsJson: Text): Text
    var
        Builder: Codeunit "DOPSWHS MTE Zpl Builder";
    begin
        exit(Builder.Build(LP, LPLine, OptionsJson));
    end;

    procedure PrintBinLabel(var Bin: Record Bin; PrinterId: Code[50]; Copies: Integer)
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if Printer.Get(PrinterId) then
            if Printer."Format" = Printer."Format"::PDF then begin
                PrintBarcodeDocument(PrinterId, Bin."Code", Copies, Bin."Code", 'RAF ETIKETI', Bin."Location Code" + ' | ' + Bin.Description);
                exit;
            end;
        EnqueueZpl(Bin."Code", BuildBinZpl(Bin), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Bin, 'Bin');
    end;

    /// <summary>Kitoko (21 Eki 2026): bin label with the layout chosen on the terminal; blank = PrintBinLabel.</summary>
    procedure PrintBinLabelWithLayout(var Bin: Record Bin; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20])
    begin
        if LayoutCode = '' then begin
            PrintBinLabel(Bin, PrinterId, Copies);
            exit;
        end;
        CheckZplLayout(LayoutCode, Enum::"DOPSWHS Label Kind"::Bin, PrinterId);
        EnqueueZpl(Bin."Code", BuildBinZplWithLayout(Bin, LayoutCode), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Bin, 'Bin');
    end;

    /// <summary>
    /// Renders the exact value scanned by a terminal as a one-page PDF and
    /// sends it to the explicitly selected document printer. This deliberately
    /// does not parse GS1/LP/item prefixes: the test output must prove which raw
    /// value reached Business Central from the scanner.
    /// </summary>
    procedure PrintBarcodeTest(PrinterId: Code[50]; BarcodeValue: Text; Copies: Integer): Integer
    begin
        exit(PrintBarcodeDocument(PrinterId, BarcodeValue, Copies, 'BARCODE-TEST', 'OKUTULAN BARKOD', 'BCWMS terminal baskı testi'));
    end;

    local procedure PrintBarcodeDocument(PrinterId: Code[50]; BarcodeValue: Text; Copies: Integer; SourceDoc: Code[50]; Heading: Text; Description: Text): Integer
    var
        BarcodeReport: Report "DOPSWHS Barcode Print Test";
        TempBlob: Codeunit "Temp Blob";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        Setup: Record "DOPSWHS Setup";
        Queue: Record "DOPSWHS Print Job Queue";
        PdfInStream: InStream;
        PdfOutStream: OutStream;
        CleanValue: Text;
        Position: Integer;
        CharacterNumber: Integer;
        JobId: Integer;
    begin
        CleanValue := BarcodeValue.Trim();
        if CleanValue = '' then
            Error('Scan a barcode before starting the print test.');
        if StrLen(CleanValue) > 48 then
            Error('The scanned barcode cannot exceed 48 characters in the printable Code 128 test.');
        for Position := 1 to StrLen(CleanValue) do begin
            CharacterNumber := CleanValue[Position];
            if (CharacterNumber < 32) or (CharacterNumber = 127) then
                Error('The scanned barcode contains an unsupported control character.');
            if CharacterNumber > 126 then
                Error('The printable Code 128 test supports standard ASCII characters only.');
        end;
        if Copies <= 0 then
            Copies := 1;
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');

        EnsureDocumentPrinter(PrinterId, Enum::"DOPSWHS IWX Report Usage"::Receipt);
        BarcodeReport.SetBarcodeValue(CleanValue);
        BarcodeReport.SetLabelContent(Heading, Description);
        TempBlob.CreateOutStream(PdfOutStream);
        if not BarcodeReport.SaveAs('', ReportFormat::Pdf, PdfOutStream) then
            Error('The scanned barcode test PDF could not be rendered: %1', LastRenderError());
        if not TempBlob.HasValue() then
            Error('The scanned barcode test produced an empty PDF.');
        PrintEnvironment.SyncCompany();
        Setup.Get('');
        TempBlob.CreateInStream(PdfInStream);
        if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then
            JobId := SelfHosted.EnqueueStreamForImmediateDispatch(
                SourceDoc,
                Report::"DOPSWHS Barcode Print Test",
                CopyStr(PrinterId, 1, 20),
                Enum::"DOPSWHS Print Format"::PDF,
                PdfInStream,
                Copies,
                '')
        else
            JobId := EnqueuePdf(SourceDoc, Report::"DOPSWHS Barcode Print Test", PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Receipt, PdfInStream);

        // This is an explicit terminal test action. Commit its durable audit row
        // and dispatch it in the same request so the operator does not have to
        // wait for the one-minute recovery worker or press Validate Azure Print.
        // The recurring worker remains the retry/recovery path for failures.
        if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then begin
            Commit();
            AzureBridge.DispatchJob(JobId);
            Commit();
            Queue.Get(JobId);
            if Queue.Status in [Queue.Status::Queued, Queue.Status::Failed] then
                Error('The barcode print job was saved but Azure dispatch failed: %1', Queue."Last Error");
        end;
        exit(JobId);
    end;

    /// <summary>
    /// Creates an A4 PDF containing the LP number as a QR code and immediately
    /// dispatches it to the selected PDF/document printer.
    /// </summary>
    procedure PrintLPDocument(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer): Integer
    var
        LpQrReport: Report "DOPSWHS LP QR Document";
        TempBlob: Codeunit "Temp Blob";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        Setup: Record "DOPSWHS Setup";
        Queue: Record "DOPSWHS Print Job Queue";
        PdfInStream: InStream;
        PdfOutStream: OutStream;
        ResolvedPrinter: Code[20];
        JobId: Integer;
    begin
        if Copies <= 0 then
            Copies := 1;
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');

        ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Enum::"DOPSWHS IWX Report Usage"::Receipt, Copies);
        if ResolvedPrinter = '' then
            Error('No PDF document printer is selected for LP QR printing.');
        EnsureDocumentPrinter(ResolvedPrinter, Enum::"DOPSWHS IWX Report Usage"::Receipt);

        LP.SetRecFilter();
        LpQrReport.SetTableView(LP);
        TempBlob.CreateOutStream(PdfOutStream);
        // BADE 16 Eyl 2026: the boolean SaveAs swallows the report's own error
        // (permission, layout, data); the terminal only saw a REF code. Surface it.
        if not LpQrReport.SaveAs('', ReportFormat::Pdf, PdfOutStream) then
            Error(LpQrRenderFailedErr, LP."No.", LastRenderError());
        if not TempBlob.HasValue() then
            Error('The LP QR report produced an empty PDF.');

        PrintEnvironment.SyncCompany();
        Setup.Get('');
        TempBlob.CreateInStream(PdfInStream);
        if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then
            JobId := SelfHosted.EnqueueStreamForImmediateDispatch(
                LP."No.",
                Report::"DOPSWHS LP QR Document",
                ResolvedPrinter,
                Enum::"DOPSWHS Print Format"::PDF,
                PdfInStream,
                Copies,
                '')
        else
            JobId := EnqueuePdf(LP."No.", Report::"DOPSWHS LP QR Document", ResolvedPrinter, Copies, Enum::"DOPSWHS IWX Report Usage"::Receipt, PdfInStream);

        if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then begin
            Commit();
            AzureBridge.DispatchJob(JobId);
            Commit();
            Queue.Get(JobId);
            if Queue.Status in [Queue.Status::Queued, Queue.Status::Failed] then
                Error('The LP QR print job was saved but Azure dispatch failed: %1', Queue."Last Error");
        end;
        exit(JobId);
    end;

    // Item/Bin etiketleri için LP-label ile aynı kanal mantığı; içerik satır-içi
    // ZPL (ayrı Report objesine gerek yok). PrintNode ZPL blob'unu kullanır.
    local procedure EnqueueZpl(SourceDoc: Code[50]; Zpl: Text; PrinterId: Code[50]; Copies: Integer; Usage: Enum "DOPSWHS IWX Report Usage"; LabelName: Text)
    var
        Setup: Record "DOPSWHS Setup";
        Queue: Record "DOPSWHS Print Job Queue";
        PrintNode: Codeunit "DOPSWHS PrintNode Client";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        OutStream: OutStream;
        ResolvedPrinter: Code[20];
    begin
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');
        PrintEnvironment.SyncCompany();
        Setup.Get('');

        if Setup."Print Channel" in [Setup."Print Channel"::SelfHosted, Setup."Print Channel"::AzureDirect] then begin
            GuardLicense().GuardFeature(Enum::"DOPSWHS License Feature"::PrintBridge);
            ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Usage, Copies);
            if ResolvedPrinter = '' then
                Error('No WMS bridge printer is mapped for %1 label printing. Configure Device Printer Mapping or pass a Printer Code.', LabelName);
            SelfHosted.Enqueue(SourceDoc, ResolvedPrinter, Enum::"DOPSWHS Print Format"::ZPL, Zpl, Copies);
            exit;
        end;
        if Setup."Print Channel" <> Setup."Print Channel"::PrintNode then
            Error('Inline %1 ZPL labels require Azure Direct, Self-Hosted or PrintNode; Business Central Native has no physical ZPL route.', LabelName);
        if Copies <= 0 then
            Copies := 1;

        Queue.Init();
        Queue."Source Doc" := SourceDoc;
        Queue."Printer ID" := PrinterId;
        Queue.Channel := Setup."Print Channel";
        Queue."Format" := Enum::"DOPSWHS Print Format"::ZPL;
        Queue.Copies := Copies;
        Queue.Status := Queue.Status::Queued;
        Queue.Created := CurrentDateTime();
        Queue.ZPL.CreateOutStream(OutStream);
        OutStream.WriteText(Zpl);
        Queue.Insert(true);
        PrintNode.SendPrintJob(Queue, Copies);
    end;

    // Kitoko (19 Eki 2026): DKÇ/EMU etiket çıkarma. Ürün/raf etiketi sabit
    // 4x2" yerine Setup'taki etiket ölçüsüne göre (Label Canvas) çizilir;
    // alan (zone) etiketi eklendi. Hepsi BADE EnqueueZpl kanalından geçer.
    /// <summary>
    /// Item label: item no. at the largest size that fits the text column,
    /// description on up to two lines, unit and GTIN, Code128 + QR carrying the
    /// bare item no. Laid out on the configured label canvas (Setup label size,
    /// 80x40 mm at DKÇ) so nothing is cut off on the right or at the bottom.
    /// </summary>
    procedure BuildItemZpl(var Item: Record Item): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
        LayoutCode: Code[20];
        Lines: List of [Text];
        Line: Text;
        UnitText: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        NoWidth: Integer;
    begin
        // Kitoko: aktif etiket tasarımı varsa onu kullan, yoksa aşağıdaki sabit tasarım.
        if LayoutEngine.FindActiveLayout(Enum::"DOPSWHS Label Kind"::Item, LayoutCode) then begin
            LayoutFields.ItemValues(Item, LayoutValues);
            exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
        end;
        Canvas.Init();
        // DKÇ (16 Eyl 2026): no caption under the item QR.
        Zpl := Canvas.Frame('ÜRÜN ETİKETİ', CompanyProperty.DisplayName(), Item."No.", '', X, ColumnWidth, Y);
        // DKÇ (17 Eyl 2026): "ürün no çok büyük, uzunsa sığmıyor". Smaller
        // preferred size, measured glyph widths; if even the small font is too
        // wide the glyphs are condensed so the number never overprints.
        NoFont := Canvas.FitFontMeasured(Item."No.", ColumnWidth, Canvas.ItemNoFont(), Canvas.SmallFont());
        NoWidth := Canvas.FitFontMeasured(Item."No.", ColumnWidth, NoFont, 10);
        Zpl += Canvas.WriteSized(X, Y, NoFont, NoWidth, ColumnWidth, Item."No.");
        Y += NoFont + 8;
        Canvas.WrapText(Item.Description, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont()), 2, Lines);
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, Line);
            Y += Canvas.Pitch();
        end;
        UnitText := 'BİRİM: ' + Item."Base Unit of Measure";
        if Item.GTIN <> '' then
            UnitText += '   GTIN: ' + Item.GTIN;
        Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(UnitText, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
        Y += Canvas.SmallFont() + 8;
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, true), Item."No.", ColumnWidth, true);
        exit(Zpl + Canvas.Finish());
    end;

    /// <summary>
    /// Bin label read from the aisle: the bin code at the largest size that
    /// fits the text column, zone / bin type / description, Code128 + QR
    /// carrying the bare bin code. Laid out on the configured label canvas.
    /// </summary>
    procedure BuildBinZpl(var Bin: Record Bin): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
        LayoutCode: Code[20];
        InfoText: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        CodeFont: Integer;
        CodeWidth: Integer;
        CodeMax: Integer;
        FitWidth: Integer;
        ZoneFont: Integer;
        ZoneWidth: Integer;
    begin
        // Kitoko (20 Eki 2026): aktif etiket tasarımı varsa onu kullan.
        if LayoutEngine.FindActiveLayout(Enum::"DOPSWHS Label Kind"::Bin, LayoutCode) then begin
            LayoutFields.BinValues(Bin, LayoutValues);
            exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
        end;
        // DKÇ (17 Eyl 2026): "tip yazısını kaldır, bölge kodu daha büyük kalın
        // fontlu yazılsın". The bin type is warehouse setup, not something the
        // operator reads off the rack; the zone is what identifies the aisle.
        InfoText := Bin.Description;

        Canvas.Init();
        // DKÇ (17 Eyl 2026): "qr altındaki QR = RAF KODU yazısını kaldır".
        Zpl := Canvas.Frame('RAF ETİKETİ', Bin."Location Code", Bin.Code, '', X, ColumnWidth, Y);
        CodeMax := Canvas.LabelHeight() * 32 div 100;
        if CodeMax < 60 then
            CodeMax := 60;
        if CodeMax > 120 then
            CodeMax := 120;
        // DKÇ (2 Eki 2026): "ODA-RAF-D" basılırken sondaki D satır başına,
        // O'nun üstüne biniyordu. Düz 0,55 tahmini tireyi (ölçülen 0,91) çok
        // dar sayıyordu; boyut ölçülmüş harf genişlikleriyle %4 payla seçilir,
        // en küçük boyut da sığmazsa harfler daraltılır, satır asla taşmaz.
        FitWidth := ColumnWidth * 96 div 100;
        CodeFont := Canvas.FitFontMeasured(Bin.Code, FitWidth, CodeMax, 36);
        CodeWidth := Canvas.FitFontMeasured(Bin.Code, FitWidth, CodeFont, 10);
        Zpl += Canvas.WriteSized(X, Y, CodeFont + CodeFont div 10, CodeWidth, ColumnWidth, Bin.Code);
        Y += CodeFont + CodeFont div 10 + 6;
        if Bin."Zone Code" <> '' then begin
            ZoneFont := Canvas.FitFontMeasured(Bin."Zone Code", FitWidth, Canvas.QtyFont(), Canvas.NormalFont());
            ZoneWidth := Canvas.FitFontMeasured(Bin."Zone Code", FitWidth, ZoneFont, 10);
            Zpl += Canvas.WriteSized(X, Y, ZoneFont, ZoneWidth, ColumnWidth, Bin."Zone Code");
            Y += ZoneFont + 6;
        end;
        if InfoText <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(InfoText, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
            Y += Canvas.Pitch();
        end;
        Y += 2;
        // DKÇ (17 Eyl 2026): "barkodun altındaki yazı kalksın". The bin code is
        // already the largest text on the label, so repeating it under the bars
        // only costs height that the bars themselves can use.
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, false), Bin.Code, ColumnWidth, false);
        exit(Zpl + Canvas.Finish());
    end;

    /// <summary>
    /// DKÇ (17 Eyl 2026): "sadece akıllı dolabın kodunu alıcam, bin/raf
    /// girmeden, alan QR'ı yani". Zone label: the zone code as the largest
    /// text, its description under it, QR + Code128 carrying the zone code.
    /// </summary>
    procedure BuildZoneZpl(var Zone: Record Zone): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        LayoutFields: Codeunit "DOPSWHS Label Layout Fields";
        LayoutValues: Dictionary of [Text, Text];
        LayoutCode: Code[20];
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        CodeFont: Integer;
        CodeWidth: Integer;
        CodeMax: Integer;
        FitWidth: Integer;
    begin
        // Kitoko (20 Eki 2026): aktif etiket tasarımı varsa onu kullan.
        if LayoutEngine.FindActiveLayout(Enum::"DOPSWHS Label Kind"::Zone, LayoutCode) then begin
            LayoutFields.ZoneValues(Zone, LayoutValues);
            exit(LayoutEngine.BuildZpl(LayoutCode, LayoutValues, 1));
        end;
        Canvas.Init();
        Zpl := Canvas.Frame('ALAN ETİKETİ', Zone."Location Code", Zone.Code, '', X, ColumnWidth, Y);
        CodeMax := Canvas.LabelHeight() * 32 div 100;
        if CodeMax < 60 then
            CodeMax := 60;
        if CodeMax > 120 then
            CodeMax := 120;
        // Raf etiketiyle aynı ölçülmüş genişlik kuralı (2 Eki 2026).
        FitWidth := ColumnWidth * 96 div 100;
        CodeFont := Canvas.FitFontMeasured(Zone.Code, FitWidth, CodeMax, 36);
        CodeWidth := Canvas.FitFontMeasured(Zone.Code, FitWidth, CodeFont, 10);
        Zpl += Canvas.WriteSized(X, Y, CodeFont + CodeFont div 10, CodeWidth, ColumnWidth, Zone.Code);
        Y += CodeFont + CodeFont div 10 + 6;
        if Zone.Description <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(Zone.Description, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
            Y += Canvas.Pitch();
        end;
        Y += 2;
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, false), Zone.Code, ColumnWidth, false);
        exit(Zpl + Canvas.Finish());
    end;

    procedure PrintZoneLabel(var Zone: Record Zone; PrinterId: Code[50]; Copies: Integer)
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if Printer.Get(PrinterId) then
            if Printer."Format" = Printer."Format"::PDF then begin
                PrintBarcodeDocument(PrinterId, Zone.Code, Copies, Zone.Code, 'ALAN ETIKETI', Zone."Location Code" + ' | ' + Zone.Description);
                exit;
            end;
        EnqueueZpl(Zone.Code, BuildZoneZpl(Zone), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Bin, 'Zone');
    end;

    /// <summary>Kitoko (21 Eki 2026): zone label with the layout chosen on the terminal; blank = PrintZoneLabel.</summary>
    procedure PrintZoneLabelWithLayout(var Zone: Record Zone; PrinterId: Code[50]; Copies: Integer; LayoutCode: Code[20])
    begin
        if LayoutCode = '' then begin
            PrintZoneLabel(Zone, PrinterId, Copies);
            exit;
        end;
        CheckZplLayout(LayoutCode, Enum::"DOPSWHS Label Kind"::Zone, PrinterId);
        EnqueueZpl(Zone.Code, BuildZoneZplWithLayout(Zone, LayoutCode), PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Bin, 'Zone');
    end;

    /// <summary>
    /// Kitoko (20 Eki 2026): etiket tasarım ekranındaki "Test Baskı"; ÖRNEK
    /// verili ZPL, ürün/raf etiketiyle aynı kuyruk kanalından gönderilir.
    /// </summary>
    procedure PrintLayoutTest(Zpl: Text; PrinterId: Code[50]; Kind: Enum "DOPSWHS Label Kind")
    var
        Printer: Record "DOPSWHS Printer";
    begin
        if Printer.Get(PrinterId) then
            if Printer."Format" = Printer."Format"::PDF then
                Error('%1 bir PDF yazıcıdır; ZPL etiket yazıcısı seçin.', PrinterId);
        case Kind of
            Kind::Item:
                EnqueueZpl('ETIKET-TEST', Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Test');
            // Kitoko (21 Eki 2026): LP tasarımı LP etiket yazıcı eşlemesiyle basılır.
            Kind::LP, Kind::Lot:
                EnqueueZpl('ETIKET-TEST', Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::LpLabel, 'Test');
            else
                EnqueueZpl('ETIKET-TEST', Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Bin, 'Test');
        end;
    end;

    local procedure AppendLabelPart(Existing: Text; Part: Text): Text
    begin
        if Existing = '' then
            exit(Part);
        exit(Existing + '   ' + Part);
    end;

    /// <summary>
    /// Renders a filtered Business Central report as PDF and routes it through
    /// the same provider queue used by terminal labels. The RecordRef is
    /// mandatory so a report can never accidentally print every record.
    /// </summary>
    procedure PrintReport(SourceDoc: Code[50]; ReportId: Integer; PrinterId: Code[50]; Copies: Integer; Usage: Enum "DOPSWHS IWX Report Usage"; SourceRecord: RecordRef): Integer
    begin
        exit(PrintReportWithParameters(SourceDoc, ReportId, '', PrinterId, Copies, Usage, SourceRecord));
    end;

    procedure PrintReportWithParameters(SourceDoc: Code[50]; ReportId: Integer; Parameters: Text; PrinterId: Code[50]; Copies: Integer; Usage: Enum "DOPSWHS IWX Report Usage"; SourceRecord: RecordRef): Integer
    var
        TempBlob: Codeunit "Temp Blob";
        PdfInStream: InStream;
        PdfOutStream: OutStream;
    begin
        if ReportId = 0 then
            Error('A report must be configured for print usage %1.', Usage);
        if SourceRecord.Number() = 0 then
            Error('A source record is required to render report %1.', ReportId);
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');

        EnsureDocumentPrinter(PrinterId, Usage);

        TempBlob.CreateOutStream(PdfOutStream);
        // BADE 16 Eyl 2026 (LP000025 MTE): the boolean SaveAs swallows the
        // report's own error (missing Execute permission on the customer report,
        // report Error(), layout/data failure) and the terminal only showed a
        // REF code. Carry the real message so the operator/admin can act.
        if not Report.SaveAs(ReportId, Parameters, ReportFormat::Pdf, PdfOutStream, SourceRecord) then
            Error(ReportRenderFailedErr, ReportId, ReportCaption(ReportId), LastRenderError());
        if not TempBlob.HasValue() then
            Error('Report %1 produced an empty PDF.', ReportId);
        TempBlob.CreateInStream(PdfInStream);
        exit(EnqueuePdf(SourceDoc, ReportId, PrinterId, Copies, Usage, PdfInStream));
    end;

    procedure EnsureDocumentPrinter(PrinterId: Code[50]; Usage: Enum "DOPSWHS IWX Report Usage")
    var
        Setup: Record "DOPSWHS Setup";
        Printer: Record "DOPSWHS Printer";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        ResolvedPrinter: Code[20];
        EffectiveCopies: Integer;
    begin
        PrintEnvironment.SyncCompany();
        if not Setup.Get('') then
            Error('Advanced WMS Setup must be configured before document printing.');
        case Setup."Print Channel" of
            Setup."Print Channel"::SelfHosted,
            Setup."Print Channel"::AzureDirect:
                begin
                    GuardLicense().GuardFeature(Enum::"DOPSWHS License Feature"::PrintBridge);
                    ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Usage, EffectiveCopies);
                    if ResolvedPrinter = '' then
                        Error('No WMS bridge printer is mapped for %1. Select a document printer or configure Device Printer Mapping.', Usage);
                    Printer.Get(ResolvedPrinter);
                    if Printer."Format" <> Printer."Format"::PDF then
                        Error('Printer %1 is configured for %2. %3 document printing requires a PDF printer.', ResolvedPrinter, Printer."Format", Usage);
                    if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then
                        AzureBridge.ValidateAzurePrinter(Printer);
                end;
            Setup."Print Channel"::PrintNode:
                if PrinterId = '' then
                    Error('A PrintNode printer ID is required for %1 document printing.', Usage);
            else
                Error('Terminal document printing requires Azure Direct, Self-Hosted or PrintNode. BC Native cannot route an API-session PDF to a physical printer.');
        end;
    end;

    procedure IsDocumentPrinterConfigured(PrinterId: Code[50]; Usage: Enum "DOPSWHS IWX Report Usage"): Boolean
    var
        Setup: Record "DOPSWHS Setup";
        Printer: Record "DOPSWHS Printer";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        ResolvedPrinter: Code[20];
    begin
        PrintEnvironment.SyncCompany();
        if not Setup.Get('') then
            exit(false);
        case Setup."Print Channel" of
            Setup."Print Channel"::SelfHosted,
            Setup."Print Channel"::AzureDirect:
                begin
                    ResolvedPrinter := ResolveConfiguredSelfHostedPrinter(PrinterId, Usage);
                    if ResolvedPrinter = '' then
                        exit(false);
                    if not Printer.Get(ResolvedPrinter) then
                        exit(false);
                    if Printer."Format" <> Printer."Format"::PDF then
                        exit(false);
                    if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then begin
                        if not AzureBridge.TryValidateAzurePrinter(Printer) then begin
                            ClearLastError();
                            exit(false);
                        end;
                    end;
                    exit(true);
                end;
            Setup."Print Channel"::PrintNode:
                exit(PrinterId <> '');
            else
                exit(false);
        end;
    end;

    [Obsolete('Use PrintReport with a filtered RecordRef and explicit usage/printer.', '1.13')]
    procedure QueueReport(SourceDoc: Code[50]; ReportId: Integer)
    begin
        Error('QueueReport can no longer create an unfiltered, empty print job. Use PrintReport with a filtered RecordRef.');
    end;

    local procedure EnqueuePdf(SourceDoc: Code[50]; ReportId: Integer; PrinterId: Code[50]; Copies: Integer; Usage: Enum "DOPSWHS IWX Report Usage"; PdfStream: InStream): Integer
    var
        Setup: Record "DOPSWHS Setup";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        ResolvedPrinter: Code[20];
    begin
        PrintEnvironment.SyncCompany();
        Setup.Get('');
        case Setup."Print Channel" of
            Setup."Print Channel"::SelfHosted,
            Setup."Print Channel"::AzureDirect:
                begin
                    GuardLicense().GuardFeature(Enum::"DOPSWHS License Feature"::PrintBridge);
                    ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Usage, Copies);
                    if ResolvedPrinter = '' then
                        Error('No WMS bridge printer is mapped for %1. Configure Device Printer Mapping or pass a Printer Code.', Usage);
                    exit(SelfHosted.EnqueueStream(SourceDoc, ReportId, ResolvedPrinter, Enum::"DOPSWHS Print Format"::PDF, PdfStream, Copies, ''));
                end;
            Setup."Print Channel"::PrintNode:
                begin
                    if Copies <= 0 then
                        Copies := 1;
                    exit(EnqueuePrintNodePdf(SourceDoc, ReportId, PrinterId, Copies, PdfStream));
                end;
            else
                Error('Terminal document printing requires Azure Direct, Self-Hosted or PrintNode. BC Native cannot route an API-session PDF to a physical printer.');
        end;
    end;

    local procedure EnqueuePrintNodePdf(SourceDoc: Code[50]; ReportId: Integer; PrinterId: Code[50]; Copies: Integer; PdfStream: InStream): Integer
    var
        Queue: Record "DOPSWHS Print Job Queue";
        PrintNode: Codeunit "DOPSWHS PrintNode Client";
        TempBlob: Codeunit "Temp Blob";
        BufferInStream: InStream;
        BufferOutStream: OutStream;
        QueueOutStream: OutStream;
    begin
        if PrinterId = '' then
            Error('A PrintNode printer ID is required for document printing.');
        TempBlob.CreateOutStream(BufferOutStream);
        CopyStream(BufferOutStream, PdfStream);
        if not TempBlob.HasValue() then
            Error('The PDF print payload is empty.');

        Queue.Init();
        Queue."Source Doc" := SourceDoc;
        Queue."Report ID" := ReportId;
        Queue."Printer ID" := PrinterId;
        Queue.Channel := Queue.Channel::PrintNode;
        Queue."Format" := Enum::"DOPSWHS Print Format"::PDF;
        Queue.Copies := Copies;
        Queue.Status := Queue.Status::Queued;
        Queue.Created := CurrentDateTime();
        Queue."Payload Size" := TempBlob.Length();
        TempBlob.CreateInStream(BufferInStream);
        Queue.ZPL.CreateOutStream(QueueOutStream);
        CopyStream(QueueOutStream, BufferInStream);
        Queue.Insert(true);
        PrintNode.SendPrintJob(Queue, Copies);
        exit(Queue."Job ID");
    end;

    local procedure GuardLicense(): Codeunit "DOPSWHS License Mgmt"
    var
        License: Codeunit "DOPSWHS License Mgmt";
    begin
        exit(License);
    end;

    local procedure ResolveSelfHostedPrinter(Candidate: Code[50]; Usage: Enum "DOPSWHS IWX Report Usage"; var Copies: Integer): Code[20]
    var
        Printer: Record "DOPSWHS Printer";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        ResolvedCode: Code[20];
        RequestedCopies: Integer;
    begin
        if Candidate <> '' then begin
            if StrLen(Candidate) > MaxStrLen(Printer."Code") then
                Error('Printer code %1 exceeds the supported length.', Candidate);
            if not Printer.Get(CopyStr(Candidate, 1, MaxStrLen(Printer."Code"))) then
                Error('Printer %1 is not registered.', Candidate);
            if not Printer.Active then
                Error('Printer %1 is inactive.', Candidate);
            if Copies <= 0 then
                Copies := Printer."Default Copies";
            if Copies <= 0 then
                Copies := 1;
            if Copies > 10 then
                Error('A print job cannot exceed 10 copies.');
            exit(Printer."Code");
        end;
        RequestedCopies := Copies;
        if not SelfHosted.ResolvePrinterAndCopies(CopyStr(UserId(), 1, 50), Usage, RequestedCopies, ResolvedCode, Copies) then
            exit('');
        exit(ResolvedCode);
    end;

    local procedure ResolveConfiguredSelfHostedPrinter(Candidate: Code[50]; Usage: Enum "DOPSWHS IWX Report Usage"): Code[20]
    var
        Printer: Record "DOPSWHS Printer";
        SelfHosted: Codeunit "DOPSWHS Self-Host Print Client";
        ResolvedCode: Code[20];
    begin
        if Candidate <> '' then begin
            if StrLen(Candidate) > MaxStrLen(Printer."Code") then
                exit('');
            ResolvedCode := CopyStr(Candidate, 1, MaxStrLen(Printer."Code"));
        end else
            ResolvedCode := SelfHosted.ResolvePrinter(CopyStr(UserId(), 1, 50), Usage);
        if (ResolvedCode = '') or (not Printer.Get(ResolvedCode)) or (not Printer.Active) then
            exit('');
        exit(ResolvedCode);
    end;

    /// <summary>The message behind a failed Report.SaveAs (BC clears it on success).</summary>
    local procedure LastRenderError(): Text
    var
        LastError: Text;
    begin
        LastError := GetLastErrorText();
        ClearLastError();
        if LastError = '' then
            exit(RenderErrorUnknownTxt);
        exit(LastError);
    end;

    local procedure ReportCaption(ReportId: Integer): Text
    var
        AllObjWithCaption: Record AllObjWithCaption;
    begin
        if AllObjWithCaption.Get(AllObjWithCaption."Object Type"::Report, ReportId) then
            exit(AllObjWithCaption."Object Caption");
        exit('');
    end;

    var
        MteNoSourceEntryErr: Label '%1 paletinin kaynak madde defteri girişi yok; müşteri MTE raporu için palet önce mal kabulle kaydedilmiş olmalı.', Comment = '%1 LP no';
        PrintEnvironment: Codeunit "DOPSWHS Print Environment";
        MteOptionsInvalidErr: Label 'MTE ek alanları okunamadı (geçersiz JSON).';
        MteDateInvalidErr: Label 'MTE tarih alanı geçersiz: %1 (gg.aa.yyyy veya yyyy-aa-gg girin).', Comment = '%1 value';
        ReportRenderFailedErr: Label '%1 %2 raporu PDF olarak oluşturulamadı. BC hatası: %3', Comment = '%1 report id, %2 report caption, %3 BC error text';
        LpQrRenderFailedErr: Label '%1 LP QR belgesi oluşturulamadı. BC hatası: %2', Comment = '%1 LP no, %2 BC error text';
        RenderErrorUnknownTxt: Label 'ayrıntı alınamadı', Comment = 'shown when GetLastErrorText is empty';
}
