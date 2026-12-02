pageextension 72440 "DOPSWHS Item Categories LP" extends "Item Categories"
{
    layout
    {
        addafter(Description)
        {
            field("DOPSWHS LP No. Series"; Rec."DOPSWHS LP No. Series") { ApplicationArea = All; ToolTip = 'Bu kategorideki ve alt kategorilerindeki maddeler için açılan LP''ler bu seriden numara alır (ör. yarı mamul için YLP): üretim çıkışı, stoktan LP ve mal kabul. Boşsa üst kategorinin serisi, o da yoksa WMS kurulumundaki seriler kullanılır.'; }
        }
    }
}
