tableextension 72200 "DOPSWHS Quarantine Bin" extends Bin
{
    fields
    {
        field(72200; "DOPSWHS Quarantine"; Boolean)
        {
            Caption = 'Karantina', Locked = true;
            DataClassification = CustomerContent;
        }
    }
}
