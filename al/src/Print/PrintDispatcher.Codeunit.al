codeunit 72051 "DOPSWHS Print Dispatcher"
{
    Access = Public;

    procedure PrintLPLabel(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer)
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
        Builder: Codeunit "DOPSWHS LP Label Builder";
        ReportLP: Record "DOPSWHS LP Header";
        SourceRecord: RecordRef;
        TemplateReportId: Integer;
    begin
        // EMU/DKÇ (15 Eyl 2026): the LP template decides copies and design. A
        // template routed to an RDLC report prints as a PDF document; every
        // other design is ZPL built by the label builder.
        if Copies <= 0 then
            Copies := Builder.ResolveCopies(LP);
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');
        if Builder.UsesReportLayout(LP, TemplateReportId) then begin
            ReportLP := LP;
            ReportLP.SetRecFilter();
            SourceRecord.GetTable(ReportLP);
            PrintReport(LP."No.", TemplateReportId, PrinterId, Copies, Enum::"DOPSWHS IWX Report Usage"::Receipt, SourceRecord);
            exit;
        end;
        Setup.Get('');
        Zpl := LabelReport.BuildZpl(LP);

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
    /// DKÇ (9 Eki 2026): item labels for many items at once (BC Item List
    /// selection). ZPL labels are sent in jobs of LabelsPerJob labels so 2,000
    /// items become ~40 queue jobs instead of 2,000. Returns the labels sent.
    /// </summary>
    procedure PrintItemLabels(var Item: Record Item; PrinterId: Code[50]; Copies: Integer): Integer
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
            repeat
                PrintItemLabel(Item, PrinterId, Copies);
                Sent += 1;
            until Item.Next() = 0;
            exit(Sent);
        end;
        repeat
            if InJob = 0 then
                FirstItemNo := Item."No.";
            Zpl += BuildItemZpl(Item);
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

    procedure LabelsPerJob(): Integer
    begin
        exit(50);
    end;

    /// One queue job per ordered Excel batch. Build and validate the entire batch
    /// before any enqueue/Commit. No Item.Mark, FindSet, deduplication or quantity multiplier.
    procedure PrintExcelItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        Count: Integer;
    begin
        if Printer.Get(PrinterId) then
            if Printer.Format <> Printer.Format::ZPL then
                Error('Excel ürün / göz etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildExcelItemLabels(RowsJson, Count);
        EnqueueZpl('EXCEL', Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Excel item/bin');
        exit(Count);
    end;

    /// <summary>
    /// DKÇ (18 Kas 2026): goods-receipt labels, printed after a terminal receipt next to the A4
    /// receipt document. One row per received line (item, lot, received quantity, receipt no);
    /// the operator chooses how many copies. QR = item no (opens the item on the terminal),
    /// Code128 = lot no (item no when the line has no lot).
    /// </summary>
    procedure PrintReceiptItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        SourceDoc: Code[50];
        Count: Integer;
    begin
        if Printer.Get(PrinterId) then
            if Printer.Format <> Printer.Format::ZPL then
                Error('Mal kabul etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildReceiptItemLabels(RowsJson, Count, SourceDoc);
        EnqueueZpl(SourceDoc, Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Receipt item labels');
        exit(Count);
    end;

    /// <summary>
    /// DKÇ (18 Kas 2026): üretimden çıkan ürünün etiketi. Mal kabul etiketiyle aynı
    /// düzen; başlık ÜRETİM, belge satırında üretim emri no. Satır alanları aynıdır
    /// (receiptNo = üretim emri no).
    /// </summary>
    procedure PrintProductionItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        SourceDoc: Code[50];
        Count: Integer;
    begin
        if Printer.Get(PrinterId) then
            if Printer.Format <> Printer.Format::ZPL then
                Error('Üretim etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildDocumentItemLabels(RowsJson, 'PRODUCTION', Count, SourceDoc);
        EnqueueZpl(SourceDoc, Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Production item labels');
        exit(Count);
    end;

    /// <summary>
    /// DKÇ (19 Kas 2026): Ürün Sorgu'da bir lota ya da LP'ye dokununca basılan
    /// etiket. Mal kabul etiketiyle aynı düzen; başlık ÜRÜN ETİKETİ, belge
    /// satırında LP numarası (receiptNo = "LP: …").
    /// </summary>
    procedure PrintStockItemLabels(RowsJson: Text; PrinterId: Code[50]): Integer
    var
        Printer: Record "DOPSWHS Printer";
        Zpl: Text;
        SourceDoc: Code[50];
        Count: Integer;
    begin
        if Printer.Get(PrinterId) then
            if Printer.Format <> Printer.Format::ZPL then
                Error('Ürün etiketleri için ZPL etiket yazıcısı seçin.');
        Zpl := BuildDocumentItemLabels(RowsJson, 'ÜRÜN ETİKETİ', Count, SourceDoc);
        EnqueueZpl(SourceDoc, Zpl, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::Item, 'Stock item labels');
        exit(Count);
    end;

    procedure BuildReceiptItemLabels(RowsJson: Text; var Count: Integer; var SourceDoc: Code[50]): Text
    begin
        exit(BuildDocumentItemLabels(RowsJson, 'MAL KABUL', Count, SourceDoc));
    end;

    procedure BuildDocumentItemLabels(RowsJson: Text; Title: Text; var Count: Integer; var SourceDoc: Code[50]): Text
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
        SourceDoc := CopyStr(Title, 1, MaxStrLen(SourceDoc));
        if not Rows.ReadFrom(RowsJson) then
            Error('Etiket satırları okunamadı.');
        if Rows.Count() = 0 then
            Error('Yazdırılacak etiket yok.');
        foreach Token in Rows do begin
            RowNo += 1;
            if not Token.IsObject() then
                Error('Etiket satırı %1 geçersiz.', RowNo);
            Row := Token.AsObject();
            ItemNo := RowText(Row, 'itemNo', 20, RowNo, true);
            if not Item.Get(ItemNo) then
                Error('Etiket satırı %1: %2 ürünü bulunamadı.', RowNo, ItemNo);
            LotNo := RowText(Row, 'lotNo', 50, RowNo, false);
            SupplierLotNo := RowText(Row, 'supplierLotNo', 50, RowNo, false);
            QtyText := RowText(Row, 'quantityText', 30, RowNo, true);
            ReceiptNo := RowText(Row, 'receiptNo', 20, RowNo, false);
            DateText := RowText(Row, 'dateText', 20, RowNo, false);
            Copies := RowInteger(Row, 'copies', RowNo);
            if (Copies < 1) or (Copies > LabelsPerJob()) then
                Error('Etiket satırı %1: adet 1 ile %2 arasında olmalı.', RowNo, LabelsPerJob());
            if Count + Copies > LabelsPerJob() then
                Error('Tek seferde en fazla %1 etiket gönderilebilir.', LabelsPerJob());
            if (RowNo = 1) and (ReceiptNo <> '') then
                SourceDoc := CopyStr(ReceiptNo, 1, MaxStrLen(SourceDoc));
            if Title = 'PRODUCTION' then
                DateText := ProductionReported(Row, ItemNo, LotNo, ReceiptNo, DateText);
            Label := BuildReceiptItemZpl(Item, Title, LotNo, SupplierLotNo, QtyText, ReceiptNo, DateText);
            for i := 1 to Copies do
                Zpl += Label;
            Count += Copies;
        end;
        exit(Zpl);
    end;

    /// <summary>Etikette çıktının bildirildiği tarih ve saat bulunur; çıktı kaydı bulunamazsa terminalin tarihi kalır.</summary>
    local procedure ProductionReported(Row: JsonObject; ItemNo: Text; LotNo: Text; OrderNo: Text; DateText: Text): Text
    var
        EnglishText: Codeunit "DOPSWHS Label English";
        Token: JsonToken;
        EntryNo: Integer;
        Reported: Text;
    begin
        if Row.Get('entryNo', Token) then
            if Token.IsValue() then
                if Evaluate(EntryNo, Token.AsValue().AsText(), 9) then;
        Reported := EnglishText.ReportedText(ItemNo, LotNo, OrderNo, EntryNo);
        if Reported = '' then
            Reported := DateText;
        exit('REPORTED: ' + Reported);
    end;

    local procedure RowText(Row: JsonObject; Name: Text; MaxLength: Integer; RowNo: Integer; Required: Boolean): Text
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

    local procedure RowInteger(Row: JsonObject; Name: Text; RowNo: Integer): Integer
    var
        Value: JsonToken;
    begin
        if not Row.Get(Name, Value) then
            Error('Etiket satırı %1: %2 eksik.', RowNo, Name);
        if not Value.IsValue() then
            Error('Etiket satırı %1: %2 geçersiz.', RowNo, Name);
        exit(Value.AsValue().AsInteger());
    end;

    local procedure BuildReceiptItemZpl(var Item: Record Item; Title: Text; LotNo: Text; SupplierLotNo: Text; QtyText: Text; ReceiptNo: Text; DateText: Text): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Line: Text;
        Info: Text;
        BarData: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        NoWidth: Integer;
        TextFont: Integer;
        QtyFont: Integer;
        QrData: Text;
        EnglishText: Codeunit "DOPSWHS Label English";
        English: Boolean;
        PartText: Text;
        LotCaption: Text;
        NameText: Text;
    begin
        // DKC (1 Ara 2026): üretimden çıkan etiket İngilizce ve lot "PTN:" ile yazılır.
        // QR ve barkod değişmez; terminal aynı etiketi okur.
        English := Title = 'PRODUCTION';
        LotCaption := 'LOT: ';
        if English then
            LotCaption := 'PTN: ';
        PartText := Item."No.";
        NameText := Item.Description;
        if English then begin
            NameText := EnglishText.Description(Item);
            QtyText := EnglishText.Quantity(QtyText);
        end;
        // DKÇ (18 Kas 2026): mal kabul etiketi kenarlardan taşıyordu; tasarım
        // etiketin %90'ına çizilir ve ortalanır.
        Canvas.InitScaled(ReceiptLabelScalePercent());
        // DKC (23 Kas 2026): lotlu etiketin QR'ı lotu da taşır; terminal okutunca
        // ürün ve lot birlikte dolar. Lotsuz etiket eskisi gibi yalnız ürün no.
        QrData := Item."No.";
        if LotNo <> '' then
            QrData := 'MADDE KODU=' + Item."No." + '; LOT NO=' + LotNo;
        Zpl := Canvas.Frame(Title, DateText, QrData, '', 34, X, ColumnWidth, Y);
        TextFont := Canvas.NormalFont() + 4;
        QtyFont := Canvas.QtyFont();
        NoFont := Canvas.FitFontMeasured(PartText, ColumnWidth, Canvas.ItemNoFont(), Canvas.SmallFont());
        NoWidth := Canvas.FitFontMeasured(PartText, ColumnWidth, NoFont, 10);
        Zpl += Canvas.WriteSized(X, Y, NoFont, NoWidth, ColumnWidth, PartText);
        Y += NoFont + 6;
        Canvas.WrapText(NameText, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont()), 1, Lines);
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, Line);
            Y += Canvas.NormalFont() + 6;
        end;
        if LotNo <> '' then begin
            Zpl += Canvas.Write(X, Y, TextFont, ColumnWidth, CopyStr(LotCaption + LotNo, 1, Canvas.MaxChars(ColumnWidth, TextFont)));
            Y += TextFont + 6;
        end;
        Zpl += Canvas.Write(X, Y, QtyFont, ColumnWidth, CopyStr(QtyText, 1, Canvas.MaxChars(ColumnWidth, QtyFont)));
        Y += QtyFont + 6;
        Info := ReceiptNo;
        if SupplierLotNo <> '' then begin
            if Info <> '' then
                Info += '  ';
            if English then
                Info += 'SUPPLIER LOT: ' + SupplierLotNo
            else
                Info += 'TED. LOT: ' + SupplierLotNo;
        end;
        if Info <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(Info, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
            Y += Canvas.SmallFont() + 6;
        end;
        BarData := LotNo;
        if BarData = '' then
            BarData := Item."No.";
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, true, 30), BarData, ColumnWidth, true);
        exit(Zpl + Canvas.Finish());
    end;

    local procedure ReceiptLabelScalePercent(): Integer
    begin
        exit(90);
    end;

    procedure BuildExcelItemLabels(RowsJson: Text; var Count: Integer): Text
    var
        Item: Record Item;
        Rows: JsonArray;
        Token: JsonToken;
        Value: JsonToken;
        Row: JsonObject;
        ItemNo: Text;
        BinCode: Text;
        Sequence: Integer;
        Previous: Integer;
        Zpl: Text;
    begin
        Count := 0;
        if not Rows.ReadFrom(RowsJson) then
            Error('Excel etiket satırları okunamadı.');
        if (Rows.Count() = 0) or (Rows.Count() > LabelsPerJob()) then
            Error('Bir Excel baskı paketinde 1–50 satır olmalı.');
        foreach Token in Rows do begin
            Row := Token.AsObject();
            if not Row.Get('order', Value) then
                Error('Etiket sırası eksik.');
            Sequence := Value.AsValue().AsInteger();
            if (Sequence < 1) or ((Count > 0) and (Sequence <> Previous + 1)) then
                Error('Excel etiket sırası kesintisiz artmalı.');
            Previous := Sequence;
            if not Row.Get('itemNo', Value) then
                Error('Ürün numarası eksik.');
            ItemNo := Value.AsValue().AsText();
            if (ItemNo = '') or (StrLen(ItemNo) > MaxStrLen(Item."No.")) then
                Error('Etiket %1: ürün numarası geçersiz.', Sequence);
            if not Item.Get(ItemNo) then
                Error('Etiket %1: %2 ürünü bulunamadı.', Sequence, ItemNo);
            Item.TestField(Blocked, false);
            if not Row.Get('bin', Value) then
                Error('Göz bilgisi eksik.');
            BinCode := Value.AsValue().AsText();
            if (BinCode.Trim() = '') or (StrLen(BinCode) > 20) then
                Error('Etiket %1: göz bilgisi geçersiz.', Sequence);
            Zpl += BuildItemBinZpl(Item, BinCode, Sequence);
            Count += 1;
        end;
        exit(Zpl);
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
    var
        TargetPrinter: Code[50];
    begin
        TargetPrinter := ResolvePalletItemLabelPrinter(PrinterId);
        if PrinterIsPdf(TargetPrinter) then
            PrintPalletItemReport(LP, TargetPrinter, Copies)
        else
            PrintPalletItemZplLabels(LP, TargetPrinter, Copies);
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
    local procedure PrintPalletItemReport(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer)
    var
        ReportLP: Record "DOPSWHS LP Header";
        SourceRecord: RecordRef;
    begin
        ReportLP := LP;
        ReportLP.SetRecFilter();
        SourceRecord.GetTable(ReportLP);
        PrintReport(
            LP."No.",
            Report::"DOPSWHS MTE LP Report",
            PrinterId,
            Copies,
            Enum::"DOPSWHS IWX Report Usage"::Receipt,
            SourceRecord);
    end;

    /// <summary>
    /// One ZPL material-identification label for every item group on the LP.
    /// This is the label the BADE terminals print on their ZPL label printer.
    /// </summary>
    local procedure PrintPalletItemZplLabels(var LP: Record "DOPSWHS LP Header"; PrinterId: Code[50]; Copies: Integer)
    var
        LPLine: Record "DOPSWHS LP Line";
        LabelLine: Record "DOPSWHS LP Line";
        PrintedGroups: Dictionary of [Text, Boolean];
        GroupKey: Text;
    begin
        LPLine.SetRange("LP No.", LP."No.");
        LPLine.SetFilter("Item No.", '<>%1', '');
        if LPLine.FindSet() then
            repeat
                GroupKey := PalletItemGroupKey(LPLine);
                if not PrintedGroups.ContainsKey(GroupKey) then begin
                    PrintedGroups.Add(GroupKey, true);
                    LabelLine := LPLine;
                    LabelLine.Quantity := PalletItemGroupQuantity(LPLine);
                    EnqueueZpl(
                        LP."No.",
                        BuildPalletItemZpl(LP, LabelLine),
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
        if GroupLine.FindSet() then
            repeat
                GroupQuantity += GroupLine.Quantity;
            until GroupLine.Next() = 0;
        exit(GroupQuantity);
    end;

    /// <summary>
    /// Pallet item label, one per item group on the pallet: item, description,
    /// lot, received total and pallet quantity; QR and Code128 carry the LP No.
    /// Laid out on the configured label canvas (Setup label size).
    /// </summary>
    procedure BuildPalletItemZpl(var LP: Record "DOPSWHS LP Header"; var LPLine: Record "DOPSWHS LP Line"): Text
    var
        LabelBuilder: Codeunit "DOPSWHS LP Label Builder";
        Item: Record Item;
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        DescriptionText: Text;
        TotalQuantity: Decimal;
        QrData: Text;
        TotalText: Text;
        PalletText: Text;
        LotText: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        Bars: Integer;
        EnglishText: Codeunit "DOPSWHS Label English";
        Title: Text;
        PartText: Text;
        QrCaption: Text;
        NoText: Text;
    begin
        Title := 'MADDE TANIMLAMA ETİKETİ';
        PartText := LPLine."Item No.";
        QrCaption := 'QR = LP NO';
        if Item.Get(LPLine."Item No.") then
            DescriptionText := Item.Description;
        TotalQuantity := LPLine."Source Document Quantity";
        if TotalQuantity = 0 then
            TotalQuantity := LPLine.Quantity;

        TotalText := StrSubstNo('TOPLAM MAL KABUL: %1 %2', TotalQuantity, LPLine."Unit of Measure");
        PalletText := StrSubstNo('%1 MİKTARI: %2 %3', LabelBuilder.KindWord(LP), LPLine.Quantity, LPLine."Unit of Measure");
        if EnglishText.IsProductionLp(LP."No.") then begin
            Title := 'ITEM LABEL';
            QrCaption := '';
            if Item."No." <> '' then
                DescriptionText := EnglishText.Description(Item);
            TotalText := StrSubstNo('TOTAL: %1 %2', EnglishText.Number(TotalQuantity), EnglishText.Uom(LPLine."Unit of Measure"));
            PalletText := StrSubstNo('%1 QTY: %2 %3', EnglishText.Kind(LabelBuilder.KindWord(LP)), EnglishText.Number(LPLine.Quantity), EnglishText.Uom(LPLine."Unit of Measure"));
        end;
        if LPLine."Lot No." <> '' then
            if QrCaption = '' then
                LotText := 'PTN: ' + LPLine."Lot No."
            else
                LotText := 'LOT: ' + LPLine."Lot No.";

        NoText := LP."No.";
        if QrCaption = '' then
            NoText := EnglishText.Kind(LabelBuilder.KindWord(LP)) + ': ' + EnglishText.NumberOnly(LP."No.");
        QrData := LP."No.";
        if QrData = '' then
            QrData := LPLine."Lot No.";
        if QrData = '' then
            QrData := LPLine."Item No.";

        Canvas.Init();
        Zpl := Canvas.Frame(Title, NoText, QrData, QrCaption, X, ColumnWidth, Y);
        NoFont := Canvas.FitFont(PartText, ColumnWidth, Canvas.BigFont() - 8, 28);
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, PartText);
        Y += NoFont + 6;
        Canvas.WrapText(DescriptionText, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont()), 1, Lines);
        if Lines.Count() > 0 then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, Lines.Get(1));
            Y += Canvas.Pitch() - 2;
        end;
        if LotText <> '' then begin
            Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(LotText, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
            Y += Canvas.Pitch() - 2;
        end;
        Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(TotalText, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
        Y += Canvas.SmallFont() + 6;
        Zpl += Canvas.Write(X, Y, Canvas.QtyFont(), ColumnWidth, CopyStr(PalletText, 1, Canvas.MaxChars(ColumnWidth, Canvas.QtyFont())));
        Y += Canvas.QtyFont() + 8;
        if LP."No." <> '' then begin
            Bars := Canvas.LabelHeight() - Canvas.Margin() - Y;
            if Bars >= 30 then
                Zpl += Canvas.Code128(X, Y, Bars, LP."No.", ColumnWidth, false);
        end;
        exit(Zpl + Canvas.Finish());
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
            Error('The scanned barcode test PDF could not be rendered.');
        if not TempBlob.HasValue() then
            Error('The scanned barcode test produced an empty PDF.');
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
        if not LpQrReport.SaveAs('', ReportFormat::Pdf, PdfOutStream) then
            Error('The LP QR PDF could not be rendered.');
        if not TempBlob.HasValue() then
            Error('The LP QR report produced an empty PDF.');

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
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        TempBlob: Codeunit "Temp Blob";
        ZplInStream: InStream;
        OutStream: OutStream;
        ResolvedPrinter: Code[20];
        JobId: Integer;
    begin
        if Copies > 10 then
            Error('A print job cannot exceed 10 copies.');
        Setup.Get('');

        if Setup."Print Channel" in [Setup."Print Channel"::SelfHosted, Setup."Print Channel"::AzureDirect] then begin
            GuardLicense().GuardFeature(Enum::"DOPSWHS License Feature"::PrintBridge);
            ResolvedPrinter := ResolveSelfHostedPrinter(PrinterId, Usage, Copies);
            if ResolvedPrinter = '' then
                Error('No WMS bridge printer is mapped for %1 label printing. Configure Device Printer Mapping or pass a Printer Code.', LabelName);
            if Setup."Print Channel" = Setup."Print Channel"::AzureDirect then begin
                TempBlob.CreateOutStream(OutStream, TextEncoding::UTF8);
                OutStream.WriteText(Zpl);
                TempBlob.CreateInStream(ZplInStream);
                JobId := SelfHosted.EnqueueStreamForImmediateDispatch(
                    SourceDoc, 0, ResolvedPrinter, Enum::"DOPSWHS Print Format"::ZPL,
                    ZplInStream, Copies, '');
                // Explicit terminal actions go to Service Bus in this request;
                // the one-minute worker remains only as the recovery path.
                Commit();
                AzureBridge.DispatchJob(JobId);
                Commit();
                Queue.Get(JobId);
                if Queue.Status in [Queue.Status::Queued, Queue.Status::Failed] then
                    Error('The %1 label job was saved but Azure dispatch failed: %2', LabelName, Queue."Last Error");
            end else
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

    /// <summary>
    /// 4x2" (812x406 dots, 203 dpi) item label: header band, large item number,
    /// two-line description, base unit, Code128 + QR. Both barcodes carry the bare
    /// item number, which the terminal resolves as an item by default.
    /// </summary>
    /// <summary>
    /// Item label: item no. at the largest size that fits the text column,
    /// description on up to two lines, unit and GTIN, Code128 + QR carrying the
    /// bare item no. Laid out on the configured label canvas (Setup label size,
    /// 80x40 mm at DKÇ) so nothing is cut off on the right or at the bottom.
    /// </summary>
    procedure BuildItemZpl(var Item: Record Item): Text
    begin
        exit(BuildItemBinZpl(Item, '', 0));
    end;

    local procedure BuildItemBinZpl(var Item: Record Item; BinCode: Text; Sequence: Integer): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Line: Text;
        UnitText: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
        NoWidth: Integer;
        TextFont: Integer;
    begin
        Canvas.Init();
        // DKÇ (16 Eyl 2026): no caption under the item QR.
        if BinCode = '' then
            Zpl := Canvas.Frame('ÜRÜN ETİKETİ', CompanyProperty.DisplayName(), Item."No.", '', 34, X, ColumnWidth, Y)
        else
            Zpl := Canvas.Frame('ÜRÜN / GÖZ', 'SIRA: ' + Format(Sequence, 0, 9), Item."No.", '', 34, X, ColumnWidth, Y);
        // DKÇ (20 Eki 2026): "etiket küçük kaldı, biraz büyüt" — 80x40'ta altta
        // ~1 cm boş kalıyordu. QR %34, ürün no ve açıklama birer kademe büyük,
        // barkod yüksekliğin %36'sına kadar uzar. Uzun ürün no yine sığdırılır.
        TextFont := Canvas.NormalFont() + 4;
        // DKÇ (17 Eyl 2026): "ürün no çok büyük, uzunsa sığmıyor". Smaller
        // preferred size, measured glyph widths; if even the small font is too
        // wide the glyphs are condensed so the number never overprints.
        NoFont := Canvas.FitFontMeasured(Item."No.", ColumnWidth, Canvas.ItemNoFont() + 8, Canvas.SmallFont());
        NoWidth := Canvas.FitFontMeasured(Item."No.", ColumnWidth, NoFont, 10);
        Zpl += Canvas.WriteSized(X, Y, NoFont, NoWidth, ColumnWidth, Item."No.");
        Y += NoFont + 8;
        if BinCode <> '' then begin
            Zpl += Canvas.Write(X, Y, TextFont, ColumnWidth, 'GÖZ: ' + BinCode);
            Y += TextFont + 6;
        end;
        Canvas.WrapText(Item.Description, Canvas.MaxChars(ColumnWidth, TextFont), 2, Lines);
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, TextFont, ColumnWidth, Line);
            Y += TextFont + 6;
        end;
        UnitText := 'BİRİM: ' + Item."Base Unit of Measure";
        if Item.GTIN <> '' then
            UnitText += '   GTIN: ' + Item.GTIN;
        Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(UnitText, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
        Y += Canvas.SmallFont() + 8;
        Zpl += Canvas.Code128(X, Y, Canvas.BarHeightToBottom(Y, true, 36), Item."No.", ColumnWidth, true);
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
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        CodeFont: Integer;
        CodeWidth: Integer;
        CodeMax: Integer;
        FitWidth: Integer;
    begin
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
        if not Report.SaveAs(ReportId, '', ReportFormat::Pdf, PdfOutStream, SourceRecord) then
            Error('Report %1 could not be rendered as PDF.', ReportId);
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

    procedure PrintExternalPdf(SourceDoc: Code[50]; PrinterId: Code[50]; PdfStream: InStream): Integer
    begin
        EnsureDocumentPrinter(PrinterId, Enum::"DOPSWHS IWX Report Usage"::PostedShipment);
        exit(EnqueuePdf(SourceDoc, 0, PrinterId, 1, Enum::"DOPSWHS IWX Report Usage"::PostedShipment, PdfStream));
    end;

    procedure IsDocumentPrinterConfigured(PrinterId: Code[50]; Usage: Enum "DOPSWHS IWX Report Usage"): Boolean
    var
        Setup: Record "DOPSWHS Setup";
        Printer: Record "DOPSWHS Printer";
        AzureBridge: Codeunit "DOPSWHS Azure Print Bridge";
        ResolvedPrinter: Code[20];
    begin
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
            if StrLen(Candidate) <= MaxStrLen(Printer."Code") then
                if Printer.Get(CopyStr(Candidate, 1, MaxStrLen(Printer."Code"))) then
                    if Printer.Active then begin
                        if Copies <= 0 then
                            Copies := Printer."Default Copies";
                        if Copies <= 0 then
                            Copies := 1;
                        if Copies > 10 then
                            Error('A print job cannot exceed 10 copies.');
                        exit(Printer."Code");
                    end;
        end;
        RequestedCopies := Copies;
        if SelfHosted.ResolvePrinterAndCopies(CopyStr(UserId(), 1, 50), Usage, RequestedCopies, ResolvedCode, Copies) then
            exit(ResolvedCode);
        if Usage in [Usage::Item, Usage::Bin] then
            if SelfHosted.ResolvePrinterAndCopies(CopyStr(UserId(), 1, 50), Enum::"DOPSWHS IWX Report Usage"::LpLabel, RequestedCopies, ResolvedCode, Copies) then
                exit(ResolvedCode);
        // Never route a PDF document to an arbitrary ZPL label printer.
        if Usage in [Usage::Receipt, Usage::PostedShipment, Usage::PackReceipt] then
            exit('');
        // Fallback: If candidate printer became inactive after print agent selection,
        // or no explicit mapping exists, pick the active ZPL printer.
        Printer.Reset();
        Printer.SetRange(Active, true);
        Printer.SetRange(Format, Printer.Format::ZPL);
        if Printer.FindFirst() then begin
            if Copies <= 0 then
                Copies := Printer."Default Copies";
            if Copies <= 0 then
                Copies := 1;
            exit(Printer.Code);
        end;
        exit('');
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
}
