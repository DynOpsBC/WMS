page 72118 "DOPSWHS Service Setup API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceSetup';
    EntitySetName = 'serviceSetups';
    SourceTable = "DOPSWHS Service Setup";
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Editable = false;
    ApplicationArea = All;
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { Caption = 'id'; }
                field(enabled; Rec."Enabled") { Caption = 'enabled'; }
                field(hideWarehouseModules; Rec."Hide Warehouse Modules") { Caption = 'hideWarehouseModules'; }
                field(allowTerminalPosting; Rec."Allow Terminal Posting") { Caption = 'allowTerminalPosting'; }
                field(requireSignature; Rec."Require Signature") { Caption = 'requireSignature'; }
                field(laborRoundingHours; Rec."Labor Rounding (Hours)") { Caption = 'laborRoundingHours'; }
                field(defaultWorkTypeCode; Rec."Default Work Type Code") { Caption = 'defaultWorkTypeCode'; }
                field(recordLocation; Rec."Record Location") { Caption = 'recordLocation'; }
                // 1.14.0.16 — optional features (all off by default).
                field(useAssignment; Rec."Use Assignment") { Caption = 'useAssignment'; }
                field(useSkillMatching; Rec."Use Skill Matching") { Caption = 'useSkillMatching'; }
                field(useSla; Rec."Use SLA") { Caption = 'useSla'; }
                field(slaWarningHours; Rec."SLA Warning (Hours)") { Caption = 'slaWarningHours'; }
                field(trackLocation; Rec."Track Location While Working") { Caption = 'trackLocation'; }
                field(trackIntervalMinutes; trackIntervalMinutesValue) { Caption = 'trackIntervalMinutes'; }
                field(useVanStock; Rec."Use Van Stock") { Caption = 'useVanStock'; }
                field(myVanLocationCode; myVanLocationCodeValue) { Caption = 'myVanLocationCode'; }
                field(useServiceLocations; Rec."Use Service Locations") { Caption = 'useServiceLocations'; }
                field(useCustomerPortal; Rec."Use Customer Portal") { Caption = 'useCustomerPortal'; }
                field(isTechnician; isTechnicianValue) { Caption = 'isTechnician'; }
                field(myResourceNo; myResourceNoValue) { Caption = 'myResourceNo'; }
                field(myResourceName; myResourceNameValue) { Caption = 'myResourceName'; }
                field(isDispatcher; isDispatcherValue) { Caption = 'isDispatcher'; }
                field(userName; userNameValue) { Caption = 'userName'; }
            }
        }
    }
    trigger OnOpenPage()
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        // Technicians only read the setup; the codeunit creates it with indirect permission.
        Mgt.EnsureSetup();
    end;
    /// <summary>Terminal "Yeni Servis": returns the new service order no.</summary>
    [ServiceEnabled]
    procedure createServiceOrder(customerNo: Code[20]; serviceItemNo: Code[20]; description: Text; priority: Text; assignToMe: Boolean): Text
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        exit(Mgt.CreateServiceOrder(customerNo, serviceItemNo, CopyStr(description, 1, 100), priority, assignToMe));
    end;

    /// <summary>Same as createServiceOrder, with the sales order the service is for (may be blank).</summary>
    [ServiceEnabled]
    procedure createServiceOrderForSalesOrder(customerNo: Code[20]; serviceItemNo: Code[20]; description: Text; priority: Text; assignToMe: Boolean; salesOrderNo: Code[20]): Text
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        exit(Mgt.CreateServiceOrder(customerNo, serviceItemNo, CopyStr(description, 1, 100), priority, assignToMe, salesOrderNo));
    end;

    /// <summary>
    /// A device or monitoring system reports a problem on a piece of equipment (IoT alert): opens a
    /// service order for the service item, found by its number or its serial number. Returns the
    /// service order no. A repeated alert for equipment that already has an open alert job is added
    /// to that job instead of opening a second one.
    /// </summary>
    [ServiceEnabled]
    procedure createServiceOrderFromAlert(serviceItemNo: Code[20]; serialNo: Text; alertText: Text; priority: Text; alertId: Text): Text
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        exit(Mgt.CreateServiceOrderFromAlert(serviceItemNo, serialNo, alertText, priority, alertId));
    end;

    trigger OnAfterGetRecord()
    var
        Tech: Record "DOPSWHS Service Technician";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        isTechnicianValue := Mgt.TryCurrentTechnician(Tech);
        Tech.CalcFields("Resource Name");
        myResourceNoValue := Tech."Resource No.";
        myResourceNameValue := Tech."Resource Name";
        isDispatcherValue := isTechnicianValue and Tech.Dispatcher;
        userNameValue := UserId();
        trackIntervalMinutesValue := Rec.TrackIntervalMinutes();
        if isTechnicianValue then
            myVanLocationCodeValue := Tech."Van Location Code"
        else
            myVanLocationCodeValue := '';
    end;

    /// <summary>Van stock of the signed-in technician: [{"itemNo":"","description":"","quantity":0.0,"unit":""}].</summary>
    [ServiceEnabled]
    procedure vanStock(): Text
    var
        VanStockMgt: Codeunit "DOPSWHS Service Van Stock";
    begin
        exit(VanStockMgt.StockJson());
    end;

    /// <summary>Open replenishment (transfer) lines to the technician's van, with status Requested, Shipped or Received.</summary>
    [ServiceEnabled]
    procedure vanReplenishments(): Text
    var
        VanStockMgt: Codeunit "DOPSWHS Service Van Stock";
    begin
        exit(VanStockMgt.ReplenishmentsJson());
    end;

    /// <summary>Asks the main warehouse for a part: a transfer order line to the van. Returns {"documentNo":"","lineNo":10000}.</summary>
    [ServiceEnabled]
    procedure requestVanReplenishment(itemNo: Code[20]; quantity: Decimal): Text
    var
        VanStockMgt: Codeunit "DOPSWHS Service Van Stock";
    begin
        exit(VanStockMgt.RequestReplenishment(itemNo, quantity));
    end;

    /// <summary>Receives a shipped replenishment in the van (posts the transfer receipt). Returns {"documentNo":"","received":true}.</summary>
    [ServiceEnabled]
    procedure receiveVanReplenishment(documentNo: Code[20]): Text
    var
        VanStockMgt: Codeunit "DOPSWHS Service Van Stock";
    begin
        exit(VanStockMgt.ReceiveReplenishment(documentNo));
    end;

    /// <summary>Customer portal: the last service orders of the customer the token belongs to.</summary>
    [ServiceEnabled]
    procedure portalOrders(token: Text): Text
    var
        Portal: Codeunit "DOPSWHS Service Portal";
    begin
        exit(Portal.OrdersJson(token));
    end;

    /// <summary>Customer portal: the service items of the customer the token belongs to.</summary>
    [ServiceEnabled]
    procedure portalItems(token: Text): Text
    var
        Portal: Codeunit "DOPSWHS Service Portal";
    begin
        exit(Portal.ItemsJson(token));
    end;

    /// <summary>Customer portal: the customer asks for service. Returns {"no":"SS000040"}.</summary>
    [ServiceEnabled]
    procedure portalCreateRequest(token: Text; serviceItemNo: Code[20]; description: Text; preferredDate: Date; contactName: Text; phoneNo: Text): Text
    var
        Portal: Codeunit "DOPSWHS Service Portal";
    begin
        exit(Portal.CreateRequest(token, serviceItemNo, description, preferredDate, contactName, phoneNo));
    end;
    var
        isTechnicianValue: Boolean;
        myResourceNoValue: Code[20];
        myResourceNameValue: Text;
        isDispatcherValue: Boolean;
        userNameValue: Text;
        trackIntervalMinutesValue: Integer;
        myVanLocationCodeValue: Code[10];
}
