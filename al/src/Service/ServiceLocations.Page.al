/// <summary>Service locations of the customers as a tree: site, and under it the lines.</summary>
page 72129 "DOPSWHS Service Locations"
{
    PageType = List;
    SourceTable = "DOPSWHS Service Location";
    SourceTableView = sorting("Customer No.", "Sort Key");
    Caption = 'Service Locations';
    ApplicationArea = DOPSWHSService;
    UsageCategory = Lists;
    CardPageId = "DOPSWHS Service Location Card";
    Editable = false;

    layout
    {
        area(Content)
        {
            repeater(Locations)
            {
                IndentationColumn = Rec.Level;
                IndentationControls = Description;
                ShowAsTree = true;

                field(Description; Rec.Description) { ApplicationArea = All; ToolTip = 'The name of the site or line as the technicians know it.'; }
                field("Code"; Rec."Code") { ApplicationArea = All; ToolTip = 'The code of the service location.'; }
                field("Customer No."; Rec."Customer No.") { ApplicationArea = All; ToolTip = 'The customer the location belongs to.'; }
                field("Customer Name"; Rec."Customer Name") { ApplicationArea = All; ToolTip = 'The name of the customer.'; }
                field("Parent Code"; Rec."Parent Code") { ApplicationArea = All; ToolTip = 'The site (or line) this location is part of. Blank for a site.'; }
                field(ServiceItems; ServiceItemCount) { ApplicationArea = All; Caption = 'Service Items'; BlankZero = true; Editable = false; ToolTip = 'The number of service items that stand at this location.'; }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(ShowServiceItems)
            {
                ApplicationArea = All;
                Caption = 'Service Items';
                Image = ServiceItem;
                ToolTip = 'Show the service items that stand at the selected location.';

                trigger OnAction()
                var
                    ServiceItem: Record "Service Item";
                begin
                    ServiceItem.SetRange("DOPSWHS Service Location Code", Rec."Code");
                    Page.Run(Page::"Service Item List", ServiceItem);
                end;
            }
        }
        area(Promoted)
        {
            group(Category_Process)
            {
                Caption = 'Process';
                actionref(ShowServiceItems_Promoted; ShowServiceItems) { }
            }
        }
    }

    trigger OnAfterGetRecord()
    var
        ServiceItem: Record "Service Item";
    begin
        ServiceItem.SetRange("DOPSWHS Service Location Code", Rec."Code");
        ServiceItemCount := ServiceItem.Count();
    end;

    var
        ServiceItemCount: Integer;
}

page 72130 "DOPSWHS Service Location Card"
{
    PageType = Card;
    SourceTable = "DOPSWHS Service Location";
    Caption = 'Service Location';
    ApplicationArea = DOPSWHSService;
    UsageCategory = None;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'General';
                field("Code"; Rec."Code") { ApplicationArea = All; ToolTip = 'A short code for the location, for example TUPRAS-IZMIT or TUPRAS-H7.'; }
                field(Description; Rec.Description) { ApplicationArea = All; ToolTip = 'The name of the site or line as the technicians know it.'; }
                field("Customer No."; Rec."Customer No.") { ApplicationArea = All; ToolTip = 'The customer the location belongs to.'; }
                field("Customer Name"; Rec."Customer Name") { ApplicationArea = All; ToolTip = 'The name of the customer.'; }
                field("Parent Code"; Rec."Parent Code") { ApplicationArea = All; ToolTip = 'The site (or line) this location is part of. Leave blank for a site. Up to three levels: site, line, section.'; }
                field(PathText; Rec.Path()) { ApplicationArea = All; Caption = 'Path'; Editable = false; ToolTip = 'The location as it is shown on the board and on the terminal.'; }
            }
        }
    }
}
