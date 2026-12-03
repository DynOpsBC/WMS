/// <summary>
/// Terminalin işlem kaydı yazdığı uç. Yalnız ekleme: kayıt sonradan değiştirilemez
/// ve silinemez. Sunucu zamanı ve BC kullanıcısı tabloda OnInsert'te atanır.
/// </summary>
page 72301 "DOPSWHS Activity Log API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'activityLog';
    EntitySetName = 'activityLogs';
    SourceTable = "DOPSWHS Activity Log";
    DelayedInsert = true;
    InsertAllowed = true;
    ModifyAllowed = false;
    DeleteAllowed = false;
    ODataKeyFields = SystemId;

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field(id; Rec.SystemId) { Caption = 'id'; Editable = false; }
                field(entryNo; Rec."Entry No.") { Caption = 'entryNo'; Editable = false; }
                field(loggedAt; Rec."Logged At") { Caption = 'loggedAt'; Editable = false; }
                field(operator; Rec.Operator) { Caption = 'operator'; }
                field(operatorName; Rec."Operator Name") { Caption = 'operatorName'; }
                field(terminalCode; Rec."Terminal Code") { Caption = 'terminalCode'; }
                field(bcUserId; Rec."BC User ID") { Caption = 'bcUserId'; Editable = false; }
                field(actionName; Rec."Action") { Caption = 'actionName'; }
                field(screen; Rec.Screen) { Caption = 'screen'; }
                field(documentNo; Rec."Document No.") { Caption = 'documentNo'; }
                field(itemNo; Rec."Item No.") { Caption = 'itemNo'; }
                field(lotNo; Rec."Lot No.") { Caption = 'lotNo'; }
                field(fromBin; Rec."From Bin") { Caption = 'fromBin'; }
                field(toBin; Rec."To Bin") { Caption = 'toBin'; }
                field(quantity; Rec.Quantity) { Caption = 'quantity'; }
                field(unitOfMeasure; Rec."Unit of Measure") { Caption = 'unitOfMeasure'; }
                field(lpNo; Rec."LP No.") { Caption = 'lpNo'; }
                field(details; Rec.Details) { Caption = 'details'; }
                field(appVersion; Rec."App Version") { Caption = 'appVersion'; }
                field(clientId; Rec."Client Id") { Caption = 'clientId'; }
                field(source; Rec.Source) { Caption = 'source'; Editable = false; }
                field(sourceEntryNo; Rec."Source Entry No.") { Caption = 'sourceEntryNo'; Editable = false; }
                field(deviceTime; Rec."Device Time") { Caption = 'deviceTime'; }
            }
        }
    }

    trigger OnInsertRecord(BelowxRec: Boolean): Boolean
    var
        Existing: Record "DOPSWHS Activity Log";
        Recorder: Codeunit "DOPSWHS Activity Log Recorder";
    begin
        // Element 4: günlük kapalıyken terminalin gönderdiği satır hata vermeden atılır.
        if not Recorder.IsEnabled() then
            exit(false);
        // Bağlantı kopunca terminal aynı satırı yeniden gönderir; ikinci kez yazılmaz.
        if not IsNullGuid(Rec."Client Id") then begin
            Existing.SetRange("Client Id", Rec."Client Id");
            if not Existing.IsEmpty() then
                Error('Bu günlük satırı zaten kayıtlı.');
        end;
        Rec.Source := Rec.Source::Terminal;
        Rec."Source Entry No." := 0;
        Rec."Entry No." := 0;
        exit(true);
    end;
}
