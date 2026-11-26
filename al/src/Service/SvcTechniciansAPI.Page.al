page 72117 "DOPSWHS Svc Technicians API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceTechnician';
    EntitySetName = 'serviceTechnicians';
    SourceTable = "DOPSWHS Service Technician";
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Editable = false;
    ApplicationArea = All;
    SourceTableView = where(Active = const(true));
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { Caption = 'id'; }
                field(userName; Rec."User Name") { Caption = 'userName'; }
                field(resourceNo; Rec."Resource No.") { Caption = 'resourceNo'; }
                field(resourceName; Rec."Resource Name") { Caption = 'resourceName'; }
                field(vanLocationCode; Rec."Van Location Code") { Caption = 'vanLocationCode'; }
                field(dispatcher; Rec."Dispatcher") { Caption = 'dispatcher'; }
                // 1.14.0.16. A colleague's position is shown to dispatchers only; a technician sees his own.
                field(lastLatitude; lastLatitudeValue) { Caption = 'lastLatitude'; }
                field(lastLongitude; lastLongitudeValue) { Caption = 'lastLongitude'; }
                field(lastLocationAt; lastLocationAtValue) { Caption = 'lastLocationAt'; }
                field(lastLocationOrderNo; lastLocationOrderNoValue) { Caption = 'lastLocationOrderNo'; }
                field(openJobs; openJobsValue) { Caption = 'openJobs'; }
                field(skills; skillsValue) { Caption = 'skills'; }
            }
        }
    }
    trigger OnAfterGetRecord()
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        if not ContextLoaded then begin
            ContextLoaded := true;
            if not Setup.Get('') then
                Clear(Setup);
            if Mgt.TryCurrentTechnician(Me) then;
        end;
        Clear(lastLatitudeValue);
        Clear(lastLongitudeValue);
        Clear(lastLocationAtValue);
        Clear(lastLocationOrderNoValue);
        if Setup."Track Location While Working" and Me.Active and (Me.Dispatcher or (Me."User Name" = Rec."User Name")) then begin
            lastLatitudeValue := Rec."Last Latitude";
            lastLongitudeValue := Rec."Last Longitude";
            lastLocationAtValue := Rec."Last Location At";
            lastLocationOrderNoValue := Rec."Last Location Order No.";
        end;
        openJobsValue := Planning.OpenJobs(Rec."Resource No.");
        skillsValue := Planning.SkillsText(Rec."Resource No.");
    end;

    var
        Setup: Record "DOPSWHS Service Setup";
        Me: Record "DOPSWHS Service Technician";
        Planning: Codeunit "DOPSWHS Service Planning";
        ContextLoaded: Boolean;
        lastLatitudeValue: Decimal;
        lastLongitudeValue: Decimal;
        lastLocationAtValue: DateTime;
        lastLocationOrderNoValue: Code[20];
        openJobsValue: Integer;
        skillsValue: Text;
}
