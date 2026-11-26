/// <summary>
/// Builds the JSON shown by the Service Management board (control add-in "DOPSWHS Service Board").
/// Reads the standard service documents only; nothing is written here. The optional features
/// (assignment, SLA, service locations, technician positions) are sent only while their switch
/// in Service Terminal Setup is on; the board hides what it does not get.
/// </summary>
codeunit 72102 "DOPSWHS Service Board Data"
{
    Access = Internal;

    var
        Setup: Record "DOPSWHS Service Setup";
        Planning: Codeunit "DOPSWHS Service Planning";
        ServiceSla: Codeunit "DOPSWHS Service SLA";
        ResourceNames: Dictionary of [Code[20], Text];
        RepairStatusTexts: Dictionary of [Code[10], Text];
        MaxOrdersTok: Label '500', Locked = true;

    procedure BuildJson(): Text
    var
        Header: Record "Service Header";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        Root: JsonObject;
        Orders: JsonArray;
        LocalDate: Date;
        MaxOrders: Integer;
        Counter: Integer;
        Truncated: Boolean;
        Result: Text;
    begin
        Evaluate(MaxOrders, MaxOrdersTok);
        LocalDate := Mgt.LocalToday();
        if not Setup.Get('') then
            Clear(Setup);
        Root.Add('today', Format(LocalDate, 0, 9));
        Root.Add('features', FeaturesJson());

        // Open work first, so a long tail of finished-but-not-invoiced orders can never push
        // waiting or overdue jobs off the board; finished orders fill the remaining room.
        Header.SetRange("Document Type", Header."Document Type"::Order);
        Header.SetFilter(Status, '<>%1', Header.Status::Finished);
        AddOrders(Header, Orders, LocalDate, MaxOrders, Counter, Truncated);
        Header.SetRange(Status, Header.Status::Finished);
        AddOrders(Header, Orders, LocalDate, MaxOrders, Counter, Truncated);

        Root.Add('orders', Orders);
        Root.Add('truncated', Truncated);
        Root.Add('technicians', TechniciansJson());
        Root.WriteTo(Result);
        exit(Result);
    end;

    local procedure AddOrders(var Header: Record "Service Header"; var Orders: JsonArray; LocalDate: Date; MaxOrders: Integer; var Counter: Integer; var Truncated: Boolean)
    begin
        Header.SetLoadFields("Document Type", "No.", "Customer No.", Name, City, Description, "Phone No.", Priority, Status,
            "Order Date", "Order Time", "Response Date", "Response Time", "DOPSWHS Sales Order No.");
        Header.Ascending(false);
        if not Header.FindSet() then
            exit;
        repeat
            if Counter >= MaxOrders then begin
                Truncated := true;
                exit;
            end;
            Orders.Add(OrderJson(Header, LocalDate));
            Counter += 1;
        until Header.Next() = 0;
    end;

    local procedure OrderJson(var Header: Record "Service Header"; LocalDate: Date): JsonObject
    var
        Allocation: Record "Service Order Allocation";
        Order: JsonObject;
        Names: JsonArray;
        ResourceNos: JsonArray;
        SeenResources: List of [Code[20]];
    begin
        Order.Add('no', Header."No.");
        Order.Add('customerNo', Header."Customer No.");
        Order.Add('name', Header.Name);
        Order.Add('city', Header.City);
        Order.Add('description', Header.Description);
        Order.Add('phone', Header."Phone No.");
        Order.Add('priority', PriorityName(Header));
        Order.Add('orderDate', DateText(Header."Order Date"));
        Order.Add('responseDate', DateText(Header."Response Date"));
        Order.Add('responseTime', TimeText(Header."Response Time"));
        Order.Add('salesOrderNo', Header."DOPSWHS Sales Order No.");

        // Jobs are not assigned: the allocations only tell who works or worked on the job.
        Allocation.SetLoadFields("Resource No.");
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Document No.", Header."No.");
        Allocation.SetFilter(Status, '%1|%2', Allocation.Status::Active, Allocation.Status::Finished);
        if Allocation.FindSet() then
            repeat
                if (Allocation."Resource No." <> '') and not SeenResources.Contains(Allocation."Resource No.") then begin
                    SeenResources.Add(Allocation."Resource No.");
                    ResourceNos.Add(Allocation."Resource No.");
                    Names.Add(ResourceName(Allocation."Resource No."));
                end;
            until Allocation.Next() = 0;
        Order.Add('technicians', Names);
        Order.Add('resourceNos', ResourceNos);
        Order.Add('items', ItemLinesJson(Header));
        Order.Add('stage', StageName(Header));
        Order.Add('overdue', (Header."Response Date" <> 0D) and (Header."Response Date" < LocalDate) and (Header.Status <> Header.Status::Finished));
        AddOptional(Header, Order);
        exit(Order);
    end;

    local procedure AddOptional(var Header: Record "Service Header"; var Order: JsonObject)
    var
        Sla: JsonObject;
        State: Text;
        DueAt: DateTime;
        RemainingMinutes: Integer;
        Responded: Boolean;
        AssignedNo: Code[20];
        AssignedDate: Date;
        LocationPath: Text;
    begin
        if Setup."Use Assignment" then
            if Planning.PlannedAssignment(Header."No.", AssignedNo, AssignedDate) then begin
                Order.Add('assignedResourceNo', AssignedNo);
                Order.Add('assignedName', ResourceName(AssignedNo));
                Order.Add('assignedDate', DateText(AssignedDate));
            end;
        if Setup."Use SLA" then begin
            ServiceSla.GetState(Header, State, DueAt, RemainingMinutes, Responded);
            if State <> '' then begin
                Sla.Add('state', State);
                Sla.Add('due', ServiceSla.DueLocalText(Header));
                Sla.Add('remaining', RemainingMinutes);
                Sla.Add('responded', Responded);
                Order.Add('sla', Sla);
            end;
        end;
        if Setup."Use Service Locations" then begin
            LocationPath := Planning.OrderLocationPath(Header."No.");
            if LocationPath <> '' then
                Order.Add('locationPath', LocationPath);
        end;
    end;

    local procedure FeaturesJson(): JsonObject
    var
        Tech: Record "DOPSWHS Service Technician";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        Features: JsonObject;
    begin
        Features.Add('assignment', Setup."Use Assignment");
        Features.Add('skills', Setup."Use Skill Matching");
        Features.Add('sla', Setup."Use SLA");
        Features.Add('locations', Setup."Use Service Locations");
        Features.Add('tracking', Setup."Track Location While Working");
        // Jobs are assigned by a user marked Dispatcher on the Service Technicians page.
        Features.Add('canAssign', Setup."Use Assignment" and Mgt.TryCurrentTechnician(Tech) and Tech.Dispatcher);
        exit(Features);
    end;

    /// <summary>The order a technician is working on now: his started, not yet finished allocation ('' when none).</summary>
    procedure JobInProgress(ResourceNo: Code[20]): Code[20]
    var
        Allocation: Record "Service Order Allocation";
    begin
        if ResourceNo = '' then
            exit('');
        Allocation.SetLoadFields("Document No.");
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Resource No.", ResourceNo);
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.SetRange("Service Started", true);
        if Allocation.FindLast() then
            exit(Allocation."Document No.");
        exit('');
    end;

    local procedure ItemLinesJson(var Header: Record "Service Header"): JsonArray
    var
        ItemLine: Record "Service Item Line";
        Items: JsonArray;
        Item: JsonObject;
    begin
        ItemLine.SetLoadFields("Document Type", "Document No.", "Line No.", "Service Item No.", Description, "Repair Status Code", "Starting Date");
        ItemLine.SetRange("Document Type", Header."Document Type");
        ItemLine.SetRange("Document No.", Header."No.");
        if ItemLine.FindSet() then
            repeat
                Clear(Item);
                Item.Add('lineNo', ItemLine."Line No.");
                Item.Add('serviceItemNo', ItemLine."Service Item No.");
                Item.Add('description', ItemLine.Description);
                Item.Add('repairStatus', ItemLine."Repair Status Code");
                Item.Add('repairStatusText', RepairStatusText(ItemLine."Repair Status Code"));
                Item.Add('started', ItemLine."Starting Date" <> 0D);
                Items.Add(Item);
            until ItemLine.Next() = 0;
        exit(Items);
    end;

    local procedure StageName(var Header: Record "Service Header"): Text
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        case Header.Status of
            Header.Status::Finished:
                if Mgt.HasUnshippedLines(Header."No.") then
                    exit('toship')
                else
                    exit('toinvoice');
            Header.Status::"On Hold":
                exit('onhold');
            Header.Status::"In Process":
                exit('inprogress');
        end;
        exit('waiting');
    end;

    local procedure PriorityName(var Header: Record "Service Header"): Text
    begin
        case Header.Priority of
            Header.Priority::High:
                exit('high');
            Header.Priority::Medium:
                exit('medium');
        end;
        exit('low');
    end;

    local procedure TechniciansJson(): JsonArray
    var
        Tech: Record "DOPSWHS Service Technician";
        Allocation: Record "Service Order Allocation";
        Techs: JsonArray;
        Entry: JsonObject;
        OpenOrders: List of [Code[20]];
    begin
        Tech.SetRange(Active, true);
        if Tech.FindSet() then
            repeat
                Tech.CalcFields("Resource Name");
                Clear(Entry);
                Entry.Add('user', Tech."User Name");
                Entry.Add('resourceNo', Tech."Resource No.");
                if Tech."Resource Name" <> '' then
                    Entry.Add('name', Tech."Resource Name")
                else
                    Entry.Add('name', Tech."User Name");

                // "Open jobs" counts the orders he is working on, not allocation lines of multi-item orders.
                Clear(OpenOrders);
                Allocation.Reset();
                Allocation.SetLoadFields("Document No.");
                Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
                Allocation.SetRange("Resource No.", Tech."Resource No.");
                Allocation.SetRange(Status, Allocation.Status::Active);
                if Allocation.FindSet() then
                    repeat
                        if not OpenOrders.Contains(Allocation."Document No.") then
                            OpenOrders.Add(Allocation."Document No.");
                    until Allocation.Next() = 0;
                Entry.Add('activeJobs', OpenOrders.Count());
                if Setup."Use Skill Matching" then
                    Entry.Add('skills', Planning.SkillsText(Tech."Resource No."));
                if Setup."Track Location While Working" then
                    AddPosition(Tech, Entry);
                Techs.Add(Entry);
            until Tech.Next() = 0;
        exit(Techs);
    end;

    /// <summary>Who is in the field: the job the technician is on and when and where his terminal was last seen.</summary>
    local procedure AddPosition(Tech: Record "DOPSWHS Service Technician"; var Entry: JsonObject)
    var
        Header: Record "Service Header";
        JobNo: Code[20];
    begin
        JobNo := JobInProgress(Tech."Resource No.");
        if JobNo <> '' then begin
            Entry.Add('jobNo', JobNo);
            Header.SetLoadFields(Name);
            if Header.Get(Header."Document Type"::Order, JobNo) then
                Entry.Add('jobCustomer', Header.Name);
        end;
        if Tech."Last Location At" = 0DT then
            exit;
        Entry.Add('lastSeen', Format(Tech."Last Location At", 0, 9));
        Entry.Add('lastSeenMinutes', Round((CurrentDateTime() - Tech."Last Location At") / 60000, 1, '<'));
        Entry.Add('lat', Tech."Last Latitude");
        Entry.Add('lon', Tech."Last Longitude");
        Entry.Add('lastOrderNo', Tech."Last Location Order No.");
    end;

    local procedure ResourceName(ResourceNo: Code[20]): Text
    var
        Res: Record Resource;
        Name: Text;
    begin
        if ResourceNames.Get(ResourceNo, Name) then
            exit(Name);
        Res.SetLoadFields(Name);
        if Res.Get(ResourceNo) and (Res.Name <> '') then
            Name := Res.Name
        else
            Name := ResourceNo;
        ResourceNames.Add(ResourceNo, Name);
        exit(Name);
    end;

    local procedure RepairStatusText(StatusCode: Code[10]): Text
    var
        RepairStatus: Record "Repair Status";
        Description: Text;
    begin
        if StatusCode = '' then
            exit('');
        if RepairStatusTexts.Get(StatusCode, Description) then
            exit(Description);
        RepairStatus.SetLoadFields(Description);
        if RepairStatus.Get(StatusCode) then
            Description := RepairStatus.Description;
        RepairStatusTexts.Add(StatusCode, Description);
        exit(Description);
    end;

    local procedure DateText(Value: Date): Text
    begin
        if Value = 0D then
            exit('');
        exit(Format(Value, 0, 9));
    end;

    local procedure TimeText(Value: Time): Text
    begin
        if Value = 0T then
            exit('');
        exit(CopyStr(Format(Value, 0, 9), 1, 5));
    end;
}
