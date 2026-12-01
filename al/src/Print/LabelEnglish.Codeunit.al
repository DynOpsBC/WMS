/// <summary>
/// DKC (1 Ara 2026): üretimden çıkan ürünün etiketleri İngilizce basılır. Ürün adı önce
/// madde çevirisinden (ENU/ENG) gelir; çeviri yoksa adın başındaki Türkçe sınıf çevrilir.
/// </summary>
codeunit 72306 "DOPSWHS Label English"
{
    Access = Internal;
    InherentPermissions = X;
    InherentEntitlements = X;
    Permissions = tabledata Item = R, tabledata "Item Translation" = R, tabledata "Item Ledger Entry" = R,
        tabledata "DOPSWHS LP Header" = R, tabledata "DOPSWHS LP Line" = R;

    procedure Description(Item: Record Item): Text
    var
        Translation: Record "Item Translation";
    begin
        Translation.SetRange("Item No.", Item."No.");
        Translation.SetRange("Variant Code", '');
        Translation.SetFilter("Language Code", 'ENU|ENG|EN');
        Translation.SetFilter(Description, '<>%1', '');
        if Translation.FindFirst() then
            exit(Translation.Description);
        exit(Prefix(Prefix(Prefix(Item.Description, 'NİHAİ ÜRÜN', 'FINISHED PRODUCT'), 'YARI MAMUL', 'SEMI-FINISHED'), 'HAMMADDE', 'RAW MATERIAL'));
    end;

    procedure Uom(UomCode: Text): Text
    begin
        case UpperCase(UomCode) of
            'ADET', 'AD':
                exit('PCS');
            'KUTU':
                exit('BOX');
            'KOLİ', 'KOLI':
                exit('CARTON');
            'PALET':
                exit('PALLET');
            'METRE', 'MT':
                exit('M');
            'LİTRE', 'LITRE', 'LT':
                exit('L');
        end;
        exit(UomCode);
    end;

    /// <summary>21600.5 → "21,600.5"; oturum dilinden bağımsız.</summary>
    procedure Number(Value: Decimal): Text
    var
        Plain: Text;
        IntPart: Text;
        Fraction: Text;
        Result: Text;
        Pos: Integer;
    begin
        Plain := Format(Abs(Value), 0, 9);
        Pos := StrPos(Plain, '.');
        IntPart := Plain;
        if Pos > 0 then begin
            IntPart := CopyStr(Plain, 1, Pos - 1);
            Fraction := CopyStr(Plain, Pos);
        end;
        while StrLen(IntPart) > 3 do begin
            Result := ',' + CopyStr(IntPart, StrLen(IntPart) - 2) + Result;
            IntPart := CopyStr(IntPart, 1, StrLen(IntPart) - 3);
        end;
        Result := IntPart + Result + Fraction;
        if Value < 0 then
            Result := '-' + Result;
        exit(Result);
    end;

    /// <summary>Terminalin "21.600,5 ADET" metni → "21,600.5 PCS" (nokta/virgül yer değiştirir).</summary>
    procedure Quantity(QtyText: Text): Text
    var
        NumberPart: Text;
        UnitPart: Text;
        Pos: Integer;
    begin
        Pos := StrPos(QtyText, ' ');
        if Pos = 0 then
            exit(ConvertStr(QtyText, '.,', ',.'));
        NumberPart := CopyStr(QtyText, 1, Pos - 1);
        UnitPart := CopyStr(QtyText, Pos + 1);
        exit(ConvertStr(NumberPart, '.,', ',.') + ' ' + Uom(UnitPart));
    end;

    procedure Kind(TurkishKind: Text): Text
    begin
        case UpperCase(TurkishKind) of
            'PALET':
                exit('PALLET');
            'KOLİ', 'KOLI':
                exit('CARTON');
            'KUTU':
                exit('BOX');
            'KASA':
                exit('CRATE');
            'ÇUVAL', 'CUVAL':
                exit('SACK');
            'SEPET':
                exit('TOTE');
            'DİĞER', 'DIĞER', 'DİGER':
                exit('');
        end;
        exit(TurkishKind);
    end;

    /// <summary>LP000619 → 000619. Etikette "LP" yazmaz; QR ve barkod tam numarayı taşır.</summary>
    procedure NumberOnly(LpNo: Text): Text
    begin
        if LpNo.ToUpper().StartsWith('LP') and (StrLen(LpNo) > 2) then
            exit(CopyStr(LpNo, 3));
        exit(LpNo);
    end;

    /// <summary>Çıktının BC'ye bildirildiği an (Türkiye saati). Terminal hareket numarasını gönderir; göndermezse emrin o lottaki son çıktısı.</summary>
    procedure ReportedText(ItemNo: Text; LotNo: Text; OrderNo: Text; EntryNo: Integer): Text
    var
        Entry: Record "Item Ledger Entry";
    begin
        if EntryNo > 0 then
            if Entry.Get(EntryNo) and (Entry."Entry Type" = Entry."Entry Type"::Output) and (Entry."Item No." = ItemNo) then
                exit(LocalText(Entry.SystemCreatedAt));
        if FindOutput(Entry, ItemNo, LotNo, OrderNo, 0DT) then
            exit(LocalText(Entry.SystemCreatedAt));
        exit('');
    end;

    /// <summary>LP'deki (palette kutulardaki) ürünün en son çıktı bildirimi.</summary>
    procedure LpReportedText(LpNo: Code[20]): Text
    var
        Child: Record "DOPSWHS LP Header";
        Latest: DateTime;
    begin
        Latest := LineReported(LpNo);
        Child.SetRange("Parent LP No.", LpNo);
        if Child.FindSet() then
            repeat
                if LineReported(Child."No.") > Latest then
                    Latest := LineReported(Child."No.");
            until Child.Next() = 0;
        exit(LocalText(Latest));
    end;

    local procedure LineReported(LpNo: Code[20]): DateTime
    var
        Line: Record "DOPSWHS LP Line";
        Entry: Record "Item Ledger Entry";
        Latest: DateTime;
    begin
        Line.SetRange("LP No.", LpNo);
        Line.SetFilter("Item No.", '<>%1', '');
        if Line.FindSet() then
            repeat
                if not ((Line."Source Item Ledger Entry No." <> 0) and Entry.Get(Line."Source Item Ledger Entry No.") and
                        (Entry."Entry Type" = Entry."Entry Type"::Output))
                then
                    if not FindOutput(Entry, Line."Item No.", Line."Lot No.", '', Line.SystemCreatedAt) then
                        Clear(Entry);
                if Entry.SystemCreatedAt > Latest then
                    Latest := Entry.SystemCreatedAt;
            until Line.Next() = 0;
        exit(Latest);
    end;

    local procedure FindOutput(var Entry: Record "Item Ledger Entry"; ItemNo: Text; LotNo: Text; OrderNo: Text; NotAfter: DateTime): Boolean
    begin
        Entry.Reset();
        Entry.SetCurrentKey("Item No.", "Entry Type");
        Entry.SetRange("Item No.", CopyStr(ItemNo, 1, 20));
        Entry.SetRange("Entry Type", Entry."Entry Type"::Output);
        Entry.SetFilter(Quantity, '>0');
        if LotNo <> '' then
            Entry.SetRange("Lot No.", CopyStr(LotNo, 1, 50));
        if OrderNo <> '' then
            Entry.SetRange("Order No.", CopyStr(OrderNo, 1, 20));
        // Kutuya konan ürün, kutu satırından sonra bildirilmiş bir çıktı olamaz.
        if NotAfter <> 0DT then begin
            Entry.SetFilter(SystemCreatedAt, '<=%1', NotAfter);
            if Entry.FindLast() then
                exit(true);
            Entry.SetRange(SystemCreatedAt);
        end;
        exit(Entry.FindLast());
    end;

    /// <summary>gg.aa.yyyy ss:dd, Türkiye saati. Oturumun saat dilimi karışmasın diye UTC metninden hesaplanır.</summary>
    local procedure LocalText(At: DateTime): Text
    var
        Iso: Text;
    begin
        if At = 0DT then
            exit('');
        Iso := Format(At + 3 * 60 * 60 * 1000, 0, 9);
        exit(CopyStr(Iso, 9, 2) + '.' + CopyStr(Iso, 6, 2) + '.' + CopyStr(Iso, 1, 4) + ' ' + CopyStr(Iso, 12, 5));
    end;

    /// <summary>LP'nin ya da üstündeki kutuların içinde üretim çıkışı ürün/lot var mı.</summary>
    procedure IsProductionLp(LpNo: Code[20]): Boolean
    var
        Child: Record "DOPSWHS LP Header";
    begin
        if HasOutputLine(LpNo) then
            exit(true);
        Child.SetRange("Parent LP No.", LpNo);
        if Child.FindSet() then
            repeat
                if HasOutputLine(Child."No.") then
                    exit(true);
            until Child.Next() = 0;
        exit(false);
    end;

    local procedure HasOutputLine(LpNo: Code[20]): Boolean
    var
        Line: Record "DOPSWHS LP Line";
        Entry: Record "Item Ledger Entry";
    begin
        Line.SetRange("LP No.", LpNo);
        Line.SetFilter("Item No.", '<>%1', '');
        if Line.FindSet() then
            repeat
                Entry.Reset();
                Entry.SetCurrentKey("Item No.", "Entry Type");
                Entry.SetRange("Item No.", Line."Item No.");
                Entry.SetRange("Entry Type", Entry."Entry Type"::Output);
                if Line."Lot No." <> '' then
                    Entry.SetRange("Lot No.", Line."Lot No.");
                if not Entry.IsEmpty() then
                    exit(true);
            until Line.Next() = 0;
        exit(false);
    end;

    local procedure Prefix(Value: Text; Turkish: Text; English: Text): Text
    begin
        if UpperCase(Value).StartsWith(Turkish) then
            exit(English + CopyStr(Value, StrLen(Turkish) + 1));
        exit(Value);
    end;
}
