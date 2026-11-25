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
    }
    keys { key(PK; "Primary Key") { Clustered = true; } }
    procedure GetSetup()
    begin
        if not Get('') then begin
            Init();
            Insert(true);
        end;
    end;
}
