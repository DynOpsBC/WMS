codeunit 72100 "DOPSWHS Service Terminal Mgt"
{
    Permissions = tabledata "Service Header" = RIMD,
        tabledata "Service Item Line" = RIMD,
        tabledata "Service Line" = RIMD,
        tabledata "Service Order Allocation" = RIMD,
        tabledata "Service Comment Line" = RIMD,
        tabledata "Document Attachment" = RIMD,
        tabledata "Repair Status" = RIMD,
        tabledata "DOPSWHS Service Setup" = RI,
        tabledata "DOPSWHS Service Technician" = RM,
        tabledata "Fault Code" = RI,
        tabledata "Service Mgt. Setup" = R,
        tabledata "Fault Area" = R,
        tabledata "Symptom Code" = R,
        tabledata "Resolution Code" = R,
        tabledata Resource = R,
        tabledata "Service Item" = R,
        tabledata "Work Type" = R,
        tabledata Location = R,
        tabledata "DOPSWHS Service Check Question" = R,
        tabledata Customer = R;

    procedure EnsureSetup()
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        Setup.GetSetup();
    end;

    procedure CurrentTechnician(var Tech: Record "DOPSWHS Service Technician")
    begin
        if not TryCurrentTechnician(Tech) then
            Error(NoTechnicianErr);
    end;

    procedure TryCurrentTechnician(var Tech: Record "DOPSWHS Service Technician"): Boolean
    begin
        Clear(Tech);
        if not Tech.Get(UserId()) then
            exit(false);
        exit(Tech.Active);
    end;

    procedure AssertDispatcher()
    var
        Tech: Record "DOPSWHS Service Technician";
    begin
        CurrentTechnician(Tech);
        if not Tech.Dispatcher then
            Error(DispatcherErr);
    end;

    /// <summary>
    /// There is no assignment step: every active technician sees every service order and may
    /// work on it. Who did the work is recorded when he starts, enters labor or finishes.
    /// </summary>
    procedure AssertCanWork(OrderNo: Code[20])
    var
        Tech: Record "DOPSWHS Service Technician";
        Header: Record "Service Header";
    begin
        Header.Get(Header."Document Type"::Order, OrderNo);
        CurrentTechnician(Tech);
    end;

    /// <summary>
    /// The office (a technician marked Dispatcher) plans a job for a technician. A job has one
    /// planned technician per service item: planning it for someone else takes it from the
    /// technician it was planned for, unless he already started.
    /// </summary>
    procedure AssignTechnician(OrderNo: Code[20]; SILineNo: Integer; ResourceNo: Code[20]; AllocDate: Date; Hours: Decimal): Integer
    begin
        AssertAssignmentOn();
        AssertDispatcher();
        exit(PlanResource(OrderNo, SILineNo, ResourceNo, AllocDate, Hours));
    end;

    /// <summary>
    /// A technician takes a job for today. A job planned for a colleague can only be moved by a
    /// dispatcher. Returns the technician's resource no.
    /// </summary>
    procedure AssignToMe(OrderNo: Code[20]; SILineNo: Integer): Code[20]
    var
        Tech: Record "DOPSWHS Service Technician";
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
    begin
        AssertAssignmentOn();
        CurrentTechnician(Tech);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        if not Tech.Dispatcher then begin
            FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", '');
            Allocation.SetRange(Status, Allocation.Status::Active);
            Allocation.SetFilter("Allocated Hours", '>0');
            Allocation.SetFilter("Resource No.", '<>%1&<>%2', '', Tech."Resource No.");
            if Allocation.FindFirst() then
                Error(AssignedToOtherErr, ResourceText(Allocation."Resource No."));
        end;
        PlanResource(OrderNo, ItemLine."Line No.", Tech."Resource No.", LocalToday(), 1);
        exit(Tech."Resource No.");
    end;

    /// <summary>
    /// Takes the planned assignment off a job that has not been started. A dispatcher removes
    /// anybody's assignment, a technician only his own.
    /// </summary>
    procedure UnassignTechnician(OrderNo: Code[20]; SILineNo: Integer)
    var
        Tech: Record "DOPSWHS Service Technician";
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
        Planned: Record "Service Order Allocation";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        AssertAssignmentOn();
        CurrentTechnician(Tech);
        GetWritableOrder(Header, OrderNo);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.SetFilter("Allocated Hours", '>0');
        Allocation.SetFilter("Resource No.", '<>%1', '');
        if not Tech.Dispatcher then
            Allocation.SetRange("Resource No.", Tech."Resource No.");
        if Allocation.FindSet() then
            repeat
                if Allocation."Service Started" then
                    Error(UnassignStartedErr, ResourceText(Allocation."Resource No."));
                EntryNos.Add(Allocation."Entry No.");
            until Allocation.Next() = 0;
        if EntryNos.Count() = 0 then begin
            if Tech.Dispatcher then
                Error(NotAssignedErr, OrderNo);
            Error(NotAssignedToYouErr, OrderNo);
        end;
        if ItemLine."Starting Date" <> 0D then
            Error(UnassignStartedErr, DescriptionOrCode(ItemLine.Description, ItemLine."Service Item No."));
        Planned.SetHideDialog(true);
        Planned.LockTable();
        foreach EntryNo in EntryNos do begin
            Planned.Get(EntryNo);
            Planned.Status := Planned.Status::Canceled;
            Planned.Modify(true);
            ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Assigned,
                StrSubstNo(UnassignedLogTxt, ResourceText(Planned."Resource No.")));
        end;
    end;

    /// <summary>
    /// Technicians for a job, those with the skills the equipment asks for first (JSON array).
    /// Any active technician may ask; the list is only offered while assignment is in use.
    /// </summary>
    procedure SuggestTechnicians(OrderNo: Code[20]; SILineNo: Integer): Text
    var
        Tech: Record "DOPSWHS Service Technician";
        ItemLine: Record "Service Item Line";
        Planning: Codeunit "DOPSWHS Service Planning";
    begin
        AssertAssignmentOn();
        CurrentTechnician(Tech);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        exit(Planning.SuggestJson(OrderNo, ItemLine."Line No."));
    end;

    /// <summary>
    /// Planned technician picked on the service order card. Every service item line that has not
    /// been started is planned for him on the planned date (today if empty). Clearing the field
    /// takes the plan made from the card off the lines that have not been started.
    /// </summary>
    procedure PlanFromHeader(var Header: Record "Service Header"; PreviousResourceNo: Code[20])
    var
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
    begin
        if Header."No." = '' then
            exit;
        AssertAssignmentOn();
        AssertDispatcher();
        ItemLine.SetRange("Document Type", Header."Document Type");
        ItemLine.SetRange("Document No.", Header."No.");
        ItemLine.SetRange("Starting Date", 0D);
        if not ItemLine.FindSet() then
            exit;
        repeat
            if Header."DOPSWHS Planned Technician" <> '' then
                PlanHeaderLine(Header, ItemLine."Line No.")
            else
                if PreviousResourceNo <> '' then begin
                    FilterAllocations(Allocation, Header."No.", ItemLine."Line No.", PreviousResourceNo);
                    Allocation.SetRange(Status, Allocation.Status::Active);
                    Allocation.SetRange("Service Started", false);
                    Allocation.SetFilter("Allocated Hours", '>0');
                    if not Allocation.IsEmpty() then
                        UnassignTechnician(Header."No.", ItemLine."Line No.");
                end;
        until ItemLine.Next() = 0;
    end;

    /// <summary>A service item line added to an order whose card names a technician is planned for him.</summary>
    procedure PlanNewItemLine(ItemLine: Record "Service Item Line")
    var
        Header: Record "Service Header";
        Setup: Record "DOPSWHS Service Setup";
        Allocation: Record "Service Order Allocation";
    begin
        if ItemLine.IsTemporary() or (ItemLine."Document Type" <> ItemLine."Document Type"::Order) or (ItemLine."Line No." = 0) then
            exit;
        if ItemLine."Starting Date" <> 0D then
            exit;
        if not Header.Get(ItemLine."Document Type", ItemLine."Document No.") then
            exit;
        if Header."DOPSWHS Planned Technician" = '' then
            exit;
        if not Setup.Get('') or not Setup."Use Assignment" then
            exit;
        FilterAllocations(Allocation, Header."No.", ItemLine."Line No.", '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.SetFilter("Resource No.", '<>%1', '');
        if not Allocation.IsEmpty() then
            exit;
        PlanHeaderLine(Header, ItemLine."Line No.");
    end;

    local procedure PlanHeaderLine(Header: Record "Service Header"; SILineNo: Integer)
    var
        PlanDate: Date;
    begin
        PlanDate := Header."DOPSWHS Planned Date";
        if PlanDate = 0D then
            PlanDate := LocalToday();
        PlanResource(Header."No.", SILineNo, Header."DOPSWHS Planned Technician", PlanDate, 1);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Service Item Line", 'OnAfterInsertEvent', '', false, false)]
    local procedure PlanOnItemLineInsert(var Rec: Record "Service Item Line"; RunTrigger: Boolean)
    begin
        PlanNewItemLine(Rec);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Service Item Line", 'OnAfterModifyEvent', '', false, false)]
    local procedure PlanOnItemLineModify(var Rec: Record "Service Item Line"; var xRec: Record "Service Item Line"; RunTrigger: Boolean)
    begin
        // The office fills the service item after the empty line was inserted; the plan then
        // carries the equipment it is for.
        if Rec."Service Item No." <> xRec."Service Item No." then
            RefreshPlannedItem(Rec)
        else
            PlanNewItemLine(Rec);
    end;

    local procedure RefreshPlannedItem(ItemLine: Record "Service Item Line")
    var
        Allocation: Record "Service Order Allocation";
    begin
        if ItemLine.IsTemporary() or (ItemLine."Document Type" <> ItemLine."Document Type"::Order) then
            exit;
        FilterAllocations(Allocation, ItemLine."Document No.", ItemLine."Line No.", '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        if Allocation.FindSet(true) then
            repeat
                Allocation."Service Item No." := ItemLine."Service Item No.";
                Allocation."Service Item Description" := ItemLine.Description;
                Allocation."Service Item Serial No." := ItemLine."Serial No.";
                Allocation.Modify();
            until Allocation.Next() = 0
        else
            PlanNewItemLine(ItemLine);
    end;

    procedure AssertAssignmentOn()
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        if not Setup.Get('') or not Setup."Use Assignment" then
            Error(AssignmentOffErr);
    end;

    local procedure PlanResource(OrderNo: Code[20]; SILineNo: Integer; ResourceNo: Code[20]; AllocDate: Date; Hours: Decimal): Integer
    var
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
        Other: Record "Service Order Allocation";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        GetWritableOrder(Header, OrderNo);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        if ResourceNo = '' then
            Error(ResourceRequiredErr);
        // The plan of another technician who has not started yet is replaced, not doubled.
        FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.SetFilter("Allocated Hours", '>0');
        Allocation.SetFilter("Resource No.", '<>%1&<>%2', '', ResourceNo);
        Allocation.SetRange("Service Started", false);
        if Allocation.FindSet() then
            repeat
                EntryNos.Add(Allocation."Entry No.");
            until Allocation.Next() = 0;
        Other.SetHideDialog(true);
        foreach EntryNo in EntryNos do begin
            Other.Get(EntryNo);
            Other.Status := Other.Status::Canceled;
            Other.Modify(true);
        end;
        exit(AllocateResource(OrderNo, ItemLine."Line No.", ResourceNo, AllocDate, Hours, true));
    end;

    /// <summary>
    /// Opens a standard service order from the terminal (customer reported a new fault on site).
    /// Any active technician may open one. AssignToMe is only sent by terminals before 1.14.113,
    /// which listed a technician's own allocations; newer terminals list every open order.
    /// </summary>
    procedure CreateServiceOrder(CustomerNo: Code[20]; ServiceItemNo: Code[20]; OrderDescription: Text[100]; PriorityName: Text; AssignToMe: Boolean): Code[20]
    begin
        exit(CreateServiceOrder(CustomerNo, ServiceItemNo, OrderDescription, PriorityName, AssignToMe, ''));
    end;

    /// <summary>SalesOrderNo: the sales order this service is for (optional), kept on the order and in the log.</summary>
    procedure CreateServiceOrder(CustomerNo: Code[20]; ServiceItemNo: Code[20]; OrderDescription: Text[100]; PriorityName: Text; AssignToMe: Boolean; SalesOrderNo: Code[20]): Code[20]
    var
        Tech: Record "DOPSWHS Service Technician";
    begin
        CurrentTechnician(Tech);
        exit(InsertServiceOrder(CustomerNo, ServiceItemNo, OrderDescription, PriorityName, AssignToMe, SalesOrderNo, ''));
    end;

    /// <summary>
    /// A device alert (IoT, monitoring system) opens a service order for a piece of equipment.
    /// The caller is an integration account, not a technician. The service item is found by its
    /// number, or by its serial number when the number is blank. While an order opened by an alert
    /// is still open for the same service item, further alerts are added to its log instead of
    /// opening another order; the same alert id sent again changes nothing.
    /// </summary>
    procedure CreateServiceOrderFromAlert(ServiceItemNo: Code[20]; SerialNo: Text; AlertText: Text; PriorityName: Text; AlertId: Text): Code[20]
    var
        ServiceItem: Record "Service Item";
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        OrderNo: Code[20];
        AlertKey: Text[100];
    begin
        if not ServiceLog.IsServiceEnabled() then
            Error(ServiceDisabledErr);
        AlertText := AlertText.Trim();
        if AlertText = '' then
            Error(AlertTextRequiredErr);
        if ServiceItemNo <> '' then
            ServiceItem.Get(ServiceItemNo)
        else begin
            if SerialNo.Trim() = '' then
                Error(AlertItemRequiredErr);
            ServiceItem.SetRange("Serial No.", CopyStr(SerialNo.Trim(), 1, MaxStrLen(ServiceItem."Serial No.")));
            case ServiceItem.Count() of
                0:
                    Error(AlertSerialNotFoundErr, SerialNo);
                1:
                    ServiceItem.FindFirst();
                else
                    Error(AlertSerialAmbiguousErr, SerialNo);
            end;
        end;
        ServiceItem.TestField("Customer No.");
        AlertKey := CopyStr(AlertId.Trim(), 1, MaxStrLen(AlertKey));
        // An id that was processed before returns its order, whatever happened to that order since;
        // alerts wait for each other here, so two arriving together cannot both open an order.
        OrderNo := ServiceLog.LockAndFindAlert(AlertKey);
        if OrderNo <> '' then
            exit(OrderNo);
        // Without an id every call counts as a new alert; the id is also what marks the order as opened by an alert.
        if AlertKey = '' then
            AlertKey := CopyStr(Format(CurrentDateTime(), 0, 9), 1, MaxStrLen(AlertKey));

        ItemLine.SetRange("Document Type", ItemLine."Document Type"::Order);
        ItemLine.SetRange("Service Item No.", ServiceItem."No.");
        if ItemLine.FindSet() then
            repeat
                if Header.Get(Header."Document Type"::Order, ItemLine."Document No.") then
                    if (Header."DOPSWHS Alert ID" <> '') and (Header.Status <> Header.Status::Finished) then begin
                        ServiceLog.AddAlert(Header."No.", ItemLine."Line No.", StrSubstNo(AlertLogTxt, AlertKey, AlertText), AlertKey);
                        exit(Header."No.");
                    end;
            until ItemLine.Next() = 0;

        OrderNo := InsertServiceOrder(ServiceItem."Customer No.", ServiceItem."No.", CopyStr(AlertText, 1, 100), PriorityName, false, '', AlertKey);
        ServiceLog.AddAlert(OrderNo, 10000, StrSubstNo(AlertLogTxt, AlertKey, AlertText), AlertKey);
        exit(OrderNo);
    end;

    /// <summary>
    /// The customer asks for service on the portal. The caller is the portal gateway, not a
    /// technician; "DOPSWHS Service Portal" has already checked the customer's link. The order is
    /// an ordinary service order (priority Medium); what the customer wrote, the day he prefers
    /// and whom to call are kept in the service log and as a comment on the order.
    /// </summary>
    procedure CreateServiceOrderFromPortal(CustomerNo: Code[20]; ServiceItemNo: Code[20]; RequestText: Text; PreferredDate: Date; ContactName: Text; PhoneNo: Text): Code[20]
    var
        Header: Record "Service Header";
        OrderNo: Code[20];
        Details: Text;
    begin
        if not ServiceLog.IsServiceEnabled() then
            Error(ServiceDisabledErr);
        RequestText := RequestText.Trim();
        ContactName := ContactName.Trim();
        PhoneNo := PhoneNo.Trim();
        if RequestText = '' then
            Error(DescriptionRequiredErr);
        if StrLen(RequestText) > 1000 then
            Error(RequestTooLongErr);
        if (PreferredDate <> 0D) and (PreferredDate < LocalToday()) then
            Error(PreferredDateErr);

        OrderNo := InsertServiceOrder(CustomerNo, ServiceItemNo, CopyStr(RequestText, 1, 100), 'Medium', false, '', '');
        Header.Get(Header."Document Type"::Order, OrderNo);
        if ContactName <> '' then
            Header."Contact Name" := CopyStr(ContactName, 1, MaxStrLen(Header."Contact Name"));
        if PhoneNo <> '' then
            Header."Phone No." := CopyStr(PhoneNo, 1, MaxStrLen(Header."Phone No."));
        if (ContactName <> '') or (PhoneNo <> '') then
            Header.Modify(true);

        Details := RequestText;
        if PreferredDate <> 0D then
            Details := JoinText(Details, StrSubstNo(PreferredDateLogTxt, Format(PreferredDate, 0, '<Day,2>.<Month,2>.<Year4>')));
        if ContactName <> '' then
            Details := JoinText(Details, StrSubstNo(ContactLogTxt, ContactName));
        if PhoneNo <> '' then
            Details := JoinText(Details, StrSubstNo(PhoneLogTxt, PhoneNo));
        ServiceLog.Add(OrderNo, 10000, Enum::"DOPSWHS Service Log Type"::"Portal Request", Details);
        // The office reads the same text on the service order itself; the log has it once.
        ServiceLog.Suppress(true);
        InsertCommentLines(Header, 10000, StrSubstNo(PortalCommentTxt, Details));
        ServiceLog.Suppress(false);
        exit(OrderNo);
    end;

    local procedure InsertCommentLines(Header: Record "Service Header"; SILineNo: Integer; CommentText: Text)
    var
        Comment: Record "Service Comment Line";
        NextNo: Integer;
    begin
        Comment."Table Name" := Comment."Table Name"::"Service Header";
        Comment."Table Subtype" := "Service Comment Table Subtype".FromInteger(Header."Document Type".AsInteger());
        Comment."No." := Header."No.";
        Comment."Table Line No." := SILineNo;
        Comment.Type := Comment.Type::Fault;
        while CommentText <> '' do begin
            NextNo += 10000;
            Comment."Line No." := NextNo;
            Comment.Date := LocalToday();
            Comment.Comment := CopyStr(CommentText, 1, MaxStrLen(Comment.Comment));
            Comment.Insert(true);
            CommentText := CopyStr(CommentText, MaxStrLen(Comment.Comment) + 1);
        end;
    end;

    local procedure InsertServiceOrder(CustomerNo: Code[20]; ServiceItemNo: Code[20]; OrderDescription: Text[100]; PriorityName: Text; AssignToMe: Boolean; SalesOrderNo: Code[20]; AlertId: Text[100]): Code[20]
    var
        Tech: Record "DOPSWHS Service Technician";
        Customer: Record Customer;
        ServiceItem: Record "Service Item";
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
    begin
        if CustomerNo = '' then
            Error(CustomerRequiredErr);
        Customer.Get(CustomerNo);
        if DelChr(OrderDescription, '<>', ' ') = '' then
            Error(DescriptionRequiredErr);
        if ServiceItemNo <> '' then begin
            ServiceItem.Get(ServiceItemNo);
            if ServiceItem."Customer No." <> CustomerNo then
                Error(ServiceItemCustomerErr, ServiceItemNo, CustomerNo);
        end;

        Header.Init();
        Header."Document Type" := Header."Document Type"::Order;
        Header.Insert(true);
        // API sessions run in UTC: without this the order (and its response time) is stamped three hours early.
        Header."Order Date" := LocalToday();
        Header."Order Time" := LocalTime();
        Header.Validate("Customer No.", CustomerNo);
        // Logged once below as "Service Opened", not also as a changed description.
        ServiceLog.Suppress(true);
        Header.Validate(Description, OrderDescription);
        ServiceLog.Suppress(false);
        Header.Validate(Priority, PriorityValue(PriorityName));
        Header."DOPSWHS Sales Order No." := SalesOrderNo;
        Header."DOPSWHS Alert ID" := AlertId;
        Header.Modify(true);

        ItemLine.Init();
        ItemLine."Document Type" := Header."Document Type";
        ItemLine."Document No." := Header."No.";
        ItemLine."Line No." := 10000;
        if ServiceItemNo <> '' then
            ItemLine.Validate("Service Item No.", ServiceItemNo)
        else
            ItemLine.Validate(Description, CopyStr(OrderDescription, 1, MaxStrLen(ItemLine.Description)));
        ItemLine.Validate(Priority, PriorityValue(PriorityName));
        ItemLine.Insert(true);
        // No response time from a contract or the service item: the SLA hours of the priority apply.
        ServiceSla.ApplyDefaultResponse(ItemLine);
        ServiceLog.Add(Header."No.", ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Created, OrderDescription);

        if AssignToMe then begin
            CurrentTechnician(Tech);
            AllocateResource(Header."No.", ItemLine."Line No.", Tech."Resource No.", LocalToday(), 1, true);
        end;
        exit(Header."No.");
    end;

    local procedure PriorityValue(PriorityName: Text): Enum "Service Priority"
    begin
        case LowerCase(PriorityName) of
            'high':
                exit(Enum::"Service Priority"::High);
            'low':
                exit(Enum::"Service Priority"::Low);
        end;
        exit(Enum::"Service Priority"::Medium);
    end;

    /// <summary>
    /// Records on the standard allocation table that the technician works on the service item, so
    /// Business Central shows who did the job. Nothing is planned: no hours, no "assigned" log entry.
    /// </summary>
    local procedure RecordTechnician(OrderNo: Code[20]; SILineNo: Integer; ResourceNo: Code[20])
    var
        Allocation: Record "Service Order Allocation";
    begin
        if ResourceNo = '' then
            exit;
        FilterAllocations(Allocation, OrderNo, SILineNo, ResourceNo);
        Allocation.SetFilter(Status, '%1|%2', Allocation.Status::Active, Allocation.Status::Finished);
        if not Allocation.IsEmpty() then
            exit;
        AllocateResource(OrderNo, SILineNo, ResourceNo, LocalToday(), 0, false);
    end;

    local procedure AllocateResource(OrderNo: Code[20]; SILineNo: Integer; ResourceNo: Code[20]; AllocDate: Date; Hours: Decimal; Planned: Boolean): Integer
    var
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
        IsNew: Boolean;
    begin
        GetWritableOrder(Header, OrderNo);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        if Planned then
            CheckPositive(Hours);
        if ResourceNo = '' then
            Error(ResourceRequiredErr);
        if AllocDate = 0D then
            Error(AllocationDateErr);
        FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", ResourceNo);
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.LockTable();
        IsNew := not Allocation.FindFirst();
        if IsNew then begin
            Allocation.Init();
            Allocation."Document Type" := Allocation."Document Type"::Order;
            Allocation."Document No." := OrderNo;
            Allocation."Service Item Line No." := ItemLine."Line No.";
        end;
        if IsNew then
            Allocation.Validate("Resource No.", ResourceNo);
        Allocation.TestField("Resource No.");
        Allocation.Validate("Allocation Date", AllocDate);
        if Planned then
            Allocation.Validate("Allocated Hours", Hours);
        Allocation."Service Item No." := ItemLine."Service Item No.";
        Allocation."Service Item Description" := ItemLine.Description;
        Allocation."Service Item Serial No." := ItemLine."Serial No.";
        Allocation.Status := Allocation.Status::Active;
        if IsNew then
            Allocation.Insert(true)
        else
            Allocation.Modify(true);
        // The callers of an unplanned allocation hold the item line themselves: it is not touched here.
        if not Planned then
            exit(Allocation."Entry No.");
        if ItemLine."Repair Status Code" = '' then begin
            ItemLine.Validate("Repair Status Code", FindRepairStatus(0));
            ItemLine.Modify(true);
        end;
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Assigned,
            StrSubstNo(AssignedLogTxt, ResourceText(ResourceNo), Format(AllocDate, 0, '<Day,2>.<Month,2>.<Year4>'), NumText(Hours)));
        exit(Allocation."Entry No.");
    end;

    procedure StartWork(OrderNo: Code[20]; SILineNo: Integer)
    var
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
        Tech: Record "DOPSWHS Service Technician";
        StartDate: Date;
        StartTime: Time;
        FirstStart: Boolean;
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        // The first start of the order, not of each of its service items.
        FirstStart := not ServiceLog.HasEntry(OrderNo, Enum::"DOPSWHS Service Log Type"::Started);
        if ItemLine."Starting Date" = 0D then
            ItemLine."Starting Date" := LocalToday();
        if ItemLine."Starting Time" = 0T then
            ItemLine."Starting Time" := LocalTime();
        StartDate := ItemLine."Starting Date";
        StartTime := ItemLine."Starting Time";
        ItemLine.Validate("Repair Status Code", FindRepairStatus(1));
        // Standard validation resets these to WorkDate/Time on every start.
        ItemLine."Starting Date" := StartDate;
        ItemLine."Starting Time" := StartTime;
        ItemLine.Modify(true);
        CurrentTechnician(Tech);
        RecordTechnician(OrderNo, ItemLine."Line No.", Tech."Resource No.");
        FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", Tech."Resource No.");
        Allocation.SetRange(Status, Allocation.Status::Active);
        if Allocation.FindSet(true) then
            repeat
                Allocation."Starting Time" := LocalTime();
                Allocation."Service Started" := true;
                Allocation.Modify(true);
            until Allocation.Next() = 0;
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Started, '');
        // Only the first start is announced; resuming after a hold is not.
        if FirstStart then
            CustomerNotify.Notify(OrderNo, Enum::"DOPSWHS Service Log Type"::Started);
    end;

    /// <summary>
    /// Position of the terminal. Kind 'start' and 'finish' are written to the service log (setup
    /// "Record Location"). Kind 'track' is the periodic position while a job is in progress (setup
    /// "Track Location While Working"): it only moves the technician's last known position and is
    /// never logged. Does nothing while the switch for the kind is off.
    /// </summary>
    procedure RecordLocation(OrderNo: Code[20]; SILineNo: Integer; Kind: Text; Latitude: Decimal; Longitude: Decimal; AccuracyMeters: Decimal)
    var
        Setup: Record "DOPSWHS Service Setup";
        ItemLine: Record "Service Item Line";
        Label: Text;
        IsTrack: Boolean;
    begin
        AssertCanWork(OrderNo);
        Setup.GetSetup();
        IsTrack := LowerCase(Kind) = 'track';
        if IsTrack then begin
            if not Setup."Track Location While Working" then
                exit;
        end else
            if not (Setup."Record Location" or Setup."Track Location While Working") then
                exit;
        if (Abs(Latitude) > 90) or (Abs(Longitude) > 180) or ((Latitude = 0) and (Longitude = 0)) then
            Error(LocationErr);
        if AccuracyMeters < 0 then
            AccuracyMeters := 0;
        case LowerCase(Kind) of
            'start':
                Label := LocationStartTxt;
            'finish':
                Label := LocationFinishTxt;
            'track':
                begin
                    // Only while he works on the job: a point sent before the start or after the finish is dropped.
                    GetItemLine(ItemLine, OrderNo, SILineNo);
                    if (ItemLine."Starting Date" = 0D) or IsFinishedRepairStatus(ItemLine."Repair Status Code") then
                        exit;
                end;
            else
                Error(LocationKindErr, Kind);
        end;
        if Setup."Track Location While Working" then
            SetLastPosition(OrderNo, Round(Latitude, 0.000001), Round(Longitude, 0.000001), Round(AccuracyMeters, 1));
        if IsTrack or not Setup."Record Location" then
            exit;
        ServiceLog.AddAt(OrderNo, SILineNo, Enum::"DOPSWHS Service Log Type"::Location,
            StrSubstNo(LocationLogTxt, Label, Format(Round(Latitude, 0.000001), 0, 9), Format(Round(Longitude, 0.000001), 0, 9), Format(Round(AccuracyMeters, 1), 0, 9)),
            Round(Latitude, 0.000001), Round(Longitude, 0.000001), Round(AccuracyMeters, 1));
    end;

    local procedure SetLastPosition(OrderNo: Code[20]; Latitude: Decimal; Longitude: Decimal; AccuracyMeters: Decimal)
    var
        Tech: Record "DOPSWHS Service Technician";
    begin
        if not Tech.Get(UserId()) then
            exit;
        Tech."Last Latitude" := Latitude;
        Tech."Last Longitude" := Longitude;
        Tech."Last Accuracy (m)" := AccuracyMeters;
        Tech."Last Location At" := CurrentDateTime();
        Tech."Last Location Order No." := OrderNo;
        Tech.Modify();
    end;

    procedure SetRepairStatus(OrderNo: Code[20]; SILineNo: Integer; RepairStatusCode: Code[10])
    var
        ItemLine: Record "Service Item Line";
        Repair: Record "Repair Status";
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        // Terminal "Beklet" only: start/finish have their own actions with codes, times and allocations.
        if not Repair.Get(RepairStatusCode) then
            Error(HoldStatusErr, RepairStatusCode);
        if not (Repair."Waiting for Customer" or Repair."Spare Part Ordered") then
            Error(HoldStatusErr, RepairStatusCode);
        ItemLine.Validate("Repair Status Code", RepairStatusCode);
        ItemLine.Modify(true);
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::"On Hold", Repair.Description);
    end;

    procedure FinishWork(OrderNo: Code[20]; SILineNo: Integer; FaultArea: Code[10]; Symptom: Code[10]; Fault: Code[10]; Resolution: Code[10]; ResolutionNote: Text)
    var
        ItemLine: Record "Service Item Line";
        Allocation: Record "Service Order Allocation";
        Tech: Record "DOPSWHS Service Technician";
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        // Ayıkband (26 Kas 2026): a finished job must say what was done.
        if (Resolution = '') and (DelChr(ResolutionNote, '<>', ' ') = '') then
            Error(ResolutionRequiredErr);
        if FaultArea <> '' then
            ItemLine.Validate("Fault Area Code", FaultArea);
        if Symptom <> '' then
            ItemLine.Validate("Symptom Code", Symptom);
        Fault := ResolveFaultCode(ItemLine, Fault);
        if Fault <> '' then
            ItemLine.Validate("Fault Code", Fault);
        if Resolution <> '' then
            ItemLine.Validate("Resolution Code", Resolution);
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Finished, FinishText(ItemLine));
        // Add the note before the repair status can finish the header.
        if ResolutionNote <> '' then
            AddComment(OrderNo, ItemLine."Line No.", 'Resolution', ResolutionNote);
        ItemLine."Finishing Date" := LocalToday();
        ItemLine."Finishing Time" := LocalTime();
        CurrentTechnician(Tech);
        RecordTechnician(OrderNo, ItemLine."Line No.", Tech."Resource No.");
        // "İşi Bitir" finishes the service item for everyone who worked on it, as the standard
        // Finished repair status does; nobody else has to finish it again.
        FilterAllocations(Allocation, OrderNo, ItemLine."Line No.", '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        if Allocation.FindSet(true) then
            repeat
                Allocation.Status := Allocation.Status::Finished;
                Allocation."Finishing Time" := LocalTime();
                Allocation.Modify(true);
            until Allocation.Next() = 0;
        ItemLine.Validate("Repair Status Code", FindRepairStatus(2));
        // Standard repair validation uses WorkDate; terminal timestamps use today.
        ItemLine.Validate("Finishing Date", LocalToday());
        ItemLine.Validate("Finishing Time", LocalTime());
        ItemLine.Modify(true);
    end;

    /// <summary>
    /// "İşi Bitir" with the checklist of the service item: the answers are checked against the
    /// questions set up for its service item group (and the general ones), written to the service
    /// log and then the job is finished. Nothing is kept when a required answer is missing.
    /// Answers: JSON array of { "group": "", "lineNo": 10000, "answer": "Yes" }.
    /// </summary>
    procedure FinishWorkWithChecklist(OrderNo: Code[20]; SILineNo: Integer; FaultArea: Code[10]; Symptom: Code[10]; Fault: Code[10]; Resolution: Code[10]; ResolutionNote: Text; Answers: Text)
    var
        ItemLine: Record "Service Item Line";
        Question: Record "DOPSWHS Service Check Question";
        Given: Dictionary of [Text, Text];
        Lines: List of [Text];
        Answer: Text;
        LineText: Text;
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        ReadChecklistAnswers(Answers, Given);
        Question.SetFilter("Service Item Group Code", '%1|%2', '', ItemLine."Service Item Group Code");
        Question.SetRange(Blocked, false);
        if Question.FindSet() then
            repeat
                Answer := '';
                if Given.Get(ChecklistKey(Question."Service Item Group Code", Question."Line No."), Answer) then
                    Answer := Answer.Trim();
                if Answer = '' then begin
                    if Question.Required then
                        Error(ChecklistRequiredErr, Question.Question);
                end else
                    Lines.Add(StrSubstNo(ChecklistLogTxt, Question.Question, ChecklistAnswerText(Question, Answer)));
            until Question.Next() = 0;
        foreach LineText in Lines do
            ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Checklist, CopyStr(LineText, 1, 2048));
        FinishWork(OrderNo, ItemLine."Line No.", FaultArea, Symptom, Fault, Resolution, ResolutionNote);
    end;

    local procedure ReadChecklistAnswers(Answers: Text; var Given: Dictionary of [Text, Text])
    var
        Items: JsonArray;
        Token: JsonToken;
        Item: JsonObject;
        Value: JsonToken;
        GroupCode: Text;
        LineNo: Integer;
    begin
        if Answers.Trim() = '' then
            exit;
        if not Items.ReadFrom(Answers) then
            Error(ChecklistFormatErr);
        foreach Token in Items do begin
            if not Token.IsObject() then
                Error(ChecklistFormatErr);
            Item := Token.AsObject();
            GroupCode := '';
            if Item.Get('group', Value) then
                if Value.IsValue() and not Value.AsValue().IsNull() then
                    GroupCode := Value.AsValue().AsText();
            if not (Item.Get('lineNo', Value) and Value.IsValue()) then
                Error(ChecklistFormatErr);
            LineNo := Value.AsValue().AsInteger();
            if Item.Get('answer', Value) and Value.IsValue() and not Value.AsValue().IsNull() then
                Given.Set(ChecklistKey(CopyStr(GroupCode, 1, 10), LineNo), Value.AsValue().AsText());
        end;
    end;

    local procedure ChecklistKey(GroupCode: Code[10]; LineNo: Integer): Text
    begin
        exit(UpperCase(GroupCode) + '|' + Format(LineNo, 0, 9));
    end;

    local procedure ChecklistAnswerText(Question: Record "DOPSWHS Service Check Question"; Answer: Text): Text
    var
        Number: Decimal;
    begin
        case Question."Answer Type" of
            Question."Answer Type"::YesNo:
                case UpperCase(Answer) of
                    'YES', 'EVET', 'TRUE':
                        exit(YesTxt);
                    'NO', 'HAYIR', 'FALSE':
                        exit(NoTxt);
                    else
                        Error(ChecklistYesNoErr, Question.Question);
                end;
            Question."Answer Type"::Number:
                begin
                    if not Evaluate(Number, Answer.Replace(',', '.'), 9) then
                        Error(ChecklistNumberErr, Question.Question);
                    exit(NumText(Number));
                end;
        end;
        exit(CopyStr(Answer, 1, 1000));
    end;

    procedure AddLabor(OrderNo: Code[20]; SILineNo: Integer; Hours: Decimal; WorkTypeCode: Code[10]; Description: Text): Integer
    var
        Line: Record "Service Line";
        ItemLine: Record "Service Item Line";
        Tech: Record "DOPSWHS Service Technician";
        Setup: Record "DOPSWHS Service Setup";
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        CheckPositive(Hours);
        CurrentTechnician(Tech);
        RecordTechnician(OrderNo, ItemLine."Line No.", Tech."Resource No.");
        Setup.GetSetup();
        NewLine(Line, OrderNo);
        Line.Validate(Type, Line.Type::Resource);
        Line.Validate("No.", Tech."Resource No.");
        Line.Validate("Service Item Line No.", ItemLine."Line No.");
        if WorkTypeCode = '' then
            WorkTypeCode := Setup."Default Work Type Code";
        if WorkTypeCode <> '' then
            Line.Validate("Work Type Code", WorkTypeCode);
        Line.Validate(Quantity, Hours);
        if Description <> '' then
            Line.Validate(Description, CopyStr(Description, 1, MaxStrLen(Line.Description)));
        Line.Modify(true);
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Labor,
            JoinText(StrSubstNo(HoursLogTxt, NumText(Hours)), JoinText(WorkTypeCode, Description)));
        exit(Line."Line No.");
    end;

    procedure AddPart(OrderNo: Code[20]; SILineNo: Integer; ItemNo: Code[20]; Qty: Decimal; LocationCode: Code[10]): Integer
    var
        Line: Record "Service Line";
        ItemLine: Record "Service Item Line";
        Header: Record "Service Header";
        Tech: Record "DOPSWHS Service Technician";
        Setup: Record "DOPSWHS Service Setup";
    begin
        PrepareItem(ItemLine, OrderNo, SILineNo);
        CheckPositive(Qty);
        CurrentTechnician(Tech);
        Setup.GetSetup();
        Header.Get(Header."Document Type"::Order, OrderNo);
        // The terminal sends no location: the van comes first, then the service warehouse. A lot
        // tracked part that the van does not carry is taken from the first location that has it.
        if LocationCode = '' then
            LocationCode := FirstLocationWithLotStock(ItemNo, Qty, Tech."Van Location Code", Setup."Default Location Code", Header."Location Code");
        NewLine(Line, OrderNo);
        Line.Validate(Type, Line.Type::Item);
        Line.Validate("No.", ItemNo);
        Line.Validate("Service Item Line No.", ItemLine."Line No.");
        Line.Validate("Location Code", LocationCode);
        Line.Validate(Quantity, Qty);
        // Ayıkband (2 Ara 2026): a lot tracked part must be in stock where it is taken from;
        // otherwise posting fails after İşi Bitir, when the line can no longer be changed on site.
        CheckLotStock(Line);
        Line.Modify(true);
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Part,
            StrSubstNo(PartLogTxt, Line."No.", Line.Description, NumText(Line.Quantity), Line."Unit of Measure Code"));
        exit(Line."Line No.");
    end;

    /// <summary>
    /// Ayıkband (7 Ara 2026): whether the customer sees prices on this order (terminal, summary,
    /// e-mail). Allowed until the order is invoiced, also after the work is finished: the
    /// technician decides it at the customer, when he knows how the job will be billed.
    /// </summary>
    procedure SetShowPrice(OrderNo: Code[20]; ShowPrice: Boolean)
    var
        Header: Record "Service Header";
    begin
        Header.Get(Header."Document Type"::Order, OrderNo);
        AssertCanWork(OrderNo);
        if Header."DOPSWHS Show Price" = ShowPrice then
            exit;
        Header."DOPSWHS Show Price" := ShowPrice;
        Header.Modify();
    end;

    /// <summary>
    /// A further fault on the same order (a second service item line): the customer reports one
    /// more problem, or one more piece of equipment, while the technician is on site. Parts and
    /// labor are entered per line, as on the office card.
    /// </summary>
    procedure AddItemLine(OrderNo: Code[20]; ServiceItemNo: Code[20]; LineDescription: Text): Integer
    var
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        ServiceItem: Record "Service Item";
        LastLine: Record "Service Item Line";
        NextNo: Integer;
    begin
        GetWritableOrder(Header, OrderNo);
        AssertCanWork(OrderNo);
        LineDescription := LineDescription.Trim();
        if (LineDescription = '') and (ServiceItemNo = '') then
            Error(DescriptionRequiredErr);
        if ServiceItemNo <> '' then begin
            ServiceItem.Get(ServiceItemNo);
            if ServiceItem."Customer No." <> Header."Customer No." then
                Error(ServiceItemCustomerErr, ServiceItemNo, Header."Customer No.");
        end;
        LastLine.SetRange("Document Type", LastLine."Document Type"::Order);
        LastLine.SetRange("Document No.", OrderNo);
        if LastLine.FindLast() then
            NextNo := LastLine."Line No.";
        ItemLine.Init();
        ItemLine."Document Type" := Header."Document Type";
        ItemLine."Document No." := Header."No.";
        ItemLine."Line No." := NextNo + 10000;
        if ServiceItemNo <> '' then
            ItemLine.Validate("Service Item No.", ServiceItemNo);
        if LineDescription <> '' then
            ItemLine.Validate(Description, CopyStr(LineDescription, 1, MaxStrLen(ItemLine.Description)));
        ItemLine.Validate(Priority, Header.Priority);
        ItemLine.Insert(true);
        ServiceSla.ApplyDefaultResponse(ItemLine);
        ServiceLog.Add(OrderNo, ItemLine."Line No.", Enum::"DOPSWHS Service Log Type"::Created, DescriptionOrCode(ItemLine.Description, ItemLine."Service Item No."));
        exit(ItemLine."Line No.");
    end;

    procedure DeleteLine(OrderNo: Code[20]; LineNo: Integer)
    var
        Line: Record "Service Line";
        Header: Record "Service Header";
    begin
        GetWritableOrder(Header, OrderNo);
        Line.Get(Line."Document Type"::Order, OrderNo, LineNo);
        AssertCanWork(OrderNo);
        AssertUnpostedLine(Line);
        ServiceLog.Add(OrderNo, Line."Service Item Line No.", Enum::"DOPSWHS Service Log Type"::"Line Deleted",
            StrSubstNo(PartLogTxt, Line."No.", Line.Description, NumText(Line.Quantity), Line."Unit of Measure Code"));
        Line.Delete(true);
    end;

    procedure AddComment(OrderNo: Code[20]; SILineNo: Integer; CommentType: Text; CommentText: Text)
    var
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        Comment: Record "Service Comment Line";
        NextNo: Integer;
    begin
        // Notes stay allowed after FinishWork: the order is finished but not posted yet.
        Header.Get(Header."Document Type"::Order, OrderNo);
        AssertCanWork(OrderNo);
        if SILineNo <> 0 then begin
            GetItemLine(ItemLine, OrderNo, SILineNo);
        end;
        Comment."Table Name" := Comment."Table Name"::"Service Header";
        Comment."Table Subtype" := "Service Comment Table Subtype".FromInteger(Header."Document Type".AsInteger());
        Comment."No." := OrderNo;
        Comment."Table Line No." := SILineNo;
        case LowerCase(CommentType) of
            'general': Comment.Type := Comment.Type::General;
            'fault': Comment.Type := Comment.Type::Fault;
            'resolution': Comment.Type := Comment.Type::Resolution;
            'internal': Comment.Type := Comment.Type::Internal;
            else Error(CommentTypeErr, CommentType);
        end;
        Comment.LockTable();
        Comment.SetRange("Table Name", Comment."Table Name");
        Comment.SetRange("Table Subtype", Comment."Table Subtype");
        Comment.SetRange("No.", OrderNo);
        Comment.SetRange("Table Line No.", SILineNo);
        Comment.SetRange(Type, Comment.Type);
        if Comment.FindLast() then
            NextNo := Comment."Line No.";
        // One log entry with the whole text; the 80-character comment lines are not logged again.
        ServiceLog.Add(OrderNo, SILineNo, CommentLogType(Comment), CommentText);
        ServiceLog.Suppress(true);
        while CommentText <> '' do begin
            NextNo += 10000;
            Comment."Line No." := NextNo;
            Comment.Date := LocalToday();
            Comment.Comment := CopyStr(CommentText, 1, MaxStrLen(Comment.Comment));
            Comment.Insert(true);
            CommentText := CopyStr(CommentText, MaxStrLen(Comment.Comment) + 1);
        end;
        ServiceLog.Suppress(false);
    end;

    local procedure CommentLogType(Comment: Record "Service Comment Line"): Enum "DOPSWHS Service Log Type"
    begin
        case Comment.Type of
            Comment.Type::Fault:
                exit(Enum::"DOPSWHS Service Log Type"::"Fault Note");
            Comment.Type::Resolution:
                exit(Enum::"DOPSWHS Service Log Type"::"Resolution Note");
            Comment.Type::Internal:
                exit(Enum::"DOPSWHS Service Log Type"::"Internal Note");
        end;
        exit(Enum::"DOPSWHS Service Log Type"::Note);
    end;

    procedure AddAttachment(OrderNo: Code[20]; FileName: Text; Base64: Text; Kind: Text): Integer
    var
        Header: Record "Service Header";
        Attachment: Record "Document Attachment";
        TempBlob: Codeunit "Temp Blob";
        Base64Convert: Codeunit "Base64 Convert";
        RecRef: RecordRef;
        ContentIn: InStream;
        ContentOut: OutStream;
    begin
        // Photos and the customer signature are taken after FinishWork, before posting.
        Header.Get(Header."Document Type"::Order, OrderNo);
        AssertCanWork(OrderNo);
        if LowerCase(Kind) = 'signature' then
            FileName := 'IMZA-' + OrderNo + '-' + Format(LocalNow(), 0, '<Year4><Month,2><Day,2><Hours24,2><Minutes,2><Seconds,2>') + '.png'
        else
            if UpperCase(CopyStr(FileName, 1, 5)) = 'IMZA-' then
                // Only the signature action may produce IMZA- files (signature requirement check).
                FileName := 'EK-' + FileName;
        TempBlob.CreateOutStream(ContentOut);
        Base64Convert.FromBase64(Base64, ContentOut);
        if TempBlob.Length() = 0 then
            Error(EmptyAttachmentErr);
        TempBlob.CreateInStream(ContentIn);
        RecRef.GetTable(Header);
        Attachment.SaveAttachmentFromStream(ContentIn, RecRef, FileName);
        if LowerCase(Kind) = 'signature' then
            ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Attachment, SignatureLogTxt)
        else
            ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Attachment, StrSubstNo(PhotoLogTxt, FileName));
        exit(Attachment.ID);
    end;

    procedure PostShipment(OrderNo: Code[20]; Consume: Boolean): Code[20]
    var
        Header: Record "Service Header";
        Line: Record "Service Line";
        TempLine: Record "Service Line" temporary;
        Setup: Record "DOPSWHS Service Setup";
        Attachment: Record "Document Attachment";
        ServicePost: Codeunit "Service-Post";
        Ship: Boolean;
        Invoice: Boolean;
    begin
        // Finished orders must remain postable after FinishWork.
        Header.Get(Header."Document Type"::Order, OrderNo);
        AssertCanWork(OrderNo);
        Setup.GetSetup();
        if not Setup."Allow Terminal Posting" then
            Error(PostingErr);
        if Setup."Require Signature" then begin
            Attachment.SetRange("Table ID", Database::"Service Header");
            Attachment.SetRange("Document Type", Attachment."Document Type"::Order);
            Attachment.SetRange("No.", OrderNo);
            Attachment.SetFilter("File Name", 'IMZA-*');
            if Attachment.IsEmpty() then
                Error(SignatureErr);
        end;
        // Ayıkband (26 Kas 2026): every service item of the order must be finished on site;
        // posting used to ship an order whose second item was never worked on.
        AssertAllItemsFinished(OrderNo);
        Line.SetRange("Document Type", Line."Document Type"::Order);
        Line.SetRange("Document No.", OrderNo);
        Line.SetFilter(Type, '<>%1', Line.Type::" ");
        Line.SetFilter("Outstanding Quantity", '<>0');
        if Line.IsEmpty() then
            Error(NothingToPostErr, OrderNo);
        Line.SetRange(Type);
        Line.SetRange("Outstanding Quantity");
        if Line.FindSet(true) then
            repeat
                if Line.Type <> Line.Type::" " then begin
                    if Line.Type = Line.Type::Item then
                        AssignLotsFifo(Line);
                    Line.Validate("Qty. to Ship", Line."Outstanding Quantity");
                    if Consume then
                        Line.Validate("Qty. to Consume", Line."Outstanding Quantity")
                    else
                        Line.Validate("Qty. to Consume", 0);
                    Line.Modify(true);
                end;
            until Line.Next() = 0;
        Ship := true;
        Invoice := false;
        ServicePost.PostWithLines(Header, TempLine, Ship, Consume, Invoice);
        Header.Get(Header."Document Type"::Order, OrderNo);
        ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Posted, StrSubstNo(PostedLogTxt, Header."Last Shipping No."));
        CustomerNotify.Notify(OrderNo, Enum::"DOPSWHS Service Log Type"::Posted);
        exit(Header."Last Shipping No.");
    end;

    /// <summary>
    /// Ayıkband (2 Ara 2026): technicians do not pick a lot on site. When the item is lot tracked
    /// and the line carries no tracking yet, the oldest lots in stock at the line's location are
    /// assigned for the outstanding quantity, the same way the office would in Item Tracking Lines.
    /// </summary>
    local procedure AssignLotsFifo(Line: Record "Service Line")
    var
        Item: Record Item;
        Tracking: Record "Item Tracking Code";
        Existing: Record "Reservation Entry";
        Entry: Record "Item Ledger Entry";
        TempReservEntry: Record "Reservation Entry" temporary;
        CreateReservEntry: Codeunit "Create Reserv. Entry";
        Needed: Decimal;
        Free: Decimal;
        Take: Decimal;
        Lots: Text;
        Done: List of [Code[50]];
    begin
        if Line."Outstanding Qty. (Base)" <= 0 then
            exit;
        if not Item.Get(Line."No.") or (Item."Item Tracking Code" = '') then
            exit;
        if not Tracking.Get(Item."Item Tracking Code") or not Tracking."Lot Specific Tracking" then
            exit;
        if Tracking."SN Specific Tracking" then
            Error(SerialTrackedErr, Line."No.");
        Existing.SetRange("Source Type", Database::"Service Line");
        Existing.SetRange("Source Subtype", Line."Document Type".AsInteger());
        Existing.SetRange("Source ID", Line."Document No.");
        Existing.SetRange("Source Ref. No.", Line."Line No.");
        Existing.SetFilter("Lot No.", '<>%1', '');
        if not Existing.IsEmpty() then
            exit;
        Needed := Line."Outstanding Qty. (Base)";
        Entry.SetCurrentKey("Item No.", Open, "Variant Code", Positive, "Location Code");
        Entry.SetRange("Item No.", Line."No.");
        Entry.SetRange(Open, true);
        Entry.SetRange("Variant Code", Line."Variant Code");
        Entry.SetRange(Positive, true);
        Entry.SetRange("Location Code", Line."Location Code");
        Entry.SetFilter("Lot No.", '<>%1', '');
        if Entry.FindSet() then
            repeat
                if not Done.Contains(Entry."Lot No.") then begin
                    Done.Add(Entry."Lot No.");
                    Free := LotFreeQty(Line, Entry."Lot No.");
                end else
                    Free := 0;
                if Free > 0 then begin
                    Take := MinValue(Free, Needed);
                    Clear(TempReservEntry);
                    TempReservEntry."Lot No." := Entry."Lot No.";
                    CreateReservEntry.CreateReservEntryFor(
                        Database::"Service Line", Line."Document Type".AsInteger(), Line."Document No.", '', 0,
                        Line."Line No.", Line."Qty. per Unit of Measure",
                        Round(Take / Line."Qty. per Unit of Measure", 0.00001), Take, TempReservEntry);
                    CreateReservEntry.CreateEntry(
                        Line."No.", Line."Variant Code", Line."Location Code", Line.Description, 0D,
                        Line."Posting Date", 0, Enum::"Reservation Status"::Surplus);
                    Needed -= Take;
                    Lots := JoinText(Lots, StrSubstNo('%1: %2', Entry."Lot No.", NumText(Take)));
                end;
            until (Entry.Next() = 0) or (Needed <= 0);
        if Needed > 0 then
            Error(LotStockErr, Line."No.", Line."Location Code", NumText(Line."Outstanding Qty. (Base)"), NumText(Line."Outstanding Qty. (Base)" - Needed));
        ServiceLog.Add(Line."Document No.", Line."Service Item Line No.", Enum::"DOPSWHS Service Log Type"::Part,
            StrSubstNo(LotLogTxt, Line."No.", Lots));
    end;

    local procedure FirstLocationWithLotStock(ItemNo: Code[20]; Qty: Decimal; Van: Code[10]; Default: Code[10]; OrderLocation: Code[10]): Code[10]
    var
        Item: Record Item;
        Tracking: Record "Item Tracking Code";
        Candidates: List of [Code[10]];
        Candidate: Code[10];
        First: Code[10];
    begin
        if Van <> '' then
            Candidates.Add(Van);
        if (Default <> '') and not Candidates.Contains(Default) then
            Candidates.Add(Default);
        if (OrderLocation <> '') and not Candidates.Contains(OrderLocation) then
            Candidates.Add(OrderLocation);
        if Candidates.Count() = 0 then
            exit('');
        First := Candidates.Get(1);
        if not Item.Get(ItemNo) or (Item."Item Tracking Code" = '') then
            exit(First);
        if not Tracking.Get(Item."Item Tracking Code") or not Tracking."Lot Specific Tracking" then
            exit(First);
        foreach Candidate in Candidates do
            if LocationLotStock(ItemNo, Candidate) >= Qty then
                exit(Candidate);
        exit(First);
    end;

    local procedure LocationLotStock(ItemNo: Code[20]; LocationCode: Code[10]): Decimal
    var
        Entry: Record "Item Ledger Entry";
        Reserved: Record "Reservation Entry";
    begin
        Entry.SetRange("Item No.", ItemNo);
        Entry.SetRange("Location Code", LocationCode);
        Entry.SetRange(Open, true);
        Entry.SetRange(Positive, true);
        Entry.SetFilter("Lot No.", '<>%1', '');
        Entry.CalcSums("Remaining Quantity");
        Reserved.SetRange("Item No.", ItemNo);
        Reserved.SetRange("Location Code", LocationCode);
        Reserved.SetFilter("Lot No.", '<>%1', '');
        Reserved.SetRange(Positive, false);
        Reserved.CalcSums("Quantity (Base)");
        exit(Entry."Remaining Quantity" + Reserved."Quantity (Base)");
    end;

    local procedure CheckLotStock(Line: Record "Service Line")
    var
        Item: Record Item;
        Tracking: Record "Item Tracking Code";
        Entry: Record "Item Ledger Entry";
        Free: Decimal;
        Lots: List of [Code[50]];
    begin
        if not Item.Get(Line."No.") or (Item."Item Tracking Code" = '') then
            exit;
        if not Tracking.Get(Item."Item Tracking Code") or not Tracking."Lot Specific Tracking" then
            exit;
        Entry.SetCurrentKey("Item No.", Open, "Variant Code", Positive, "Location Code");
        Entry.SetRange("Item No.", Line."No.");
        Entry.SetRange(Open, true);
        Entry.SetRange("Variant Code", Line."Variant Code");
        Entry.SetRange(Positive, true);
        Entry.SetRange("Location Code", Line."Location Code");
        Entry.SetFilter("Lot No.", '<>%1', '');
        if Entry.FindSet() then
            repeat
                if not Lots.Contains(Entry."Lot No.") then begin
                    Lots.Add(Entry."Lot No.");
                    Free += LotFreeQty(Line, Entry."Lot No.");
                end;
            until Entry.Next() = 0;
        if Free < Line."Quantity (Base)" then
            Error(PartStockErr, Line."No.", Line."Location Code", NumText(Free), Line."Unit of Measure Code");
    end;

    /// <summary>Lot stock at the line's location less what other documents already hold of it.</summary>
    local procedure LotFreeQty(Line: Record "Service Line"; LotNo: Code[50]): Decimal
    var
        Entry: Record "Item Ledger Entry";
        Reserved: Record "Reservation Entry";
    begin
        Entry.SetRange("Item No.", Line."No.");
        Entry.SetRange("Variant Code", Line."Variant Code");
        Entry.SetRange("Location Code", Line."Location Code");
        Entry.SetRange("Lot No.", LotNo);
        Entry.SetRange(Open, true);
        Entry.SetRange(Positive, true);
        Entry.CalcSums("Remaining Quantity");
        Reserved.SetRange("Item No.", Line."No.");
        Reserved.SetRange("Variant Code", Line."Variant Code");
        Reserved.SetRange("Location Code", Line."Location Code");
        Reserved.SetRange("Lot No.", LotNo);
        Reserved.SetRange(Positive, false);
        Reserved.CalcSums("Quantity (Base)");
        exit(Entry."Remaining Quantity" + Reserved."Quantity (Base)");
    end;

    local procedure MinValue(A: Decimal; B: Decimal): Decimal
    begin
        if A < B then
            exit(A);
        exit(B);
    end;

    procedure ElapsedHours(StartDate: Date; StartTime: Time; Rounding: Decimal): Decimal
    var
        Elapsed: Decimal;
    begin
        if StartDate = 0D then
            exit(0);
        Elapsed := (LocalNow() - CreateDateTime(StartDate, StartTime)) / 3600000;
        if Elapsed < 0 then
            exit(0);
        if Rounding > 0 then
            exit(Round(Elapsed, Rounding, '>'));
        exit(Elapsed);
    end;

    procedure TechnicianNames(OrderNo: Code[20]): Text
    var
        Allocation: Record "Service Order Allocation";
        Res: Record Resource;
        Seen: List of [Code[20]];
        Names: Text;
    begin
        // Finished allocations too: the office must still see who did a finished or posted job.
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Document No.", OrderNo);
        Allocation.SetFilter(Status, '%1|%2', Allocation.Status::Active, Allocation.Status::Finished);
        Allocation.SetFilter("Resource No.", '<>%1', '');
        if Allocation.FindSet() then
            repeat
                if not Seen.Contains(Allocation."Resource No.") then begin
                    Seen.Add(Allocation."Resource No.");
                    if Res.Get(Allocation."Resource No.") then begin
                        if Names <> '' then
                            Names += ', ';
                        Names += Res.Name;
                    end;
                end;
            until Allocation.Next() = 0;
        exit(Names);
    end;

    procedure AllocatedHours(OrderNo: Code[20]): Decimal
    var
        Allocation: Record "Service Order Allocation";
    begin
        FilterAllocations(Allocation, OrderNo, 0, '');
        Allocation.SetRange(Status, Allocation.Status::Active);
        Allocation.CalcSums("Allocated Hours");
        exit(Allocation."Allocated Hours");
    end;

    /// <summary>
    /// True while something is still to be posted: a typed line with unshipped quantity, or no
    /// typed line at all (the office has to look at such an order before it can be closed).
    /// </summary>
    procedure HasUnshippedLines(OrderNo: Code[20]): Boolean
    var
        ServiceLine: Record "Service Line";
    begin
        ServiceLine.SetRange("Document Type", ServiceLine."Document Type"::Order);
        ServiceLine.SetRange("Document No.", OrderNo);
        ServiceLine.SetFilter(Type, '<>%1', ServiceLine.Type::" ");
        if ServiceLine.IsEmpty() then
            exit(true);
        ServiceLine.SetFilter("Qty. to Ship", '<>0');
        if not ServiceLine.IsEmpty() then
            exit(true);
        ServiceLine.SetRange("Qty. to Ship");
        ServiceLine.SetLoadFields(Quantity, "Quantity Shipped");
        if ServiceLine.FindSet() then
            repeat
                if ServiceLine.Quantity > ServiceLine."Quantity Shipped" then
                    exit(true);
            until ServiceLine.Next() = 0;
        exit(false);
    end;

    procedure FirstServiceItemLineNo(OrderNo: Code[20]): Integer
    var
        ItemLine: Record "Service Item Line";
    begin
        ItemLine.SetRange("Document Type", ItemLine."Document Type"::Order);
        ItemLine.SetRange("Document No.", OrderNo);
        if ItemLine.FindFirst() then
            exit(ItemLine."Line No.");
        Error(NoItemErr, OrderNo);
    end;

    /// <summary>
    /// The terminal asks only "where" (fault area) and "what" (symptom); the fault code follows from
    /// them. Standard BC keeps a fault code per area + symptom pair, so a code defined for the area
    /// alone (blank symptom, like the default GENEL) is copied to the chosen symptom instead of
    /// failing the lookup ("GENEL, Fault Code listesinde tanımlı değil").
    /// </summary>
    local procedure ResolveFaultCode(ItemLine: Record "Service Item Line"; Fault: Code[10]): Code[10]
    var
        ServiceMgtSetup: Record "Service Mgt. Setup";
        FaultCode: Record "Fault Code";
        Generic: Record "Fault Code";
        FullLevel: Boolean;
    begin
        // Fault codes are keyed by area + symptom only at the full (IRIS) reporting level.
        FullLevel := ServiceMgtSetup.Get() and
            (ServiceMgtSetup."Fault Reporting Level" = ServiceMgtSetup."Fault Reporting Level"::"Fault+Symptom+Area (IRIS)");
        if Fault = '' then begin
            // A code the office already put on the line (and that survived the area/symptom validation) stays.
            if (ItemLine."Fault Code" <> '') or not FullLevel or (ItemLine."Fault Area Code" = '') then
                exit('');
            // Exactly one code defined for this area + symptom (e.g. Rulo + Ses = RULMAN): that is the fault.
            if ItemLine."Symptom Code" <> '' then begin
                FaultCode.SetRange("Fault Area Code", ItemLine."Fault Area Code");
                FaultCode.SetRange("Symptom Code", ItemLine."Symptom Code");
                if FaultCode.Count() = 1 then begin
                    FaultCode.FindFirst();
                    exit(FaultCode.Code);
                end;
                FaultCode.Reset();
            end;
            if not FaultCode.Get(ItemLine."Fault Area Code", ItemLine."Symptom Code", GeneralFaultTok) and
               not FaultCode.Get(ItemLine."Fault Area Code", '', GeneralFaultTok)
            then
                exit('');
            Fault := GeneralFaultTok;
        end;
        // An explicit code (older terminal) at another reporting level goes to the standard validation as it is.
        if not FullLevel then
            exit(Fault);
        if FaultCode.Get(ItemLine."Fault Area Code", ItemLine."Symptom Code", Fault) then
            exit(Fault);
        if (ItemLine."Symptom Code" <> '') and Generic.Get(ItemLine."Fault Area Code", '', Fault) then begin
            FaultCode.Init();
            FaultCode."Fault Area Code" := ItemLine."Fault Area Code";
            FaultCode."Symptom Code" := ItemLine."Symptom Code";
            FaultCode.Code := Fault;
            FaultCode.Description := Generic.Description;
            FaultCode.Insert(true);
            exit(Fault);
        end;
        Error(FaultCodeErr, Fault, ItemLine."Fault Area Code", ItemLine."Symptom Code");
    end;

    local procedure FinishText(ItemLine: Record "Service Item Line"): Text
    var
        FaultArea: Record "Fault Area";
        SymptomCode: Record "Symptom Code";
        ResolutionCode: Record "Resolution Code";
        Result: Text;
    begin
        if FaultArea.Get(ItemLine."Fault Area Code") then
            Result := JoinText(Result, StrSubstNo(FaultAreaLogTxt, DescriptionOrCode(FaultArea.Description, FaultArea.Code)));
        if SymptomCode.Get(ItemLine."Symptom Code") then
            Result := JoinText(Result, StrSubstNo(SymptomLogTxt, DescriptionOrCode(SymptomCode.Description, SymptomCode.Code)));
        if ResolutionCode.Get(ItemLine."Resolution Code") then
            Result := JoinText(Result, StrSubstNo(ResolutionLogTxt, DescriptionOrCode(ResolutionCode.Description, ResolutionCode.Code)));
        exit(Result);
    end;

    local procedure DescriptionOrCode(Description: Text; Code: Text): Text
    begin
        if Description <> '' then
            exit(Description);
        exit(Code);
    end;

    local procedure JoinText(First: Text; Second: Text): Text
    begin
        if First = '' then
            exit(Second);
        if Second = '' then
            exit(First);
        exit(First + ' · ' + Second);
    end;

    /// <summary>Log texts are read in Turkish whatever the session language (API sessions are en-US).</summary>
    local procedure NumText(Value: Decimal): Text
    begin
        exit(ConvertStr(Format(Value, 0, 9), '.', ','));
    end;

    local procedure ResourceText(ResourceNo: Code[20]): Text
    var
        Res: Record Resource;
    begin
        if Res.Get(ResourceNo) and (Res.Name <> '') then
            exit(Res.Name);
        exit(ResourceNo);
    end;

    /// <summary>
    /// BC online runs AL in UTC, while Time fields on service documents are shown
    /// without conversion. Technicians must see the clock time of their own zone.
    /// </summary>
    procedure LocalNow(): DateTime
    var
        TypeHelper: Codeunit "Type Helper";
    begin
        exit(TypeHelper.GetCurrentDateTimeInUserTimeZone());
    end;

    procedure LocalToday(): Date
    begin
        exit(DT2Date(LocalNow()));
    end;

    local procedure LocalTime(): Time
    begin
        exit(DT2Time(LocalNow()));
    end;

    local procedure GetWritableOrder(var Header: Record "Service Header"; OrderNo: Code[20])
    begin
        Header.Get(Header."Document Type"::Order, OrderNo);
        if Header.Status = Header.Status::Finished then
            Error(FinishedErr, OrderNo);
    end;

    local procedure GetItemLine(var ItemLine: Record "Service Item Line"; OrderNo: Code[20]; SILineNo: Integer)
    begin
        if SILineNo = 0 then
            SILineNo := FirstServiceItemLineNo(OrderNo);
        ItemLine.Get(ItemLine."Document Type"::Order, OrderNo, SILineNo);
    end;

    local procedure PrepareItem(var ItemLine: Record "Service Item Line"; OrderNo: Code[20]; SILineNo: Integer)
    var
        Header: Record "Service Header";
    begin
        GetWritableOrder(Header, OrderNo);
        GetItemLine(ItemLine, OrderNo, SILineNo);
        AssertCanWork(OrderNo);
        // Notes, attachments and posting do not use PrepareItem and stay allowed.
        if IsFinishedRepairStatus(ItemLine."Repair Status Code") then
            Error(ItemFinishedErr, ItemLine.Description);
    end;

    local procedure AssertAllItemsFinished(OrderNo: Code[20])
    var
        ItemLine: Record "Service Item Line";
    begin
        ItemLine.SetRange("Document Type", ItemLine."Document Type"::Order);
        ItemLine.SetRange("Document No.", OrderNo);
        if ItemLine.FindSet() then
            repeat
                if (ItemLine."Finishing Date" = 0D) and not IsFinishedRepairStatus(ItemLine."Repair Status Code") then
                    Error(ItemNotFinishedErr, DescriptionOrCode(ItemLine.Description, ItemLine."Service Item No."));
            until ItemLine.Next() = 0;
    end;

    local procedure IsFinishedRepairStatus(RepairCode: Code[10]): Boolean
    var
        Repair: Record "Repair Status";
    begin
        if RepairCode = '' then
            exit(false);
        if not Repair.Get(RepairCode) then
            exit(false);
        exit(Repair.Finished);
    end;

    local procedure AssertUnpostedLine(Line: Record "Service Line")
    begin
        if (Line."Quantity Shipped" <> 0) or (Line."Quantity Consumed" <> 0) or (Line."Quantity Invoiced" <> 0) then
            Error(PostedErr, Line."Line No.");
    end;

    local procedure FilterAllocations(var Allocation: Record "Service Order Allocation"; OrderNo: Code[20]; SILineNo: Integer; ResourceNo: Code[20])
    begin
        Allocation.Reset();
        Allocation.SetHideDialog(true);
        Allocation.SetRange("Document Type", Allocation."Document Type"::Order);
        Allocation.SetRange("Document No.", OrderNo);
        Allocation.SetRange(Posted, false);
        if SILineNo <> 0 then
            Allocation.SetRange("Service Item Line No.", SILineNo);
        if ResourceNo <> '' then
            Allocation.SetRange("Resource No.", ResourceNo);
    end;

    local procedure FindRepairStatus(Kind: Integer): Code[10]
    var
        Repair: Record "Repair Status";
    begin
        case Kind of
            0: Repair.SetRange(Initial, true);
            1: Repair.SetRange("In Process", true);
            2: Repair.SetRange(Finished, true);
        end;
        if not Repair.FindFirst() then
            Error(RepairStatusErr);
        exit(Repair.Code);
    end;

    local procedure CheckPositive(Value: Decimal)
    begin
        if Value <= 0 then
            Error(PositiveErr);
    end;

    local procedure NewLine(var Line: Record "Service Line"; OrderNo: Code[20])
    var
        NextNo: Integer;
    begin
        Line.LockTable();
        Line.SetRange("Document Type", Line."Document Type"::Order);
        Line.SetRange("Document No.", OrderNo);
        if Line.FindLast() then
            NextNo := Line."Line No.";
        Line.Init();
        Line."Document Type" := Line."Document Type"::Order;
        Line."Document No." := OrderNo;
        Line."Line No." := NextNo + 10000;
        Line.Insert(true);
    end;

    var
        ServiceLog: Codeunit "DOPSWHS Service Log";
        CustomerNotify: Codeunit "DOPSWHS Service Notification";
        ServiceSla: Codeunit "DOPSWHS Service SLA";
        SerialTrackedErr: Label '%1 seri numarası takipli; seri numarasını Business Central''de servis satırının ürün izleme satırlarına girin.', Comment = '%1 = Madde no';
        PartStockErr: Label '%1 için %2 konumunda yeterli stok yok (kullanılabilir %3 %4). Parçayı stoğu olan konumdan ekleyin.', Comment = '%1 = Madde, %2 = Konum, %3 = Miktar, %4 = Birim';
        LotStockErr: Label '%1 için %2 konumunda yeterli lotlu stok yok: gereken %3, lotlu stok %4.', Comment = '%1 = Madde, %2 = Konum, %3 = Gereken, %4 = Bulunan';
        LotLogTxt: Label 'Lot otomatik seçildi (%1): %2', Comment = '%1 = Madde, %2 = Lot ve miktar listesi';
        AssignmentOffErr: Label 'Teknisyen ataması kapalı. Servis Terminali Kurulumu''nda "Teknisyen Ataması Kullan" seçeneğini açın.';
        AssignedToOtherErr: Label 'Bu iş %1 için planlanmış. Atamayı servis yöneticisi değiştirebilir.', Comment = '%1 = Teknisyen adı';
        NotAssignedErr: Label '%1 servis siparişinde kaldırılacak bir atama yok.', Comment = '%1 = Servis siparişi numarası';
        NotAssignedToYouErr: Label '%1 servis siparişi size atanmamış. Başkasının atamasını servis yöneticisi kaldırabilir.', Comment = '%1 = Servis siparişi numarası';
        UnassignStartedErr: Label '%1 için işe başlanmış; atama kaldırılamaz.', Comment = '%1 = Teknisyen adı veya ekipman';
        UnassignedLogTxt: Label 'Atama kaldırıldı: %1', Comment = '%1 = Teknisyen adı';
        PreferredDateErr: Label 'Tercih edilen tarih geçmişte olamaz.';
        RequestTooLongErr: Label 'Talep metni en fazla 1000 karakter olabilir.';
        PreferredDateLogTxt: Label 'Tercih edilen tarih: %1', Comment = '%1 = Tarih';
        ContactLogTxt: Label 'İlgili: %1', Comment = '%1 = İlgili kişi';
        PhoneLogTxt: Label 'Tel: %1', Comment = '%1 = Telefon';
        PortalCommentTxt: Label 'Müşteri portalı talebi: %1', Comment = '%1 = Talep metni ve ayrıntılar';
        ServiceDisabledErr: Label 'Servis terminali bu şirkette etkin değil.';
        AlertTextRequiredErr: Label 'Uyarı metni boş olamaz.';
        AlertItemRequiredErr: Label 'Servis maddesi no veya seri no gönderin.';
        AlertSerialNotFoundErr: Label '%1 seri numaralı servis maddesi bulunamadı.', Comment = '%1 = Seri no';
        AlertSerialAmbiguousErr: Label '%1 seri numarası birden fazla servis maddesinde var; servis maddesi no gönderin.', Comment = '%1 = Seri no';
        AlertLogTxt: Label 'Uyarı %1: %2', Comment = '%1 = Uyarı kimliği, %2 = Uyarı metni';
        LocationErr: Label 'Geçersiz konum.';
        LocationKindErr: Label 'Geçersiz konum türü: %1.', Comment = '%1 = Tür';
        LocationStartTxt: Label 'Başlangıç konumu';
        LocationFinishTxt: Label 'Bitiş konumu';
        LocationLogTxt: Label '%1: %2, %3 (±%4 m)', Comment = '%1 = Başlangıç/Bitiş, %2 = Enlem, %3 = Boylam, %4 = Doğruluk';
        GeneralFaultTok: Label 'GENEL', Locked = true;
        FaultCodeErr: Label '%1 arıza kodu, %2 arıza alanı ve %3 belirtisi için tanımlı değil. BC''de Arıza Kodları sayfasından tanımlayın veya başka bir seçim yapın.', Comment = '%1 = Arıza kodu, %2 = Arıza alanı kodu, %3 = Belirti kodu';
        AssignedLogTxt: Label '%1 · %2 · %3 saat', Comment = '%1 = Teknisyen adı, %2 = Tarih, %3 = Planlanan saat';
        HoursLogTxt: Label '%1 saat', Comment = '%1 = İşçilik saati';
        PartLogTxt: Label '%1 %2 · %3 %4', Comment = '%1 = No, %2 = Açıklama, %3 = Miktar, %4 = Birim';
        FaultAreaLogTxt: Label 'Arıza yeri: %1', Comment = '%1 = Arıza alanı';
        SymptomLogTxt: Label 'Sorun: %1', Comment = '%1 = Belirti';
        ResolutionLogTxt: Label 'Yapılan: %1', Comment = '%1 = Çözüm';
        SignatureLogTxt: Label 'Müşteri imzası alındı';
        PhotoLogTxt: Label 'Fotoğraf: %1', Comment = '%1 = Dosya adı';
        PostedLogTxt: Label 'Servis sevkiyatı %1', Comment = '%1 = Sevkiyat no';
        ResourceRequiredErr: Label 'Teknisyen kaynağı boş olamaz.';
        AllocationDateErr: Label 'Tahsis tarihi boş olamaz.';
        NoTechnicianErr: Label 'Bu kullanıcı servis teknisyeni olarak tanımlı değil (Servis Teknisyenleri sayfası).';
        DispatcherErr: Label 'Bu işlem için servis yöneticisi yetkisi gereklidir.';
        FinishedErr: Label '%1 servis siparişi tamamlandı; değişiklik yapılamaz.', Comment = '%1 = Servis siparişi numarası';
        PostedErr: Label '%1 satırı kaydedilmiş; değişiklik yapılamaz.', Comment = '%1 = Servis satırı numarası';
        PositiveErr: Label 'Miktar veya saat sıfırdan büyük olmalıdır.';
        ResolutionRequiredErr: Label 'İşi bitirmek için ne yapıldığını seçin veya açıklama yazın.';
        ItemNotFinishedErr: Label '%1 ekipmanı henüz bitirilmedi. Servisi kaydetmeden önce bütün ekipmanlarda İşi Bitir''i tamamlayın.', Comment = '%1 = Servis maddesi';
        NothingToPostErr: Label '%1 servis siparişinde kaydedilecek parça veya işçilik yok. İşi Bitir''de işçilik süresi girin.', Comment = '%1 = Servis siparişi numarası';
        NoItemErr: Label '%1 siparişinde servis kalemi satırı bulunamadı.', Comment = '%1 = Servis siparişi numarası';
        RepairStatusErr: Label 'Gerekli onarım durumu tanımlı değil. Varsayılan servis kodlarını oluşturun.';
        CommentTypeErr: Label 'Geçersiz yorum türü: %1.', Comment = '%1 = Yorum türü';
        PostingErr: Label 'Terminalden servis kaydına izin verilmiyor.';
        SignatureErr: Label 'Servis kaydından önce müşteri imzası eklenmelidir.';
        HoldStatusErr: Label '%1 bir bekletme durumu değil. Müşteri bekleniyor veya parça sipariş edildi durumlarından birini seçin.', Comment = '%1 = Onarım durumu kodu';
        ItemFinishedErr: Label '%1 için iş bitirildi; yeni işlem yapılamaz. Not, fotoğraf ve imza eklenebilir.', Comment = '%1 = Servis kalemi açıklaması';
        EmptyAttachmentErr: Label 'Ek dosyası boş.';
        CustomerRequiredErr: Label 'Müşteri seçin.';
        DescriptionRequiredErr: Label 'Arıza açıklaması girin.';
        ChecklistLogTxt: Label '%1: %2', Comment = '%1 = Kontrol sorusu, %2 = Cevap';
        ChecklistRequiredErr: Label 'Kontrol listesindeki "%1" sorusunu cevaplayın.', Comment = '%1 = Kontrol sorusu';
        ChecklistYesNoErr: Label '"%1" sorusu için Evet veya Hayır seçin.', Comment = '%1 = Kontrol sorusu';
        ChecklistNumberErr: Label '"%1" sorusu için sayı girin.', Comment = '%1 = Kontrol sorusu';
        ChecklistFormatErr: Label 'Kontrol listesi cevapları okunamadı.';
        YesTxt: Label 'Evet';
        NoTxt: Label 'Hayır';
        ServiceItemCustomerErr: Label '%1 servis maddesi %2 müşterisine ait değil.', Comment = '%1 = Servis maddesi no, %2 = Müşteri no';
}
