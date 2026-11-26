/// <summary>
/// Last known position of each technician (setup "Track Location While Working"): where he was
/// seen last, when, and on which job.
/// </summary>
page 72134 "DOPSWHS Technician Locations"
{
    PageType = List;
    SourceTable = "DOPSWHS Service Technician";
    SourceTableView = where(Active = const(true));
    Caption = 'Technician Locations';
    ApplicationArea = DOPSWHSService;
    UsageCategory = Lists;
    Editable = false;
    InsertAllowed = false;
    DeleteAllowed = false;
    ModifyAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Technicians)
            {
                field("Resource Name"; Rec."Resource Name") { ApplicationArea = All; ToolTip = 'The technician.'; }
                field("Last Location At"; Rec."Last Location At") { ApplicationArea = All; StyleExpr = SeenStyle; ToolTip = 'When the terminal of the technician last sent its position.'; }
                field(CurrentJob; CurrentJobText) { ApplicationArea = All; Caption = 'Current Job'; ToolTip = 'The service order the technician is working on now.'; }
                field("Last Location Order No."; Rec."Last Location Order No.") { ApplicationArea = All; ToolTip = 'The service order the last position was sent for.'; }
                field("Last Latitude"; Rec."Last Latitude") { ApplicationArea = All; BlankZero = true; ToolTip = 'Latitude of the last position.'; }
                field("Last Longitude"; Rec."Last Longitude") { ApplicationArea = All; BlankZero = true; ToolTip = 'Longitude of the last position.'; }
                field("Last Accuracy (m)"; Rec."Last Accuracy (m)") { ApplicationArea = All; BlankZero = true; ToolTip = 'How accurate the last position is, in metres.'; }
                field("Resource No."; Rec."Resource No.") { ApplicationArea = All; Visible = false; ToolTip = 'The resource of the technician.'; }
                field("User Name"; Rec."User Name") { ApplicationArea = All; Visible = false; ToolTip = 'The Business Central user of the technician.'; }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(ShowOnMap)
            {
                ApplicationArea = All;
                Caption = 'Show on Map';
                Image = Map;
                Enabled = HasLocation;
                ToolTip = 'Open the last position of the selected technician on a map.';

                trigger OnAction()
                begin
                    if (Rec."Last Latitude" = 0) and (Rec."Last Longitude" = 0) then
                        exit;
                    Hyperlink(StrSubstNo(MapUrlTok, Format(Rec."Last Latitude", 0, 9), Format(Rec."Last Longitude", 0, 9)));
                end;
            }
            action(ServiceOrder)
            {
                ApplicationArea = All;
                Caption = 'Service Order';
                Image = ServiceItem;
                ToolTip = 'Open the service order the technician is working on, or the one his last position was sent for.';

                trigger OnAction()
                var
                    Header: Record "Service Header";
                    OrderNo: Code[20];
                begin
                    OrderNo := CurrentOrderNo;
                    if OrderNo = '' then
                        OrderNo := Rec."Last Location Order No.";
                    if Header.Get(Header."Document Type"::Order, OrderNo) then
                        Page.Run(Page::"Service Order", Header)
                    else
                        Message(NoOrderMsg);
                end;
            }
        }
        area(Promoted)
        {
            group(Category_Process)
            {
                Caption = 'Process';
                actionref(ShowOnMap_Promoted; ShowOnMap) { }
                actionref(ServiceOrder_Promoted; ServiceOrder) { }
            }
        }
    }

    trigger OnAfterGetRecord()
    var
        Header: Record "Service Header";
        BoardData: Codeunit "DOPSWHS Service Board Data";
    begin
        HasLocation := (Rec."Last Latitude" <> 0) or (Rec."Last Longitude" <> 0);
        CurrentOrderNo := BoardData.JobInProgress(Rec."Resource No.");
        CurrentJobText := CurrentOrderNo;
        if (CurrentOrderNo <> '') and Header.Get(Header."Document Type"::Order, CurrentOrderNo) then
            CurrentJobText := CurrentOrderNo + ' · ' + Header.Name;
        // A position older than an hour is history, not where he is.
        if (Rec."Last Location At" <> 0DT) and (CurrentDateTime() - Rec."Last Location At" < 3600000) then
            SeenStyle := 'Favorable'
        else
            SeenStyle := 'Subordinate';
    end;

    var
        CurrentJobText: Text;
        CurrentOrderNo: Code[20];
        SeenStyle: Text;
        HasLocation: Boolean;
        MapUrlTok: Label 'https://www.google.com/maps?q=%1,%2', Locked = true;
        NoOrderMsg: Label 'There is no open service order for this technician.';
}
