/// <summary>
/// Etiketi hangi operatörün bastığı. Terminal yazıcı kodunun sonuna "|OP0003" ekler;
/// Take kodu ayırıp saklar, yazıcı kodunu sade döndürür. Kuyruğa giren her ZPL etiketin
/// sağ alt köşesine kod basılır ve baskı işlem günlüğüne yazılır.
/// </summary>
codeunit 72305 "DOPSWHS Operator Context"
{
    Access = Internal;
    SingleInstance = true;
    InherentPermissions = X;
    InherentEntitlements = X;

    var
        CurrentCode: Code[6];
        SetAt: DateTime;

    procedure Take(PrinterId: Code[50]): Code[50]
    var
        LocalUser: Record "DOPSWHS Local User";
        Pos: Integer;
        Candidate: Text;
    begin
        CurrentCode := '';
        Pos := StrPos(PrinterId, '|');
        if Pos = 0 then
            exit(PrinterId);
        Candidate := CopyStr(PrinterId, Pos + 1);
        // Yalnız BC'de tanımlı ve açık operatörün kodu basılır.
        if StrLen(Candidate) = MaxStrLen(CurrentCode) then
            if FindOperator(CopyStr(Candidate, 1, 6), LocalUser) and not LocalUser.Disabled then begin
                CurrentCode := LocalUser."Operator Code";
                SetAt := CurrentDateTime();
            end;
        exit(CopyStr(CopyStr(PrinterId, 1, Pos - 1), 1, 50));
    end;

    procedure Current(): Code[6]
    begin
        // AL "or" iki yanı da hesaplar: operatör kodu olmayan baskıda SetAt boş kalır ve
        // boş tarihten çıkarma "The date is not valid." hatası verip baskıyı durdururdu.
        if (CurrentCode = '') or (SetAt = 0DT) then
            exit('');
        // Aynı oturum başka istekte yeniden kullanılırsa eski kod taşınmasın.
        if CurrentDateTime() - SetAt > 5 * 60 * 1000 then
            exit('');
        exit(CurrentCode);
    end;

    [TryFunction]
    procedure TryStamp(var Zpl: Text)
    begin
        Zpl := Stamp(Zpl);
    end;

    /// <summary>Her etiketin (^XA..^XZ) sağ alt köşesine ters renkli kod kutusu ekler; kod yoksa "BC YÖNETİCİ".</summary>
    procedure Stamp(Zpl: Text): Text
    var
        Setup: Record "DOPSWHS Setup";
        OpCode: Code[6];
        LabelWidth: Integer;
        LabelHeight: Integer;
        TopOffset: Integer;
        X: Integer;
        Y: Integer;
        Box: Text;
    begin
        OpCode := Current();
        LabelWidth := 640;
        LabelHeight := 320;
        if Setup.Get() then begin
            if Setup."Label Width (mm)" > 0 then
                LabelWidth := Round(Setup."Label Width (mm)" * 8, 1);
            if Setup."Label Height (mm)" > 0 then
                LabelHeight := Round(Setup."Label Height (mm)" * 8, 1);
            TopOffset := Round(Setup."Label Top Offset (mm)" * 8, 1);
        end;
        Y := LabelHeight - 26;
        // ^LT bütün etiketi aşağı kaydırır; kutu kâğıdın dışına taşmasın.
        if TopOffset > 0 then
            Y -= TopOffset;
        if OpCode <> '' then begin
            X := LabelWidth - 104;
            Box := '^LH0,0^FO' + Format(X, 0, 9) + ',' + Format(Y, 0, 9) + '^GB92,24,24^FS' +
                '^FO' + Format(X, 0, 9) + ',' + Format(Y + 2, 0, 9) + '^A0N,22,22^FR^FB92,1,0,C^FD' + OpCode + '^FS^XZ';
        end else begin
            // Operatör kodu yok (Yönetici girişi ya da BC'den baskı): kod yerine "BC YÖNETİCİ".
            X := LabelWidth - 140;
            Box := '^LH0,0^FO' + Format(X, 0, 9) + ',' + Format(Y, 0, 9) + '^GB128,24,24^FS' +
                '^FO' + Format(X, 0, 9) + ',' + Format(Y + 3, 0, 9) + '^A0N,19,16^FR^FB128,1,0,C^FDBC YÖNETİCİ^FS^XZ';
        end;
        exit(Zpl.Replace('^XZ', Box));
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Local User", 'R')]
    local procedure FindOperator(OpCode: Code[6]; var LocalUser: Record "DOPSWHS Local User"): Boolean
    begin
        LocalUser.SetRange("Operator Code", OpCode);
        exit(LocalUser.FindFirst());
    end;
}
