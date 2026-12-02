tableextension 72434 "DOPSWHS Prod Order Send" extends "Production Order"
{
    fields
    {
        field(72434; "DOPSWHS Sent to Terminal"; Boolean) { Caption = 'Terminale Gönderildi', Locked = true; DataClassification = CustomerContent; Editable = false; }
        field(72435; "DOPSWHS Sent At"; DateTime) { Caption = 'Terminale Gönderilme Zamanı', Locked = true; DataClassification = CustomerContent; Editable = false; }
        field(72436; "DOPSWHS Sent By"; Code[50]) { Caption = 'Terminale Gönderen', Locked = true; DataClassification = EndUserIdentifiableInformation; Editable = false; }
        // Emrin gönderildiği üretim terminali. Boş = bütün üretim terminalleri.
        field(72437; "DOPSWHS Sent Terminal"; Code[20]) { Caption = 'Gönderilen Terminal', Locked = true; DataClassification = CustomerContent; Editable = false; TableRelation = "DOPSWHS WMS Terminal"; ValidateTableRelation = false; }
    }
}
