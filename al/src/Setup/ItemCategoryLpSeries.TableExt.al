/// <summary>
/// BADE (2 Ara 2026, Merve): LP numara serisi madde kategorisine göre. Yarı mamul kategorisine
/// YLP yazılırsa o kategorideki (ve alt kategorilerindeki) maddeler için açılan LP'ler YLP alır.
/// </summary>
tableextension 72440 "DOPSWHS Item Category LP" extends "Item Category"
{
    fields
    {
        field(72440; "DOPSWHS LP No. Series"; Code[20])
        {
            Caption = 'LP No. Serisi';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";
        }
    }
}
