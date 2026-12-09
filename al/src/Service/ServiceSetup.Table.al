table 72100 "DOPSWHS Service Setup"
{
    DataClassification = CustomerContent;
    fields
    {
        field(1; "Primary Key"; Code[10]) { }
        field(2; Enabled; Boolean) { }
        field(3; "Hide Warehouse Modules"; Boolean) { }
        field(4; "Default Work Type Code"; Code[10]) { TableRelation = "Work Type"; }
        field(5; "Default Location Code"; Code[10]) { TableRelation = Location; }
        field(6; "Allow Terminal Posting"; Boolean) { InitValue = true; }
        field(7; "Require Signature"; Boolean) { }
        field(8; "Labor Rounding (Hours)"; Decimal) { InitValue = 0.25; MinValue = 0; }
        // Position of the terminal when the technician starts and finishes a job (never tracked in between).
        field(9; "Record Location"; Boolean) { Caption = 'Record Location at Start and Finish'; }
        field(10; "Notify Customer on Start"; Boolean) { Caption = 'E-Mail Customer When Work Starts'; }
        field(11; "Notify Customer on Post"; Boolean) { Caption = 'E-Mail Customer When Service Is Posted'; }
        // Receives a copy of every notification. In a sandbox it is the only recipient.
        field(12; "Notification Copy E-Mail"; Text[250]) { Caption = 'Notification Copy E-Mail'; ExtendedDatatype = EMail; }
        // Periodic maintenance: contract visits planned up to this many days ahead are created as service orders.
        field(13; "Maintenance Lead Days"; Integer) { Caption = 'Maintenance Lead Days'; MinValue = 0; MaxValue = 60; }
        // 1.14.0.16: optional features, all off by default (a customer who does not want them sees no change).
        // Planning: the office assigns a job to a technician on the board; the terminal shows "my jobs".
        field(14; "Use Assignment"; Boolean) { Caption = 'Use Technician Assignment'; }
        // Technicians are suggested by the skills (standard Resource Skills) the equipment asks for.
        field(15; "Use Skill Matching"; Boolean) { Caption = 'Suggest Technicians by Skill'; }
        field(16; "Use SLA"; Boolean) { Caption = 'Use SLA'; }
        field(17; "SLA Warning (Hours)"; Decimal) { Caption = 'SLA Warning (Hours)'; InitValue = 2; MinValue = 0; DecimalPlaces = 0 : 2; }
        // Response target of an order opened on the terminal, by an alert or on the portal, when
        // neither a service contract nor the service item gives a response time.
        field(18; "SLA Response Hours (High)"; Decimal) { Caption = 'SLA Response Hours (High Priority)'; MinValue = 0; DecimalPlaces = 0 : 2; }
        field(19; "SLA Response Hours (Medium)"; Decimal) { Caption = 'SLA Response Hours (Medium Priority)'; MinValue = 0; DecimalPlaces = 0 : 2; }
        field(20; "SLA Response Hours (Low)"; Decimal) { Caption = 'SLA Response Hours (Low Priority)'; MinValue = 0; DecimalPlaces = 0 : 2; }
        // The office address that is told about a missed response target; blank = service log only.
        field(21; "SLA Alert E-Mail"; Text[250]) { Caption = 'SLA Alert E-Mail'; ExtendedDatatype = EMail; }
        // Site > line hierarchy of the customer's equipment.
        field(22; "Use Service Locations"; Boolean) { Caption = 'Use Service Locations'; }
        field(23; "Use Van Stock"; Boolean) { Caption = 'Use Van Stock'; }
        field(24; "Van Replenish From Location"; Code[10]) { Caption = 'Van Replenish From Location'; TableRelation = Location where("Use As In-Transit" = const(false)); }
        field(25; "Van In-Transit Code"; Code[10]) { Caption = 'Van In-Transit Code'; TableRelation = Location where("Use As In-Transit" = const(true)); }
        field(26; "Use Customer Portal"; Boolean) { Caption = 'Use Customer Portal'; }
        // Address of the portal gateway (docs/service/portal); only used to show the customer link.
        field(27; "Portal URL"; Text[250]) { Caption = 'Portal URL'; ExtendedDatatype = URL; }
        // The terminal sends its position every few minutes while a job is in progress (privacy switch).
        field(28; "Track Location While Working"; Boolean) { Caption = 'Track Location While Working'; }
        field(29; "Track Interval (Minutes)"; Integer) { Caption = 'Track Interval (Minutes)'; InitValue = 10; MinValue = 1; MaxValue = 120; }
        // New service orders start with "Show Price to Customer" set to this value.
        field(30; "Show Prices by Default"; Boolean) { Caption = 'Show Prices to Customer by Default'; }
    }
    keys { key(PK; "Primary Key") { Clustered = true; } }
    procedure GetSetup()
    begin
        if not Get('') then begin
            Init();
            Insert(true);
        end;
    end;

    /// <summary>The setup record of a company that used the service module before 1.14.0.16 has 0 here.</summary>
    procedure TrackIntervalMinutes(): Integer
    begin
        if "Track Interval (Minutes)" > 0 then
            exit("Track Interval (Minutes)");
        exit(10);
    end;
}
