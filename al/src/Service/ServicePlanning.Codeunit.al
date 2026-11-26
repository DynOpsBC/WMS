/// <summary>
/// Planning helpers of the service module: who a job is assigned to, which skills a piece of
/// equipment asks for (standard Resource Skills) and which technician fits. Read-only; the
/// assignment itself is written by "DOPSWHS Service Terminal Mgt".
/// </summary>
codeunit 72109 "DOPSWHS Service Planning"
{
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "DOPSWHS Service Technician" = R,
        tabledata "DOPSWHS Service Location" = R,
        tabledata "Service Header" = R,
        tabledata "Service Item Line" = R,
        tabledata "Service Item" = R,
        tabledata "Service Order Allocation" = R,
        tabledata "Resource Skill" = R,
        tabledata Resource = R;

    /// <summary>
    /// The technician the office planned for the order: an allocation with planned hours. An
    /// allocation without hours only records who worked on the job and is not an assignment.
    /// The allocation still to be done comes first, then a finished one.
    /// </summary>
    procedure PlannedAssignment(OrderNo: Code[20]; var ResourceNo: Code[20]; var AllocDate: Date): Boolean
    var
        Allocation: Record "Service Order Allocation";
    begin
        ResourceNo := '';
        AllocDate := 0D;
        FilterPlanned(Allocation, OrderNo);
        Allocation.SetRange(Status, Allocation.Status::Active);
        if not Allocation.FindFirst() then begin
            Allocation.SetRange(Status, Allocation.Status::Finished);
            if not Allocation.FindFirst() then
                exit(false);
        end;
        ResourceNo := Allocation."Resource No.";
        AllocDate := Allocation."Allocation Date";
        exit(true);
    end;

    procedure IsAssignedTo(OrderNo: Code[20]; ResourceNo: Code[20]): Boolean
    var
        Allocation: Record "Service Order Allocation";
    begin
        if ResourceNo = '' then
            exit(false);
        FilterPlanned(Allocation, OrderNo);
        Allocation.SetFilter(Status, '%1|%2', Allocation.Status::Active, Allocation.Status::Finished);
        Allocation.SetRange("Resource No.", ResourceNo);
        exit(not Allocation.IsEmpty());
    end;

    local procedure FilterPlanned(var Allocation: Record "Service Order Allocation"; OrderNo: Code[20])
    begin
        Allocation.Reset();
        Allocation.SetLoadFields("Resource No.", "Allocation Date", Status, "Allocated Hours");
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Document No.", OrderNo);
        Allocation.SetFilter("Resource No.", '<>%1', '');
        Allocation.SetFilter("Allocated Hours", '>0');
    end;

    /// <summary>The orders a technician still has to work on (active allocations; an order counts once).</summary>
    procedure OpenJobs(ResourceNo: Code[20]): Integer
    var
        Allocation: Record "Service Order Allocation";
        OpenOrders: List of [Code[20]];
    begin
        if ResourceNo = '' then
            exit(0);
        Allocation.SetLoadFields("Document No.");
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Resource No.", ResourceNo);
        Allocation.SetRange(Status, Allocation.Status::Active);
        if Allocation.FindSet() then
            repeat
                if not OpenOrders.Contains(Allocation."Document No.") then
                    OpenOrders.Add(Allocation."Document No.");
            until Allocation.Next() = 0;
        exit(OpenOrders.Count());
    end;

    /// <summary>The skill codes of the technician's resource, comma separated ('' while skill matching is off).</summary>
    procedure SkillsText(ResourceNo: Code[20]): Text
    var
        Skills: List of [Code[10]];
    begin
        if not SkillMatchingOn() then
            exit('');
        ResourceSkills(ResourceNo, Skills);
        exit(JoinCodes(Skills));
    end;

    /// <summary>
    /// Technicians for a job as JSON: those who have every skill the equipment asks for come
    /// first, then the one with fewer open jobs.
    /// [{"resourceNo":"","name":"","skillMatch":true,"missingSkills":"","openJobs":0,"vanLocationCode":""}]
    /// </summary>
    procedure SuggestJson(OrderNo: Code[20]; SILineNo: Integer): Text
    var
        ItemLine: Record "Service Item Line";
        Tech: Record "DOPSWHS Service Technician";
        Required: List of [Code[10]];
        Has: List of [Code[10]];
        Missing: List of [Code[10]];
        Sorted: List of [Text];
        Entries: Dictionary of [Text, JsonObject];
        Entry: JsonObject;
        Result: JsonArray;
        SortKey: Text;
        Skill: Code[10];
        Jobs: Integer;
        ResultText: Text;
    begin
        ItemLine.Get(ItemLine."Document Type"::Order, OrderNo, SILineNo);
        if SkillMatchingOn() then
            RequiredSkills(ItemLine, Required);
        Tech.SetRange(Active, true);
        if Tech.FindSet() then
            repeat
                Tech.CalcFields("Resource Name");
                Clear(Missing);
                if Required.Count() > 0 then begin
                    ResourceSkills(Tech."Resource No.", Has);
                    foreach Skill in Required do
                        if not Has.Contains(Skill) then
                            Missing.Add(Skill);
                end;
                Jobs := OpenJobs(Tech."Resource No.");
                Clear(Entry);
                Entry.Add('resourceNo', Tech."Resource No.");
                if Tech."Resource Name" <> '' then
                    Entry.Add('name', Tech."Resource Name")
                else
                    Entry.Add('name', Tech."User Name");
                Entry.Add('skillMatch', Missing.Count() = 0);
                Entry.Add('missingSkills', JoinCodes(Missing));
                Entry.Add('openJobs', Jobs);
                Entry.Add('vanLocationCode', Tech."Van Location Code");
                // Fitting technicians first, then the least busy, then by name.
                if Missing.Count() = 0 then
                    SortKey := '0'
                else
                    SortKey := '1';
                SortKey += Format(Jobs, 0, '<Integer,6><Filler Character,0>') + UpperCase(Tech."Resource Name") + '|' + Tech."Resource No.";
                if not Entries.ContainsKey(SortKey) then begin
                    Entries.Add(SortKey, Entry);
                    InsertSorted(Sorted, SortKey);
                end;
            until Tech.Next() = 0;
        foreach SortKey in Sorted do
            Result.Add(Entries.Get(SortKey));
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>
    /// What the equipment asks for: the skills of the service item and of its service item group
    /// (standard "Resource Skills" of Business Central).
    /// </summary>
    procedure RequiredSkills(ItemLine: Record "Service Item Line"; var Skills: List of [Code[10]])
    var
        ResourceSkill: Record "Resource Skill";
    begin
        Clear(Skills);
        if ItemLine."Service Item No." <> '' then
            CollectSkills(ResourceSkill.Type::"Service Item", ItemLine."Service Item No.", Skills);
        if ItemLine."Service Item Group Code" <> '' then
            CollectSkills(ResourceSkill.Type::"Service Item Group", ItemLine."Service Item Group Code", Skills);
    end;

    procedure ResourceSkills(ResourceNo: Code[20]; var Skills: List of [Code[10]])
    var
        ResourceSkill: Record "Resource Skill";
    begin
        Clear(Skills);
        if ResourceNo <> '' then
            CollectSkills(ResourceSkill.Type::Resource, ResourceNo, Skills);
    end;

    local procedure CollectSkills(SkillType: Enum "Resource Skill Type"; No: Code[20]; var Skills: List of [Code[10]])
    var
        ResourceSkill: Record "Resource Skill";
    begin
        ResourceSkill.SetRange(Type, SkillType);
        ResourceSkill.SetRange("No.", No);
        if ResourceSkill.FindSet() then
            repeat
                if not Skills.Contains(ResourceSkill."Skill Code") then
                    Skills.Add(ResourceSkill."Skill Code");
            until ResourceSkill.Next() = 0;
    end;

    /// <summary>"Tesis › Hat" of the service item ('' while service locations are off or none is set).</summary>
    procedure LocationPath(ServiceItemNo: Code[20]): Text
    var
        ServiceItem: Record "Service Item";
        ServiceLocation: Record "DOPSWHS Service Location";
    begin
        if (ServiceItemNo = '') or not LocationsOn() then
            exit('');
        ServiceItem.SetLoadFields("DOPSWHS Service Location Code");
        if not ServiceItem.Get(ServiceItemNo) then
            exit('');
        if ServiceItem."DOPSWHS Service Location Code" = '' then
            exit('');
        if not ServiceLocation.Get(ServiceItem."DOPSWHS Service Location Code") then
            exit('');
        exit(ServiceLocation.Path());
    end;

    procedure LocationCode(ServiceItemNo: Code[20]): Code[20]
    var
        ServiceItem: Record "Service Item";
    begin
        if (ServiceItemNo = '') or not LocationsOn() then
            exit('');
        ServiceItem.SetLoadFields("DOPSWHS Service Location Code");
        if not ServiceItem.Get(ServiceItemNo) then
            exit('');
        exit(ServiceItem."DOPSWHS Service Location Code");
    end;

    /// <summary>Location path of the first service item of the order.</summary>
    procedure OrderLocationPath(OrderNo: Code[20]): Text
    var
        ItemLine: Record "Service Item Line";
    begin
        if not LocationsOn() then
            exit('');
        ItemLine.SetLoadFields("Service Item No.");
        ItemLine.SetRange("Document Type", ItemLine."Document Type"::Order);
        ItemLine.SetRange("Document No.", OrderNo);
        if not ItemLine.FindFirst() then
            exit('');
        exit(LocationPath(ItemLine."Service Item No."));
    end;

    local procedure LocationsOn(): Boolean
    begin
        LoadSetup();
        exit(Setup."Use Service Locations");
    end;

    local procedure SkillMatchingOn(): Boolean
    begin
        LoadSetup();
        exit(Setup."Use Skill Matching");
    end;

    local procedure LoadSetup()
    begin
        if SetupLoaded then
            exit;
        if not Setup.Get('') then
            Clear(Setup);
        SetupLoaded := true;
    end;

    local procedure JoinCodes(Codes: List of [Code[10]]): Text
    var
        Code: Code[10];
        Result: Text;
    begin
        foreach Code in Codes do begin
            if Result <> '' then
                Result += ', ';
            Result += Code;
        end;
        exit(Result);
    end;

    local procedure InsertSorted(var Sorted: List of [Text]; NewKey: Text)
    var
        Index: Integer;
    begin
        for Index := 1 to Sorted.Count() do
            if NewKey < Sorted.Get(Index) then begin
                Sorted.Insert(Index, NewKey);
                exit;
            end;
        Sorted.Add(NewKey);
    end;

    var
        Setup: Record "DOPSWHS Service Setup";
        SetupLoaded: Boolean;
}
