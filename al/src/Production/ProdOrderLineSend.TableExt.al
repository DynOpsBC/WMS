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
        // Emrin gönderildiği terminaller (boş = bütün üretim terminalleri); liste sunucuda bununla süzülür.
        field(72439; "DOPSWHS Sent Terminals"; Text[250])
        {
            Caption = 'Gönderilen Terminaller', Locked = true;
            FieldClass = FlowField;
            CalcFormula = lookup("Production Order"."DOPSWHS Sent Terminals" where(Status = field(Status), "No." = field("Prod. Order No.")));
            Editable = false;
        }
        // Terminal kendi adını bu süzgeçle bildirir (productionOrderLines?$filter=... and terminalFilter eq 'X').
        field(72438; "DOPSWHS Terminal Filter"; Code[20])
        {
            Caption = 'Terminal Süzgeci', Locked = true;
            FieldClass = FlowFilter;
        }
    }
}
