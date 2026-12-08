// BC "Yenile" (Create Prod. Order Lines.CheckMultiLevelStructure), sipariş üzerine üretilen
// (Make-to-Order + Üretim Emri) bir bileşene, üst madde Make-to-Order olmasa bile
// "Planning Level Code" = 1 yazar. Üst madde Make-to-Stock olduğunda bu bileşen için emirde
// alt satır oluşturulmaz (Supplied-by Line No. = 0) ama seviye 1 kalır; ambar çekmesi
// (Whse.-Source - Create Document) yalnız "Planning Level Code" = 0 bileşenleri aldığından
// bileşen (ör. BADE yarı mamul bulk) çekmeye hiç gelmez.
codeunit 72200 "DOPSWHS Prod Planning Lvl Fix"
{
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Create Prod. Order Lines", 'OnAfterShouldIncreasePlanningLevel', '', false, false)]
    local procedure KeepLevelZeroWhenParentIsNotMakeToOrder(ProdOrderComp: Record "Prod. Order Component"; StockkeepingUnit: Record "Stockkeeping Unit"; var IncreasePlanningLevel: Boolean)
    begin
        if not IncreasePlanningLevel then
            exit;
        if not ParentIsMakeToOrder(ProdOrderComp) then
            IncreasePlanningLevel := false;
    end;

    // Daha önce yenilenmiş açık emirler için: çekme oluşturulmadan önce, hiçbir emir satırının
    // karşılamadığı seviye > 0 bileşenleri tekrar 0 yapar.
    [EventSubscriber(ObjectType::Table, Database::"Production Order", 'OnCreatePickOnBeforeFindProdOrderComponent', '', false, false)]
    local procedure NormalizeOrphanPlanningLevels(var ProdOrderComponent: Record "Prod. Order Component")
    var
        Component: Record "Prod. Order Component";
    begin
        if ProdOrderComponent.GetFilter("Prod. Order No.") = '' then
            exit;
        Component.CopyFilters(ProdOrderComponent);
        Component.SetFilter("Planning Level Code", '>0');
        Component.SetRange("Supplied-by Line No.", 0);
        if Component.FindSet(true) then
            repeat
                if not IsSuppliedInOrder(Component) then begin
                    Component."Planning Level Code" := 0;
                    Component.Modify();
                end;
            until Component.Next() = 0;
    end;

    local procedure ParentIsMakeToOrder(ProdOrderComp: Record "Prod. Order Component"): Boolean
    var
        ProdOrderLine: Record "Prod. Order Line";
        ParentItem: Record Item;
        ParentSku: Record "Stockkeeping Unit";
    begin
        if not ProdOrderLine.Get(ProdOrderComp.Status, ProdOrderComp."Prod. Order No.", ProdOrderComp."Prod. Order Line No.") then
            exit(true);
        if ParentSku.Get(ProdOrderLine."Location Code", ProdOrderLine."Item No.", ProdOrderLine."Variant Code") then
            exit(ParentSku."Manufacturing Policy" = ParentSku."Manufacturing Policy"::"Make-to-Order");
        if not ParentItem.Get(ProdOrderLine."Item No.") then
            exit(true);
        exit(ParentItem."Manufacturing Policy" = ParentItem."Manufacturing Policy"::"Make-to-Order");
    end;

    local procedure IsSuppliedInOrder(Component: Record "Prod. Order Component"): Boolean
    var
        ProdOrderLine: Record "Prod. Order Line";
    begin
        ProdOrderLine.SetRange(Status, Component.Status);
        ProdOrderLine.SetRange("Prod. Order No.", Component."Prod. Order No.");
        ProdOrderLine.SetRange("Item No.", Component."Item No.");
        ProdOrderLine.SetRange("Variant Code", Component."Variant Code");
        ProdOrderLine.SetFilter("Line No.", '<>%1', Component."Prod. Order Line No.");
        exit(not ProdOrderLine.IsEmpty());
    end;
}
