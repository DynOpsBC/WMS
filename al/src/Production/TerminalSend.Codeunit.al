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
    /// BC düğmesi. Birden fazla üretim terminali işaretliyse hangi terminale gönderileceği sorulur;
    /// emir yalnız seçilen terminalde listelenir, yeniden gönderince hedef değişir. Tek üretim
    /// terminali varsa ya da hiç yoksa sorulmaz: gönderilir, hepsi zaten gönderilmişse onayla geri alınır.
    /// </summary>
    procedure SendOrRecall(var Selected: Record "Production Order")
    var
        TerminalCode: Code[20];
        Changed: Integer;
    begin
        if ProductionTerminalCount() > 1 then begin
            if not AskTerminal(Selected, TerminalCode) then
                exit;
            Changed := SendTo(Selected, TerminalCode);
            if Changed = 0 then
                Message('Seçilen emirler zaten burada: %1', TargetCaption(TerminalCode))
            else
                Message('%1 emir gönderildi: %2', Changed, TargetCaption(TerminalCode));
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

    /// <summary>Yalnız verilen üretim terminaline gönderir; TerminalCode boşsa bütün üretim terminallerine.</summary>
    procedure SendTo(var ProdOrder: Record "Production Order"; TerminalCode: Code[20]): Integer
    var
        Terminal: Record "DOPSWHS WMS Terminal";
    begin
        if TerminalCode <> '' then begin
            Terminal.Get(TerminalCode);
            Terminal.TestField(Disabled, false);
            Terminal.TestField("Shows Production Orders", true);
        end;
        exit(SetSent(ProdOrder, true, TerminalCode));
    end;

    procedure Recall(var ProdOrder: Record "Production Order"): Integer
    begin
        exit(SetSent(ProdOrder, false, ''));
    end;

    /// <summary>Liste ve kartta gösterilen hedef: "TERMİNAL-1 · isim (konum)", hedef boşsa "Hepsi".</summary>
    procedure TargetText(ProdOrder: Record "Production Order"): Text
    begin
        if not ProdOrder."DOPSWHS Sent to Terminal" then
            exit('');
        exit(TargetCaption(ProdOrder."DOPSWHS Sent Terminal"));
    end;

    local procedure TargetCaption(TerminalCode: Code[20]): Text
    var
        Terminal: Record "DOPSWHS WMS Terminal";
    begin
        if TerminalCode = '' then
            exit(AllTerminalsTxt);
        if Terminal.Get(TerminalCode) then
            exit(TerminalLabel(Terminal));
        exit(TerminalCode);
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
    /// "Hangi terminale?" sorusu. Seçenekler: her üretim terminali (kod · isim (konum)) ve
    /// sonda "Hepsi". Vazgeçilirse false.
    /// </summary>
    local procedure AskTerminal(var Selected: Record "Production Order"; var TerminalCode: Code[20]): Boolean
    var
        Terminal: Record "DOPSWHS WMS Terminal";
        Codes: List of [Code[20]];
        Options: Text;
        Choice: Integer;
        DefaultChoice: Integer;
    begin
        TerminalCode := '';
        Terminal.SetRange("Shows Production Orders", true);
        Terminal.SetRange(Disabled, false);
        if not Terminal.FindSet() then
            exit(true);
        repeat
            Codes.Add(Terminal.Code);
            // StrMenu seçenekleri virgülle ayrılır; isimdeki virgül seçeneği bölmesin.
            Options += ConvertStr(TerminalLabel(Terminal), ',', ' ') + ',';
        until Terminal.Next() = 0;
        Options += AllTerminalsTxt;

        // Öneri: emrin şu anki hedefi; yeni emirde ilk terminal.
        DefaultChoice := 1;
        if Selected.FindFirst() then
            if Selected."DOPSWHS Sent to Terminal" then
                if Selected."DOPSWHS Sent Terminal" = '' then
                    DefaultChoice := Codes.Count() + 1
                else
                    if Codes.Contains(Selected."DOPSWHS Sent Terminal") then
                        DefaultChoice := Codes.IndexOf(Selected."DOPSWHS Sent Terminal");

        Choice := StrMenu(Options, DefaultChoice, StrSubstNo('%1 emir hangi terminale gönderilsin?', Selected.Count()));
        if Choice = 0 then
            exit(false);
        if Choice <= Codes.Count() then
            TerminalCode := Codes.Get(Choice);
        exit(true);
    end;

    local procedure SetSent(var Selected: Record "Production Order"; Sent: Boolean; TerminalCode: Code[20]) Changed: Integer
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
            if (ProdOrder."DOPSWHS Sent to Terminal" <> Sent) or (Sent and (ProdOrder."DOPSWHS Sent Terminal" <> TerminalCode)) then begin
                ProdOrder."DOPSWHS Sent to Terminal" := Sent;
                if Sent then begin
                    ProdOrder."DOPSWHS Sent At" := CurrentDateTime();
                    ProdOrder."DOPSWHS Sent By" := CopyStr(UserId(), 1, MaxStrLen(ProdOrder."DOPSWHS Sent By"));
                    ProdOrder."DOPSWHS Sent Terminal" := TerminalCode;
                end else begin
                    ProdOrder."DOPSWHS Sent At" := 0DT;
                    ProdOrder."DOPSWHS Sent By" := '';
                    ProdOrder."DOPSWHS Sent Terminal" := '';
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
