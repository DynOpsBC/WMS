// Service location (site › line) on the service item card. Shown only while Service Terminal Setup
// has "Use Service Locations" switched on.
pageextension 72125 "DOPSWHS Svc Item Card" extends "Service Item Card"
{
    layout
    {
        addafter("Location of Service Item")
        {
            field("DOPSWHS Service Location Code"; Rec."DOPSWHS Service Location Code")
            {
                ApplicationArea = DOPSWHSService;
                Visible = DOPSWHSLocationsOn;
                ToolTip = 'The site or line of the customer where this equipment stands. The service board and the terminal show it on the job.';

                trigger OnValidate()
                begin
                    CurrPage.Update(true);
                end;
            }
            field(DOPSWHSLocationPath; DOPSWHSLocationPathText)
            {
                ApplicationArea = DOPSWHSService;
                Caption = 'Service Location';
                Editable = false;
                Visible = DOPSWHSLocationsOn;
                ToolTip = 'The full path of the service location, from the site down to the line.';
            }
        }
    }

    trigger OnOpenPage()
    var
        ServiceLog: Codeunit "DOPSWHS Service Log";
    begin
        DOPSWHSLocationsOn := ServiceLog.UsesServiceLocations();
    end;

    trigger OnAfterGetRecord()
    var
        ServiceLocation: Record "DOPSWHS Service Location";
    begin
        DOPSWHSLocationPathText := '';
        if DOPSWHSLocationsOn and (Rec."DOPSWHS Service Location Code" <> '') then
            if ServiceLocation.Get(Rec."DOPSWHS Service Location Code") then
                DOPSWHSLocationPathText := ServiceLocation.Path();
    end;

    var
        DOPSWHSLocationsOn: Boolean;
        DOPSWHSLocationPathText: Text;
}
