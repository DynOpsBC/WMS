table 72190 "DOPS Svc Seed"
{
    DataClassification = SystemMetadata;
    fields
    {
        field(1; "Code"; Code[10]) { }
        field(2; "Last Result"; Text[2048]) { }
    }
    keys { key(PK; "Code") { Clustered = true; } }
}

page 72190 "DOPS Svc Seed API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'seed';
    APIVersion = 'v1.0';
    EntityName = 'serviceSeed';
    EntitySetName = 'serviceSeeds';
    SourceTable = "DOPS Svc Seed";
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    DeleteAllowed = false;
    ModifyAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { }
                field(code; Rec."Code") { }
                field(lastResult; Rec."Last Result") { }
            }
        }
    }

    trigger OnOpenPage()
    begin
        if not Rec.Get('SEED') then begin
            Rec.Init();
            Rec."Code" := 'SEED';
            Rec.Insert();
        end;
    end;

    [ServiceEnabled]
    procedure resetSeed(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
        Result: Text;
    begin
        Seeder.DeleteDemoOrders();
        Result := Seeder.Seed();
        Rec."Last Result" := CopyStr(Result, 1, MaxStrLen(Rec."Last Result"));
        Rec.Modify();
        exit(Result);
    end;

    [ServiceEnabled]
    procedure addDemoOrder(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.AddExtraOrder());
    end;

    [ServiceEnabled]
    procedure seedChecklist(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SeedChecklist());
    end;

    /// <summary>Sandbox test switch for the location and customer notification settings.</summary>
    [ServiceEnabled]
    procedure setServiceOptions(recordLocation: Boolean; notifyOnStart: Boolean; notifyOnPost: Boolean; copyEMail: Text): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SetServiceOptions(recordLocation, notifyOnStart, notifyOnPost, copyEMail));
    end;

    /// <summary>Demo service contract (3-month maintenance) for one service item, first visit due today.</summary>
    [ServiceEnabled]
    procedure seedContract(serviceItemNo: Code[20]): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SeedContract(serviceItemNo));
    end;

    /// <summary>Runs the periodic maintenance job; returns the number of service orders created.</summary>
    [ServiceEnabled]
    procedure runMaintenance(): Text
    var
        Maintenance: Codeunit "DOPSWHS Service Maintenance";
    begin
        exit(Format(Maintenance.CreateDueOrders(), 0, 9));
    end;

    /// <summary>Sandbox test switches for the optional features of 1.14.0.16 (assignment, skills, SLA, locations, van stock, portal, tracking).</summary>
    [ServiceEnabled]
    procedure setFeatureSwitches(useAssignment: Boolean; useSkillMatching: Boolean; useSla: Boolean; useServiceLocations: Boolean; useVanStock: Boolean; useCustomerPortal: Boolean; trackLocation: Boolean): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SetFeatureSwitches(useAssignment, useSkillMatching, useSla, useServiceLocations, useVanStock, useCustomerPortal, trackLocation));
    end;

    /// <summary>What the sandbox has for the 1.14.0.16 tests: locations, numbering, candidate parts (read-only).</summary>
    [ServiceEnabled]
    procedure inspectFeatures(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.InspectFeatures());
    end;

    /// <summary>Demo data for the 1.14.0.16 features: SLA hours, skills, second technician, van location, service locations, portal link.</summary>
    [ServiceEnabled]
    procedure seedFeatures(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SeedFeatures());
    end;

    /// <summary>Moves the order and response time of a service order back by a number of hours (to test SLA states).</summary>
    [ServiceEnabled]
    procedure shiftOrder(orderNo: Code[20]; hoursBack: Integer): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.ShiftOrder(orderNo, hoursBack));
    end;

    /// <summary>Deletes a stray test resolution code from the sandbox.</summary>
    [ServiceEnabled]
    procedure deleteResolution(code: Code[10]): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.DeleteResolution(code));
    end;

    /// <summary>Renames a sandbox service order (guide screenshots must not show test wording).</summary>
    [ServiceEnabled]
    procedure renameOrder(orderNo: Code[20]; description: Text): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.RenameOrder(orderNo, description));
    end;

    /// <summary>
    /// Office flow of 2 Dec 2026: opens a service order the way the card does (insert, customer,
    /// planned technician, then service item lines filled after insert) and reports the plans.
    /// </summary>
    [ServiceEnabled]
    procedure officeOrder(customerNo: Code[20]; serviceItemNo: Code[20]; secondServiceItemNo: Code[20]; resourceNo: Code[20]; plannedDate: Date; description: Text): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.OfficeOrder(customerNo, serviceItemNo, secondServiceItemNo, resourceNo, plannedDate, description));
    end;

    /// <summary>Office side of a van replenishment: posts the shipment of the transfer order.</summary>
    [ServiceEnabled]
    procedure shipVanReplenishment(documentNo: Code[20]): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.ShipTransfer(documentNo));
    end;

    /// <summary>Sets only "Record Location at Start and Finish" (the other notification options stay as they are).</summary>
    [ServiceEnabled]
    procedure setRecordLocation(recordLocation: Boolean): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SetRecordLocation(recordLocation));
    end;

    /// <summary>Sets the office address that is told about missed response targets ('' = none).</summary>
    [ServiceEnabled]
    procedure setSlaAlertEMail(eMail: Text): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
    begin
        exit(Seeder.SetSlaAlertEMail(eMail));
    end;

    /// <summary>Runs the SLA watch; returns the number of orders newly found late.</summary>
    [ServiceEnabled]
    procedure runSlaWatch(): Text
    var
        ServiceSla: Codeunit "DOPSWHS Service SLA";
    begin
        exit(Format(ServiceSla.CheckBreaches(), 0, 9));
    end;

    [ServiceEnabled]
    procedure runSeed(): Text
    var
        Seeder: Codeunit "DOPS Svc Seeder";
        Result: Text;
    begin
        Result := Seeder.Seed();
        Rec."Last Result" := CopyStr(Result, 1, MaxStrLen(Rec."Last Result"));
        Rec.Modify();
        exit(Result);
    end;
}

codeunit 72191 "DOPS Svc Seeder"
{
    Permissions = tabledata Resource = RIM, tabledata "Resource Unit of Measure" = RIM, tabledata "Service Item" = RIM,
        tabledata "Service Item Group" = RIM, tabledata "Service Header" = RIMD, tabledata "Service Item Line" = RIM,
        tabledata "Symptom Code" = RIM, tabledata "Resolution Code" = RIM, tabledata "Fault Code" = RIM, tabledata "Fault Area" = RIM,
        tabledata "DOPSWHS Service Setup" = RIM, tabledata "Service Mgt. Setup" = RIM, tabledata "No. Series" = RI, tabledata "No. Series Line" = RI, tabledata "DOPSWHS Service Technician" = RIM, tabledata "DOPSWHS Service Check Question" = RIM, tabledata "Service Contract Header" = RIM, tabledata "Service Contract Line" = RIM,
        tabledata "Skill Code" = RIM, tabledata "Resource Skill" = RIM, tabledata Location = RIM, tabledata "DOPSWHS Service Location" = RIM,
        tabledata "DOPSWHS Svc Portal Access" = RIM, tabledata "Transfer Header" = RIM, tabledata "Transfer Line" = RIM,
        tabledata "Inventory Posting Setup" = RIM, tabledata "General Posting Setup" = RIM;

    var
        Log: TextBuilder;

    procedure OfficeOrder(CustomerNo: Code[20]; ServiceItemNo: Code[20]; SecondServiceItemNo: Code[20]; ResourceNo: Code[20]; PlannedDate: Date; Description: Text): Text
    var
        EnvInfo: Codeunit "Environment Information";
        Header: Record "Service Header";
        Allocation: Record "Service Order Allocation";
        Result: TextBuilder;
    begin
        if not EnvInfo.IsSandbox() then
            Error('Yalnız sandbox.');
        Header.Init();
        Header."Document Type" := Header."Document Type"::Order;
        Header.Insert(true);
        Header.Validate("Customer No.", CustomerNo);
        Header.Validate(Description, CopyStr(Description, 1, MaxStrLen(Header.Description)));
        Header.Validate("DOPSWHS Planned Date", PlannedDate);
        Header.Validate("DOPSWHS Planned Technician", ResourceNo);
        Header.Modify(true);
        AddOfficeItemLine(Header, ServiceItemNo);
        if SecondServiceItemNo <> '' then
            AddOfficeItemLine(Header, SecondServiceItemNo);
        Result.Append(Header."No.");
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Document No.", Header."No.");
        if Allocation.FindSet() then
            repeat
                Result.Append(StrSubstNo(' | satir %1 madde %2 kaynak %3 tarih %4 saat %5 durum %6', Allocation."Service Item Line No.",
                    Allocation."Service Item No.", Allocation."Resource No.", Allocation."Allocation Date", Allocation."Allocated Hours", Allocation.Status));
            until Allocation.Next() = 0;
        exit(Result.ToText());
    end;

    local procedure AddOfficeItemLine(Header: Record "Service Header"; ServiceItemNo: Code[20])
    var
        ItemLine: Record "Service Item Line";
        Last: Record "Service Item Line";
    begin
        Last.SetRange("Document Type", Header."Document Type");
        Last.SetRange("Document No.", Header."No.");
        ItemLine.Init();
        ItemLine."Document Type" := Header."Document Type";
        ItemLine."Document No." := Header."No.";
        ItemLine."Line No." := 10000;
        if Last.FindLast() then
            ItemLine."Line No." := Last."Line No." + 10000;
        ItemLine.Insert(true);
        ItemLine.Validate("Service Item No.", ServiceItemNo);
        ItemLine.Modify(true);
    end;

    procedure Seed(): Text
    var
        EnvInfo: Codeunit "Environment Information";
        Defaults: Codeunit "DOPSWHS Service Defaults";
        GenProd: Code[20];
        VatProd: Code[20];
        SiAkcansa: Code[20];
        SiAksa: Code[20];
        SiTupras: Code[20];
        OrderNo: Code[20];
    begin
        if not EnvInfo.IsSandbox() then
            Error('Bu demo verisi yalnız sandbox ortamında oluşturulabilir.');
        SetFaultLevel();
        Defaults.CreateMissingDefaults();
        Log.AppendLine('defaults ok');

        AddSymptom('ASINMA', 'Bant yüzeyinde aşınma');
        AddSymptom('EKACILMA', 'Bant ekinde açılma');
        AddResolution('VULKANIZE', 'Sıcak vulkanize ek yapıldı');
        AddResolution('SOGUKEK', 'Soğuk ek yapıldı');
        AddFault('BANT', 'YIRTIK', 'YIRTIK', 'Bant yırtığı');
        AddFault('BANT', 'EKACILMA', 'EK', 'Ek bölgesi arızası');
        AddFault('BANT', 'KAYMA', 'GERGI', 'Gergi / hizalama sorunu');
        AddFault('RULO', 'SES', 'RULMAN', 'Taşıyıcı rulo rulmanı');

        PickPostingGroups(GenProd, VatProd);
        AddResource('TEKN01', 'Ahmet Saha', GenProd, VatProd);
        AddResource('TEKN02', 'Mehmet Usta', GenProd, VatProd);

        AddServiceItemGroup('KONVEYOR', 'Konveyör hatları');
        SiAkcansa := AddServiceItem('120.01.00008', 'K-12 klinker taşıma bandı (1200 mm)', 'AKC-K12');
        SiAksa := AddServiceItem('120.01.00002', 'B-3 hammadde besleme konveyörü', 'AKS-B3');
        SiTupras := AddServiceItem('120.01.00004', 'H-7 kok taşıma hattı', 'TUP-H7');

        SetupTerminal();

        OrderNo := AddOrder('120.01.00008', SiAkcansa, 'K-12 bandında yırtık, ek yapılacak', 'Bant ortasında 40 cm yırtık; hat durdu.');
        SetPriority(OrderNo, 2);
        OrderNo := AddOrder('120.01.00002', SiAksa, 'B-3 konveyör periyodik bakım', 'Aylık bakım: rulo ve gergi kontrolü.');
        Allocate(OrderNo, 'TEKN01', 2);
        OrderNo := AddOrder('120.01.00004', SiTupras, 'H-7 hattında bant kayması', 'Tahrik tamburunda kayma, ses var.');
        SetPriority(OrderNo, 1);
        Allocate(OrderNo, 'TEKN01', 3);
        exit(Log.ToText());
    end;

    /// <summary>Demo checklist: one general question and two for the KONVEYOR group.</summary>
    procedure SeedChecklist(): Text
    var
        EnvInfo: Codeunit "Environment Information";
    begin
        if not EnvInfo.IsSandbox() then
            Error('Bu demo verisi yalnız sandbox ortamında oluşturulabilir.');
        AddServiceItemGroup('KONVEYOR', 'Konveyör hatları');
        AddQuestion('', 10000, 'Çalışma alanı temizlendi, emniyet kilitleri kaldırıldı mı?', Enum::"DOPSWHS Svc Check Answer Type"::YesNo, true);
        AddQuestion('KONVEYOR', 10000, 'Bant gerginliği ölçümü (mm)', Enum::"DOPSWHS Svc Check Answer Type"::Number, true);
        AddQuestion('KONVEYOR', 20000, 'Rulo ve rulman gözlemi', Enum::"DOPSWHS Svc Check Answer Type"::Text, false);
        exit(Log.ToText());
    end;

    local procedure AddQuestion(GroupCode: Code[10]; LineNo: Integer; QuestionText: Text[250]; AnswerType: Enum "DOPSWHS Svc Check Answer Type"; IsRequired: Boolean)
    var
        Q: Record "DOPSWHS Service Check Question";
    begin
        if Q.Get(GroupCode, LineNo) then exit;
        Q.Init();
        Q."Service Item Group Code" := GroupCode;
        Q."Line No." := LineNo;
        Q.Question := QuestionText;
        Q."Answer Type" := AnswerType;
        Q.Required := IsRequired;
        Q.Insert();
        Log.AppendLine('checklist ' + GroupCode + ' ' + Format(LineNo));
    end;

    procedure SeedContract(ServiceItemNo: Code[20]): Text
    var
        EnvInfo: Codeunit "Environment Information";
        ServiceMgtSetup: Record "Service Mgt. Setup";
        ServiceItem: Record "Service Item";
        Contract: Record "Service Contract Header";
        ContractLine: Record "Service Contract Line";
        Period: DateFormula;
    begin
        if not EnvInfo.IsSandbox() then
            Error('Bu demo verisi yalnız sandbox ortamında oluşturulabilir.');
        ServiceItem.Get(ServiceItemNo);
        ServiceMgtSetup.Get();
        if ServiceMgtSetup."Service Contract Nos." = '' then
            ServiceMgtSetup."Service Contract Nos." := Series('SRV-SOZ', 'Servis sözleşmeleri', 'SZ000001');
        if ServiceMgtSetup."Contract Serv. Ord.  Max. Days" = 0 then
            ServiceMgtSetup."Contract Serv. Ord.  Max. Days" := 31;
        ServiceMgtSetup.Modify();

        Evaluate(Period, '<3M>');
        Contract.Init();
        Contract."Contract Type" := Contract."Contract Type"::Contract;
        Contract.Insert(true);
        Contract.Validate("Customer No.", ServiceItem."Customer No.");
        Contract.Validate("Starting Date", Today());
        Contract.Validate("Service Period", Period);
        Contract.Description := 'Üç aylık periyodik bakım (demo)';
        Contract.Modify(true);

        ContractLine.Init();
        ContractLine."Contract Type" := Contract."Contract Type";
        ContractLine."Contract No." := Contract."Contract No.";
        ContractLine."Line No." := 10000;
        ContractLine."Customer No." := Contract."Customer No.";
        ContractLine."Ship-to Code" := Contract."Ship-to Code";
        ContractLine."Starting Date" := Contract."Starting Date";
        ContractLine.Validate("Service Item No.", ServiceItem."No.");
        ContractLine.Validate("Service Period", Period);
        ContractLine."Next Planned Service Date" := Today();
        ContractLine.Insert(true);

        // Demo only: the contract is marked signed directly, without invoicing set up.
        Contract.Get(Contract."Contract Type", Contract."Contract No.");
        Contract.Status := Contract.Status::Signed;
        Contract."Change Status" := Contract."Change Status"::Locked;
        Contract.Modify();
        ContractLine.Get(ContractLine."Contract Type", ContractLine."Contract No.", ContractLine."Line No.");
        ContractLine."Contract Status" := ContractLine."Contract Status"::Signed;
        ContractLine."Next Planned Service Date" := Today();
        ContractLine.Modify();
        exit(Contract."Contract No.");
    end;

    procedure SetServiceOptions(RecordLocation: Boolean; NotifyOnStart: Boolean; NotifyOnPost: Boolean; CopyEMail: Text): Text
    var
        EnvInfo: Codeunit "Environment Information";
        Setup: Record "DOPSWHS Service Setup";
    begin
        if not EnvInfo.IsSandbox() then
            Error('Bu ayar yalnız sandbox ortamında değiştirilebilir.');
        Setup.GetSetup();
        Setup."Record Location" := RecordLocation;
        Setup."Notify Customer on Start" := NotifyOnStart;
        Setup."Notify Customer on Post" := NotifyOnPost;
        Setup."Notification Copy E-Mail" := CopyStr(CopyEMail, 1, MaxStrLen(Setup."Notification Copy E-Mail"));
        Setup.Modify();
        exit('ok');
    end;

    procedure SetFeatureSwitches(UseAssignment: Boolean; UseSkillMatching: Boolean; UseSla: Boolean; UseServiceLocations: Boolean; UseVanStock: Boolean; UseCustomerPortal: Boolean; TrackLocation: Boolean): Text
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        AssertSandbox();
        Setup.GetSetup();
        Setup."Use Assignment" := UseAssignment;
        Setup."Use Skill Matching" := UseSkillMatching;
        Setup."Use SLA" := UseSla;
        Setup."Use Service Locations" := UseServiceLocations;
        Setup."Use Van Stock" := UseVanStock;
        Setup."Use Customer Portal" := UseCustomerPortal;
        Setup."Track Location While Working" := TrackLocation;
        if Setup."Track Interval (Minutes)" = 0 then
            Setup."Track Interval (Minutes)" := 10;
        Setup.Modify();
        exit('ok');
    end;

    procedure InspectFeatures(): Text
    var
        Location: Record Location;
        InventorySetup: Record "Inventory Setup";
        ServiceMgtSetup: Record "Service Mgt. Setup";
        Entry: Record "Item Ledger Entry";
        Item: Record Item;
        EmailAccount: Codeunit "Email Account";
        Seen: List of [Code[20]];
        Root: JsonObject;
        Locations: JsonArray;
        Items: JsonArray;
        Obj: JsonObject;
        Result: Text;
    begin
        AssertSandbox();
        if Location.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('code', Location.Code);
                Obj.Add('inTransit', Location."Use As In-Transit");
                Obj.Add('requireShipment', Location."Require Shipment");
                Obj.Add('requireReceive', Location."Require Receive");
                Obj.Add('requirePick', Location."Require Pick");
                Obj.Add('binMandatory', Location."Bin Mandatory");
                Locations.Add(Obj);
            until Location.Next() = 0;
        Root.Add('locations', Locations);
        if InventorySetup.Get() then
            Root.Add('transferOrderNos', InventorySetup."Transfer Order Nos.");
        if ServiceMgtSetup.Get() then begin
            Root.Add('baseCalendar', ServiceMgtSetup."Base Calendar Code");
            Root.Add('defaultResponseHours', ServiceMgtSetup."Default Response Time (Hours)");
            Root.Add('resourceSkillsOption', Format(ServiceMgtSetup."Resource Skills Option"));
        end;
        Root.Add('emailAccount', EmailAccount.IsAnyAccountRegistered());
        // Parts that can be moved to the van without lot or serial numbers.
        Entry.SetRange("Location Code", 'MERKEZ');
        Entry.SetRange(Open, true);
        Entry.SetFilter("Remaining Quantity", '>=%1', 5);
        if Entry.FindSet() then
            repeat
                if not Seen.Contains(Entry."Item No.") then begin
                    Seen.Add(Entry."Item No.");
                    if Item.Get(Entry."Item No.") and (Item."Item Tracking Code" = '') and (Item.Type = Item.Type::Inventory) and not Item.Blocked then begin
                        Clear(Obj);
                        Obj.Add('no', Item."No.");
                        Obj.Add('description', Item.Description);
                        Obj.Add('unit', Item."Base Unit of Measure");
                        Obj.Add('remaining', Entry."Remaining Quantity");
                        Items.Add(Obj);
                    end;
                end;
            until (Entry.Next() = 0) or (Items.Count() >= 8) or (Seen.Count() >= 400);
        Root.Add('items', Items);
        Root.WriteTo(Result);
        exit(Result);
    end;

    /// <summary>Idempotent demo data for assignment, skills, SLA, service locations, van stock and the portal.</summary>
    procedure SeedFeatures(): Text
    var
        Setup: Record "DOPSWHS Service Setup";
        Tech: Record "DOPSWHS Service Technician";
        Location: Record Location;
        Access: Record "DOPSWHS Svc Portal Access";
        ServiceItem: Record "Service Item";
        GenProd: Code[20];
        VatProd: Code[20];
        InTransit: Code[10];
    begin
        AssertSandbox();
        // Second technician (no Business Central user behind it) so that suggestions have a choice.
        PickPostingGroups(GenProd, VatProd);
        AddResource('TEKN02', 'Mehmet Usta', GenProd, VatProd);
        if not Tech.Get('DEMO.TEKN02') then begin
            Tech.Init();
            Tech."User Name" := 'DEMO.TEKN02';
            Tech."Resource No." := 'TEKN02';
            Tech.Active := true;
            Tech.Insert();
            Log.AppendLine('technician DEMO.TEKN02 -> TEKN02');
        end;

        // Skills: belts need BANT, the H-7 line also YUKSEKTE (work at height). TEKN01 has both, TEKN02 only BANT.
        AddSkill('BANT', 'Bant ek ve vulkanize');
        AddSkill('YUKSEKTE', 'Yüksekte çalışma belgesi');
        AddResourceSkill(Enum::"Resource Skill Type"::"Service Item Group", 'KONVEYOR', 'BANT');
        ServiceItem.SetRange("Serial No.", 'TUP-H7');
        if ServiceItem.FindFirst() then
            AddResourceSkill(Enum::"Resource Skill Type"::"Service Item", ServiceItem."No.", 'YUKSEKTE');
        AddResourceSkill(Enum::"Resource Skill Type"::Resource, 'TEKN01', 'BANT');
        AddResourceSkill(Enum::"Resource Skill Type"::Resource, 'TEKN01', 'YUKSEKTE');
        AddResourceSkill(Enum::"Resource Skill Type"::Resource, 'TEKN02', 'BANT');

        // Van: its own location, filled from MERKEZ.
        if not Location.Get('ARAC01') then begin
            Location.Init();
            Location.Code := 'ARAC01';
            Location.Name := 'Servis aracı 01 (Ahmet Saha)';
            Location.Insert(true);
            Log.AppendLine('location ARAC01');
        end;
        Location.Reset();
        Location.SetRange("Use As In-Transit", true);
        if Location.FindFirst() then
            InTransit := Location.Code
        else begin
            Location.Init();
            Location.Code := 'TRANSIT';
            Location.Name := 'Transit';
            Location."Use As In-Transit" := true;
            Location.Insert(true);
            InTransit := Location.Code;
            Log.AppendLine('location TRANSIT');
        end;
        // A new location posts nothing until it has inventory posting setup: same accounts as the main warehouse.
        CopyInventoryPostingSetup('MERKEZ', 'ARAC01');
        CopyInventoryPostingSetup('MERKEZ', InTransit);
        if Tech.Get(UserId()) then begin
            Tech."Van Location Code" := 'ARAC01';
            Tech.Modify();
        end;

        Setup.GetSetup();
        Setup."SLA Warning (Hours)" := 2;
        Setup."SLA Response Hours (High)" := 4;
        Setup."SLA Response Hours (Medium)" := 8;
        Setup."SLA Response Hours (Low)" := 24;
        Setup."Van Replenish From Location" := 'MERKEZ';
        Setup."Van In-Transit Code" := InTransit;
        Setup."Track Interval (Minutes)" := 10;
        Setup.Modify();
        Log.AppendLine('setup: SLA 4/8/24 h, van MERKEZ -> ARAC01 via ' + InTransit);

        // Service locations: site > line, and the equipment standing on the line.
        AddServiceLocation('TUPRAS-IZMIT', '120.01.00004', 'TÜPRAŞ İzmit Rafinerisi', '');
        AddServiceLocation('TUPRAS-H7', '120.01.00004', 'H-7 Kok Hattı', 'TUPRAS-IZMIT');
        AddServiceLocation('AKC-CANAK', '120.01.00008', 'Akçansa Çanakkale Fabrikası', '');
        AddServiceLocation('AKC-K12', '120.01.00008', 'K-12 Klinker Hattı', 'AKC-CANAK');
        PlaceServiceItem('TUP-H7', 'TUPRAS-H7');
        PlaceServiceItem('AKC-K12', 'AKC-K12');

        // Portal link for TÜPRAŞ.
        if not Access.Get('120.01.00004') then begin
            Access.Init();
            Access."Customer No." := '120.01.00004';
            Access.Insert(true);
        end;
        if not Access.Active then begin
            Access.Active := true;
            Access.Modify();
        end;
        Log.AppendLine('portal 120.01.00004 token ' + Access.TokenText());
        exit(Log.ToText());
    end;

    /// <summary>
    /// Sandbox only: a transfer posts with a blank business posting group. Where that general posting
    /// setup has no inventory adjustment account, the account of the same product group is copied.
    /// </summary>
    local procedure PrepareTransferPosting(DocumentNo: Code[20])
    var
        TransferLine: Record "Transfer Line";
        Item: Record Item;
        Blank: Record "General Posting Setup";
        Source: Record "General Posting Setup";
    begin
        TransferLine.SetRange("Document No.", DocumentNo);
        TransferLine.SetRange("Derived From Line No.", 0);
        if TransferLine.FindSet() then
            repeat
                if Item.Get(TransferLine."Item No.") and (Item."Gen. Prod. Posting Group" <> '') then begin
                    Source.Reset();
                    Source.SetRange("Gen. Prod. Posting Group", Item."Gen. Prod. Posting Group");
                    Source.SetFilter("Inventory Adjmt. Account", '<>%1', '');
                    if Source.FindFirst() then
                        if not Blank.Get('', Item."Gen. Prod. Posting Group") then begin
                            Blank.Init();
                            Blank."Gen. Bus. Posting Group" := '';
                            Blank."Gen. Prod. Posting Group" := Item."Gen. Prod. Posting Group";
                            Blank."Inventory Adjmt. Account" := Source."Inventory Adjmt. Account";
                            Blank.Insert();
                            Log.AppendLine('general posting setup (blank, ' + Item."Gen. Prod. Posting Group" + ') created');
                        end else
                            if Blank."Inventory Adjmt. Account" = '' then begin
                                Blank."Inventory Adjmt. Account" := Source."Inventory Adjmt. Account";
                                Blank.Modify();
                                Log.AppendLine('general posting setup (blank, ' + Item."Gen. Prod. Posting Group" + ') inventory adjmt. account ' + Source."Inventory Adjmt. Account");
                            end;
                end;
            until TransferLine.Next() = 0;
    end;

    local procedure CopyInventoryPostingSetup(FromLocation: Code[10]; ToLocation: Code[10])
    var
        Source: Record "Inventory Posting Setup";
        Target: Record "Inventory Posting Setup";
    begin
        Source.SetRange("Location Code", FromLocation);
        if Source.FindSet() then
            repeat
                if not Target.Get(ToLocation, Source."Invt. Posting Group Code") then begin
                    Target := Source;
                    Target."Location Code" := ToLocation;
                    Target.Insert();
                    Log.AppendLine('inventory posting setup ' + ToLocation + ' ' + Source."Invt. Posting Group Code");
                end;
            until Source.Next() = 0;
    end;

    procedure SetRecordLocation(RecordLocation: Boolean): Text
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        AssertSandbox();
        Setup.GetSetup();
        Setup."Record Location" := RecordLocation;
        Setup.Modify();
        exit('ok');
    end;

    procedure SetSlaAlertEMail(EMail: Text): Text
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        AssertSandbox();
        Setup.GetSetup();
        Setup."SLA Alert E-Mail" := CopyStr(EMail, 1, MaxStrLen(Setup."SLA Alert E-Mail"));
        Setup.Modify();
        exit('ok');
    end;

    procedure ShiftOrder(OrderNo: Code[20]; HoursBack: Integer): Text
    var
        SH: Record "Service Header";
        SIL: Record "Service Item Line";
        Shifted: DateTime;
    begin
        AssertSandbox();
        SH.Get(SH."Document Type"::Order, OrderNo);
        Shifted := CreateDateTime(SH."Order Date", SH."Order Time") - HoursBack * 3600000;
        SH."Order Date" := DT2Date(Shifted);
        SH."Order Time" := DT2Time(Shifted);
        if SH."Response Date" <> 0D then begin
            Shifted := CreateDateTime(SH."Response Date", SH."Response Time") - HoursBack * 3600000;
            SH."Response Date" := DT2Date(Shifted);
            SH."Response Time" := DT2Time(Shifted);
        end;
        SH.Modify();
        SIL.SetRange("Document Type", SH."Document Type");
        SIL.SetRange("Document No.", OrderNo);
        if SIL.FindSet(true) then
            repeat
                if SIL."Response Date" <> 0D then begin
                    Shifted := CreateDateTime(SIL."Response Date", SIL."Response Time") - HoursBack * 3600000;
                    SIL."Response Date" := DT2Date(Shifted);
                    SIL."Response Time" := DT2Time(Shifted);
                    SIL.Modify();
                end;
            until SIL.Next() = 0;
        exit(Format(SH."Response Date", 0, 9) + ' ' + Format(SH."Response Time", 0, 9));
    end;

    procedure DeleteResolution(Code: Code[10]): Text
    var
        Resolution: Record "Resolution Code";
    begin
        AssertSandbox();
        if Resolution.Get(Code) then
            Resolution.Delete(false);
        exit('ok');
    end;

    procedure RenameOrder(OrderNo: Code[20]; NewDescription: Text): Text
    var
        Header: Record "Service Header";
    begin
        AssertSandbox();
        Header.Get(Header."Document Type"::Order, OrderNo);
        Header.Description := CopyStr(NewDescription, 1, MaxStrLen(Header.Description));
        Header.Modify(false);
        exit(Header.Description);
    end;

    procedure ShipTransfer(DocumentNo: Code[20]): Text
    var
        TransferHeader: Record "Transfer Header";
        PostShipment: Codeunit "TransferOrder-Post Shipment";
    begin
        AssertSandbox();
        TransferHeader.Get(DocumentNo);
        PrepareTransferPosting(DocumentNo);
        PostShipment.SetHideValidationDialog(true);
        PostShipment.Run(TransferHeader);
        exit('shipped ' + DocumentNo + ' ' + Log.ToText());
    end;

    local procedure AssertSandbox()
    var
        EnvInfo: Codeunit "Environment Information";
    begin
        if not EnvInfo.IsSandbox() then
            Error('Bu demo verisi yalnız sandbox ortamında oluşturulabilir.');
    end;

    local procedure AddSkill(Code: Code[10]; Descr: Text[100])
    var
        Skill: Record "Skill Code";
    begin
        if Skill.Get(Code) then exit;
        Skill.Init(); Skill.Code := Code; Skill.Description := Descr; Skill.Insert();
        Log.AppendLine('skill ' + Code);
    end;

    local procedure AddResourceSkill(SkillType: Enum "Resource Skill Type"; No: Code[20]; SkillCode: Code[10])
    var
        ResourceSkill: Record "Resource Skill";
    begin
        if ResourceSkill.Get(SkillType, No, SkillCode) then exit;
        ResourceSkill.Init();
        ResourceSkill.Type := SkillType;
        ResourceSkill."No." := No;
        ResourceSkill."Skill Code" := SkillCode;
        ResourceSkill.Insert();
        Log.AppendLine('skill ' + Format(SkillType) + ' ' + No + ' ' + SkillCode);
    end;

    local procedure AddServiceLocation(Code: Code[20]; CustomerNo: Code[20]; Descr: Text[100]; ParentCode: Code[20])
    var
        ServiceLocation: Record "DOPSWHS Service Location";
    begin
        if ServiceLocation.Get(Code) then exit;
        ServiceLocation.Init();
        ServiceLocation.Code := Code;
        ServiceLocation.Validate("Customer No.", CustomerNo);
        ServiceLocation.Description := Descr;
        ServiceLocation.Validate("Parent Code", ParentCode);
        ServiceLocation.Insert(true);
        Log.AppendLine('service location ' + Code);
    end;

    local procedure PlaceServiceItem(Serial: Code[50]; LocationCode: Code[20])
    var
        SI: Record "Service Item";
    begin
        SI.SetRange("Serial No.", Serial);
        if not SI.FindFirst() then exit;
        if SI."DOPSWHS Service Location Code" = LocationCode then exit;
        SI.Validate("DOPSWHS Service Location Code", LocationCode);
        SI.Modify(true);
        Log.AppendLine('service item ' + SI."No." + ' @ ' + LocationCode);
    end;

    procedure AddExtraOrder(): Text
    var
        EnvInfo: Codeunit "Environment Information";
        SiAta: Code[20];
        OrderNo: Code[20];
    begin
        if not EnvInfo.IsSandbox() then
            Error('Yalnız sandbox.');
        SiAta := AddServiceItem('120.01.00003', 'Ocak konveyörü C-2 (800 mm)', 'ATA-C2');
        OrderNo := AddOrder('120.01.00003', SiAta, 'C-2 bant kenarında aşınma', 'Bant kenarı aşınmış, hizalama kontrol edilecek.');
        SetPriority(OrderNo, 1);
        exit(Log.ToText());
    end;

    procedure DeleteDemoOrders()
    var
        SH: Record "Service Header";
        EnvInfo: Codeunit "Environment Information";
    begin
        if not EnvInfo.IsSandbox() then
            Error('Yalnız sandbox.');
        SH.SetRange("Document Type", SH."Document Type"::Order);
        SH.SetFilter(Description, '%1|%2|%3', 'K-12 bandında yırtık, ek yapılacak', 'B-3 konveyör periyodik bakım', 'H-7 hattında bant kayması');
        if SH.FindSet(true) then
            repeat
                SH.Delete(true);
            until SH.Next() = 0;
        Log.AppendLine('demo orders deleted');
    end;

    local procedure SetFaultLevel()
    var
        MgtSetup: Record "Service Mgt. Setup";
    begin
        if not MgtSetup.Get() then begin
            MgtSetup.Init();
            MgtSetup.Insert();
        end;
        MgtSetup."Fault Reporting Level" := MgtSetup."Fault Reporting Level"::"Fault+Symptom+Area (IRIS)";
        // Sandbox: the copied production setup points service orders at an already used series.
        MgtSetup."Service Order Nos." := Series('SRV-SIP', 'Servis siparişleri', 'SS000001');
        MgtSetup."Service Item Nos." := Series('SRV-MAD', 'Servis maddeleri', 'SM000001');
        MgtSetup."Posted Service Shipment Nos." := Series('SRV-SEV', 'Kayıtlı servis sevkiyatları', 'SV000001');
        MgtSetup."Posted Service Invoice Nos." := Series('SRV-FAT', 'Kayıtlı servis faturaları', 'SF000001');
        MgtSetup.Modify();
        Log.AppendLine('service numbering SRV-*');
    end;

    local procedure Series(Code: Code[20]; Descr: Text[100]; StartNo: Code[20]): Code[20]
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if not NoSeries.Get(Code) then begin
            NoSeries.Init(); NoSeries.Code := Code; NoSeries.Description := Descr; NoSeries."Default Nos." := true; NoSeries."Manual Nos." := true; NoSeries.Insert();
            NoSeriesLine.Init(); NoSeriesLine."Series Code" := Code; NoSeriesLine."Line No." := 10000; NoSeriesLine."Starting No." := StartNo; NoSeriesLine."Increment-by No." := 1; NoSeriesLine.Insert();
        end;
        exit(Code);
    end;

    local procedure AddSymptom(Code: Code[10]; Descr: Text[100])
    var
        S: Record "Symptom Code";
    begin
        if S.Get(Code) then exit;
        S.Init(); S.Code := Code; S.Description := Descr; S.Insert();
    end;

    local procedure AddResolution(Code: Code[10]; Descr: Text[80])
    var
        R: Record "Resolution Code";
    begin
        if R.Get(Code) then exit;
        R.Init(); R.Code := Code; R.Description := Descr; R.Insert();
    end;

    local procedure AddFault(AreaCode: Code[10]; Symptom: Code[10]; Code: Code[10]; Descr: Text[80])
    var
        F: Record "Fault Code";
        FA: Record "Fault Area";
        S: Record "Symptom Code";
    begin
        if not FA.Get(AreaCode) then begin
            FA.Init(); FA.Code := AreaCode; FA.Description := AreaCode; FA.Insert();
        end;
        if not S.Get(Symptom) then
            AddSymptom(Symptom, Symptom);
        if F.Get(AreaCode, Symptom, Code) then exit;
        F.Init(); F."Fault Area Code" := AreaCode; F."Symptom Code" := Symptom; F.Code := Code; F.Description := Descr; F.Insert();
    end;

    local procedure PickPostingGroups(var GenProd: Code[20]; var VatProd: Code[20])
    var
        Item: Record Item;
    begin
        Item.SetRange("Gen. Prod. Posting Group", 'M_MAMUL');
        Item.SetFilter("VAT Prod. Posting Group", '<>%1', '');
        if not Item.FindFirst() then begin
            Item.Reset();
            Item.SetFilter("Gen. Prod. Posting Group", '<>%1', '');
            Item.SetFilter("VAT Prod. Posting Group", '<>%1', '');
            Item.FindFirst();
        end;
        GenProd := Item."Gen. Prod. Posting Group";
        VatProd := Item."VAT Prod. Posting Group";
        Log.AppendLine(StrSubstNo('posting groups %1 / %2', GenProd, VatProd));
    end;

    local procedure AddResource(No: Code[20]; Name: Text[100]; GenProd: Code[20]; VatProd: Code[20])
    var
        Res: Record Resource;
        ResUom: Record "Resource Unit of Measure";
    begin
        if not Res.Get(No) then begin
            Res.Init();
            Res."No." := No;
            Res.Insert(true);
        end;
        if not ResUom.Get(No, 'SAAT') then begin
            ResUom.Init(); ResUom."Resource No." := No; ResUom.Code := 'SAAT'; ResUom."Qty. per Unit of Measure" := 1; ResUom."Related to Base Unit of Meas." := true; ResUom.Insert();
        end;
        Res.Get(No);
        Res.Type := Res.Type::Person;
        Res.Validate(Name, Name);
        Res.Validate("Base Unit of Measure", 'SAAT');
        Res.Validate("Gen. Prod. Posting Group", GenProd);
        Res.Validate("VAT Prod. Posting Group", VatProd);
        Res.Validate("Direct Unit Cost", 600);
        Res.Validate("Unit Price", 1500);
        Res.Modify(true);
        Log.AppendLine('resource ' + No);
    end;

    local procedure AddServiceItemGroup(Code: Code[10]; Descr: Text[100])
    var
        G: Record "Service Item Group";
    begin
        if G.Get(Code) then exit;
        G.Init(); G.Code := Code; G.Description := Descr; G.Insert();
    end;

    local procedure AddServiceItem(CustomerNo: Code[20]; Descr: Text[100]; Serial: Code[50]): Code[20]
    var
        SI: Record "Service Item";
    begin
        SI.SetRange("Serial No.", Serial);
        if SI.FindFirst() then exit(SI."No.");
        SI.Init();
        SI.Insert(true);
        SI.Validate(Description, Descr);
        SI.Validate("Customer No.", CustomerNo);
        SI.Validate("Service Item Group Code", 'KONVEYOR');
        SI."Serial No." := Serial;
        SI.Modify(true);
        Log.AppendLine('service item ' + SI."No.");
        exit(SI."No.");
    end;

    local procedure SetupTerminal()
    var
        Setup: Record "DOPSWHS Service Setup";
        Tech: Record "DOPSWHS Service Technician";
    begin
        Setup.GetSetup();
        Setup.Enabled := true;
        Setup."Hide Warehouse Modules" := true;
        Setup."Default Location Code" := 'MERKEZ';
        Setup."Allow Terminal Posting" := true;
        Setup.Modify();
        if not Tech.Get(UserId()) then begin
            Tech.Init();
            Tech."User Name" := CopyStr(UserId(), 1, MaxStrLen(Tech."User Name"));
            Tech.Insert();
        end;
        Tech.Validate("Resource No.", 'TEKN01');
        Tech."Van Location Code" := 'MERKEZ';
        Tech.Dispatcher := true;
        Tech.Active := true;
        Tech.Modify();
        Log.AppendLine('technician ' + Tech."User Name" + ' -> TEKN01');
    end;

    local procedure AddOrder(CustomerNo: Code[20]; ServiceItemNo: Code[20]; Descr: Text[100]; Fault: Text): Code[20]
    var
        SH: Record "Service Header";
        SIL: Record "Service Item Line";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        SH.SetRange("Document Type", SH."Document Type"::Order);
        SH.SetRange(Description, Descr);
        if SH.FindFirst() then exit(SH."No.");
        SH.Init();
        SH."Document Type" := SH."Document Type"::Order;
        SH.Insert(true);
        SH.Validate("Customer No.", CustomerNo);
        SH.Validate(Description, Descr);
        SH.Validate("Location Code", 'MERKEZ');
        SH.Modify(true);
        SIL.Init();
        SIL."Document Type" := SH."Document Type";
        SIL."Document No." := SH."No.";
        SIL."Line No." := 10000;
        SIL.Insert(true);
        SIL.Validate("Service Item No.", ServiceItemNo);
        SIL.Modify(true);
        Mgt.AddComment(SH."No.", 10000, 'Fault', Fault);
        Log.AppendLine('order ' + SH."No.");
        exit(SH."No.");
    end;

    local procedure SetPriority(OrderNo: Code[20]; Level: Integer)
    var
        SH: Record "Service Header";
        SIL: Record "Service Item Line";
    begin
        SH.Get(SH."Document Type"::Order, OrderNo);
        case Level of
            1: SH.Validate(Priority, SH.Priority::Medium);
            2: SH.Validate(Priority, SH.Priority::High);
        end;
        SH.Modify(true);
        SIL.SetRange("Document Type", SH."Document Type");
        SIL.SetRange("Document No.", OrderNo);
        if SIL.FindSet(true) then
            repeat
                case Level of
                    1: SIL.Validate(Priority, SIL.Priority::Medium);
                    2: SIL.Validate(Priority, SIL.Priority::High);
                end;
                SIL.Modify(true);
            until SIL.Next() = 0;
    end;

    local procedure Allocate(OrderNo: Code[20]; ResourceNo: Code[20]; Hours: Decimal)
    var
        Alloc: Record "Service Order Allocation";
        Setup: Record "DOPSWHS Service Setup";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        Alloc.SetRange("Document No.", OrderNo);
        Alloc.SetRange("Resource No.", ResourceNo);
        Alloc.SetRange(Status, Alloc.Status::Active);
        if not Alloc.IsEmpty() then exit;
        // 1.14.0.16: assignment is an optional feature; without it the demo orders stay unassigned.
        if not Setup.Get('') or not Setup."Use Assignment" then exit;
        Mgt.AssignTechnician(OrderNo, 10000, ResourceNo, Today(), Hours);
        Log.AppendLine('allocated ' + OrderNo + ' -> ' + ResourceNo);
    end;
}
