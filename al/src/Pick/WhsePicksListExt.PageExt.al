pageextension 72489 "DOPSWHS Whse Picks List Ext" extends "Warehouse Picks"
{
    // DKC (9 Ara 2026): listede toplamanın kaynak belgesi (ör. Üretim Emri UR000416).
    layout
    {
        addafter("No.")
        {
            field("DOPSWHS Source No."; Rec."DOPSWHS Source No.")
            {
                ApplicationArea = All;
                ToolTip = 'Toplamanın istinaden açıldığı kaynak belge no. (ör. UR000416).';
            }
            field("DOPSWHS Source Document"; Rec."DOPSWHS Source Document")
            {
                ApplicationArea = All;
                ToolTip = 'Toplamanın istinaden açıldığı kaynak belge türü.';
            }
        }
    }
}
