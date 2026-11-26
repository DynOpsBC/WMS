/// <summary>
/// Where the customer's equipment stands: site › line (› section), up to three levels. A service
/// item points to one location; the board and the terminal show its path ("Tesis › Hat").
/// </summary>
table 72105 "DOPSWHS Service Location"
{
    Caption = 'Service Location';
    DataClassification = CustomerContent;
    LookupPageId = "DOPSWHS Service Locations";
    DrillDownPageId = "DOPSWHS Service Locations";

    fields
    {
        field(1; "Code"; Code[20]) { Caption = 'Code'; NotBlank = true; }
        field(2; "Customer No."; Code[20])
        {
            Caption = 'Customer No.';
            TableRelation = Customer;

            trigger OnValidate()
            var
                Parent: Record "DOPSWHS Service Location";
            begin
                if "Customer No." = xRec."Customer No." then
                    exit;
                if HasChildren() then
                    Error(CustomerChildrenErr, Code);
                if IsUsed() then
                    Error(CustomerUsedErr, Code);
                if ("Parent Code" <> '') and Parent.Get("Parent Code") and (Parent."Customer No." <> "Customer No.") then
                    Error(ParentCustomerErr, Parent.Code, Parent."Customer No.");
            end;
        }
        field(3; Description; Text[100]) { Caption = 'Description'; }
        field(4; "Parent Code"; Code[20])
        {
            Caption = 'Parent Code';
            TableRelation = "DOPSWHS Service Location" where("Customer No." = field("Customer No."));

            trigger OnValidate()
            begin
                if ("Parent Code" <> xRec."Parent Code") and HasChildren() then
                    Error(ParentChildrenErr, Code);
                Place();
            end;
        }
        // 0 = site, 1 = line, 2 = section. Kept by the table: the tree and the API read it.
        field(5; Level; Integer) { Caption = 'Level'; Editable = false; MinValue = 0; }
        field(6; "Customer Name"; Text[100])
        {
            Caption = 'Customer Name';
            FieldClass = FlowField;
            CalcFormula = lookup(Customer.Name where("No." = field("Customer No.")));
            Editable = false;
        }
        // Parent codes followed by the own code: sorting by it lists every location under its parent.
        field(7; "Sort Key"; Code[64]) { Caption = 'Sort Key'; Editable = false; }
    }

    keys
    {
        key(PK; "Code") { Clustered = true; }
        key(Tree; "Customer No.", "Sort Key") { }
        key(Parent; "Parent Code") { }
    }

    fieldgroups
    {
        fieldgroup(DropDown; "Code", Description, "Customer No.") { }
    }

    trigger OnInsert()
    begin
        TestField("Customer No.");
        Place();
    end;

    trigger OnModify()
    begin
        TestField("Customer No.");
        Place();
    end;

    trigger OnDelete()
    begin
        if HasChildren() then
            Error(DeleteChildrenErr, Code);
        if IsUsed() then
            Error(DeleteUsedErr, Code);
    end;

    trigger OnRename()
    begin
        Error(RenameErr);
    end;

    /// <summary>"Tesis › Hat": the descriptions from the site down to this location.</summary>
    procedure Path(): Text
    var
        Parent: Record "DOPSWHS Service Location";
        Result: Text;
        Guard: Integer;
    begin
        Result := Title();
        Parent := Rec;
        while (Parent."Parent Code" <> '') and (Guard < 5) do begin
            if not Parent.Get(Parent."Parent Code") then
                exit(Result);
            Result := Parent.Title() + PathSeparatorTok + Result;
            Guard += 1;
        end;
        exit(Result);
    end;

    procedure Title(): Text
    begin
        if Description <> '' then
            exit(Description);
        exit(Code);
    end;

    /// <summary>Checks the parent (same customer, no loop, at most three levels) and sets level and sort key.</summary>
    local procedure Place()
    var
        Parent: Record "DOPSWHS Service Location";
    begin
        if "Parent Code" = '' then begin
            Level := 0;
            "Sort Key" := Code;
            exit;
        end;
        if "Parent Code" = Code then
            Error(ParentSelfErr);
        if not Parent.Get("Parent Code") then
            Error(ParentMissingErr, "Parent Code");
        if "Customer No." = '' then
            "Customer No." := Parent."Customer No.";
        if Parent."Customer No." <> "Customer No." then
            Error(ParentCustomerErr, Parent.Code, Parent."Customer No.");
        if Parent.Level >= MaxLevel() then
            Error(DepthErr, Parent.Code);
        Level := Parent.Level + 1;
        "Sort Key" := CopyStr(Parent."Sort Key" + '|' + Code, 1, MaxStrLen("Sort Key"));
    end;

    local procedure MaxLevel(): Integer
    begin
        exit(2);
    end;

    local procedure HasChildren(): Boolean
    var
        Child: Record "DOPSWHS Service Location";
    begin
        if Code = '' then
            exit(false);
        Child.SetRange("Parent Code", Code);
        exit(not Child.IsEmpty());
    end;

    local procedure IsUsed(): Boolean
    var
        ServiceItem: Record "Service Item";
    begin
        if Code = '' then
            exit(false);
        ServiceItem.SetRange("DOPSWHS Service Location Code", Code);
        exit(not ServiceItem.IsEmpty());
    end;

    var
        PathSeparatorTok: Label ' › ', Locked = true;
        ParentSelfErr: Label 'Bir yer kendisinin üst yeri olamaz.';
        ParentMissingErr: Label '%1 kodlu üst yer bulunamadı. Önce üst yeri (tesis) tanımlayın.', Comment = '%1 = Üst yer kodu';
        ParentCustomerErr: Label '%1 üst yeri %2 müşterisine ait. Aynı müşterinin yerlerinden birini seçin.', Comment = '%1 = Üst yer kodu, %2 = Müşteri no';
        DepthErr: Label '%1 yerinin altına yer açılamaz: en fazla üç düzey (tesis › hat › bölüm) kullanılır.', Comment = '%1 = Üst yer kodu';
        ParentChildrenErr: Label '%1 yerinin alt yerleri var; üst yeri değiştirilemez. Önce alt yerleri taşıyın.', Comment = '%1 = Yer kodu';
        CustomerChildrenErr: Label '%1 yerinin alt yerleri var; müşterisi değiştirilemez.', Comment = '%1 = Yer kodu';
        CustomerUsedErr: Label '%1 yeri servis maddelerinde kullanılıyor; müşterisi değiştirilemez.', Comment = '%1 = Yer kodu';
        DeleteChildrenErr: Label '%1 yerinin alt yerleri var. Önce alt yerleri silin.', Comment = '%1 = Yer kodu';
        DeleteUsedErr: Label '%1 yeri servis maddelerinde kullanılıyor. Önce servis maddelerinden bu yeri kaldırın.', Comment = '%1 = Yer kodu';
        RenameErr: Label 'Yer kodu değiştirilemez. Yeni bir yer açıp servis maddelerini ona taşıyın.';
}
