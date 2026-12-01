/// <summary>
/// Template-driven ZPL label designs for license plates (EMU/DKÇ, 15 Eyl 2026).
/// One "Print label" per LP: the LP template decides the design (pallet /
/// carton / box / sack / standard), whether the inner layers (contents) are
/// listed and how many copies are printed. Every design is laid out on the
/// label canvas configured in Setup (codeunit "DOPSWHS Label Canvas", 80x40 mm
/// at DKÇ by default; 16 Eyl 2026) and carries a QR with the LP number (the
/// terminal reopens the exact record) and a Code128 with the SSCC once the LP
/// was stopped, otherwise with the LP number.
/// </summary>
codeunit 72302 "DOPSWHS LP Label Builder"
{
    Access = Public;
    Permissions =
        tabledata "DOPSWHS LP Header" = R,
        tabledata "DOPSWHS LP Line" = R,
        tabledata "DOPSWHS LP Template" = R,
        tabledata Item = R;

    var
        EnglishText: Codeunit "DOPSWHS Label English";
        English: Boolean;

    procedure BuildZpl(var LP: Record "DOPSWHS LP Header"): Text
    var
        Template: Record "DOPSWHS LP Template";
        Design: Enum "DOPSWHS LP Label Design";
    begin
        English := EnglishText.IsProductionLp(LP."No.");
        ResolveTemplate(LP, Template);
        Design := ResolveDesign(Template);
        case Design of
            Design::Pallet:
                exit(BuildPalletZpl(LP, Template));
            Design::Carton:
                exit(BuildCartonZpl(LP, Template));
            Design::Box:
                exit(BuildBoxZpl(LP, Template));
            Design::Sack:
                exit(BuildSackZpl(LP, Template));
            else
                exit(BuildStandardZpl(LP));
        end;
    end;

    /// <summary>True when the template routes the label to an RDLC report (PDF document printer).</summary>
    procedure UsesReportLayout(var LP: Record "DOPSWHS LP Header"; var ReportId: Integer): Boolean
    var
        Template: Record "DOPSWHS LP Template";
    begin
        Clear(ReportId);
        if not ResolveTemplate(LP, Template) then
            exit(false);
        if Template."Label Design" <> Template."Label Design"::Report then
            exit(false);
        ReportId := Template."Label Report ID";
        exit(ReportId <> 0);
    end;

    /// <summary>Copies configured on the LP template; at least one.</summary>
    procedure ResolveCopies(var LP: Record "DOPSWHS LP Header"): Integer
    var
        Template: Record "DOPSWHS LP Template";
    begin
        if ResolveTemplate(LP, Template) and (Template."Label Copies" > 0) then
            exit(Template."Label Copies");
        exit(1);
    end;

    procedure ResolveDesign(Template: Record "DOPSWHS LP Template"): Enum "DOPSWHS LP Label Design"
    begin
        if Template."Label Design" <> Template."Label Design"::ByContainerKind then
            exit(Template."Label Design");
        case Template."Container Kind" of
            Template."Container Kind"::Pallet:
                exit(Enum::"DOPSWHS LP Label Design"::Pallet);
            Template."Container Kind"::Carton:
                exit(Enum::"DOPSWHS LP Label Design"::Carton);
            Template."Container Kind"::Box:
                exit(Enum::"DOPSWHS LP Label Design"::Box);
            Template."Container Kind"::Sack:
                exit(Enum::"DOPSWHS LP Label Design"::Sack);
            else
                exit(Enum::"DOPSWHS LP Label Design"::Standard);
        end;
    end;

    /// <summary>Caption of the container kind for labels and packing lists ('' when unspecified).</summary>
    procedure ContainerKindCaption(LpNo: Code[20]): Text
    var
        LP: Record "DOPSWHS LP Header";
        Template: Record "DOPSWHS LP Template";
    begin
        if not LP.Get(LpNo) then
            exit('');
        if not ResolveTemplate(LP, Template) then
            exit('');
        if Template."Container Kind" = Template."Container Kind"::Unspecified then
            exit('');
        exit(Format(Template."Container Kind"));
    end;

    /// <summary>
    /// Etikette taşıyıcının adı: şablonun taşıyıcı türü (Kutu, Koli, Palet...), tür
    /// belirtilmemişse şablon kodu/açıklamasındaki KUTU, KOLİ, PALET, ÇUVAL; hiçbiri
    /// yoksa 'LP'. Büyük harf döner (ör. 'KUTU').
    /// </summary>
    procedure KindWord(var LP: Record "DOPSWHS LP Header"): Text
    var
        Template: Record "DOPSWHS LP Template";
        Hint: Text;
    begin
        if not ResolveTemplate(LP, Template) then
            exit('LP');
        case Template."Container Kind" of
            Template."Container Kind"::Pallet:
                exit('PALET');
            Template."Container Kind"::Carton:
                exit('KOLİ');
            Template."Container Kind"::Box:
                exit('KUTU');
            Template."Container Kind"::Sack:
                exit('ÇUVAL');
            Template."Container Kind"::Tote:
                exit('SEPET');
        end;
        Hint := UpperCase(Template.Code + ' ' + Template.Description);
        if Hint.Contains('KUTU') or Hint.Contains('BOX') then
            exit('KUTU');
        if Hint.Contains('KASA') then
            exit('KASA');
        if Hint.Contains('KOLİ') or Hint.Contains('KOLI') then
            exit('KOLİ');
        if Hint.Contains('ÇUVAL') or Hint.Contains('CUVAL') then
            exit('ÇUVAL');
        if Hint.Contains('PALET') or Hint.Contains('PALLET') then
            exit('PALET');
        exit('LP');
    end;

    procedure ResolveTemplate(var LP: Record "DOPSWHS LP Header"; var Template: Record "DOPSWHS LP Template"): Boolean
    begin
        Clear(Template);
        if LP."LP Template Code" = '' then
            exit(false);
        exit(Template.Get(LP."LP Template Code"));
    end;

    // ------------------------------------------------------------------
    // Designs
    // ------------------------------------------------------------------

    /// <summary>Standard LP: number, first item, lot, quantity, Code128 (SSCC or LP), footer, QR.</summary>
    local procedure BuildStandardZpl(var LP: Record "DOPSWHS LP Header"): Text
    var
        Kind: Text;
        Content: Record "DOPSWHS LP Line";
        Item: Record Item;
        Canvas: Codeunit "DOPSWHS Label Canvas";
        ItemText: Text;
        LotText: Text;
        QtyText: Text;
        Zpl: Text;
        LineCount: Integer;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
    begin
        Content.SetRange("LP No.", LP."No.");
        Content.SetFilter("Item No.", '<>%1', '');
        if Content.FindSet() then begin
            repeat
                LineCount += 1;
                if LineCount = 1 then begin
                    ItemText := Content."Item No.";
                    if Item.Get(Content."Item No.") then
                        ItemText += '  ' + ItemName(Item);
                    QtyText := StrSubstNo(L('MİKTAR: %1 %2', 'QTY: %1 %2'), Qty(Content.Quantity), Unit(Content."Unit of Measure"));
                    if Content."Lot No." <> '' then
                        LotText := LotPrefix() + Content."Lot No.";
                end;
            until Content.Next() = 0;
            if LineCount > 1 then begin
                if LotText <> '' then
                    LotText += '   ';
                LotText += StrSubstNo(L('+%1 DİĞER SATIR', '+%1 MORE LINES'), LineCount - 1);
            end;
        end else
            // DKC (26 Kas 2026): kutuları üstüne konmuş palet boş değildir.
            if not ChildBoxSummary(LP, ItemText, LotText, QtyText) then
                QtyText := L('BOŞ TAŞIYICI', 'EMPTY CARRIER');

        Canvas.Init();
        Kind := KindWord(LP);
        if English then
            Kind := EnglishText.Kind(Kind);
        if Kind = 'LP' then
            Kind := L('LP ETİKETİ', 'LABEL')
        else
            Kind += L(' / LP ETİKETİ', '');
        Zpl := Canvas.Frame(Kind, PlaceText(LP), LP."No.", L('QR = LP NO', ''), X, ColumnWidth, Y);
        NoFont := Canvas.FitFont(DisplayNo(LP, LP."No."), ColumnWidth, Canvas.BigFont(), 28);
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, DisplayNo(LP, LP."No."));
        Y += NoFont + 6;
        Zpl += TextLine(Canvas, X, Y, ColumnWidth, ItemText);
        Zpl += TextLine(Canvas, X, Y, ColumnWidth, LotText);
        // Miktar ve birim kesilmesin: sığmazsa yazı küçülür.
        NoFont := Canvas.FitFont(QtyText, ColumnWidth, Canvas.QtyFont(), Canvas.SmallFont());
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, CopyStr(QtyText, 1, Canvas.MaxChars(ColumnWidth, NoFont)));
        Y += NoFont + 8;
        Zpl += Barcode(Canvas, LP, X, Y, ColumnWidth);
        Zpl += Canvas.FooterLine(X, ColumnWidth, FooterText(LP));
        exit(Zpl + Canvas.Finish());
    end;

    /// <summary>
    /// Pallet: big LP number, contents (inner layers) or a summary, totals,
    /// Code128 (SSCC once stopped, printed in clear under the bars) and QR.
    /// </summary>
    local procedure BuildPalletZpl(var LP: Record "DOPSWHS LP Header"; Template: Record "DOPSWHS LP Template"): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Zpl: Text;
        TotalsText: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
    begin
        Canvas.Init();
        CollectContent(LP, Canvas.MaxContentLines(), Template."Label Includes Contents", Lines, TotalsText);
        Zpl := Canvas.Frame(L('PALET', 'PALLET'), PlaceText(LP), LP."No.", L('QR = LP NO', ''), X, ColumnWidth, Y);
        NoFont := Canvas.FitFont(DisplayNo(LP, LP."No."), ColumnWidth, Canvas.BigFont() - 8, 28);
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, DisplayNo(LP, LP."No."));
        Y += NoFont + 6;
        Zpl += ContentLines(Canvas, X, Y, ColumnWidth, Lines);
        Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(TotalsText, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
        Y += Canvas.Pitch();
        Zpl += Barcode(Canvas, LP, X, Y, ColumnWidth);
        Zpl += Canvas.FooterLine(X, ColumnWidth, FooterText(LP));
        exit(Zpl + Canvas.Finish());
    end;

    /// <summary>Carton: LP number, the pallet it sits on, contents/summary, Code128, QR.</summary>
    local procedure BuildCartonZpl(var LP: Record "DOPSWHS LP Header"; Template: Record "DOPSWHS LP Template"): Text
    begin
        exit(BuildInnerContainerZpl(LP, Template, L('KOLİ', 'CARTON'), L('PALET', 'PALLET')));
    end;

    /// <summary>Box: like the carton but names the carton/pallet it belongs to.</summary>
    local procedure BuildBoxZpl(var LP: Record "DOPSWHS LP Header"; Template: Record "DOPSWHS LP Template"): Text
    begin
        exit(BuildInnerContainerZpl(LP, Template, L('KUTU', 'BOX'), L('ÜST KAP', 'PARENT')));
    end;

    local procedure BuildInnerContainerZpl(var LP: Record "DOPSWHS LP Header"; Template: Record "DOPSWHS LP Template"; Title: Text; ParentCaption: Text): Text
    var
        Canvas: Codeunit "DOPSWHS Label Canvas";
        Lines: List of [Text];
        Zpl: Text;
        ParentText: Text;
        TotalsText: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
    begin
        Canvas.Init();
        // Inner containers always show at least the first item: a box label
        // without its content is useless on the shelf.
        CollectContent(LP, Canvas.MaxContentLines(), true, Lines, TotalsText);
        if not Template."Label Includes Contents" then
            while Lines.Count() > 1 do
                Lines.RemoveAt(Lines.Count());
        if LP."Parent LP No." <> '' then
            ParentText := ParentCaption + ': ' + ShortNo(LP."Parent LP No.") + ParentKindSuffix(LP."Parent LP No.")
        else
            ParentText := ParentCaption + ': —';

        Zpl := Canvas.Frame(Title, PlaceText(LP), LP."No.", L('QR = LP NO', ''), X, ColumnWidth, Y);
        NoFont := Canvas.FitFont(DisplayNo(LP, LP."No."), ColumnWidth, Canvas.BigFont() - 8, 28);
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, DisplayNo(LP, LP."No."));
        Y += NoFont + 6;
        Zpl += Canvas.Write(X, Y, Canvas.NormalFont() - 2, ColumnWidth, CopyStr(ParentText, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont() - 2)));
        Y += Canvas.Pitch() - 4;
        Zpl += ContentLines(Canvas, X, Y, ColumnWidth, Lines);
        Zpl += Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(TotalsText, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
        Y += Canvas.Pitch();
        Zpl += Barcode(Canvas, LP, X, Y, ColumnWidth);
        Zpl += Canvas.FooterLine(X, ColumnWidth, FooterText(LP));
        exit(Zpl + Canvas.Finish());
    end;

    /// <summary>Sack: one item, its lot / expiry and the net quantity in large type.</summary>
    local procedure BuildSackZpl(var LP: Record "DOPSWHS LP Header"; Template: Record "DOPSWHS LP Template"): Text
    var
        Content: Record "DOPSWHS LP Line";
        Item: Record Item;
        Canvas: Codeunit "DOPSWHS Label Canvas";
        ItemText: Text;
        LotText: Text;
        NetText: Text;
        Zpl: Text;
        X: Integer;
        ColumnWidth: Integer;
        Y: Integer;
        NoFont: Integer;
    begin
        Content.SetRange("LP No.", LP."No.");
        Content.SetFilter("Item No.", '<>%1', '');
        if Content.FindFirst() then begin
            ItemText := Content."Item No.";
            if Item.Get(Content."Item No.") then
                ItemText += '  ' + ItemName(Item);
            if Content."Lot No." <> '' then
                LotText := LotPrefix() + Content."Lot No.";
            if Content."Expiration Date" <> 0D then
                LotText += L('   SKT ', '   EXP ') + Format(Content."Expiration Date", 0, '<Day,2>.<Month,2>.<Year4>');
            NetText := StrSubstNo('NET: %1 %2', Qty(Content.Quantity), Unit(Content."Unit of Measure"));
            if Content.Count() > 1 then
                NetText += StrSubstNo(L('  (+%1 satır)', '  (+%1 lines)'), Content.Count() - 1);
        end else
            NetText := L('BOŞ ÇUVAL', 'EMPTY SACK');

        Canvas.Init();
        Zpl := Canvas.Frame(L('ÇUVAL', 'SACK'), PlaceText(LP), LP."No.", L('QR = LP NO', ''), X, ColumnWidth, Y);
        NoFont := Canvas.FitFont(DisplayNo(LP, LP."No."), ColumnWidth, Canvas.BigFont() - 8, 28);
        Zpl += Canvas.Write(X, Y, NoFont, ColumnWidth, DisplayNo(LP, LP."No."));
        Y += NoFont + 6;
        Zpl += TextLine(Canvas, X, Y, ColumnWidth, ItemText);
        Zpl += TextLine(Canvas, X, Y, ColumnWidth, LotText);
        Zpl += Canvas.Write(X, Y, Canvas.QtyFont(), ColumnWidth, CopyStr(NetText, 1, Canvas.MaxChars(ColumnWidth, Canvas.QtyFont())));
        Y += Canvas.QtyFont() + 8;
        Zpl += Barcode(Canvas, LP, X, Y, ColumnWidth);
        Zpl += Canvas.FooterLine(X, ColumnWidth, FooterText(LP));
        exit(Zpl + Canvas.Finish());
    end;

    // ------------------------------------------------------------------
    // Layout helpers
    // ------------------------------------------------------------------

    /// <summary>Normal-font line truncated to the column; advances Y when something was written.</summary>
    local procedure TextLine(var Canvas: Codeunit "DOPSWHS Label Canvas"; X: Integer; var Y: Integer; ColumnWidth: Integer; Value: Text): Text
    var
        Zpl: Text;
    begin
        if Value = '' then
            exit('');
        Zpl := Canvas.Write(X, Y, Canvas.NormalFont(), ColumnWidth, CopyStr(Value, 1, Canvas.MaxChars(ColumnWidth, Canvas.NormalFont())));
        Y += Canvas.Pitch() - 2;
        exit(Zpl);
    end;

    /// <summary>Content lines in the small font; advances Y.</summary>
    local procedure ContentLines(var Canvas: Codeunit "DOPSWHS Label Canvas"; X: Integer; var Y: Integer; ColumnWidth: Integer; Lines: List of [Text]): Text
    var
        Zpl: Text;
        Line: Text;
    begin
        foreach Line in Lines do begin
            Zpl += Canvas.Write(X, Y, Canvas.SmallFont(), ColumnWidth, CopyStr(Line, 1, Canvas.MaxChars(ColumnWidth, Canvas.SmallFont())));
            Y += Canvas.SmallFont() + 4;
        end;
        exit(Zpl);
    end;

    /// <summary>
    /// Code128 from Y down to the footer: the SSCC once the LP was stopped
    /// (printed in clear under the bars, it appears nowhere else), otherwise
    /// the LP number without the clear text (it is already the headline).
    /// </summary>
    local procedure Barcode(var Canvas: Codeunit "DOPSWHS Label Canvas"; var LP: Record "DOPSWHS LP Header"; X: Integer; Y: Integer; ColumnWidth: Integer): Text
    var
        Human: Boolean;
    begin
        Human := LP.SSCC <> '';
        exit(Canvas.Code128(X, Y, Canvas.BarHeightAboveFooter(Y, Human), BarcodeData(LP), ColumnWidth, Human));
    end;

    // ------------------------------------------------------------------
    // Content
    // ------------------------------------------------------------------

    /// <summary>
    /// Up to MaxLines content lines: nested LPs first ("LP000045 KOLİ · 12 ADET"),
    /// then item lines ("AB.00175 · Lot A101296 · 6000 ADET"). When the label
    /// must not list contents, only the totals line is produced.
    /// </summary>
    local procedure CollectContent(var LP: Record "DOPSWHS LP Header"; MaxLines: Integer; IncludeContents: Boolean; var Lines: List of [Text]; var TotalsText: Text)
    var
        Content: Record "DOPSWHS LP Line";
        Child: Record "DOPSWHS LP Header";
        ItemCount: Integer;
        ChildCount: Integer;
        TotalQty: Decimal;
        Uom: Code[10];
        MixedUom: Boolean;
        Hidden: Integer;
        LineText: Text;
        SummaryItem: Text;
        SummaryLot: Text;
    begin
        Clear(Lines);
        Content.SetRange("LP No.", LP."No.");
        if Content.FindSet() then
            repeat
                if Content."Child LP No." <> '' then begin
                    ChildCount += 1;
                    if Child.Get(Content."Child LP No.") then begin
                        Child.CalcFields("Total Quantity");
                        LineText := ShortNo(Content."Child LP No.") + ' ' + KindCaption(Child."No.") + ' · ' + Qty(Child."Total Quantity");
                    end else
                        LineText := ShortNo(Content."Child LP No.");
                    if IncludeContents and (Lines.Count() < MaxLines) then
                        Lines.Add(LineText)
                    else
                        if IncludeContents then
                            Hidden += 1;
                end else
                    if Content."Item No." <> '' then begin
                        ItemCount += 1;
                        TotalQty += Content.Quantity;
                        if Uom = '' then
                            Uom := Content."Unit of Measure"
                        else
                            if Uom <> Content."Unit of Measure" then
                                MixedUom := true;
                        LineText := Content."Item No.";
                        if Content."Lot No." <> '' then
                            LineText += L(' · Lot ', ' · PTN: ') + Content."Lot No.";
                        if Content."Serial No." <> '' then
                            LineText += ' · SN ' + Content."Serial No.";
                        LineText += ' · ' + Qty(Content.Quantity) + ' ' + Unit(Content."Unit of Measure");
                        if IncludeContents and (Lines.Count() < MaxLines) then
                            Lines.Add(LineText)
                        else
                            if IncludeContents then
                                Hidden += 1;
                    end;
            until Content.Next() = 0;
        if Hidden > 0 then
            Lines.Add(StrSubstNo(L('+%1 satır daha', '+%1 more lines'), Hidden));

        if (ItemCount = 0) and (ChildCount = 0) then begin
            if ChildBoxSummary(LP, SummaryItem, SummaryLot, TotalsText) then begin
                if IncludeContents then begin
                    if SummaryItem <> '' then
                        Lines.Add(SummaryItem);
                    if SummaryLot <> '' then
                        Lines.Add(SummaryLot);
                end;
            end else
                TotalsText := L('BOŞ TAŞIYICI', 'EMPTY CARRIER');
        end else begin
            if ChildCount > 0 then
                TotalsText := StrSubstNo(L('%1 KAP', '%1 CONTAINERS'), ChildCount);
            if ItemCount > 0 then begin
                if TotalsText <> '' then
                    TotalsText += ' · ';
                if MixedUom then
                    TotalsText += StrSubstNo(L('%1 ÜRÜN SATIRI', '%1 ITEM LINES'), ItemCount)
                else
                    TotalsText += StrSubstNo(L('%1 ÜRÜN · %2 %3', '%1 ITEM · %2 %3'), ItemCount, Qty(TotalQty), Unit(Uom));
            end;
        end;
        if LP."Weight kg" <> 0 then
            TotalsText += StrSubstNo(' · %1 kg', LP."Weight kg");
    end;

    /// <summary>
    /// Üstüne kutu LP'leri konmuş palet ("Parent LP No." ile bağlı kutular): ürün, lot ve
    /// "3 KUTU · 300 ADET" özeti. Kutusu yoksa false.
    /// </summary>
    local procedure ChildBoxSummary(var LP: Record "DOPSWHS LP Header"; var ItemText: Text; var LotText: Text; var QtyText: Text): Boolean
    var
        Child: Record "DOPSWHS LP Header";
        Line: Record "DOPSWHS LP Line";
        Item: Record Item;
        Lots: List of [Text];
        FirstItem: Code[20];
        Uom: Code[10];
        Boxes: Integer;
        Total: Decimal;
        MixedItem: Boolean;
        MixedUom: Boolean;
    begin
        Child.SetRange("Parent LP No.", LP."No.");
        if not Child.FindSet() then
            exit(false);
        repeat
            Boxes += 1;
            Line.SetRange("LP No.", Child."No.");
            Line.SetFilter("Item No.", '<>%1', '');
            if Line.FindSet() then
                repeat
                    if FirstItem = '' then
                        FirstItem := Line."Item No."
                    else
                        if FirstItem <> Line."Item No." then
                            MixedItem := true;
                    if Uom = '' then
                        Uom := Line."Unit of Measure"
                    else
                        if Uom <> Line."Unit of Measure" then
                            MixedUom := true;
                    Total += Line.Quantity;
                    if (Line."Lot No." <> '') and not Lots.Contains(Line."Lot No.") then
                        Lots.Add(Line."Lot No.");
                until Line.Next() = 0;
        until Child.Next() = 0;
        if MixedItem then
            ItemText := L('KARIŞIK ÜRÜN', 'MIXED ITEMS')
        else
            if FirstItem <> '' then begin
                ItemText := FirstItem;
                if Item.Get(FirstItem) then
                    ItemText += '  ' + ItemName(Item);
            end;
        case Lots.Count() of
            0:
                LotText := '';
            1:
                LotText := LotPrefix() + Lots.Get(1);
            else
                LotText := StrSubstNo(L('%1 LOT', '%1 PTN'), Lots.Count());
        end;
        QtyText := StrSubstNo(L('%1 KUTU', '%1 BOXES'), Boxes);
        if (Total <> 0) and not MixedUom then
            QtyText += StrSubstNo(' · %1 %2', Qty(Total), Unit(Uom));
        exit(true);
    end;

    local procedure L(Turkish: Text; EnglishValue: Text): Text
    begin
        if English then
            exit(EnglishValue);
        exit(Turkish);
    end;

    local procedure LotPrefix(): Text
    begin
        exit(L('LOT: ', 'PTN: '));
    end;

    /// <summary>İngilizce etikette "LP000619" yerine "BOX: 000619" / "PALLET: 000443"; QR ve barkod değişmez.</summary>
    local procedure DisplayNo(var LP: Record "DOPSWHS LP Header"; LpNo: Text): Text
    var
        Kind: Text;
    begin
        if not English then
            exit(LpNo);
        Kind := EnglishText.Kind(KindWord(LP));
        if Kind in ['', 'LP'] then
            Kind := 'BOX';
        exit(Kind + ': ' + EnglishText.NumberOnly(LpNo));
    end;

    local procedure ItemName(Item: Record Item): Text
    begin
        if English then
            exit(EnglishText.Description(Item));
        exit(Item.Description);
    end;

    local procedure Unit(UomCode: Text): Text
    begin
        if English then
            exit(EnglishText.Uom(UomCode));
        exit(UomCode);
    end;

    local procedure Qty(Value: Decimal): Text
    begin
        // İngilizce etikette sayı oturum diline göre değişmesin: 21,600.5
        if English then
            exit(EnglishText.Number(Value));
        exit(Format(Value));
    end;

    local procedure ShortNo(LpNo: Text): Text
    begin
        if English then
            exit(EnglishText.NumberOnly(LpNo));
        exit(LpNo);
    end;

    local procedure KindCaption(LpNo: Code[20]): Text
    begin
        if English then
            exit(EnglishText.Kind(ContainerKindCaption(LpNo)));
        exit(ContainerKindCaption(LpNo));
    end;

    local procedure ParentKindSuffix(ParentLpNo: Code[20]): Text
    var
        Kind: Text;
    begin
        Kind := KindCaption(ParentLpNo);
        if Kind = '' then
            exit('');
        exit(' (' + Kind + ')');
    end;

    /// <summary>SSCC once the LP was stopped, otherwise the LP number.</summary>
    local procedure BarcodeData(var LP: Record "DOPSWHS LP Header"): Text
    begin
        if LP.SSCC <> '' then
            exit(LP.SSCC);
        exit(LP."No.");
    end;

    local procedure PlaceText(var LP: Record "DOPSWHS LP Header"): Text
    begin
        if LP."Bin Code" <> '' then
            exit(LP."Location Code" + ' / ' + LP."Bin Code");
        exit(LP."Location Code");
    end;

    local procedure FooterText(var LP: Record "DOPSWHS LP Header"): Text
    var
        Footer: Text;
    begin
        if English then
            Footer := 'REPORTED: ' + EnglishText.LpReportedText(LP."No.")
        else
            Footer := Format(LP."Built DateTime", 0, '<Day,2>.<Month,2>.<Year4> <Hours24>:<Minutes,2>');
        if LP."Weight kg" <> 0 then
            Footer += '   ' + Format(LP."Weight kg") + ' kg';
        if (LP."Length cm" <> 0) or (LP."Width cm" <> 0) or (LP."Height cm" <> 0) then
            Footer += '   ' + Format(LP."Length cm") + 'x' + Format(LP."Width cm") + 'x' + Format(LP."Height cm") + ' cm';
        if LP."Source Document No." <> '' then
            Footer += L('   Belge: ', '   Doc: ') + LP."Source Document No."
        else
            if (LP."Built By User" <> '') and not English then
                Footer += L('   Oluşturan: ', '   By: ') + LP."Built By User";
        exit(Footer);
    end;
}
