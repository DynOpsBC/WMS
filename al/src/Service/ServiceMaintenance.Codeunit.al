/// <summary>
/// Periodic maintenance: creates the service orders that are due on the service contracts, with
/// the standard "Create Contract Service Orders" job of Business Central. The orders are ordinary
/// service orders, so they appear on the board and on every terminal like any other job.
/// Run it from Service Terminal Setup, or daily through the job queue (this codeunit).
/// </summary>
codeunit 72108 "DOPSWHS Service Maintenance"
{
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "Service Mgt. Setup" = R,
        tabledata "Service Header" = RM,
        tabledata "Service Item Line" = R,
        tabledata "Job Queue Entry" = RIM;

    trigger OnRun()
    begin
        CreateDueOrders();
    end;

    /// <summary>
    /// Creates the orders for every contract line whose next planned service date is today or
    /// earlier (within the period the Service Management Setup allows), or up to the lead days of
    /// the setup ahead. Returns the number of service orders created.
    /// </summary>
    procedure CreateDueOrders(): Integer
    var
        Setup: Record "DOPSWHS Service Setup";
        ServiceMgtSetup: Record "Service Mgt. Setup";
        Header: Record "Service Header";
        ContractOrders: Report "Create Contract Service Orders";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        StartDate: Date;
        EndDate: Date;
        Before: Integer;
        MaxDays: Integer;
    begin
        if not ServiceLog.IsServiceEnabled() then
            Error(DisabledErr);
        Setup.Get('');
        ServiceMgtSetup.Get();
        MaxDays := ServiceMgtSetup."Contract Serv. Ord.  Max. Days";
        if MaxDays <= 0 then
            Error(MaxDaysErr);
        EndDate := Mgt.LocalToday() + Setup."Maintenance Lead Days";
        // As far back as the standard job allows, so a visit missed on an earlier day is still created.
        StartDate := EndDate - MaxDays + 1;

        Header.SetRange("Document Type", Header."Document Type"::Order);
        Header.SetFilter("Contract No.", '<>%1', '');
        Before := Header.Count();

        ContractOrders.InitializeRequest(StartDate, EndDate, 0);
        ContractOrders.SetHideDialog(true);
        ContractOrders.UseRequestPage(false);
        ContractOrders.RunModal();

        DescribeNewOrders();
        exit(Header.Count() - Before);
    end;

    /// <summary>
    /// The standard job leaves the order description blank; the board and the terminal list show
    /// the description, so a contract order gets "Periyodik bakım" with its equipment, and its
    /// first entry in the service log.
    /// </summary>
    local procedure DescribeNewOrders()
    var
        Header: Record "Service Header";
        ItemLine: Record "Service Item Line";
        NewDescription: Text;
    begin
        Header.SetRange("Document Type", Header."Document Type"::Order);
        Header.SetFilter("Contract No.", '<>%1', '');
        Header.SetFilter(Status, '<>%1', Header.Status::Finished);
        if Header.FindSet(true) then
            repeat
                if not ServiceLog.HasEntry(Header."No.", Enum::"DOPSWHS Service Log Type"::Created) then begin
                    NewDescription := Header.Description;
                    if NewDescription = '' then begin
                        NewDescription := StrSubstNo(MaintenanceTxt, Header."Contract No.");
                        ItemLine.SetRange("Document Type", Header."Document Type");
                        ItemLine.SetRange("Document No.", Header."No.");
                        if ItemLine.FindFirst() and (ItemLine.Description <> '') then
                            NewDescription += ' · ' + ItemLine.Description;
                        // Logged once below as "Service Opened", not also as a changed description.
                        ServiceLog.Suppress(true);
                        Header.Validate(Description, CopyStr(NewDescription, 1, MaxStrLen(Header.Description)));
                        ServiceLog.Suppress(false);
                        Header.Modify(true);
                    end;
                    ServiceLog.Add(Header."No.", 0, Enum::"DOPSWHS Service Log Type"::Created, NewDescription);
                end;
            until Header.Next() = 0;
    end;

    /// <summary>Daily job queue entry for this codeunit (06:00). Does nothing when it already exists.</summary>
    procedure ScheduleDaily()
    var
        JobQueueEntry: Record "Job Queue Entry";
    begin
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"DOPSWHS Service Maintenance");
        if not JobQueueEntry.IsEmpty() then begin
            Message(AlreadyScheduledMsg);
            exit;
        end;
        JobQueueEntry.Init();
        JobQueueEntry."Object Type to Run" := JobQueueEntry."Object Type to Run"::Codeunit;
        JobQueueEntry."Object ID to Run" := Codeunit::"DOPSWHS Service Maintenance";
        JobQueueEntry.Description := CopyStr(JobDescriptionTxt, 1, MaxStrLen(JobQueueEntry.Description));
        JobQueueEntry."Recurring Job" := true;
        JobQueueEntry."Run on Mondays" := true;
        JobQueueEntry."Run on Tuesdays" := true;
        JobQueueEntry."Run on Wednesdays" := true;
        JobQueueEntry."Run on Thursdays" := true;
        JobQueueEntry."Run on Fridays" := true;
        JobQueueEntry."Run on Saturdays" := true;
        JobQueueEntry."Run on Sundays" := true;
        JobQueueEntry."Starting Time" := 060000T;
        JobQueueEntry."No. of Minutes between Runs" := 1440;
        JobQueueEntry."Maximum No. of Attempts to Run" := 3;
        Codeunit.Run(Codeunit::"Job Queue - Enqueue", JobQueueEntry);
        Message(ScheduledMsg);
    end;

    var
        ServiceLog: Codeunit "DOPSWHS Service Log";
        DisabledErr: Label 'Servis terminali bu şirkette etkin değil.';
        MaxDaysErr: Label 'Servis Yönetimi Kurulumu''nda "Sözleşme Servis Siparişi Maks. Gün" alanını doldurun (ör. 31).';
        MaintenanceTxt: Label 'Periyodik bakım · %1', Comment = '%1 = Sözleşme no';
        JobDescriptionTxt: Label 'Servis: periyodik bakım siparişlerini oluştur';
        ScheduledMsg: Label 'Periyodik bakım siparişleri her gün 06:00''da kendiliğinden oluşturulacak.';
        AlreadyScheduledMsg: Label 'Günlük periyodik bakım işi zaten tanımlı (İş Kuyruğu Girişleri).';
}
