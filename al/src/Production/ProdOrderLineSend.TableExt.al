tableextension 72435 "DOPSWHS Prod Line Send" extends "Prod. Order Line"
{
    fields
    {
        field(72434; "DOPSWHS Sent to Terminal"; Boolean)
        {
            Caption = 'Terminale Gönderildi', Locked = true;
            FieldClass = FlowField;
            CalcFormula = exist("Production Order" where(Status = field(Status), "No." = field("Prod. Order No."), "DOPSWHS Sent to Terminal" = const(true)));
            Editable = false;
        }
    }
}
