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
    end;
    var
        isTechnicianValue: Boolean;
        myResourceNoValue: Code[20];
        myResourceNameValue: Text;
        isDispatcherValue: Boolean;
        userNameValue: Text;
}
