page 72286 "DOPSWHS Local User Card"
{
    PageType = Card;
    SourceTable = "DOPSWHS Local User";
    Caption = 'WMS Operatörü';
    InsertAllowed = false;
    DeleteAllowed = false;
    ApplicationArea = All;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'General';
                field("Operator Code"; Rec."Operator Code") { ApplicationArea = All; Editable = false; }
                field("Username"; Rec.Username) { ApplicationArea = All; Editable = false; }
                field("Display Name"; Rec."Display Name") { ApplicationArea = All; Editable = false; }
                field("Department"; Rec."Department") { ApplicationArea = All; }
                field("Disabled"; Rec.Disabled) { ApplicationArea = All; }
            }
            group(Defaults)
            {
                Caption = 'Mobil Varsayılanları';
                field("Default Location Code"; Rec."Default Location Code") { ApplicationArea = All; }
                field("Default Bin Code"; Rec."Default Bin Code") { ApplicationArea = All; }
                field("Locale"; Rec.Locale) { ApplicationArea = All; ToolTip = 'tr / en / de'; }
                field("Hide Test Tools"; Rec."Hide Test Tools") { ApplicationArea = All; }
                field("Hide Admin Tools"; Rec."Hide Admin Tools") { ApplicationArea = All; }
            }
            group(Telemetry)
            {
                Caption = 'Telemetri';
                field("Last Login DateTime"; Rec."Last Login DateTime") { ApplicationArea = All; Editable = false; }
                field("Failed Login Count"; Rec."Failed Login Count") { ApplicationArea = All; Editable = false; }
                field("Created DateTime"; Rec."Created DateTime") { ApplicationArea = All; Editable = false; }
                field("Created By"; Rec."Created By") { ApplicationArea = All; Editable = false; }
            }
        }
    }
}
