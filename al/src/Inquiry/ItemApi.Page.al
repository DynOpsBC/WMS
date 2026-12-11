page 72086 "DOPSWHS Item API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'item';
    EntitySetName = 'items';
    SourceTable = Item;
    DelayedInsert = true;
    ODataKeyFields = "No.";
    ApplicationArea = All;
    Permissions = tabledata "Item Tracking Code" = R;

    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(no; Rec."No.") { Caption = 'no'; }
                field(description; Rec.Description) { Caption = 'description'; }
                field(baseUnitOfMeasure; Rec."Base Unit of Measure") { Caption = 'baseUnitOfMeasure'; }
                field(lotTrackingRequired; LotTrackingRequired)
                {
                    Caption = 'lotTrackingRequired';
                    Editable = false;
                }
                field(serialTrackingRequired; SerialTrackingRequired)
                {
                    Caption = 'serialTrackingRequired';
                    Editable = false;
                }
                field(itemCategoryCode; Rec."Item Category Code") { Caption = 'itemCategoryCode'; }
                field(blocked; Rec.Blocked) { Caption = 'blocked'; }
                field(defaultLpTemplateCode; Rec."DOPSWHS Default LP Template") { Caption = 'defaultLpTemplateCode'; }
                field(defaultPrintRuleCode; Rec."DOPSWHS Default Print Rule") { Caption = 'defaultPrintRuleCode'; }
                // PDF feedback (Item Inquiry section 1): clients reported
                // "stok yok" because Inventory FlowField was missing.
                // Exposes the standard Inventory + on-order quantities so
                // mobile/web can render a real stock card.
                field(inventory; Rec.Inventory)
                {
                    Caption = 'inventory';
                    Editable = false;
                }
                field(quantityOnPurchOrder; Rec."Qty. on Purch. Order")
                {
                    Caption = 'quantityOnPurchOrder';
                    Editable = false;
                }
                field(quantityOnSalesOrder; Rec."Qty. on Sales Order")
                {
                    Caption = 'quantityOnSalesOrder';
                    Editable = false;
                }
                field(quantityOnProdOrder; Rec."Qty. on Prod. Order")
                {
                    Caption = 'quantityOnProdOrder';
                    Editable = false;
                }
                field(reservedQtyOnInventory; Rec."Reserved Qty. on Inventory")
                {
                    Caption = 'reservedQtyOnInventory';
                    Editable = false;
                }
            }
        }
    }

    trigger OnAfterGetRecord()
    var
        ItemTrackingCode: Record "Item Tracking Code";
    begin
        // FlowField'lar API page'inde otomatik hesaplanmaz; explicit CalcFields
        // çağrılmazsa response'da Inventory=0 döner ve Item Inquiry "stok yok"
        // göstermeye devam eder (Codex review Finding 6).
        Rec.CalcFields(
            Inventory,
            "Qty. on Purch. Order",
            "Qty. on Sales Order",
            "Qty. on Prod. Order",
            "Reserved Qty. on Inventory");

        Clear(LotTrackingRequired);
        Clear(SerialTrackingRequired);
        if (Rec."Item Tracking Code" <> '') and ItemTrackingCode.Get(Rec."Item Tracking Code") then begin
            LotTrackingRequired :=
                ItemTrackingCode."Lot Specific Tracking" or
                ItemTrackingCode."Lot Warehouse Tracking";
            SerialTrackingRequired :=
                ItemTrackingCode."SN Specific Tracking" or
                ItemTrackingCode."SN Warehouse Tracking";
        end;
    end;

    var
        LotTrackingRequired: Boolean;
        SerialTrackingRequired: Boolean;

    [ServiceEnabled]
    procedure printLabel(printerId: Code[50]; copies: Integer)
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintItemLabel(Rec, printerId, copies);
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): printLabel with the item label design chosen on the
    /// terminal (labelLayouts, kind Item). Blank layoutCode = printLabel.
    /// </summary>
    [ServiceEnabled]
    procedure printLabelWithLayout(printerId: Code[50]; copies: Integer; layoutCode: Code[20])
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        Dispatcher.PrintItemLabelWithLayout(Rec, printerId, copies, layoutCode);
    end;

    /// <summary>
    /// Kitoko (19 Eki 2026): DKÇ/EMU toplu ürün etiketi. The terminal sends the
    /// item numbers in batches (itemNosJson: ["A","B",...], at most 100). One call
    /// queues the whole batch as LabelsPerJob-sized ZPL jobs. Bound to any item;
    /// the bound record is not used. Returns the labels queued; unknown item
    /// numbers are skipped.
    /// </summary>
    [ServiceEnabled]
    procedure printLabels(itemNosJson: Text; printerId: Code[50]): Integer
    var
        Item: Record Item;
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
        ItemNos: JsonArray;
        Token: JsonToken;
        ItemNo: Code[20];
    begin
        if not ItemNos.ReadFrom(itemNosJson) then
            Error('Ürün listesi okunamadı.');
        if ItemNos.Count() > 100 then
            Error('Tek istekte en fazla 100 ürün etiketi gönderilebilir.');
        foreach Token in ItemNos do begin
            ItemNo := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(ItemNo));
            if Item.Get(ItemNo) then
                Item.Mark(true);
        end;
        Item.MarkedOnly(true);
        exit(Dispatcher.PrintItemLabels(Item, printerId, 1));
    end;

    /// <summary>
    /// Element 4 (3 Ara 2026, DKC ile aynı uç): terminalin Üretim Çıktısı ekranından üretim
    /// etiketi (ürün, lot, miktar, üretim emri).
    /// </summary>
    [ServiceEnabled]
    procedure printProductionLabels(rowsJson: Text; printerId: Code[50]): Integer
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        exit(Dispatcher.PrintProductionItemLabels(rowsJson, printerId));
    end;

    /// <summary>
    /// Element 4 (11 Ara 2026, DKC ile aynı uç): terminalde mal kabul kaydından sonra kabul
    /// edilen satırların ürün etiketi (ürün, lot, miktar, mal kabul no). Bağlı kayıt kullanılmaz.
    /// </summary>
    [ServiceEnabled]
    procedure printReceiptLabels(rowsJson: Text; printerId: Code[50]): Integer
    var
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
    begin
        exit(Dispatcher.PrintReceiptItemLabels(rowsJson, printerId));
    end;

    /// <summary>Kitoko terminal: prints the QR-only ETIKETV2 item layout.</summary>
    [ServiceEnabled]
    procedure printLabelsV2(itemNosJson: Text; printerId: Code[50]): Integer
    var
        Item: Record Item;
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
        ItemNos: JsonArray;
        Token: JsonToken;
        ItemNo: Code[20];
    begin
        if not ItemNos.ReadFrom(itemNosJson) then
            Error('Ürün listesi okunamadı.');
        if ItemNos.Count() > 100 then
            Error('Tek istekte en fazla 100 ürün etiketi gönderilebilir.');
        foreach Token in ItemNos do begin
            ItemNo := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(ItemNo));
            if Item.Get(ItemNo) then
                Item.Mark(true);
        end;
        Item.MarkedOnly(true);
        exit(Dispatcher.PrintItemLabelsWithLayout(Item, printerId, 1, 'ETIKETV2'));
    end;

    /// <summary>
    /// Kitoko (21 Eki 2026): printLabels with the item label design chosen on the
    /// terminal. Blank layoutCode = printLabels (active design or built-in).
    /// </summary>
    [ServiceEnabled]
    procedure printLabelsWithLayout(itemNosJson: Text; printerId: Code[50]; layoutCode: Code[20]): Integer
    var
        Item: Record Item;
        Dispatcher: Codeunit "DOPSWHS Print Dispatcher";
        LayoutEngine: Codeunit "DOPSWHS Label Layout Engine";
        ItemNos: JsonArray;
        Token: JsonToken;
        ItemNo: Code[20];
    begin
        if layoutCode <> '' then
            LayoutEngine.CheckLayoutKind(layoutCode, Enum::"DOPSWHS Label Kind"::Item);
        if not ItemNos.ReadFrom(itemNosJson) then
            Error('Ürün listesi okunamadı.');
        if ItemNos.Count() > 100 then
            Error('Tek istekte en fazla 100 ürün etiketi gönderilebilir.');
        foreach Token in ItemNos do begin
            ItemNo := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(ItemNo));
            if Item.Get(ItemNo) then
                Item.Mark(true);
        end;
        Item.MarkedOnly(true);
        exit(Dispatcher.PrintItemLabelsWithLayout(Item, printerId, 1, layoutCode));
    end;
}
