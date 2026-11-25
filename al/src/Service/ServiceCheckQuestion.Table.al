/// <summary>
/// Checklist the technician answers when finishing a job ("İşi Bitir"). Questions with a blank
/// service item group are asked for every job; the others only for service items of that group.
/// The answers are kept in the service log, so they survive posting and invoicing.
/// </summary>
table 72104 "DOPSWHS Service Check Question"
{
    Caption = 'Service Checklist Question';
    DataClassification = CustomerContent;
    LookupPageId = "DOPSWHS Service Checklist";
    DrillDownPageId = "DOPSWHS Service Checklist";

    fields
    {
        field(1; "Service Item Group Code"; Code[10]) { Caption = 'Service Item Group Code'; TableRelation = "Service Item Group"; }
        field(2; "Line No."; Integer) { Caption = 'Line No.'; }
        field(10; Question; Text[250]) { Caption = 'Question'; }
        field(11; "Answer Type"; Enum "DOPSWHS Svc Check Answer Type") { Caption = 'Answer Type'; }
        field(12; Required; Boolean) { Caption = 'Required'; }
        field(13; Blocked; Boolean) { Caption = 'Blocked'; }
    }

    keys
    {
        key(PK; "Service Item Group Code", "Line No.") { Clustered = true; }
    }

    trigger OnInsert()
    var
        Last: Record "DOPSWHS Service Check Question";
    begin
        // Numbered per group: a new question goes after the last one of its own group.
        if "Line No." <> 0 then
            exit;
        Last.SetRange("Service Item Group Code", "Service Item Group Code");
        if Last.FindLast() then
            "Line No." := Last."Line No." + 10000
        else
            "Line No." := 10000;
    end;
}
