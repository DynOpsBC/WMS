/// <summary>
/// BC'de deftere işlenen her hareketi (terminal, ShopFloor, elle ya da iş kuyruğu)
/// WMS İşlem Günlüğü'ne yazar ve günlüğü değiştirmeye/silmeye kapatır.
/// Tablo olayları kullanılır: kaydı hangi kod eklerse eklesin yakalanır. Yetkiler
/// doğrudan verilir; WMS izni olmayan kullanıcının nakli bu yüzden hata almaz.
/// </summary>
codeunit 72304 "DOPSWHS Activity Log Recorder"
{
    Access = Internal;
    SingleInstance = true;
    InherentEntitlements = X;
    InherentPermissions = X;

    [EventSubscriber(ObjectType::Table, Database::"Warehouse Entry", 'OnAfterInsertEvent', '', false, false)]
    local procedure LogWarehouseEntry(var Rec: Record "Warehouse Entry"; RunTrigger: Boolean)
    var
        Log: Record "DOPSWHS Activity Log";
    begin
        if Rec.IsTemporary() then
            exit;
        if not IsEnabled() then
            exit;
        Log.Source := Log.Source::Warehouse;
        Log."Source Entry No." := Rec."Entry No.";
        Log."Action" := CopyStr('Depo: ' + Format(Rec."Entry Type"), 1, MaxStrLen(Log."Action"));
        Log."Document No." := Rec."Whse. Document No.";
        if Log."Document No." = '' then
            Log."Document No." := Rec."Source No.";
        Log."Item No." := Rec."Item No.";
        Log."Lot No." := Rec."Lot No.";
        // Negatif satır raftan çıkış, pozitif satır rafa giriştir.
        if Rec.Quantity < 0 then
            Log."From Bin" := Rec."Bin Code"
        else
            Log."To Bin" := Rec."Bin Code";
        Log.Quantity := Rec.Quantity;
        Log."Unit of Measure" := Rec."Unit of Measure Code";
        Log."LP No." := Rec."DOPSWHS LP No.";
        Log.Details := CopyStr(StrSubstNo('Kaynak belge=%1, lokasyon=%2, referans=%3', Rec."Source No.", Rec."Location Code", Rec."Reference No."), 1, MaxStrLen(Log.Details));
        Log."BC Location Code" := Rec."Location Code";
        InsertLog(Log);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Item Ledger Entry", 'OnAfterInsertEvent', '', false, false)]
    local procedure LogItemLedgerEntry(var Rec: Record "Item Ledger Entry"; RunTrigger: Boolean)
    var
        Log: Record "DOPSWHS Activity Log";
    begin
        if Rec.IsTemporary() then
            exit;
        if not IsEnabled() then
            exit;
        Log.Source := Log.Source::Item;
        Log."Source Entry No." := Rec."Entry No.";
        Log."Action" := CopyStr('Stok: ' + Format(Rec."Entry Type"), 1, MaxStrLen(Log."Action"));
        Log."Document No." := Rec."Document No.";
        Log."Item No." := Rec."Item No.";
        Log."Lot No." := Rec."Lot No.";
        Log.Quantity := Rec.Quantity;
        Log."Unit of Measure" := Rec."Unit of Measure Code";
        Log."LP No." := Rec."DOPSWHS LP No.";
        Log.Details := CopyStr(StrSubstNo('Emir=%1, lokasyon=%2, belge türü=%3', Rec."Order No.", Rec."Location Code", Format(Rec."Document Type")), 1, MaxStrLen(Log.Details));
        InsertLog(Log);
    end;

    [EventSubscriber(ObjectType::Table, Database::"DOPSWHS LP Movement Ledger", 'OnAfterInsertEvent', '', false, false)]
    local procedure LogLpMovement(var Rec: Record "DOPSWHS LP Movement Ledger"; RunTrigger: Boolean)
    var
        Log: Record "DOPSWHS Activity Log";
    begin
        if Rec.IsTemporary() then
            exit;
        if not IsEnabled() then
            exit;
        Log.Source := Log.Source::LP;
        Log."Source Entry No." := Rec."Entry No.";
        Log."Action" := CopyStr('LP: ' + Format(Rec.Action), 1, MaxStrLen(Log."Action"));
        Log."Document No." := Rec."Related Document";
        Log."Item No." := Rec."Item No.";
        Log."Lot No." := Rec."Lot Serial";
        Log."From Bin" := Rec."From Bin";
        Log."To Bin" := Rec."To Bin";
        Log.Quantity := Rec.Quantity;
        Log."LP No." := Rec."LP No.";
        InsertLog(Log);
    end;

    /// <summary>Kuyruğa giren her baskı: hangi belge, hangi yazıcı, kaç kopya, hangi operatör.</summary>
    internal procedure LogPrint(SourceDoc: Code[50]; PrinterCode: Code[20]; Copies: Integer; PrintFormat: Text; OpCode: Code[6])
    var
        Log: Record "DOPSWHS Activity Log";
    begin
        Log.Source := Log.Source::Label;
        Log."Action" := 'Baskı';
        Log."Action Text" := CopyStr(StrSubstNo('%1 bastı (%2 kopya)', PrintFormat, Copies), 1, MaxStrLen(Log."Action Text"));
        if PrintFormat = 'ZPL' then
            Log."Action Text" := CopyStr(StrSubstNo('Etiket bastı (%1 kopya)', Copies), 1, MaxStrLen(Log."Action Text"));
        Log."Document No." := CopyStr(SourceDoc, 1, MaxStrLen(Log."Document No."));
        Log."Printer Code" := PrinterCode;
        Log.Quantity := Copies;
        Log.Operator := OperatorUser(OpCode);
        InsertLog(Log);
    end;

    /// <summary>Üretim emrinin terminale gönderilmesi ya da geri alınması.</summary>
    internal procedure LogTerminalSend(ProdOrder: Record "Production Order"; Sent: Boolean)
    var
        Log: Record "DOPSWHS Activity Log";
    begin
        Log.Source := Log.Source::ProductionOrder;
        if Sent then
            Log."Action" := 'Terminale gönderildi'
        else
            Log."Action" := 'Terminalden geri alındı';
        Log."Document No." := ProdOrder."No.";
        if ProdOrder."Source Type" = ProdOrder."Source Type"::Item then
            Log."Item No." := ProdOrder."Source No.";
        Log.Quantity := ProdOrder.Quantity;
        Log."BC Location Code" := ProdOrder."Location Code";
        if Sent then
            if ProdOrder."DOPSWHS Sent Terminals" <> '' then
                Log.Details := CopyStr('Hedef terminal=' + ProdOrder."DOPSWHS Sent Terminals".Trim().TrimStart(';').TrimEnd(';').Replace(';', ', '), 1, MaxStrLen(Log.Details))
            else
                Log.Details := 'Hedef terminal=hepsi';
        InsertLog(Log);
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Local User", 'R')]
    local procedure OperatorUser(OpCode: Code[6]): Code[20]
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        if OpCode = '' then
            exit('');
        LocalUser.SetRange("Operator Code", OpCode);
        if LocalUser.FindFirst() then
            exit(LocalUser.Username);
    end;

    /// <summary>
    /// Element 4: günlük yalnız Kurulum'daki "WMS İşlem Günlüğü" açıkken tutulur (varsayılan kapalı).
    /// Kurulum her oturumda bir kez okunur; nakil sırasında her satır için yeniden okunmaz.
    /// </summary>
    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Setup", 'R')]
    procedure IsEnabled(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
    begin
        if EnabledRead then
            exit(EnabledValue);
        Setup.SetLoadFields("Activity Log Enabled");
        EnabledValue := Setup.Get() and Setup."Activity Log Enabled";
        EnabledRead := true;
        exit(EnabledValue);
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Activity Log", 'RI')]
    local procedure InsertLog(var Log: Record "DOPSWHS Activity Log")
    begin
        if not IsEnabled() then
            exit;
        Log."Entry No." := 0;
        if Log."Action Text" = '' then
            Log."Action Text" := Log."Action";
        if Log.Result = '' then
            Log.Result := 'TAMAM';
        Log.Insert(true);
    end;

    [EventSubscriber(ObjectType::Table, Database::"DOPSWHS Activity Log", 'OnBeforeModifyEvent', '', false, false)]
    local procedure BlockModify(var Rec: Record "DOPSWHS Activity Log"; var xRec: Record "DOPSWHS Activity Log"; RunTrigger: Boolean)
    begin
        if not Rec.IsTemporary() then
            Error(ImmutableErr);
    end;

    [EventSubscriber(ObjectType::Table, Database::"DOPSWHS Activity Log", 'OnBeforeDeleteEvent', '', false, false)]
    local procedure BlockDelete(var Rec: Record "DOPSWHS Activity Log"; RunTrigger: Boolean)
    begin
        if not Rec.IsTemporary() then
            Error(ImmutableErr);
    end;

    [EventSubscriber(ObjectType::Table, Database::"DOPSWHS Activity Log", 'OnBeforeRenameEvent', '', false, false)]
    local procedure BlockRename(var Rec: Record "DOPSWHS Activity Log"; var xRec: Record "DOPSWHS Activity Log"; RunTrigger: Boolean)
    begin
        if not Rec.IsTemporary() then
            Error(ImmutableErr);
    end;

    var
        EnabledRead: Boolean;
        EnabledValue: Boolean;
        ImmutableErr: Label 'WMS İşlem Günlüğü kayıtları değiştirilemez ve silinemez.', Locked = true;
}
