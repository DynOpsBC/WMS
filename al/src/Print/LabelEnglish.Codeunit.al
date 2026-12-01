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
