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
                field(Name; Rec.Name) { ApplicationArea = All; ToolTip = 'Terminale verilen isim (örn. Pres Hattı 1). Terminale Gönder penceresinde terminal kodunun yanında görünür.'; }
                field(Place; Rec.Place) { ApplicationArea = All; ToolTip = 'Terminalin fabrikada bulunduğu yer (örn. Üretim holü, paketleme). Terminale Gönder penceresinde görünür.'; }
                field("Label Printer Code"; Rec."Label Printer Code") { ApplicationArea = All; }
                field("Document Printer Code"; Rec."Document Printer Code") { ApplicationArea = All; }
                field("Shows Production Orders"; Rec."Shows Production Orders") { ApplicationArea = All; ToolTip = 'Terminale gönderilen üretim emirleri yalnız bu işaretin açık olduğu terminallerde listelenir. Hiçbir terminalde açık değilse gönderilen emirleri bütün terminaller görür.'; }
                field(Disabled; Rec.Disabled) { ApplicationArea = All; }
            }
        }
    }
}
