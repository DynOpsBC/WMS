page 72107 "DOPSWHS Service Lines API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceLine';
    EntitySetName = 'serviceLines';
    SourceTable = "Service Line";
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Editable = false;
    ApplicationArea = All;
    SourceTableView = where("Document Type" = const(Order));
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { Caption = 'id'; }
                field(documentNo; Rec."Document No.") { Caption = 'documentNo'; }
                field(lineNo; Rec."Line No.") { Caption = 'lineNo'; }
                field(serviceItemLineNo; Rec."Service Item Line No.") { Caption = 'serviceItemLineNo'; }
                field(no; Rec."No.") { Caption = 'no'; }
                field(description; Rec."Description") { Caption = 'description'; }
                field(quantity; Rec."Quantity") { Caption = 'quantity'; }
                field(unitOfMeasureCode; Rec."Unit of Measure Code") { Caption = 'unitOfMeasureCode'; }
                field(locationCode; Rec."Location Code") { Caption = 'locationCode'; }
                field(quantityShipped; Rec."Quantity Shipped") { Caption = 'quantityShipped'; }
                field(quantityConsumed; Rec."Quantity Consumed") { Caption = 'quantityConsumed'; }
                field(quantityInvoiced; Rec."Quantity Invoiced") { Caption = 'quantityInvoiced'; }
                field(workTypeCode; Rec."Work Type Code") { Caption = 'workTypeCode'; }
                field(type; typeValue) { Caption = 'type'; }
                // 1.14.0.21 — zero/false unless the order is set to show prices to the customer.
                field(unitPrice; unitPriceValue) { Caption = 'unitPrice'; }
                field(lineDiscountPercent; discountValue) { Caption = 'lineDiscountPercent'; }
                field(lineAmount; lineAmountValue) { Caption = 'lineAmount'; }
                field(vatPercent; vatPercentValue) { Caption = 'vatPercent'; }
                field(warrantyApplied; warrantyValue) { Caption = 'warrantyApplied'; }
            }
        }
    }
    trigger OnAfterGetRecord()
    var
        Header: Record "Service Header";
        VatAmount: Decimal;
    begin
        typeValue := Rec.Type.Names.Get(Rec.Type.Ordinals.IndexOf(Rec.Type.AsInteger()));
        Clear(unitPriceValue);
        Clear(discountValue);
        Clear(lineAmountValue);
        Clear(vatPercentValue);
        Clear(warrantyValue);
        if not Header.Get(Rec."Document Type", Rec."Document No.") then
            exit;
        if not Header."DOPSWHS Show Price" then
            exit;
        unitPriceValue := Rec."Unit Price";
        discountValue := Rec."Line Discount %";
        vatPercentValue := Rec."VAT %";
        warrantyValue := Rec.Warranty and (Rec."Line Discount Type" = Rec."Line Discount Type"::"Warranty Disc.");
        Pricing.LineAmounts(Rec.Quantity, Rec."Unit Price", Rec."Line Discount %", Rec."VAT %", Header."Prices Including VAT", lineAmountValue, VatAmount);
    end;
    var
        Pricing: Codeunit "DOPSWHS Service Pricing";
        typeValue: Text;
        unitPriceValue: Decimal;
        discountValue: Decimal;
        lineAmountValue: Decimal;
        vatPercentValue: Decimal;
        warrantyValue: Boolean;
}
