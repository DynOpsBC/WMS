/// <summary>
/// Üretim çıktısında başlangıç/bitiş saati ve çalışma süresi zorunluluğu.
/// Kontrol kayıt anında çalışır; günlük, terminal ve ShopFloor'u birlikte kapsar.
/// WMS Kurulum "Output Times Required" kapalıyken hiçbir davranış değişmez.
/// </summary>
codeunit 72303 "DOPSWHS Output Times"
{
    Permissions = tabledata "DOPSWHS Setup" = R;

    procedure IsRequired(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
    begin
        if not Setup.Get() then
            exit(false);
        exit(Setup."Output Times Required");
    end;

    procedure ParseEntered(StartTime: Text; EndTime: Text; RunMinutes: Decimal; var ParsedStart: Time; var ParsedEnd: Time)
    begin
        // XML saat biçimi saniye ister; terminal SS:DD gönderir.
        if StrLen(StartTime) = 5 then
            StartTime += ':00';
        if StrLen(EndTime) = 5 then
            EndTime += ':00';
        // Boş ya da hatalı saat reddedilir; saat hiçbir zaman kendiliğinden doldurulmaz.
        if not Evaluate(ParsedStart, StartTime, 9) or (ParsedStart = 0T) then
            Error('Başlangıç saatini girin (SS:DD).');
        if not Evaluate(ParsedEnd, EndTime, 9) or (ParsedEnd = 0T) then
            Error('Bitiş saatini girin (SS:DD).');
        if ParsedStart = ParsedEnd then
            Error('Başlangıç ve bitiş saati aynı olamaz.');
        if RunMinutes <= 0 then
            Error('Çalışma süresini dakika olarak girin.');
    end;

    procedure ApplyToJournal(Request: Record "DOPSWHS Prod Output Request"; var Journal: Record "Item Journal Line")
    var
        ShopCalendar: Codeunit "Shop Calendar Management";
    begin
        if Request."Starting Time" = 0T then
            exit;
        // Validate başlangıçta bitişi kendiliğinden doldurur; doğrudan atanır.
        Journal."Starting Time" := Request."Starting Time";
        Journal."Ending Time" := Request."Ending Time";
        if (Journal."Operation No." <> '') and (not Journal.SubcontractingWorkCenterUsed()) then
            // Dakika, iş merkezinin kapasite birimine çevrilir.
            Journal.Validate("Run Time", Round(Request."Run Time (Minutes)" * 60000 / ShopCalendar.TimeFactor(Journal."Cap. Unit of Measure Code"), 0.00001));
    end;

    [EventSubscriber(ObjectType::Table, Database::"Item Journal Line", 'OnAfterValidateEvent', 'Starting Time', false, false)]
    local procedure KeepEndingTimeBlank(var Rec: Record "Item Journal Line"; var xRec: Record "Item Journal Line"; CurrFieldNo: Integer)
    begin
        // BC başlangıç girilince bitişi aynı saatle doldurur; zorunlu alan sahte dolmasın.
        if (Rec."Entry Type" = Rec."Entry Type"::Output) and (xRec."Ending Time" = 0T) and (Rec."Ending Time" = Rec."Starting Time") then
            if IsRequired() then
                Rec."Ending Time" := 0T;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Item Jnl.-Check Line", 'OnAfterCheckItemJnlLine', '', false, false)]
    local procedure CheckOutputTimes(var ItemJnlLine: Record "Item Journal Line"; CalledFromInvtPutawayPick: Boolean; CalledFromAdjustment: Boolean)
    var
        SourceCodeSetup: Record "Source Code Setup";
    begin
        if CalledFromAdjustment or (ItemJnlLine."Entry Type" <> ItemJnlLine."Entry Type"::Output) or
           (ItemJnlLine."Order Type" <> ItemJnlLine."Order Type"::Production)
        then
            exit;
        // İptal/düzeltme (negatif ya da uygulanan) ve yalnız süre kaydı kapsam dışı.
        if (ItemJnlLine."Output Quantity" <= 0) or (ItemJnlLine."Applies-to Entry" <> 0) then
            exit;
        if not IsRequired() then
            exit;
        if SourceCodeSetup.Get() then
            if (SourceCodeSetup.Flushing <> '') and (ItemJnlLine."Source Code" = SourceCodeSetup.Flushing) then
                exit;
        if ItemJnlLine.SubcontractingWorkCenterUsed() then
            exit;
        if ItemJnlLine."Starting Time" = 0T then
            Error('%1 üretim emri: çıktı için başlangıç saati zorunludur.', ItemJnlLine."Order No.");
        if ItemJnlLine."Ending Time" = 0T then
            Error('%1 üretim emri: çıktı için bitiş saati zorunludur.', ItemJnlLine."Order No.");
        if ItemJnlLine."Starting Time" = ItemJnlLine."Ending Time" then
            Error('%1 üretim emri: başlangıç ve bitiş saati aynı olamaz.', ItemJnlLine."Order No.");
        if (ItemJnlLine."Operation No." <> '') and (ItemJnlLine."Run Time" <= 0) then
            Error('%1 üretim emri: çıktı için çalışma süresi zorunludur.', ItemJnlLine."Order No.");
    end;
}
