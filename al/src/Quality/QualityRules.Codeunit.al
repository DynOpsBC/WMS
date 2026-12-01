/// <summary>
/// Kalite kuralları (WMS Kurulum > Kalite):
/// 1. Satınalma mal kabulü ve üretim çıktısı her lot için Açık kalite kaydı açar.
/// 2. Geçmemiş (Açık, Devam Ediyor, Kaldı) lot depo içinde yalnız Karantina rafına taşınabilir.
/// 3. Geçmemiş lot satış sevkiyatıyla çıkamaz.
/// Ayar açılmadan önce depoya girmiş stokun kaydı yoktur ve serbesttir.
/// </summary>
codeunit 72205 "DOPSWHS Quality Rules"
{
    Permissions = tabledata "DOPSWHS Quality Order" = rim,
                  tabledata "DOPSWHS Setup" = r,
                  tabledata Bin = r;

    [EventSubscriber(ObjectType::Table, Database::"Item Ledger Entry", 'OnAfterInsertEvent', '', false, false)]
    local procedure CreateOnInbound(var Rec: Record "Item Ledger Entry"; RunTrigger: Boolean)
    var
        Setup: Record "DOPSWHS Setup";
        Order: Record "DOPSWHS Quality Order";
        Mgmt: Codeunit "DOPSWHS Quality Mgmt";
        SourceType: Integer;
    begin
        if Rec.IsTemporary() or (Rec.Quantity <= 0) or not Setup.Get() or not Setup."Quality Control Enabled" then
            exit;
        case true of
            (Rec."Entry Type" = Rec."Entry Type"::Purchase) and Setup."Quality On Receipt":
                SourceType := 1; // Receipt
            (Rec."Entry Type" = Rec."Entry Type"::Output) and Setup."Quality On Output":
                SourceType := 2; // Production
            else
                exit;
        end;
        Order.Get(Mgmt.CreateOrder(SourceType, Rec."Document No.", Rec."Item No.", Rec.Quantity, Rec."Location Code", '', ''));
        Order."Variant Code" := Rec."Variant Code";
        Order."Lot No." := Rec."Lot No.";
        Order."Item Ledger Entry No." := Rec."Entry No.";
        Order."Order No." := Rec."Order No.";
        Order."Unit of Measure Code" := Rec."Unit of Measure Code";
        Order.Modify();
    end;

    [EventSubscriber(ObjectType::Table, Database::"Warehouse Entry", 'OnBeforeInsertEvent', '', false, false)]
    local procedure GuardMovement(var Rec: Record "Warehouse Entry"; RunTrigger: Boolean)
    var
        Bin: Record Bin;
    begin
        // Yalnız raftan rafa taşıma (yerleştirme, hareket, raf yeniden sınıflandırma) denetlenir;
        // mal kabulün ve çıktının ilk rafa girişi serbesttir.
        if Rec.IsTemporary() or (Rec."Entry Type" <> Rec."Entry Type"::Movement) or (Rec.Quantity <= 0) or (Rec."Bin Code" = '') then
            exit;
        if not Enabled() then
            exit;
        if Bin.Get(Rec."Location Code", Rec."Bin Code") then
            if Bin."DOPSWHS Quarantine" then
                exit;
        if IsBlocked(Rec."Item No.", Rec."Variant Code", Rec."Lot No.", Rec."Location Code") then
            Error(MoveErr, Rec."Item No.", LotText(Rec."Lot No."), StateText(Rec."Item No.", Rec."Variant Code", Rec."Lot No.", Rec."Location Code"), Rec."Bin Code");
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Item Jnl.-Check Line", 'OnAfterCheckItemJnlLine', '', false, false)]
    local procedure GuardShipment(var ItemJnlLine: Record "Item Journal Line"; CalledFromInvtPutawayPick: Boolean; CalledFromAdjustment: Boolean)
    var
        Setup: Record "DOPSWHS Setup";
        Tracking: Record "Reservation Entry";
    begin
        if CalledFromAdjustment or (ItemJnlLine."Entry Type" <> ItemJnlLine."Entry Type"::Sale) or (ItemJnlLine.Quantity <= 0) then
            exit;
        if not Setup.Get() or not Setup."Quality Control Enabled" or not Setup."Quality Before Shipment" then
            exit;
        if ItemJnlLine."Lot No." <> '' then begin
            CheckShip(ItemJnlLine, ItemJnlLine."Lot No.");
            exit;
        end;
        Tracking.SetRange("Source Type", Database::"Item Journal Line");
        Tracking.SetRange("Source ID", ItemJnlLine."Journal Template Name");
        Tracking.SetRange("Source Batch Name", ItemJnlLine."Journal Batch Name");
        Tracking.SetRange("Source Ref. No.", ItemJnlLine."Line No.");
        if Tracking.FindSet() then
            repeat
                CheckShip(ItemJnlLine, Tracking."Lot No.");
            until Tracking.Next() = 0
        else
            CheckShip(ItemJnlLine, '');
    end;

    local procedure CheckShip(ItemJnlLine: Record "Item Journal Line"; LotNo: Code[50])
    begin
        if IsBlocked(ItemJnlLine."Item No.", ItemJnlLine."Variant Code", LotNo, ItemJnlLine."Location Code") then
            Error(ShipErr, ItemJnlLine."Item No.", LotText(LotNo), StateText(ItemJnlLine."Item No.", ItemJnlLine."Variant Code", LotNo, ItemJnlLine."Location Code"));
    end;

    procedure IsBlocked(ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; LocationCode: Code[10]): Boolean
    var
        Order: Record "DOPSWHS Quality Order";
    begin
        FilterLot(Order, ItemNo, VariantCode, LotNo, LocationCode);
        Order.SetFilter(Status, '%1|%2|%3', Order.Status::Open, Order.Status::InProgress, Order.Status::Failed);
        exit(not Order.IsEmpty());
    end;

    local procedure StateText(ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; LocationCode: Code[10]): Text
    var
        Order: Record "DOPSWHS Quality Order";
    begin
        FilterLot(Order, ItemNo, VariantCode, LotNo, LocationCode);
        Order.SetRange(Status, Order.Status::Failed);
        if not Order.IsEmpty() then
            exit('kalite onayından geçmedi');
        exit('kalite onayı bekliyor');
    end;

    local procedure FilterLot(var Order: Record "DOPSWHS Quality Order"; ItemNo: Code[20]; VariantCode: Code[10]; LotNo: Code[50]; LocationCode: Code[10])
    begin
        Order.SetCurrentKey("Item No.", "Variant Code", "Lot No.", "Location Code", Status);
        Order.SetRange("Item No.", ItemNo);
        Order.SetRange("Variant Code", VariantCode);
        Order.SetRange("Lot No.", LotNo);
        Order.SetRange("Location Code", LocationCode);
        // Eski, elle açılmış ve madde hareketine bağlı olmayan kayıtlar kuralı tetiklemez.
        Order.SetFilter("Item Ledger Entry No.", '<>0');
    end;

    local procedure LotText(LotNo: Code[50]): Text
    begin
        if LotNo <> '' then
            exit(' lot ' + LotNo);
    end;

    local procedure Enabled(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
    begin
        exit(Setup.Get() and Setup."Quality Control Enabled");
    end;

    var
        MoveErr: Label '%1%2 %3. Yalnız karantina rafına taşınabilir; %4 karantina rafı değil.', Locked = true;
        ShipErr: Label '%1%2 %3; sevk edilemez.', Locked = true;
}
