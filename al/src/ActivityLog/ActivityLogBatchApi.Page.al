/// <summary>Terminal birikmiş günlük satırlarını tek istekte yazar (tuşlar dahil).</summary>
page 72305 "DOPSWHS Activity Log Batch API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'activityLogBatch';
    EntitySetName = 'activityLogBatches';
    SourceTable = "DOPSWHS Setup";
    ODataKeyFields = "Primary Key";
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field(primaryKey; Rec."Primary Key") { Caption = 'primaryKey'; }
            }
        }
    }

    [ServiceEnabled]
    procedure append(rowsJson: Text): Integer
    var
        Log: Record "DOPSWHS Activity Log";
        Existing: Record "DOPSWHS Activity Log";
        Rows: JsonArray;
        Token: JsonToken;
        Row: JsonObject;
        ClientId: Guid;
        Written: Integer;
        Qty: Decimal;
    begin
        if not Rows.ReadFrom(rowsJson) then
            Error('Günlük satırları okunamadı.');
        if Rows.Count() > 100 then
            Error('Bir istekte en çok 100 günlük satırı yazılabilir.');
        foreach Token in Rows do begin
            Row := Token.AsObject();
            Clear(ClientId);
            if Evaluate(ClientId, T(Row, 'clientId', 50)) then;
            Existing.SetRange("Client Id", ClientId);
            if IsNullGuid(ClientId) or Existing.IsEmpty() then begin
                Clear(Log);
                Log.Source := Log.Source::Terminal;
                if T(Row, 'kind', 10) = 'button' then
                    Log.Source := Log.Source::Button;
                Log."Client Id" := ClientId;
                Log.Operator := CopyStr(T(Row, 'operator', 20), 1, 20);
                Log."Operator Name" := CopyStr(T(Row, 'operatorName', 100), 1, 100);
                Log."Terminal Code" := CopyStr(T(Row, 'terminalCode', 20), 1, 20);
                Log."Action" := CopyStr(T(Row, 'actionName', 80), 1, 80);
                Log."Action Text" := CopyStr(T(Row, 'actionText', 150), 1, 150);
                Log.Screen := CopyStr(T(Row, 'screen', 50), 1, 50);
                Log."Screen Title" := CopyStr(T(Row, 'screenTitle', 50), 1, 50);
                Log.Result := CopyStr(T(Row, 'result', 10), 1, 10);
                Log."Error Text" := CopyStr(T(Row, 'errorText', 250), 1, 250);
                Log."Document No." := CopyStr(T(Row, 'documentNo', 40), 1, 40);
                Log."Item No." := CopyStr(T(Row, 'itemNo', 20), 1, 20);
                Log."Lot No." := CopyStr(T(Row, 'lotNo', 50), 1, 50);
                Log."From Bin" := CopyStr(T(Row, 'fromBin', 20), 1, 20);
                Log."To Bin" := CopyStr(T(Row, 'toBin', 20), 1, 20);
                Log."Unit of Measure" := CopyStr(T(Row, 'unitOfMeasure', 10), 1, 10);
                Log."LP No." := CopyStr(T(Row, 'lpNo', 20), 1, 20);
                Log.Details := CopyStr(T(Row, 'details', 250), 1, 250);
                Log."App Version" := CopyStr(T(Row, 'appVersion', 30), 1, 30);
                if Evaluate(Log."Device Time", T(Row, 'deviceTime', 40), 9) then;
                if Evaluate(Qty, T(Row, 'quantity', 30), 9) then
                    Log.Quantity := Qty;
                Log."Entry No." := 0;
                Log.Insert(true);
                Written += 1;
            end;
        end;
        exit(Written);
    end;

    /// <summary>Yeni kullanıcı açar; yönetim anahtarı zorunlu.</summary>
    [ServiceEnabled]
    [NonDebuggable]
    procedure registerUser(newUsername: Code[20]; displayName: Text[100]; department: Text[50]; password: Text; defaultLocation: Code[10]; managementKey: Text): Text
    var
        LocalUser: Record "DOPSWHS Local User";
        AuthMgt: Codeunit "DOPSWHS Local Auth Mgmt";
    begin
        AuthMgt.Register(newUsername, displayName, password, defaultLocation, '', managementKey);
        LocalUser.Get(newUsername);
        LocalUser."Department" := department;
        LocalUser.Modify(true);
        exit(LocalUser."Operator Code");
    end;

    local procedure T(Row: JsonObject; Name: Text; MaxLen: Integer): Text
    var
        Token: JsonToken;
    begin
        if not Row.Get(Name, Token) then
            exit('');
        if not Token.IsValue() or Token.AsValue().IsNull() then
            exit('');
        exit(CopyStr(Token.AsValue().AsText(), 1, MaxLen));
    end;
}
