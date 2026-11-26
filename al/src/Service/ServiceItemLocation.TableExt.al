// Where the equipment stands at the customer (site › line). Optional: setup "Use Service Locations".
tableextension 72124 "DOPSWHS Svc Item Location" extends "Service Item"
{
    fields
    {
        field(72105; "DOPSWHS Service Location Code"; Code[20])
        {
            Caption = 'Service Location Code';
            DataClassification = CustomerContent;
            TableRelation = "DOPSWHS Service Location" where("Customer No." = field("Customer No."));
        }
        modify("Customer No.")
        {
            trigger OnAfterValidate()
            var
                ServiceLocation: Record "DOPSWHS Service Location";
            begin
                // The equipment moved to another customer: the old customer's site no longer applies.
                if "DOPSWHS Service Location Code" = '' then
                    exit;
                if not ServiceLocation.ReadPermission() then
                    exit;
                if ServiceLocation.Get("DOPSWHS Service Location Code") and (ServiceLocation."Customer No." = "Customer No.") then
                    exit;
                "DOPSWHS Service Location Code" := '';
            end;
        }
    }
}
