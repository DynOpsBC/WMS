page 72131 "DOPSWHS Svc Locations API"
{
    // Service locations (site › line) for the terminal (read-only).
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceLocation';
    EntitySetName = 'serviceLocations';
    SourceTable = "DOPSWHS Service Location";
    SourceTableView = sorting("Customer No.", "Sort Key");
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
                field(code; Rec."Code") { Caption = 'code'; }
                field(description; Rec.Description) { Caption = 'description'; }
                field(customerNo; Rec."Customer No.") { Caption = 'customerNo'; }
                field(parentCode; Rec."Parent Code") { Caption = 'parentCode'; }
                field(level; Rec.Level) { Caption = 'level'; }
                field(path; pathValue) { Caption = 'path'; }
            }
        }
    }
    trigger OnAfterGetRecord()
    begin
        pathValue := Rec.Path();
    end;

    var
        pathValue: Text;
}
