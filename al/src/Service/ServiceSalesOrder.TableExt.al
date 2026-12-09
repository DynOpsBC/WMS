// "Sales order this service is for": typed in the office or picked on the terminal. The same
// field number on the posted documents lets standard posting carry the value over.
tableextension 72121 "DOPSWHS Svc Header Sales Order" extends "Service Header"
{
    fields
    {
        field(72101; "DOPSWHS Sales Order No."; Code[20])
        {
            Caption = 'Sales Order No.';
            DataClassification = CustomerContent;
            TableRelation = "Sales Header"."No." where("Document Type" = const(Order));
            // The sales order may already be invoiced and gone; its number must still be accepted.
            ValidateTableRelation = false;

            trigger OnValidate()
            var
                ServiceLog: Codeunit "DOPSWHS Service Log";
            begin
                if "Document Type" = "Document Type"::Order then
                    ServiceLog.SetSalesOrder("No.", "DOPSWHS Sales Order No.");
            end;
        }
        // Set when the order was opened by a device alert (IoT); a repeated alert finds the open order by it.
        field(72102; "DOPSWHS Alert ID"; Text[100])
        {
            Caption = 'Device Alert ID';
            DataClassification = CustomerContent;
            Editable = false;
        }
        // Ayıkband (2 Ara 2026): the office picks the technician while it opens the order. Every
        // service item line of the order, also the ones added later, is planned for him.
        field(72103; "DOPSWHS Planned Technician"; Code[20])
        {
            Caption = 'Planned Technician';
            DataClassification = CustomerContent;
            TableRelation = "DOPSWHS Service Technician"."Resource No." where(Active = const(true));
            ValidateTableRelation = false;

            trigger OnValidate()
            var
                ServiceMgt: Codeunit "DOPSWHS Service Terminal Mgt";
            begin
                if "Document Type" = "Document Type"::Order then
                    ServiceMgt.PlanFromHeader(Rec, xRec."DOPSWHS Planned Technician");
            end;
        }
        field(72104; "DOPSWHS Planned Date"; Date)
        {
            Caption = 'Planned Date';
            DataClassification = CustomerContent;

            trigger OnValidate()
            var
                ServiceMgt: Codeunit "DOPSWHS Service Terminal Mgt";
            begin
                if ("Document Type" = "Document Type"::Order) and ("DOPSWHS Planned Technician" <> '') then
                    ServiceMgt.PlanFromHeader(Rec, "DOPSWHS Planned Technician");
            end;
        }
        // Ayıkband (7 Ara 2026): some services are shown to the customer with prices, others are
        // invoiced later and the customer sees no price. Chosen per order, on the card or the terminal.
        field(72105; "DOPSWHS Show Price"; Boolean)
        {
            Caption = 'Show Price to Customer';
            DataClassification = CustomerContent;
        }
    }
}

tableextension 72122 "DOPSWHS Svc Shpt. Sales Order" extends "Service Shipment Header"
{
    fields
    {
        field(72101; "DOPSWHS Sales Order No."; Code[20])
        {
            Caption = 'Sales Order No.';
            DataClassification = CustomerContent;
        }
        // Same number as on the Service Header: posting carries the choice over to the shipment.
        field(72105; "DOPSWHS Show Price"; Boolean)
        {
            Caption = 'Show Price to Customer';
            DataClassification = CustomerContent;
        }
    }
}

tableextension 72123 "DOPSWHS Svc Inv. Sales Order" extends "Service Invoice Header"
{
    fields
    {
        field(72101; "DOPSWHS Sales Order No."; Code[20])
        {
            Caption = 'Sales Order No.';
            DataClassification = CustomerContent;
        }
    }
}
