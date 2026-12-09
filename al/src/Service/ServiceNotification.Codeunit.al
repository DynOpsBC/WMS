/// <summary>
/// Customer e-mails of the service module: "work started" and "service posted" (with the summary
/// of the job). Internal notes, positions and other office-only log entries are never included.
/// A notification can never block or undo service work: it runs in its own transaction after the
/// work is committed, and a failure is only written to the service log.
/// In a sandbox the customer is never e-mailed; only the copy address of the setup receives it.
/// </summary>
codeunit 72107 "DOPSWHS Service Notification"
{
    // The request (order and kind) is passed in a temporary log entry.
    TableNo = "DOPSWHS Service Log Entry";
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "DOPSWHS Service Log Entry" = R,
        tabledata "Service Header" = R,
        tabledata "Service Item Line" = R,
        tabledata "Service Line" = R,
        tabledata "Service Comment Line" = R,
        tabledata "Fault Area" = R,
        tabledata "Symptom Code" = R,
        tabledata "Resolution Code" = R;

    trigger OnRun()
    begin
        if Rec."Entry Type" = Rec."Entry Type"::"SLA Breached" then
            SendSlaMail(Rec."Entry Text")
        else
            Send(Rec."Service Order No.", Rec."Entry Type", false);
    end;

    /// <summary>
    /// Tells the office (setup "SLA Alert E-Mail") which orders missed their response target.
    /// Lines: one order per line. Like the customer notifications it runs in its own transaction
    /// after the service log is committed: without an address or an e-mail account nothing is
    /// sent, and a failed e-mail never fails the SLA watch.
    /// </summary>
    procedure NotifySlaBreach(Lines: Text): Boolean
    var
        Setup: Record "DOPSWHS Service Setup";
        TempRequest: Record "DOPSWHS Service Log Entry" temporary;
        EmailAccount: Codeunit "Email Account";
    begin
        if not Setup.ReadPermission() then
            exit(false);
        if not Setup.Get('') then
            exit(false);
        if Setup."SLA Alert E-Mail".Trim() = '' then
            exit(false);
        if not EmailAccount.IsAnyAccountRegistered() then
            exit(false);
        TempRequest."Entry Type" := TempRequest."Entry Type"::"SLA Breached";
        TempRequest."Entry Text" := CopyStr(Lines, 1, MaxStrLen(TempRequest."Entry Text"));
        Commit();
        ClearLastError();
        exit(Codeunit.Run(Codeunit::"DOPSWHS Service Notification", TempRequest));
    end;

    local procedure SendSlaMail(Lines: Text)
    var
        Setup: Record "DOPSWHS Service Setup";
        EmailMessage: Codeunit "Email Message";
        Email: Codeunit Email;
        ToList: List of [Text];
        Html: TextBuilder;
        Line: Text;
        NewLine: Text[1];
    begin
        Setup.Get('');
        SplitAddresses(Setup."SLA Alert E-Mail", ToList);
        if ToList.Count() = 0 then
            exit;
        NewLine[1] := 10;
        Html.Append('<div style="font-family:Segoe UI,Arial,sans-serif;font-size:14px;color:#1d2433;max-width:640px">');
        Html.Append('<p>' + Esc(SlaBodyTxt) + '</p><ul style="margin:4px 0;padding-left:20px">');
        foreach Line in Lines.Split(NewLine) do
            if Line.Trim() <> '' then
                Html.Append('<li>' + Esc(Line.Trim()) + '</li>');
        Html.Append('</ul><p style="color:#5b6476;font-size:12px;margin-top:18px">' + Esc(StrSubstNo(FooterTxt, CompanyProperty.DisplayName())) + '</p></div>');
        EmailMessage.Create(ToList, StrSubstNo(SlaSubjectTxt, CompanyProperty.DisplayName()), Html.ToText(), true);
        Email.Enqueue(EmailMessage, Enum::"Email Scenario"::Default);
    end;

    /// <summary>Called by the terminal procedures after the step is done. Kind: Started or Posted.</summary>
    procedure Notify(OrderNo: Code[20]; Kind: Enum "DOPSWHS Service Log Type")
    var
        TempRequest: Record "DOPSWHS Service Log Entry" temporary;
    begin
        if not IsSwitchedOn(Kind) then
            exit;
        TempRequest."Service Order No." := OrderNo;
        TempRequest."Entry Type" := Kind;
        // The work itself is kept whatever happens to the e-mail.
        Commit();
        ClearLastError();
        if not Codeunit.Run(Codeunit::"DOPSWHS Service Notification", TempRequest) then
            ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Notification, StrSubstNo(FailedTxt, GetLastErrorText()));
    end;

    /// <summary>"Send Summary to Customer" on the service order: sends the summary now, whatever the setup switches say.</summary>
    procedure SendSummaryNow(OrderNo: Code[20])
    var
        Header: Record "Service Header";
        ToList: List of [Text];
        BccList: List of [Text];
        Reason: Text;
    begin
        Header.Get(Header."Document Type"::Order, OrderNo);
        // The summary tells the customer the service is completed.
        if Header.Status <> Header.Status::Finished then
            Error(NotFinishedErr, OrderNo);
        if not ResolveRecipients(Header, ToList, BccList, Reason) then
            Error(Reason);
        if not Confirm(SendConfirmQst, true, JoinList(ToList)) then
            exit;
        Send(OrderNo, Enum::"DOPSWHS Service Log Type"::Posted, true);
        Message(SentMsg, JoinList(ToList));
    end;

    /// <summary>What would be sent now, as JSON: recipients, subject, HTML body and, when nothing would be sent, why.</summary>
    procedure PreviewJson(OrderNo: Code[20]; KindText: Text): Text
    var
        Header: Record "Service Header";
        Kind: Enum "DOPSWHS Service Log Type";
        ToList: List of [Text];
        BccList: List of [Text];
        Reason: Text;
        Root: JsonObject;
        Result: Text;
        WouldSend: Boolean;
    begin
        Kind := KindOf(KindText);
        Header.Get(Header."Document Type"::Order, OrderNo);
        WouldSend := ResolveRecipients(Header, ToList, BccList, Reason);
        if WouldSend and not IsSwitchedOn(Kind) then begin
            WouldSend := false;
            Reason := SwitchedOffTxt;
        end;
        Root.Add('kind', KindText);
        Root.Add('wouldSend', WouldSend);
        Root.Add('reason', Reason);
        Root.Add('to', JoinList(ToList));
        Root.Add('bcc', JoinList(BccList));
        Root.Add('subject', SubjectOf(Header, Kind));
        Root.Add('html', BuildHtml(Header, Kind));
        Root.WriteTo(Result);
        exit(Result);
    end;

    local procedure Send(OrderNo: Code[20]; Kind: Enum "DOPSWHS Service Log Type"; Manual: Boolean)
    var
        Header: Record "Service Header";
        EmailMessage: Codeunit "Email Message";
        Email: Codeunit Email;
        ToList: List of [Text];
        CcList: List of [Text];
        BccList: List of [Text];
        Reason: Text;
    begin
        Header.Get(Header."Document Type"::Order, OrderNo);
        if not ResolveRecipients(Header, ToList, BccList, Reason) then begin
            if Manual then
                Error(Reason);
            ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Notification, StrSubstNo(SkippedTxt, Reason));
            exit;
        end;
        EmailMessage.Create(ToList, SubjectOf(Header, Kind), BuildHtml(Header, Kind), true, CcList, BccList);
        Email.Enqueue(EmailMessage, Enum::"Email Scenario"::Default);
        ServiceLog.Add(OrderNo, 0, Enum::"DOPSWHS Service Log Type"::Notification, StrSubstNo(SentLogTxt, KindLabel(Kind), JoinList(ToList)));
    end;

    local procedure IsSwitchedOn(Kind: Enum "DOPSWHS Service Log Type"): Boolean
    var
        Setup: Record "DOPSWHS Service Setup";
    begin
        if not Setup.ReadPermission() then
            exit(false);
        if not Setup.Get('') then
            exit(false);
        if not Setup.Enabled then
            exit(false);
        case Kind of
            Kind::Started:
                exit(Setup."Notify Customer on Start");
            Kind::Posted:
                exit(Setup."Notify Customer on Post");
        end;
        exit(false);
    end;

    /// <summary>
    /// Production: the e-mail address(es) of the service order, with the copy address in BCC.
    /// Sandbox: the copy address only, so test data never reaches a real customer.
    /// </summary>
    local procedure ResolveRecipients(Header: Record "Service Header"; var ToList: List of [Text]; var BccList: List of [Text]; var Reason: Text): Boolean
    var
        Setup: Record "DOPSWHS Service Setup";
        EmailAccount: Codeunit "Email Account";
        Environment: Codeunit "Environment Information";
        CopyAddress: Text;
    begin
        Clear(ToList);
        Clear(BccList);
        Reason := '';
        if Setup.Get('') then
            CopyAddress := Setup."Notification Copy E-Mail".Trim();
        if Environment.IsSandbox() then begin
            SplitAddresses(CopyAddress, ToList);
            if ToList.Count() = 0 then begin
                Reason := SandboxNoCopyTxt;
                exit(false);
            end;
        end else begin
            SplitAddresses(Header."E-Mail", ToList);
            if ToList.Count() = 0 then begin
                Reason := StrSubstNo(NoCustomerMailTxt, Header."No.");
                exit(false);
            end;
            SplitAddresses(CopyAddress, BccList);
        end;
        if not EmailAccount.IsAnyAccountRegistered() then begin
            Reason := NoAccountTxt;
            exit(false);
        end;
        exit(true);
    end;

    local procedure SplitAddresses(Addresses: Text; var Result: List of [Text])
    var
        Part: Text;
    begin
        foreach Part in Addresses.Split(';', ',') do begin
            Part := Part.Trim();
            if (Part <> '') and Part.Contains('@') and not Result.Contains(Part) then
                Result.Add(Part);
        end;
    end;

    local procedure KindOf(KindText: Text): Enum "DOPSWHS Service Log Type"
    begin
        case LowerCase(KindText) of
            'started':
                exit(Enum::"DOPSWHS Service Log Type"::Started);
            'posted':
                exit(Enum::"DOPSWHS Service Log Type"::Posted);
        end;
        Error(KindErr, KindText);
    end;

    local procedure KindLabel(Kind: Enum "DOPSWHS Service Log Type"): Text
    begin
        if Kind = Kind::Started then
            exit(StartedSubjectTxt);
        exit(PostedSubjectTxt);
    end;

    local procedure SubjectOf(Header: Record "Service Header"; Kind: Enum "DOPSWHS Service Log Type"): Text
    begin
        exit(StrSubstNo(SubjectTxt, KindLabel(Kind), Header."No.", CompanyProperty.DisplayName()));
    end;

    local procedure BuildHtml(Header: Record "Service Header"; Kind: Enum "DOPSWHS Service Log Type"): Text
    var
        Html: TextBuilder;
        Greeting: Text;
        Technicians: Text;
    begin
        Greeting := Header."Contact Name";
        if Greeting = '' then
            Greeting := Header.Name;
        Technicians := ServiceLog.TechnicianNames(Header."No.");

        Html.Append('<div style="font-family:Segoe UI,Arial,sans-serif;font-size:14px;color:#1d2433;max-width:640px">');
        Html.Append('<p>' + Esc(StrSubstNo(GreetingTxt, Greeting)) + '</p>');
        if Kind = Kind::Started then
            Html.Append('<p>' + Esc(StrSubstNo(StartedBodyTxt, Header."No.")) + '</p>')
        else
            Html.Append('<p>' + Esc(StrSubstNo(PostedBodyTxt, Header."No.")) + '</p>');

        Html.Append('<table style="border-collapse:collapse;width:100%;margin:12px 0">');
        Html.Append(Row(OrderNoTxt, Header."No."));
        Html.Append(Row(CustomerTxt, Header.Name));
        Html.Append(Row(ProblemTxt, Header.Description));
        Html.Append(Row(TechnicianTxt, Technicians));
        Html.Append('</table>');

        AppendItems(Html, Header, Kind);
        if Kind = Kind::Posted then begin
            AppendLines(Html, Header);
            AppendChecklist(Html, Header."No.");
            AppendNotes(Html, Header);
        end;

        Html.Append('<p style="color:#5b6476;font-size:12px;margin-top:18px">' + Esc(StrSubstNo(FooterTxt, CompanyProperty.DisplayName())) + '</p>');
        Html.Append('</div>');
        exit(Html.ToText());
    end;

    local procedure AppendItems(var Html: TextBuilder; Header: Record "Service Header"; Kind: Enum "DOPSWHS Service Log Type")
    var
        ItemLine: Record "Service Item Line";
        FaultArea: Record "Fault Area";
        Symptom: Record "Symptom Code";
        Resolution: Record "Resolution Code";
        Name: Text;
    begin
        ItemLine.SetRange("Document Type", Header."Document Type");
        ItemLine.SetRange("Document No.", Header."No.");
        if not ItemLine.FindSet() then
            exit;
        repeat
            Name := ItemLine.Description;
            if ItemLine."Serial No." <> '' then
                Name += ' · ' + StrSubstNo(SerialTxt, ItemLine."Serial No.");
            Html.Append('<h3 style="font-size:15px;margin:16px 0 4px">' + Esc(EquipmentTxt) + '</h3>');
            Html.Append('<table style="border-collapse:collapse;width:100%">');
            Html.Append(Row(EquipmentTxt, Name));
            if ItemLine."Starting Date" <> 0D then
                Html.Append(Row(StartedAtTxt, DateTimeText(ItemLine."Starting Date", ItemLine."Starting Time")));
            if Kind = Kind::Posted then begin
                if ItemLine."Finishing Date" <> 0D then
                    Html.Append(Row(FinishedAtTxt, DateTimeText(ItemLine."Finishing Date", ItemLine."Finishing Time")));
                if FaultArea.Get(ItemLine."Fault Area Code") then
                    Html.Append(Row(FaultAreaTxt, TextOr(FaultArea.Description, FaultArea.Code)));
                Symptom.SetRange(Code, ItemLine."Symptom Code");
                if (ItemLine."Symptom Code" <> '') and Symptom.FindFirst() then
                    Html.Append(Row(SymptomTxt, TextOr(Symptom.Description, Symptom.Code)));
                if Resolution.Get(ItemLine."Resolution Code") then
                    Html.Append(Row(ResolutionTxt, TextOr(Resolution.Description, Resolution.Code)));
            end;
            Html.Append('</table>');
        until ItemLine.Next() = 0;
    end;

    local procedure AppendLines(var Html: TextBuilder; Header: Record "Service Header")
    var
        Line: Record "Service Line";
        Pricing: Codeunit "DOPSWHS Service Pricing";
        KindText: Text;
        PriceCell: Text;
        LineNet: Decimal;
        LineVat: Decimal;
        TotalNet: Decimal;
        TotalVat: Decimal;
        Currency: Text;
    begin
        Line.SetRange("Document Type", Header."Document Type");
        Line.SetRange("Document No.", Header."No.");
        Line.SetFilter(Type, '<>%1', Line.Type::" ");
        Line.SetFilter(Quantity, '<>0');
        if not Line.FindSet() then
            exit;
        Currency := Pricing.CurrencyOf(Header."Currency Code");
        Html.Append('<h3 style="font-size:15px;margin:16px 0 4px">' + Esc(WorkTitleTxt) + '</h3>');
        Html.Append('<table style="border-collapse:collapse;width:100%">');
        repeat
            case Line.Type of
                Line.Type::Resource:
                    KindText := LaborTxt;
                Line.Type::Item:
                    KindText := PartTxt;
                else
                    KindText := OtherTxt;
            end;
            PriceCell := '';
            // The price column exists only when the order is set to show prices to the customer.
            if Header."DOPSWHS Show Price" then begin
                Pricing.LineAmounts(Line.Quantity, Line."Unit Price", Line."Line Discount %", Line."VAT %", Header."Prices Including VAT", LineNet, LineVat);
                TotalNet += LineNet;
                TotalVat += LineVat;
                PriceCell := '<td style="' + CellStyle() + ';text-align:right;white-space:nowrap">' + Esc(MoneyText(LineNet, Currency));
                if Line.Warranty and (Line."Line Discount Type" = Line."Line Discount Type"::"Warranty Disc.") then
                    PriceCell += '<br><span style="color:#5b6476;font-size:12px">' + Esc(WarrantyTxt) + '</span>';
                PriceCell += '</td>';
            end;
            Html.Append('<tr><td style="' + CellStyle() + ';color:#5b6476;width:22%">' + Esc(KindText) + '</td><td style="' + CellStyle() + '">' + Esc(Line.Description) +
                '</td><td style="' + CellStyle() + ';text-align:right;white-space:nowrap">' + Esc(NumText(Line.Quantity) + ' ' + Line."Unit of Measure Code") + '</td>' + PriceCell + '</tr>');
        until Line.Next() = 0;
        if Header."DOPSWHS Show Price" then begin
            Html.Append(TotalRow(SubtotalTxt, TotalNet, Currency, false));
            Html.Append(TotalRow(VatTxt, TotalVat, Currency, false));
            Html.Append(TotalRow(GrandTotalTxt, TotalNet + TotalVat, Currency, true));
        end;
        Html.Append('</table>');
    end;

    local procedure TotalRow(Caption: Text; Amount: Decimal; Currency: Text; Bold: Boolean): Text
    var
        Weight: Text;
    begin
        if Bold then
            Weight := ';font-weight:bold';
        exit('<tr><td colspan="3" style="' + CellStyle() + ';text-align:right' + Weight + '">' + Esc(Caption) + '</td><td style="' + CellStyle() +
            ';text-align:right;white-space:nowrap' + Weight + '">' + Esc(MoneyText(Amount, Currency)) + '</td></tr>');
    end;

    /// <summary>
    /// "4.500,00 TL". Written by hand: the terminal session runs in en-US, where Format would print
    /// "4,500.00", which reads as 4,5 lira to a Turkish customer.
    /// </summary>
    local procedure MoneyText(Amount: Decimal; Currency: Text): Text
    var
        Cents: BigInteger;
        Whole: Text;
        Grouped: Text;
        Sign: Text;
    begin
        Cents := Round(Abs(Amount) * 100, 1, '=');
        Whole := Format(Cents div 100, 0, 9);
        while StrLen(Whole) > 3 do begin
            Grouped := '.' + CopyStr(Whole, StrLen(Whole) - 2) + Grouped;
            Whole := CopyStr(Whole, 1, StrLen(Whole) - 3);
        end;
        if Amount < 0 then
            Sign := '-';
        exit(Sign + Whole + Grouped + ',' + PadStr('', 2 - StrLen(Format(Cents mod 100, 0, 9)), '0') + Format(Cents mod 100, 0, 9) + ' ' + Currency);
    end;

    local procedure AppendChecklist(var Html: TextBuilder; OrderNo: Code[20])
    var
        Entry: Record "DOPSWHS Service Log Entry";
    begin
        Entry.SetCurrentKey("Service Order No.", "Entry No.");
        Entry.SetRange("Service Order No.", OrderNo);
        Entry.SetRange("Entry Type", Entry."Entry Type"::Checklist);
        Entry.SetFilter("Entry Text", '<>%1', '');
        if not Entry.FindSet() then
            exit;
        Html.Append('<h3 style="font-size:15px;margin:16px 0 4px">' + Esc(ChecklistTitleTxt) + '</h3><ul style="margin:4px 0;padding-left:20px">');
        repeat
            Html.Append('<li>' + Esc(Entry."Entry Text") + '</li>');
        until Entry.Next() = 0;
        Html.Append('</ul>');
    end;

    /// <summary>
    /// The general, fault and resolution comments as they stand on the order now: a comment the
    /// office corrected or deleted is sent corrected, or not at all. Internal comments are never read.
    /// The terminal stores a long note as 80-character lines; a full line continues in the next one.
    /// </summary>
    local procedure AppendNotes(var Html: TextBuilder; Header: Record "Service Header")
    var
        Comment: Record "Service Comment Line";
        Notes: List of [Text];
        Note: Text;
        Current: Text;
        LastType: Integer;
        LastLine: Integer;
        Continues: Boolean;
    begin
        Comment.SetRange("Table Name", Comment."Table Name"::"Service Header");
        Comment.SetRange("Table Subtype", "Service Comment Table Subtype".FromInteger(Header."Document Type".AsInteger()));
        Comment.SetRange("No.", Header."No.");
        Comment.SetFilter(Type, '%1|%2|%3', Comment.Type::General, Comment.Type::Fault, Comment.Type::Resolution);
        if Comment.FindSet() then
            repeat
                if Continues and (Comment.Type.AsInteger() = LastType) and (Comment."Table Line No." = LastLine) then
                    Current += Comment.Comment
                else begin
                    if Current.Trim() <> '' then
                        Notes.Add(Current);
                    Current := Comment.Comment;
                end;
                Continues := StrLen(Comment.Comment) = MaxStrLen(Comment.Comment);
                LastType := Comment.Type.AsInteger();
                LastLine := Comment."Table Line No.";
            until Comment.Next() = 0;
        if Current.Trim() <> '' then
            Notes.Add(Current);
        if Notes.Count() = 0 then
            exit;
        Html.Append('<h3 style="font-size:15px;margin:16px 0 4px">' + Esc(NotesTitleTxt) + '</h3><ul style="margin:4px 0;padding-left:20px">');
        foreach Note in Notes do
            Html.Append('<li>' + Esc(Note) + '</li>');
        Html.Append('</ul>');
    end;

    local procedure Row(Caption: Text; Value: Text): Text
    begin
        if Value = '' then
            exit('');
        exit('<tr><td style="' + CellStyle() + ';color:#5b6476;width:32%">' + Esc(Caption) + '</td><td style="' + CellStyle() + '">' + Esc(Value) + '</td></tr>');
    end;

    local procedure CellStyle(): Text
    begin
        exit('padding:6px 8px;border-bottom:1px solid #e3e6ee;vertical-align:top');
    end;

    local procedure Esc(Value: Text): Text
    begin
        Value := Value.Replace('&', '&amp;');
        Value := Value.Replace('<', '&lt;');
        Value := Value.Replace('>', '&gt;');
        exit(Value.Replace('"', '&quot;'));
    end;

    local procedure TextOr(Value: Text; Fallback: Text): Text
    begin
        if Value <> '' then
            exit(Value);
        exit(Fallback);
    end;

    local procedure NumText(Value: Decimal): Text
    begin
        exit(ConvertStr(Format(Value, 0, 9), '.', ','));
    end;

    local procedure DateTimeText(Day: Date; Clock: Time): Text
    begin
        if Clock = 0T then
            exit(Format(Day, 0, '<Day,2>.<Month,2>.<Year4>'));
        exit(Format(Day, 0, '<Day,2>.<Month,2>.<Year4>') + ' ' + Format(Clock, 0, '<Hours24,2>:<Minutes,2>'));
    end;

    local procedure JoinList(Items: List of [Text]): Text
    var
        Item: Text;
        Result: Text;
    begin
        foreach Item in Items do begin
            if Result <> '' then
                Result += '; ';
            Result += Item;
        end;
        exit(Result);
    end;

    var
        ServiceLog: Codeunit "DOPSWHS Service Log";
        SubjectTxt: Label '%1 — %2 · %3', Comment = '%1 = Servis başladı / Servis tamamlandı, %2 = Servis siparişi no, %3 = Şirket adı';
        StartedSubjectTxt: Label 'Servis başladı';
        PostedSubjectTxt: Label 'Servis tamamlandı';
        GreetingTxt: Label 'Sayın %1,', Comment = '%1 = İlgili kişi veya müşteri adı';
        StartedBodyTxt: Label '%1 numaralı servis kaydınız için teknisyenimiz çalışmaya başladı. İş tamamlandığında servis özetini ayrıca ileteceğiz.', Comment = '%1 = Servis siparişi no';
        PostedBodyTxt: Label '%1 numaralı servis kaydınız tamamlandı. Yapılan işin özeti aşağıdadır.', Comment = '%1 = Servis siparişi no';
        OrderNoTxt: Label 'Servis no';
        CustomerTxt: Label 'Müşteri';
        ProblemTxt: Label 'Bildirilen sorun';
        TechnicianTxt: Label 'Teknisyen';
        EquipmentTxt: Label 'Ekipman';
        SerialTxt: Label 'Seri no %1', Comment = '%1 = Seri no';
        StartedAtTxt: Label 'Başlama';
        FinishedAtTxt: Label 'Bitiş';
        FaultAreaTxt: Label 'Arıza yeri';
        SymptomTxt: Label 'Sorun';
        ResolutionTxt: Label 'Yapılan işlem';
        WorkTitleTxt: Label 'İşçilik ve kullanılan parçalar';
        LaborTxt: Label 'İşçilik';
        PartTxt: Label 'Parça';
        OtherTxt: Label 'Diğer';
        WarrantyTxt: Label 'Garanti kapsamında';
        SubtotalTxt: Label 'Ara toplam';
        VatTxt: Label 'KDV';
        GrandTotalTxt: Label 'Genel toplam';
        ChecklistTitleTxt: Label 'Kontrol listesi';
        NotesTitleTxt: Label 'Notlar';
        FooterTxt: Label 'Bu e-posta %1 servis sistemi tarafından otomatik gönderilmiştir.', Comment = '%1 = Şirket adı';
        SentLogTxt: Label '%1 e-postası gönderim kuyruğuna alındı: %2', Comment = '%1 = Servis başladı / Servis tamamlandı, %2 = Alıcılar';
        SkippedTxt: Label 'E-posta gönderilmedi: %1', Comment = '%1 = Neden';
        FailedTxt: Label 'E-posta gönderilemedi: %1', Comment = '%1 = Hata';
        SandboxNoCopyTxt: Label 'Sandbox ortamında müşteriye e-posta gönderilmez; Servis Terminali Kurulumu''nda bildirim kopya adresi tanımlı değil.';
        NoCustomerMailTxt: Label '%1 servis siparişinde müşteri e-posta adresi yok.', Comment = '%1 = Servis siparişi no';
        NoAccountTxt: Label 'Business Central''da e-posta hesabı tanımlı değil.';
        SwitchedOffTxt: Label 'Bu bildirim Servis Terminali Kurulumu''nda kapalı.';
        NotFinishedErr: Label '%1 servis siparişinde iş henüz bitirilmedi. Özet yalnız işi bitirilmiş servisler için gönderilir.', Comment = '%1 = Servis siparişi no';
        KindErr: Label 'Geçersiz bildirim türü: %1.', Comment = '%1 = Tür';
        SlaSubjectTxt: Label 'SLA aşıldı — %1', Comment = '%1 = Şirket adı';
        SlaBodyTxt: Label 'Aşağıdaki servis siparişlerinde hedef yanıt süresi aşıldı:';
        SendConfirmQst: Label 'Servis özeti %1 adresine gönderilsin mi?', Comment = '%1 = Alıcılar';
        SentMsg: Label 'Servis özeti gönderim kuyruğuna alındı: %1', Comment = '%1 = Alıcılar';
}
