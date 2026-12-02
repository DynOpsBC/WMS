/// <summary>
/// Serbest bırakılan üretim emrini terminale gönderme. WMS Kurulum "Terminal Send
/// Required" kapalıyken terminal bütün emirlerle çalışır. Toplama ve ShopFloor
/// bu kontrole bağlı değildir.
/// </summary>
codeunit 72307 "DOPSWHS Terminal Send"
{
    Permissions = tabledata "Production Order" = r,
                  tabledata "DOPSWHS WMS Terminal" = r;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Setup", 'R')]
    procedure IsRequired(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
    begin
        if not Setup.Get() then
            exit(false);
        exit(Setup."Terminal Send Required");
    end;

    procedure IsSent(ProdOrderNo: Code[20]): Boolean
    var
        ProdOrder: Record "Production Order";
    begin
        ProdOrder.SetLoadFields("DOPSWHS Sent to Terminal");
        if not ProdOrder.Get(ProdOrder.Status::Released, ProdOrderNo) then
            exit(false);
        exit(ProdOrder."DOPSWHS Sent to Terminal");
    end;

    /// <summary>En az bir terminal "Üretim Emirlerini Görür" işaretliyse emirler yalnız o terminallere gider.</summary>
    procedure ProductionTerminalsInUse(): Boolean
    var
        Terminal: Record "DOPSWHS WMS Terminal";
    begin
        Terminal.SetRange("Shows Production Orders", true);
        Terminal.SetRange(Disabled, false);
        exit(not Terminal.IsEmpty());
    end;

    /// <summary>
    /// Bu terminal gönderilen üretim emirlerini listeleyebilir mi? İşaretli terminal yokken herkes
    /// görür. Varsa terminalini bildirmeyen (eski sürüm) ya da işaretsiz terminal hiçbir emir görmez.
    /// </summary>
    procedure TerminalMaySee(TerminalCode: Code[20]): Boolean
    var
        Terminal: Record "DOPSWHS WMS Terminal";
    begin
        if not ProductionTerminalsInUse() then
            exit(true);
        if TerminalCode = '' then
            exit(false);
        if not Terminal.Get(TerminalCode) then
            exit(false);
        exit(Terminal."Shows Production Orders" and not Terminal.Disabled);
    end;

    procedure CheckSent(ProdOrderNo: Code[20])
    begin
        if not IsRequired() then
            exit;
        if not IsSent(ProdOrderNo) then
            Error('Bu emir terminale gönderilmedi: %1', ProdOrderNo);
    end;

    /// <summary>
    /// BC düğmesi. Birden fazla üretim terminali işaretliyse üretim terminalleri listesi açılır;
    /// seçilen bir ya da birkaç terminale gönderilir, emir yalnız onlarda listelenir, yeniden
    /// gönderince hedef değişir. Tek üretim terminali varsa ya da hiç yoksa liste açılmaz:
    /// gönderilir, hepsi zaten gönderilmişse onayla geri alınır.
    /// </summary>
    procedure SendOrRecall(var Selected: Record "Production Order")
    var
        TerminalCodes: Text;
        Changed: Integer;
    begin
        if ProductionTerminalCount() > 1 then begin
            if not PickTerminals(TerminalCodes) then
                exit;
            Changed := SendTo(Selected, TerminalCodes);
            if Changed = 0 then
                Message('Seçilen emirler zaten burada: %1', TargetCaption(Normalize(TerminalCodes)))
            else
                Message('%1 emir gönderildi: %2', Changed, TargetCaption(Normalize(TerminalCodes)));
            exit;
        end;
        if AllSent(Selected) then begin
            if not Confirm('Seçilen %1 emir zaten terminale gönderilmiş. Terminalden geri alınsın mı?', false, Selected.Count()) then
                exit;
            Message('%1 emir terminalden geri alındı.', Recall(Selected));
            exit;
        end;
        Message('%1 emir terminale gönderildi.', Send(Selected));
    end;

    procedure AllSent(var Selected: Record "Production Order"): Boolean
    begin
        if not Selected.FindSet() then
            exit(false);
        repeat
            if not Selected."DOPSWHS Sent to Terminal" then
                exit(false);
        until Selected.Next() = 0;
        exit(true);
    end;

    /// <summary>Bütün üretim terminallerine gönderir (hedef boş).</summary>
    procedure Send(var ProdOrder: Record "Production Order"): Integer
    begin
        exit(SetSent(ProdOrder, true, ''));
    end;

    /// <summary>
    /// Yalnız verilen üretim terminallerine gönderir. TerminalCodes: "TERMİNAL-1" ya da
    /// noktalı virgülle "TERMİNAL-1;TERMİNAL-2"; boşsa bütün üretim terminallerine.
    /// </summary>
    procedure SendTo(var ProdOrder: Record "Production Order"; TerminalCodes: Text): Integer
    begin
        exit(SetSent(ProdOrder, true, Normalize(TerminalCodes)));
    end;

    procedure Recall(var ProdOrder: Record "Production Order"): Integer
    begin
        exit(SetSent(ProdOrder, false, ''));
    end;

    /// <summary>Liste ve kartta gösterilen hedef: "TERMİNAL-1 · isim (konum)", birden fazlaysa virgülle; hedef boşsa "Hepsi".</summary>
    procedure TargetText(ProdOrder: Record "Production Order"): Text
    begin
        if not ProdOrder."DOPSWHS Sent to Terminal" then
            exit('');
        exit(TargetCaption(ProdOrder."DOPSWHS Sent Terminals"));
    end;

    /// <summary>Liste süzgeci: hedefi boş (hepsi) ya da bu terminali içeren emirler.</summary>
    procedure TargetFilter(TerminalCode: Code[20]): Text
    begin
        exit('*;' + TerminalCode + ';*');
    end;

    /// <summary>
    /// Seçimi saklanan biçime çevirir: ";TERMİNAL-1;TERMİNAL-2;" (kod sırasıyla, yinelenmeden).
    /// Her terminal açık ve "Üretim Emirlerini Görür" işaretli olmalıdır. Boş seçim boş döner.
    /// </summary>
    local procedure Normalize(TerminalCodes: Text) Target: Text
    var
        ProdOrder: Record "Production Order";
        Terminal: Record "DOPSWHS WMS Terminal";
        Wanted: List of [Code[20]];
        Part: Text;
    begin
        foreach Part in TerminalCodes.Split(';') do
            if Part.Trim() <> '' then begin
                Terminal.Get(CopyStr(Part.Trim(), 1, MaxStrLen(Terminal.Code)));
                Terminal.TestField(Disabled, false);
                Terminal.TestField("Shows Production Orders", true);
                if not Wanted.Contains(Terminal.Code) then
                    Wanted.Add(Terminal.Code);
            end;
        if Wanted.Count() = 0 then
            exit('');
        Terminal.Reset();
        if Terminal.FindSet() then
            repeat
                if Wanted.Contains(Terminal.Code) then
                    Target += Terminal.Code + ';';
            until Terminal.Next() = 0;
        Target := ';' + Target;
        if StrLen(Target) > MaxStrLen(ProdOrder."DOPSWHS Sent Terminals") then
            Error('Bir emir en fazla %1 karakterlik terminal listesine gönderilebilir; daha az terminal seçin.', MaxStrLen(ProdOrder."DOPSWHS Sent Terminals"));
    end;

    local procedure TargetCaption(Target: Text) Result: Text
    var
        Terminal: Record "DOPSWHS WMS Terminal";
        Part: Text;
    begin
        if Target = '' then
            exit(AllTerminalsTxt);
        foreach Part in Target.Split(';') do
            if Part <> '' then begin
                if Result <> '' then
                    Result += ', ';
                if Terminal.Get(CopyStr(Part, 1, MaxStrLen(Terminal.Code))) then
                    Result += TerminalLabel(Terminal)
                else
                    Result += Part;
            end;
    end;

    local procedure TerminalLabel(Terminal: Record "DOPSWHS WMS Terminal") Result: Text
    begin
        Result := Terminal.Code;
        if Terminal.Name <> '' then
            Result += ' · ' + Terminal.Name;
        if Terminal.Place <> '' then
            Result += ' (' + Terminal.Place + ')';
    end;

    local procedure ProductionTerminalCount(): Integer
    var
        Terminal: Record "DOPSWHS WMS Terminal";
    begin
        Terminal.SetRange("Shows Production Orders", true);
        Terminal.SetRange(Disabled, false);
        exit(Terminal.Count());
    end;

    /// <summary>
    /// Üretim terminalleri listesini açar (kod, isim, konum). Bir ya da birkaç satır seçilip
    /// Tamam denir; seçilen kodlar noktalı virgülle döner. Vazgeçilirse false.
    /// </summary>
    local procedure PickTerminals(var TerminalCodes: Text): Boolean
    var
        Terminal: Record "DOPSWHS WMS Terminal";
        Pick: Page "DOPSWHS Terminal Send Pick";
    begin
        TerminalCodes := '';
        Pick.LookupMode(true);
        if Pick.RunModal() <> Action::LookupOK then
            exit(false);
        Pick.GetSelected(Terminal);
        if Terminal.FindSet() then
            repeat
                TerminalCodes += Terminal.Code + ';';
            until Terminal.Next() = 0;
        exit(TerminalCodes <> '');
    end;

    local procedure SetSent(var Selected: Record "Production Order"; Sent: Boolean; Target: Text) Changed: Integer
    var
        ProdOrder: Record "Production Order";
        Log: Codeunit "DOPSWHS Activity Log Recorder";
    begin
        if not Selected.FindSet() then
            exit;
        repeat
            ProdOrder.LockTable();
            ProdOrder.Get(Selected.Status, Selected."No.");
            ProdOrder.TestField(Status, ProdOrder.Status::Released);
            // Gönderilmiş emir başka terminale yeniden gönderilirse hedef değişir.
            if (ProdOrder."DOPSWHS Sent to Terminal" <> Sent) or (Sent and (ProdOrder."DOPSWHS Sent Terminals" <> Target)) then begin
                ProdOrder."DOPSWHS Sent to Terminal" := Sent;
                if Sent then begin
                    ProdOrder."DOPSWHS Sent At" := CurrentDateTime();
                    ProdOrder."DOPSWHS Sent By" := CopyStr(UserId(), 1, MaxStrLen(ProdOrder."DOPSWHS Sent By"));
                    ProdOrder."DOPSWHS Sent Terminals" := CopyStr(Target, 1, MaxStrLen(ProdOrder."DOPSWHS Sent Terminals"));
                end else begin
                    ProdOrder."DOPSWHS Sent At" := 0DT;
                    ProdOrder."DOPSWHS Sent By" := '';
                    ProdOrder."DOPSWHS Sent Terminals" := '';
                end;
                ProdOrder.Modify();
                Log.LogTerminalSend(ProdOrder, Sent);
                Changed += 1;
            end;
        until Selected.Next() = 0;
    end;

    var
        AllTerminalsTxt: Label 'Hepsi (bütün üretim terminalleri)', Locked = true;
}
