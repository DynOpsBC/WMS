/// <summary>
/// Customer portal, Business Central side (setup "Use Customer Portal"). The portal gateway
/// (docs/service/portal) signs in with a service account and passes the token of the customer's
/// link; everything here is limited to the customer that token belongs to.
/// An unknown token, a link that was switched off and a switched-off portal all give the same
/// answer, so a caller learns nothing by guessing.
/// </summary>
codeunit 72112 "DOPSWHS Service Portal"
{
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "DOPSWHS Svc Portal Access" = RIM,
        tabledata "DOPSWHS Service Log Entry" = R,
        tabledata Customer = R,
        tabledata "Service Header" = RM,
        tabledata "Service Item Line" = R,
        tabledata "Service Item" = R,
        tabledata "Service Comment Line" = RI,
        tabledata "Service Shipment Header" = R,
        tabledata "Service Shipment Item Line" = R;

    /// <summary>
    /// {"customerName":"","orders":[{"no":"","description":"","status":"Bekliyor|Sahada|Beklemede|Tamamlandı",
    /// "orderDate":"","responseDate":"","technician":"","equipment":""}]} — the last 20 service orders of the customer.
    /// </summary>
    procedure OrdersJson(TokenText: Text): Text
    var
        Customer: Record Customer;
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        Shipment: Record "Service Shipment Header";
        ShipmentItem: Record "Service Shipment Item Line";
        Root: JsonObject;
        Orders: JsonArray;
        Order: JsonObject;
        Seen: List of [Code[20]];
        ResultText: Text;
    begin
        Resolve(TokenText, Customer);
        Root.Add('customerName', Customer.Name);

        Header.SetRange("Document Type", Header."Document Type"::Order);
        Header.SetRange("Customer No.", Customer."No.");
        Header.Ascending(false);
        if Header.FindSet() then
            repeat
                Clear(Order);
                Order.Add('no', Header."No.");
                Order.Add('description', Header.Description);
                Order.Add('status', StatusText(Header));
                Order.Add('orderDate', DateText(Header."Order Date"));
                Order.Add('responseDate', DateText(Header."Response Date"));
                Order.Add('technician', ServiceLog.TechnicianNames(Header."No."));
                // Without a service item the item line only repeats the order description.
                ItemLine.SetRange("Document Type", Header."Document Type");
                ItemLine.SetRange("Document No.", Header."No.");
                ItemLine.SetFilter("Service Item No.", '<>%1', '');
                if ItemLine.FindFirst() then
                    Order.Add('equipment', ItemLine.Description)
                else
                    Order.Add('equipment', '');
                Orders.Add(Order);
                Seen.Add(Header."No.");
            until (Header.Next() = 0) or (Orders.Count() >= MaxOrders());

        // Orders that were invoiced are gone from the open documents; their posted shipment remains.
        if Orders.Count() < MaxOrders() then begin
            Shipment.SetRange("Customer No.", Customer."No.");
            Shipment.SetFilter("Order No.", '<>%1', '');
            Shipment.Ascending(false);
            if Shipment.FindSet() then
                repeat
                    if not Seen.Contains(Shipment."Order No.") then begin
                        Seen.Add(Shipment."Order No.");
                        Clear(Order);
                        Order.Add('no', Shipment."Order No.");
                        Order.Add('description', Shipment.Description);
                        Order.Add('status', DoneTxt);
                        Order.Add('orderDate', DateText(Shipment."Order Date"));
                        Order.Add('responseDate', DateText(Shipment."Response Date"));
                        Order.Add('technician', ServiceLog.TechnicianNames(Shipment."Order No."));
                        ShipmentItem.SetRange("No.", Shipment."No.");
                        ShipmentItem.SetFilter("Service Item No.", '<>%1', '');
                        if ShipmentItem.FindFirst() then
                            Order.Add('equipment', ShipmentItem.Description)
                        else
                            Order.Add('equipment', '');
                        Orders.Add(Order);
                    end;
                until (Shipment.Next() = 0) or (Orders.Count() >= MaxOrders());
        end;

        Root.Add('orders', Orders);
        Root.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>[{"no":"","description":"","serialNo":""}] — the equipment (service items) of the customer.</summary>
    procedure ItemsJson(TokenText: Text): Text
    var
        Customer: Record Customer;
        ServiceItem: Record "Service Item";
        Items: JsonArray;
        Item: JsonObject;
        ResultText: Text;
    begin
        Resolve(TokenText, Customer);
        ServiceItem.SetLoadFields(Description, "Serial No.");
        ServiceItem.SetRange("Customer No.", Customer."No.");
        if ServiceItem.FindSet() then
            repeat
                Clear(Item);
                Item.Add('no', ServiceItem."No.");
                Item.Add('description', ServiceItem.Description);
                Item.Add('serialNo', ServiceItem."Serial No.");
                Items.Add(Item);
            until (ServiceItem.Next() = 0) or (Items.Count() >= 500);
        Items.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>
    /// The customer asks for service: opens a service order (priority Medium) for the customer of
    /// the token and writes "Customer Portal Request" to the service log. Returns {"no":"SS000040"}.
    /// </summary>
    procedure CreateRequest(TokenText: Text; ServiceItemNo: Code[20]; RequestText: Text; PreferredDate: Date; ContactName: Text; PhoneNo: Text): Text
    var
        Customer: Record Customer;
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        Root: JsonObject;
        ResultText: Text;
    begin
        Resolve(TokenText, Customer);
        if RequestsToday(Customer."No.") >= MaxRequestsPerDay() then
            Error(TooManyRequestsErr);
        Root.Add('no', Mgt.CreateServiceOrderFromPortal(Customer."No.", ServiceItemNo, RequestText, PreferredDate, ContactName, PhoneNo));
        Root.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>The link of the customer: gateway address of the setup + /p/ + token ('' without an address).</summary>
    procedure LinkOf(Access: Record "DOPSWHS Svc Portal Access"): Text
    var
        Setup: Record "DOPSWHS Service Setup";
        BaseUrl: Text;
    begin
        if not Setup.Get('') then
            exit('');
        BaseUrl := Setup."Portal URL".Trim().TrimEnd('/');
        if (BaseUrl = '') or IsNullGuid(Access.Token) then
            exit('');
        exit(BaseUrl + '/p/' + Access.TokenText());
    end;

    /// <summary>
    /// The customer of a token. Every reason to refuse ends in the same error: the token is not a
    /// GUID, is unknown, its link is switched off, or the portal is not in use.
    /// </summary>
    local procedure Resolve(TokenText: Text; var Customer: Record Customer)
    var
        Setup: Record "DOPSWHS Service Setup";
        Access: Record "DOPSWHS Svc Portal Access";
        TokenId: Guid;
        Ok: Boolean;
    begin
        Clear(Customer);
        Ok := Evaluate(TokenId, TokenText.Trim());
        if Ok then
            Ok := not IsNullGuid(TokenId);
        if Ok then begin
            Access.SetRange(Token, TokenId);
            Ok := Access.FindFirst();
        end;
        if Ok then
            Ok := Access.Active;
        if Ok then
            Ok := Setup.Get('') and Setup.Enabled and Setup."Use Customer Portal";
        if Ok then
            Ok := Customer.Get(Access."Customer No.");
        if not Ok then
            Error(InvalidLinkErr);
    end;

    local procedure RequestsToday(CustomerNo: Code[20]): Integer
    var
        Entry: Record "DOPSWHS Service Log Entry";
    begin
        Entry.SetRange("Entry Type", Entry."Entry Type"::"Portal Request");
        Entry.SetRange("Customer No.", CustomerNo);
        Entry.SetFilter("Logged At", '>=%1', CurrentDateTime() - 24 * 60 * 60 * 1000);
        exit(Entry.Count());
    end;

    local procedure StatusText(Header: Record "Service Header"): Text
    begin
        case Header.Status of
            Header.Status::"In Process":
                exit(OnSiteTxt);
            Header.Status::"On Hold":
                exit(OnHoldTxt);
            Header.Status::Finished:
                exit(DoneTxt);
        end;
        exit(WaitingTxt);
    end;

    local procedure DateText(Value: Date): Text
    begin
        if Value = 0D then
            exit('');
        exit(Format(Value, 0, 9));
    end;

    local procedure MaxOrders(): Integer
    begin
        exit(20);
    end;

    local procedure MaxRequestsPerDay(): Integer
    begin
        exit(20);
    end;

    var
        ServiceLog: Codeunit "DOPSWHS Service Log";
        InvalidLinkErr: Label 'Portal bağlantısı geçersiz veya kapatılmış. Servis firmanızdan yeni bağlantı isteyin.';
        TooManyRequestsErr: Label 'Bugün için çok sayıda talep gönderildi. Lütfen servis firmanızı arayın.';
        WaitingTxt: Label 'Bekliyor', Locked = true;
        OnSiteTxt: Label 'Sahada', Locked = true;
        OnHoldTxt: Label 'Beklemede', Locked = true;
        DoneTxt: Label 'Tamamlandı', Locked = true;
}
