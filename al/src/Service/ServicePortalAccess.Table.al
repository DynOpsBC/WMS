/// <summary>
/// Customer portal link: one secret token per customer. Whoever opens the link sees the service
/// orders of that customer and can ask for service. Switching Active off closes the link at once.
/// </summary>
table 72106 "DOPSWHS Svc Portal Access"
{
    Caption = 'Service Portal Access';
    DataClassification = CustomerContent;

    fields
    {
        field(1; "Customer No."; Code[20]) { Caption = 'Customer No.'; TableRelation = Customer; NotBlank = true; }
        field(2; Token; Guid) { Caption = 'Token'; Editable = false; }
        field(3; Active; Boolean) { Caption = 'Active'; InitValue = true; }
        field(4; "Customer Name"; Text[100])
        {
            Caption = 'Customer Name';
            FieldClass = FlowField;
            CalcFormula = lookup(Customer.Name where("No." = field("Customer No.")));
            Editable = false;
        }
        field(5; "Created At"; DateTime) { Caption = 'Created At'; Editable = false; }
    }

    keys
    {
        key(PK; "Customer No.") { Clustered = true; }
        key(Token; Token) { }
    }

    trigger OnInsert()
    begin
        TestField("Customer No.");
        if IsNullGuid(Token) then
            NewToken();
    end;

    /// <summary>A new token: the link the customer has stops working.</summary>
    procedure NewToken()
    begin
        Token := CreateGuid();
        "Created At" := CurrentDateTime();
    end;

    /// <summary>The token as it is written in the link (no braces, lower case).</summary>
    procedure TokenText(): Text
    begin
        if IsNullGuid(Token) then
            exit('');
        exit(LowerCase(DelChr(Format(Token), '=', '{}')));
    end;
}
