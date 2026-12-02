page 72321 "DOPSWHS Terminal Card"
{
    PageType = Card;
    SourceTable = "DOPSWHS WMS Terminal";
    Caption = 'WMS Terminali';
    ApplicationArea = All;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'Terminal';
                field(Code; Rec.Code) { ApplicationArea = All; }
                field("Label Printer Code"; Rec."Label Printer Code") { ApplicationArea = All; }
                field("Document Printer Code"; Rec."Document Printer Code") { ApplicationArea = All; }
                field("Shows Production Orders"; Rec."Shows Production Orders") { ApplicationArea = All; ToolTip = 'Terminale gönderilen üretim emirleri yalnız bu işaretin açık olduğu terminallerde listelenir. Hiçbir terminalde açık değilse gönderilen emirleri bütün terminaller görür.'; }
                field(Disabled; Rec.Disabled) { ApplicationArea = All; }
            }
        }
    }
}
