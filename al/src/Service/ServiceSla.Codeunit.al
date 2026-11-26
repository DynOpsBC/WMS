/// <summary>
/// Response target (SLA) of the service orders. The target is the standard Response Date and
/// Response Time of the service order: a service contract, the service item or the service item
/// group fills it as in standard Business Central; for an order opened on the terminal, by a
/// device alert or on the customer portal without such a response time, the hours per priority of
/// Service Terminal Setup apply.
/// Run by the job queue this codeunit is the "SLA watch": every open order whose target is missed
/// gets one "SLA Breached" entry in the service log, and the office is e-mailed when an address
/// is set up.
/// </summary>
codeunit 72110 "DOPSWHS Service SLA"
{
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "DOPSWHS Service Log Entry" = R,
        tabledata "Service Header" = R,
        tabledata "Service Item Line" = RM,
        tabledata "Job Queue Entry" = RIM;

    trigger OnRun()
    begin
        CheckBreaches();
    end;

    procedure IsOn(): Boolean
    begin
        LoadSetup();
        exit(Setup.Enabled and Setup."Use SLA");
    end;

    /// <summary>
    /// State: '' (SLA off, or the order has no target), 'OnTime', 'AtRisk' or 'Breached'.
    /// DueAt is the target as a point in time; RemainingMinutes is negative once the target is missed.
    /// The clock stops when the technician starts the job: an order answered in time stays OnTime
    /// (Responded = true, RemainingMinutes = how early or late the start was).
    /// </summary>
    procedure GetState(Header: Record "Service Header"; var State: Text; var DueAt: DateTime; var RemainingMinutes: Integer; var Responded: Boolean)
    var
        DueLocal: DateTime;
        NowLocal: DateTime;
        RespondedLocal: DateTime;
        RemainingMin: Decimal;
        OffsetMs: BigInteger;
    begin
        State := '';
        DueAt := 0DT;
        RemainingMinutes := 0;
        Responded := false;
        if not IsOn() then
            exit;
        if not TargetOf(Header, DueLocal) then
            exit;
        NowLocal := Mgt.LocalNow();
        RespondedLocal := RespondedAt(Header, NowLocal);
        Responded := RespondedLocal <> 0DT;
        if Responded then
            RemainingMin := (DueLocal - RespondedLocal) / 60000
        else
            RemainingMin := (DueLocal - NowLocal) / 60000;
        RemainingMinutes := Round(RemainingMin, 1, '<');
        // Dates and times on service documents are the clock of the user's time zone.
        OffsetMs := Round((NowLocal - CurrentDateTime()) / 60000, 1) * 60000;
        DueAt := DueLocal - OffsetMs;
        if RemainingMin < 0 then
            State := 'Breached'
        else
            if not Responded and (RemainingMin <= Setup."SLA Warning (Hours)" * 60) then
                State := 'AtRisk'
            else
                State := 'OnTime';
    end;

    /// <summary>Local (user time zone) target of the order as text, for the board: yyyy-MM-ddTHH:mm.</summary>
    procedure DueLocalText(Header: Record "Service Header"): Text
    var
        DueLocal: DateTime;
    begin
        if not TargetOf(Header, DueLocal) then
            exit('');
        exit(Format(DueLocal, 0, '<Year4>-<Month,2>-<Day,2>T<Hours24,2>:<Minutes,2>'));
    end;

    /// <summary>
    /// The response target of the order in the user's clock. Standard Business Central stamps the
    /// order time as "response time" when no response time is defined anywhere; that is not a target.
    /// </summary>
    local procedure TargetOf(Header: Record "Service Header"; var DueLocal: DateTime): Boolean
    begin
        DueLocal := 0DT;
        if Header."Response Date" = 0D then
            exit(false);
        if Header."Response Time" = 0T then
            DueLocal := CreateDateTime(Header."Response Date", 235959T)
        else
            DueLocal := CreateDateTime(Header."Response Date", Header."Response Time");
        if Header."Order Date" <> 0D then
            if DueLocal <= CreateDateTime(Header."Order Date", Header."Order Time") then
                exit(false);
        exit(true);
    end;

    /// <summary>When the first technician started (earliest service item); a job finished without a start counts from its finish.</summary>
    local procedure RespondedAt(Header: Record "Service Header"; NowLocal: DateTime): DateTime
    var
        ItemLine: Record "Service Item Line";
        Started: DateTime;
        Candidate: DateTime;
    begin
        ItemLine.SetLoadFields("Starting Date", "Starting Time", "Finishing Date", "Finishing Time");
        ItemLine.SetRange("Document Type", Header."Document Type");
        ItemLine.SetRange("Document No.", Header."No.");
        ItemLine.SetFilter("Starting Date", '<>%1', 0D);
        if ItemLine.FindSet() then
            repeat
                Candidate := CreateDateTime(ItemLine."Starting Date", ItemLine."Starting Time");
                if (Started = 0DT) or (Candidate < Started) then
                    Started := Candidate;
            until ItemLine.Next() = 0;
        if Started <> 0DT then
            exit(Started);
        if Header.Status <> Header.Status::Finished then
            exit(0DT);
        ItemLine.SetRange("Starting Date");
        ItemLine.SetFilter("Finishing Date", '<>%1', 0D);
        if ItemLine.FindSet() then
            repeat
                Candidate := CreateDateTime(ItemLine."Finishing Date", ItemLine."Finishing Time");
                if (Started = 0DT) or (Candidate < Started) then
                    Started := Candidate;
            until ItemLine.Next() = 0;
        if Started <> 0DT then
            exit(Started);
        exit(NowLocal);
    end;

    /// <summary>
    /// Called for a service item line just created by the terminal, an alert or the portal: when
    /// nothing in standard Business Central gave it a response time, the hours of its priority are
    /// applied. Standard code then works out the response date and time (service hours included).
    /// </summary>
    procedure ApplyDefaultResponse(var ItemLine: Record "Service Item Line")
    var
        Hours: Decimal;
    begin
        if not IsOn() then
            exit;
        if ItemLine."Response Time (Hours)" <> 0 then
            exit;
        case ItemLine.Priority of
            ItemLine.Priority::High:
                Hours := Setup."SLA Response Hours (High)";
            ItemLine.Priority::Medium:
                Hours := Setup."SLA Response Hours (Medium)";
            else
                Hours := Setup."SLA Response Hours (Low)";
        end;
        if Hours <= 0 then
            exit;
        ItemLine.Validate("Response Time (Hours)", Hours);
        ItemLine.Modify(true);
    end;

    /// <summary>
    /// SLA watch: writes "SLA Breached" once for every open order whose target is missed and tells
    /// the office by e-mail. Returns the number of orders newly found late.
    /// </summary>
    procedure CheckBreaches(): Integer
    var
        Header: Record "Service Header";
        Lines: TextBuilder;
        State: Text;
        DueAt: DateTime;
        RemainingMinutes: Integer;
        Responded: Boolean;
        Found: Integer;
        Locked: Boolean;
        LogText: Text;
    begin
        Clear(Setup);
        SetupLoaded := false;
        if not IsOn() then
            exit(0);
        Header.SetRange("Document Type", Header."Document Type"::Order);
        Header.SetFilter(Status, '<>%1', Header.Status::Finished);
        Header.SetFilter("Response Date", '<>%1&<=%2', 0D, Mgt.LocalToday());
        if Header.FindSet() then
            repeat
                GetState(Header, State, DueAt, RemainingMinutes, Responded);
                if State = 'Breached' then begin
                    // Runs wait for each other here, so an order is never logged twice.
                    if not Locked then begin
                        ServiceLog.LockAndFindAlert('');
                        Locked := true;
                    end;
                    if not ServiceLog.HasEntry(Header."No.", Enum::"DOPSWHS Service Log Type"::"SLA Breached") then begin
                        LogText := StrSubstNo(BreachLogTxt, DueText(Header), DelayText(-RemainingMinutes));
                        ServiceLog.Add(Header."No.", 0, Enum::"DOPSWHS Service Log Type"::"SLA Breached", LogText);
                        // A user who cannot write the log is skipped; such a run must not mail on every pass.
                        if ServiceLog.HasEntry(Header."No.", Enum::"DOPSWHS Service Log Type"::"SLA Breached") then begin
                            Found += 1;
                            if Lines.Length() < 1800 then
                                Lines.AppendLine(StrSubstNo(MailLineTxt, Header."No.", Header.Name, Header.Description, LogText));
                        end;
                    end;
                end;
            until Header.Next() = 0;
        if Found > 0 then
            OfficeNotify.NotifySlaBreach(Lines.ToText());
        exit(Found);
    end;

    /// <summary>Job queue entry for the SLA watch, every 15 minutes. Does nothing when it already exists.</summary>
    procedure Schedule()
    var
        JobQueueEntry: Record "Job Queue Entry";
    begin
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"DOPSWHS Service SLA");
        if not JobQueueEntry.IsEmpty() then begin
            Message(AlreadyScheduledMsg);
            exit;
        end;
        JobQueueEntry.Init();
        JobQueueEntry."Object Type to Run" := JobQueueEntry."Object Type to Run"::Codeunit;
        JobQueueEntry."Object ID to Run" := Codeunit::"DOPSWHS Service SLA";
        JobQueueEntry.Description := CopyStr(JobDescriptionTxt, 1, MaxStrLen(JobQueueEntry.Description));
        JobQueueEntry."Recurring Job" := true;
        JobQueueEntry."Run on Mondays" := true;
        JobQueueEntry."Run on Tuesdays" := true;
        JobQueueEntry."Run on Wednesdays" := true;
        JobQueueEntry."Run on Thursdays" := true;
        JobQueueEntry."Run on Fridays" := true;
        JobQueueEntry."Run on Saturdays" := true;
        JobQueueEntry."Run on Sundays" := true;
        JobQueueEntry."No. of Minutes between Runs" := 15;
        JobQueueEntry."Maximum No. of Attempts to Run" := 3;
        Codeunit.Run(Codeunit::"Job Queue - Enqueue", JobQueueEntry);
        Message(ScheduledMsg);
    end;

    local procedure DueText(Header: Record "Service Header"): Text
    begin
        if Header."Response Time" = 0T then
            exit(Format(Header."Response Date", 0, '<Day,2>.<Month,2>.<Year4>'));
        exit(Format(Header."Response Date", 0, '<Day,2>.<Month,2>.<Year4>') + ' ' + Format(Header."Response Time", 0, '<Hours24,2>:<Minutes,2>'));
    end;

    local procedure DelayText(Minutes: Integer): Text
    begin
        if Minutes < 60 then
            exit(StrSubstNo(MinutesTxt, Minutes));
        if Minutes < 2880 then
            exit(StrSubstNo(HoursTxt, Minutes div 60, Minutes mod 60));
        exit(StrSubstNo(DaysTxt, Minutes div 1440, (Minutes mod 1440) div 60));
    end;

    local procedure LoadSetup()
    begin
        if SetupLoaded then
            exit;
        if not Setup.Get('') then
            Clear(Setup);
        SetupLoaded := true;
    end;

    var
        Setup: Record "DOPSWHS Service Setup";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        ServiceLog: Codeunit "DOPSWHS Service Log";
        OfficeNotify: Codeunit "DOPSWHS Service Notification";
        SetupLoaded: Boolean;
        BreachLogTxt: Label 'Hedef yanıt %1 · %2 gecikme', Comment = '%1 = Hedef tarih ve saat, %2 = Gecikme süresi';
        MailLineTxt: Label '%1 · %2 · %3 · %4', Comment = '%1 = Servis siparişi no, %2 = Müşteri, %3 = Açıklama, %4 = Hedef ve gecikme';
        MinutesTxt: Label '%1 dk', Comment = '%1 = Dakika';
        HoursTxt: Label '%1 sa %2 dk', Comment = '%1 = Saat, %2 = Dakika';
        DaysTxt: Label '%1 gün %2 sa', Comment = '%1 = Gün, %2 = Saat';
        JobDescriptionTxt: Label 'Servis: SLA (hedef yanıt süresi) takibi';
        ScheduledMsg: Label 'SLA takibi her 15 dakikada bir kendiliğinden çalışacak (İş Kuyruğu Girişleri).';
        AlreadyScheduledMsg: Label 'SLA takip işi zaten tanımlı (İş Kuyruğu Girişleri).';
}
