/// <summary>
/// Serbest bırakılan üretim emrini terminale gönderme. WMS Kurulum "Terminal Send
/// Required" kapalıyken terminal bütün emirlerle çalışır. Toplama ve ShopFloor
/// bu kontrole bağlı değildir.
/// </summary>
codeunit 72307 "DOPSWHS Terminal Send"
{
    Permissions = tabledata "Production Order" = r;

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

    procedure CheckSent(ProdOrderNo: Code[20])
    begin
        if not IsRequired() then
            exit;
        if not IsSent(ProdOrderNo) then
            Error('Bu emir terminale gönderilmedi: %1', ProdOrderNo);
    end;

    /// <summary>
    /// BC düğmesi: seçimdeki emirler gönderilir. Seçimin tamamı zaten gönderilmişse
    /// onayla geri alınır; karışık seçimde gönderilmiş emirler yerinde kalır.
    /// </summary>
    procedure SendOrRecall(var Selected: Record "Production Order")
    begin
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

    procedure Send(var ProdOrder: Record "Production Order"): Integer
    begin
        exit(SetSent(ProdOrder, true));
    end;

    procedure Recall(var ProdOrder: Record "Production Order"): Integer
    begin
        exit(SetSent(ProdOrder, false));
    end;

    local procedure SetSent(var Selected: Record "Production Order"; Sent: Boolean) Changed: Integer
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
            if ProdOrder."DOPSWHS Sent to Terminal" <> Sent then begin
                ProdOrder."DOPSWHS Sent to Terminal" := Sent;
                if Sent then begin
                    ProdOrder."DOPSWHS Sent At" := CurrentDateTime();
                    ProdOrder."DOPSWHS Sent By" := CopyStr(UserId(), 1, MaxStrLen(ProdOrder."DOPSWHS Sent By"));
                end else begin
                    ProdOrder."DOPSWHS Sent At" := 0DT;
                    ProdOrder."DOPSWHS Sent By" := '';
                end;
                ProdOrder.Modify();
                Log.LogTerminalSend(ProdOrder, Sent);
                Changed += 1;
            end;
        until Selected.Next() = 0;
    end;
}
