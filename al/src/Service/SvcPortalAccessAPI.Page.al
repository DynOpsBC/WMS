page 72133 "DOPSWHS Svc Portal Access API"
{
    // Customer portal links, for administration only (read-only; dispatchers). The links are
    // created and switched off on the "Service Portal Access" page in Business Central.
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'servicePortalAccessLink';
    EntitySetName = 'servicePortalAccess';
    SourceTable = "DOPSWHS Svc Portal Access";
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
                field(customerNo; Rec."Customer No.") { Caption = 'customerNo'; }
                field(customerName; Rec."Customer Name") { Caption = 'customerName'; }
                field(token; Rec.Token) { Caption = 'token'; }
                field(active; Rec.Active) { Caption = 'active'; }
            }
        }
    }
    trigger OnOpenPage()
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        // The token is the key to a customer's orders: not for every technician.
        Mgt.AssertDispatcher();
    end;
}
