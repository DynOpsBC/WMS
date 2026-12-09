/// <summary>
/// Ayıkband (7 Ara 2026): prices of a service order are shown to the customer only when the order
/// says so ("Show Price to Customer"). Every surface that reaches the customer or the terminal
/// (service lines API, order API, summary, e-mail) asks here, so the choice is enforced on the
/// server and not only hidden on a screen. Prices themselves are always kept on the lines: an order
/// that is not shown is invoiced later from the same lines.
/// </summary>
codeunit 72113 "DOPSWHS Service Pricing"
{
    Access = Internal;

    /// <summary>True when the live order, or else its last posted shipment, is set to show prices.</summary>
    procedure ShowPrice(OrderNo: Code[20]): Boolean
    var
        Header: Record "Service Header";
        Shipment: Record "Service Shipment Header";
    begin
        if Header.Get(Header."Document Type"::Order, OrderNo) then
            exit(Header."DOPSWHS Show Price");
        Shipment.SetRange("Order No.", OrderNo);
        if Shipment.FindLast() then
            exit(Shipment."DOPSWHS Show Price");
        exit(false);
    end;

    procedure CurrencyOf(CurrencyCode: Code[10]): Text
    var
        GLSetup: Record "General Ledger Setup";
    begin
        if CurrencyCode <> '' then
            exit(CurrencyCode);
        GLSetup.SetLoadFields("LCY Code");
        if GLSetup.Get() then
            exit(GLSetup."LCY Code");
        exit('');
    end;

    /// <summary>Net and VAT of a line. Prices that include VAT are split, not added to.</summary>
    procedure LineAmounts(Quantity: Decimal; UnitPrice: Decimal; DiscountPct: Decimal; VatPct: Decimal; PricesIncludingVAT: Boolean; var Net: Decimal; var Vat: Decimal)
    var
        Gross: Decimal;
    begin
        Gross := Round(Quantity * UnitPrice * (1 - DiscountPct / 100), 0.01);
        if PricesIncludingVAT then begin
            Net := Round(Gross / (1 + VatPct / 100), 0.01);
            Vat := Gross - Net;
        end else begin
            Net := Gross;
            Vat := Round(Net * VatPct / 100, 0.01);
        end;
    end;

    /// <summary>Totals of the live lines of an order (quantity, not only what is still chargeable).</summary>
    procedure LiveTotals(Header: Record "Service Header"; var Net: Decimal; var Vat: Decimal)
    var
        Line: Record "Service Line";
        LineNet: Decimal;
        LineVat: Decimal;
    begin
        Net := 0;
        Vat := 0;
        Line.SetRange("Document Type", Header."Document Type");
        Line.SetRange("Document No.", Header."No.");
        Line.SetFilter(Type, '<>%1', Line.Type::" ");
        if Line.FindSet() then
            repeat
                LineAmounts(Line.Quantity, Line."Unit Price", Line."Line Discount %", Line."VAT %", Header."Prices Including VAT", LineNet, LineVat);
                Net += LineNet;
                Vat += LineVat;
            until Line.Next() = 0;
    end;

    /// <summary>The price block of the terminal and the summary: empty (nothing at all) while prices are not shown.</summary>
    procedure LivePriceJson(Header: Record "Service Header"): JsonObject
    var
        Result: JsonObject;
        Net: Decimal;
        Vat: Decimal;
    begin
        if not Header."DOPSWHS Show Price" then
            exit(Result);
        LiveTotals(Header, Net, Vat);
        Result.Add('net', Net);
        Result.Add('vat', Vat);
        Result.Add('gross', Net + Vat);
        Result.Add('currency', CurrencyOf(Header."Currency Code"));
        exit(Result);
    end;

    /// <summary>New orders start with the setup default; the office or the technician changes it per order.</summary>
    [EventSubscriber(ObjectType::Table, Database::"Service Header", 'OnBeforeInsertEvent', '', false, false)]
    local procedure DefaultOnInsert(var Rec: Record "Service Header")
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        if Rec.IsTemporary() or (Rec."Document Type" <> Rec."Document Type"::Order) then
            exit;
        // Users without the service permission set can still open service orders.
        if not Setup.ReadPermission() then
            exit;
        if Setup.Get('') then
            Rec."DOPSWHS Show Price" := Setup."Show Prices by Default";
    end;
}
