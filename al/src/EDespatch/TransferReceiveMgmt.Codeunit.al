codeunit 72480 "DOPSWHS Transfer Receive Mgmt"
{
    // Handheld receipt of a shipped transfer order (goods in transit) at the
    // transfer-to location, without a warehouse receipt (Agrozan, 9 Ara 2026).
    Access = Public;

    var
        TransferNotFoundErr: Label 'Transfer emri %1 bulunamadı. Listeyi yenileyin.', Comment = '%1 = transfer order no.';
        RequiresWhseReceiptErr: Label '%1 lokasyonu ambar mal kabulü gerektiriyor. Transferi Mal Kabul ekranından alın.', Comment = '%1 = location code';
        DirectTransferErr: Label '%1 doğrudan transfer; sevk edilince alınmış sayılır.', Comment = '%1 = transfer order no.';
        NothingToReceiveErr: Label '%1 transferinde teslim alınacak (yolda) miktar yok.', Comment = '%1 = transfer order no.';
        LineNotFoundErr: Label '%1 transferinde %2 numaralı satır bulunamadı.', Comment = '%1 = transfer order no., %2 = line no.';
        QtyTooHighErr: Label '%1 satırında teslim miktarı %2, yoldaki %3 miktarını aşıyor.', Comment = '%1 = line no., %2 = quantity, %3 = in transit';
        InvalidJsonErr: Label 'Gönderilen satırlar geçerli JSON değil.';
        ReceiptNotFoundErr: Label '%1 transferi kaydedildi ancak transfer giriş belgesi bulunamadı.', Comment = '%1 = transfer order no.';

    /// <summary>
    /// Receives a transfer order. LinesJson: [{lineNo, quantity, binCode}] sets Qty. to Receive
    /// (other lines get 0); empty receives everything in transit. Returns {transferOrderNo, postedReceiptNo}.
    /// </summary>
    procedure ReceiveTransferOrder(TransferNo: Code[20]; LinesJson: Text; OperatorUserId: Code[50]): Text
    var
        TransferHeader: Record "Transfer Header";
        Location: Record Location;
        TransferReceiptHeader: Record "Transfer Receipt Header";
        PostReceipt: Codeunit "TransferOrder-Post Receipt";
        Result: JsonObject;
        ResultText: Text;
    begin
        if not TransferHeader.Get(TransferNo) then
            Error(TransferNotFoundErr, TransferNo);
        if TransferHeader."Direct Transfer" then
            Error(DirectTransferErr, TransferNo);
        if Location.Get(TransferHeader."Transfer-to Code") then
            if Location."Require Receive" then
                Error(RequiresWhseReceiptErr, Location.Code);

        ApplyQtyToReceive(TransferHeader, LinesJson);
        if not HasQtyToReceive(TransferNo) then
            Error(NothingToReceiveErr, TransferNo);

        TransferHeader.Get(TransferNo);
        TransferHeader.Validate("Posting Date", WorkDate());
        TransferHeader.Modify(true);
        PostReceipt.SetHideValidationDialog(true);
        PostReceipt.Run(TransferHeader);

        TransferReceiptHeader.SetRange("Transfer Order No.", TransferNo);
        if not TransferReceiptHeader.FindLast() then
            Error(ReceiptNotFoundErr, TransferNo);

        Session.LogMessage('AdvWMS.Transfer.Received', StrSubstNo('Transfer order %1 received from mobile by %2.', TransferNo, OperatorUserId),
            Verbosity::Normal, DataClassification::SystemMetadata, TelemetryScope::ExtensionPublisher, 'docNo', TransferNo);
        Result.Add('transferOrderNo', TransferNo);
        Result.Add('postedReceiptNo', TransferReceiptHeader."No.");
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    local procedure ApplyQtyToReceive(TransferHeader: Record "Transfer Header"; LinesJson: Text)
    var
        TransferLine: Record "Transfer Line";
        Rows: JsonArray;
        RowToken: JsonToken;
        Row: JsonObject;
        LineNo: Integer;
        Qty: Decimal;
        BinCode: Code[20];
    begin
        TransferLine.SetRange("Document No.", TransferHeader."No.");
        TransferLine.SetRange("Derived From Line No.", 0);
        if LinesJson = '' then begin
            if TransferLine.FindSet(true) then
                repeat
                    if TransferLine."Qty. to Receive" <> TransferLine."Qty. in Transit" then begin
                        TransferLine.Validate("Qty. to Receive", TransferLine."Qty. in Transit");
                        TransferLine.Modify(true);
                    end;
                until TransferLine.Next() = 0;
            exit;
        end;

        if not Rows.ReadFrom(LinesJson) then
            Error(InvalidJsonErr);
        if TransferLine.FindSet(true) then
            repeat
                if TransferLine."Qty. to Receive" <> 0 then begin
                    TransferLine.Validate("Qty. to Receive", 0);
                    TransferLine.Modify(true);
                end;
            until TransferLine.Next() = 0;

        foreach RowToken in Rows do begin
            Row := RowToken.AsObject();
            LineNo := JsonInteger(Row, 'lineNo');
            Qty := JsonDecimal(Row, 'quantity');
            BinCode := CopyStr(JsonText(Row, 'binCode'), 1, MaxStrLen(BinCode));
            if not TransferLine.Get(TransferHeader."No.", LineNo) then
                Error(LineNotFoundErr, TransferHeader."No.", LineNo);
            if TransferLine."Qty. to Receive" + Qty > TransferLine."Qty. in Transit" then
                Error(QtyTooHighErr, LineNo, TransferLine."Qty. to Receive" + Qty, TransferLine."Qty. in Transit");
            if (BinCode <> '') and (BinCode <> TransferLine."Transfer-To Bin Code") then
                TransferLine.Validate("Transfer-To Bin Code", BinCode);
            TransferLine.Validate("Qty. to Receive", TransferLine."Qty. to Receive" + Qty);
            TransferLine.Modify(true);
        end;
    end;

    local procedure HasQtyToReceive(TransferNo: Code[20]): Boolean
    var
        TransferLine: Record "Transfer Line";
    begin
        TransferLine.SetRange("Document No.", TransferNo);
        TransferLine.SetRange("Derived From Line No.", 0);
        TransferLine.SetFilter("Qty. to Receive", '<>%1', 0);
        exit(not TransferLine.IsEmpty());
    end;

    local procedure JsonText(Source: JsonObject; Name: Text): Text
    var
        Token: JsonToken;
    begin
        if not Source.Get(Name, Token) then
            exit('');
        if not Token.IsValue() then
            exit('');
        if Token.AsValue().IsNull() then
            exit('');
        exit(Token.AsValue().AsText());
    end;

    local procedure JsonDecimal(Source: JsonObject; Name: Text): Decimal
    var
        Token: JsonToken;
    begin
        if not Source.Get(Name, Token) then
            exit(0);
        if not Token.IsValue() then
            exit(0);
        if Token.AsValue().IsNull() then
            exit(0);
        exit(Token.AsValue().AsDecimal());
    end;

    local procedure JsonInteger(Source: JsonObject; Name: Text): Integer
    var
        Token: JsonToken;
    begin
        if not Source.Get(Name, Token) then
            exit(0);
        if not Token.IsValue() then
            exit(0);
        if Token.AsValue().IsNull() then
            exit(0);
        exit(Token.AsValue().AsInteger());
    end;
}
