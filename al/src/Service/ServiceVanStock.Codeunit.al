/// <summary>
/// Van stock of a technician (setup "Use Van Stock"). The van is an ordinary location
/// (Service Technicians: Van Location Code): its stock is what the item ledger says, parts used
/// on a job are taken from it, and it is filled with a standard transfer order from the
/// replenishment location of the setup. The office ships the transfer; the technician receives
/// it on the terminal.
/// </summary>
codeunit 72111 "DOPSWHS Service Van Stock"
{
    Permissions = tabledata "DOPSWHS Service Setup" = R,
        tabledata "DOPSWHS Service Technician" = R,
        tabledata "Item Ledger Entry" = R,
        tabledata Item = R,
        tabledata Location = R,
        tabledata "Inventory Setup" = R,
        tabledata "Transfer Header" = RIMD,
        tabledata "Transfer Line" = RIMD;

    /// <summary>[{"itemNo":"","description":"","quantity":0.0,"unit":""}] — what is in the van now.</summary>
    procedure StockJson(): Text
    var
        Tech: Record "DOPSWHS Service Technician";
        Item: Record Item;
        VanStock: Query "DOPSWHS Svc Van Stock";
        Result: JsonArray;
        Entry: JsonObject;
        ResultText: Text;
    begin
        VanStock.SetRange(LocationCode, VanLocation(Tech));
        VanStock.Open();
        while VanStock.Read() do
            if VanStock.RemainingQuantity > 0 then begin
                Clear(Entry);
                Clear(Item);
                Item.SetLoadFields(Description, "Base Unit of Measure");
                if Item.Get(VanStock.ItemNo) then;
                Entry.Add('itemNo', VanStock.ItemNo);
                Entry.Add('description', Item.Description);
                Entry.Add('quantity', VanStock.RemainingQuantity);
                Entry.Add('unit', Item."Base Unit of Measure");
                Result.Add(Entry);
            end;
        VanStock.Close();
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>
    /// The transfer lines on their way to the van.
    /// [{"documentNo":"","itemNo":"","description":"","quantity":0.0,"quantityShipped":0.0,"quantityReceived":0.0,"unit":"","status":"Requested|Shipped|Received"}]
    /// </summary>
    procedure ReplenishmentsJson(): Text
    var
        Tech: Record "DOPSWHS Service Technician";
        Line: Record "Transfer Line";
        Result: JsonArray;
        Entry: JsonObject;
        ResultText: Text;
    begin
        Line.SetRange("Transfer-to Code", VanLocation(Tech));
        Line.SetRange("Derived From Line No.", 0);
        Line.SetFilter("Item No.", '<>%1', '');
        Line.SetFilter(Quantity, '<>0');
        if Line.FindSet() then
            repeat
                Clear(Entry);
                Entry.Add('documentNo', Line."Document No.");
                Entry.Add('itemNo', Line."Item No.");
                Entry.Add('description', Line.Description);
                Entry.Add('quantity', Line.Quantity);
                Entry.Add('quantityShipped', Line."Quantity Shipped");
                Entry.Add('quantityReceived', Line."Quantity Received");
                Entry.Add('unit', Line."Unit of Measure Code");
                Entry.Add('status', LineStatus(Line));
                Result.Add(Entry);
            until Line.Next() = 0;
        Result.WriteTo(ResultText);
        exit(ResultText);
    end;

    local procedure LineStatus(Line: Record "Transfer Line"): Text
    begin
        // Shipped and not yet received: this is what the technician can take over.
        if Line."Qty. in Transit" > 0 then
            exit('Shipped');
        if Line."Quantity Received" >= Line.Quantity then
            exit('Received');
        exit('Requested');
    end;

    /// <summary>
    /// The technician asks for a part: a line on today's open transfer order from the replenishment
    /// location to his van (the order is created when there is none; the same item asked again
    /// today is added to its line). Returns {"documentNo":"","lineNo":10000}.
    /// </summary>
    procedure RequestReplenishment(ItemNo: Code[20]; Quantity: Decimal): Text
    var
        Setup: Record "DOPSWHS Service Setup";
        Tech: Record "DOPSWHS Service Technician";
        Item: Record Item;
        Header: Record "Transfer Header";
        Line: Record "Transfer Line";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        Root: JsonObject;
        VanCode: Code[10];
        NextNo: Integer;
        ResultText: Text;
    begin
        VanCode := VanLocation(Tech);
        Setup.Get('');
        if Setup."Van Replenish From Location" = '' then
            Error(FromLocationErr);
        if Setup."Van Replenish From Location" = VanCode then
            Error(SameLocationErr, VanCode);
        if Quantity <= 0 then
            Error(QuantityErr);
        if ItemNo = '' then
            Error(ItemRequiredErr);
        if not Item.Get(ItemNo) then
            Error(ItemNotFoundErr, ItemNo);
        if Item.Blocked then
            Error(ItemBlockedErr, ItemNo);
        if Item.Type <> Item.Type::Inventory then
            Error(ItemTypeErr, ItemNo);

        FindOrCreateOrder(Header, Setup, VanCode, Tech."Resource No.", Mgt.LocalToday());

        Line.LockTable();
        Line.SetRange("Document No.", Header."No.");
        Line.SetRange("Derived From Line No.", 0);
        Line.SetRange("Item No.", ItemNo);
        Line.SetRange("Variant Code", '');
        Line.SetRange("Quantity Shipped", 0);
        if Line.FindFirst() then begin
            Line.Validate(Quantity, Line.Quantity + Quantity);
            Line.Modify(true);
        end else begin
            Line.Reset();
            Line.SetRange("Document No.", Header."No.");
            if Line.FindLast() then
                NextNo := Line."Line No.";
            Line.Init();
            Line.Validate("Document No.", Header."No.");
            Line."Line No." := NextNo + 10000;
            Line.Insert(true);
            Line.Validate("Item No.", ItemNo);
            Line.Validate(Quantity, Quantity);
            Line.Modify(true);
        end;
        Root.Add('documentNo', Header."No.");
        Root.Add('lineNo', Line."Line No.");
        Root.WriteTo(ResultText);
        exit(ResultText);
    end;

    local procedure FindOrCreateOrder(var Header: Record "Transfer Header"; Setup: Record "DOPSWHS Service Setup"; VanCode: Code[10]; ResourceNo: Code[20]; OrderDate: Date)
    var
        InventorySetup: Record "Inventory Setup";
    begin
        Header.Reset();
        Header.SetRange("Transfer-from Code", Setup."Van Replenish From Location");
        Header.SetRange("Transfer-to Code", VanCode);
        Header.SetRange(Status, Header.Status::Open);
        Header.SetRange("Posting Date", OrderDate);
        if Header.FindSet() then
            repeat
                // An order the office already started to ship is left alone.
                Header.CalcFields("Has Shipped Lines");
                if not Header."Has Shipped Lines" then
                    exit;
            until Header.Next() = 0;

        if not InventorySetup.Get() or (InventorySetup."Transfer Order Nos." = '') then
            Error(NoSeriesErr);
        Header.Reset();
        Header.Init();
        Header."No." := '';
        Header.Insert(true);
        Header.Validate("Transfer-from Code", Setup."Van Replenish From Location");
        Header.Validate("Transfer-to Code", VanCode);
        // A transfer route between the two locations gives the in-transit location; else the setup does.
        if Header."In-Transit Code" = '' then begin
            if Setup."Van In-Transit Code" = '' then
                Error(InTransitErr);
            Header.Validate("In-Transit Code", Setup."Van In-Transit Code");
        end;
        Header.Validate("Posting Date", OrderDate);
        Header.Validate("Shipment Date", OrderDate);
        Header."External Document No." := CopyStr(StrSubstNo(ExternalDocTxt, ResourceNo), 1, MaxStrLen(Header."External Document No."));
        Header.Modify(true);
    end;

    /// <summary>
    /// The technician takes over what the office shipped: posts the transfer receipt for every
    /// shipped quantity of the order. Returns {"documentNo":"","received":true}.
    /// </summary>
    procedure ReceiveReplenishment(DocumentNo: Code[20]): Text
    var
        Tech: Record "DOPSWHS Service Technician";
        Header: Record "Transfer Header";
        Line: Record "Transfer Line";
        Location: Record Location;
        PostReceipt: Codeunit "TransferOrder-Post Receipt";
        Root: JsonObject;
        VanCode: Code[10];
        AnyShipped: Boolean;
        ResultText: Text;
    begin
        VanCode := VanLocation(Tech);
        if (DocumentNo = '') or not Header.Get(DocumentNo) then
            Error(OrderNotFoundErr, DocumentNo);
        if Header."Transfer-to Code" <> VanCode then
            Error(NotYourVanErr, DocumentNo, VanCode);
        if Location.Get(VanCode) and (Location."Require Receive" or Location."Bin Mandatory") then
            Error(VanWarehouseErr, VanCode);

        Line.SetRange("Document No.", DocumentNo);
        Line.SetRange("Derived From Line No.", 0);
        if Line.FindSet(true) then
            repeat
                if Line."Qty. in Transit" > 0 then
                    AnyShipped := true;
                if Line."Qty. to Receive" <> Line."Qty. in Transit" then begin
                    Line.Validate("Qty. to Receive", Line."Qty. in Transit");
                    Line.Modify(true);
                end;
            until Line.Next() = 0;
        if not AnyShipped then
            Error(NotShippedErr, DocumentNo);

        PostReceipt.SetHideValidationDialog(true);
        PostReceipt.Run(Header);

        Root.Add('documentNo', DocumentNo);
        Root.Add('received', true);
        Root.WriteTo(ResultText);
        exit(ResultText);
    end;

    /// <summary>The van location of the signed-in technician; an error says what is missing.</summary>
    procedure VanLocation(var Tech: Record "DOPSWHS Service Technician"): Code[10]
    var
        Setup: Record "DOPSWHS Service Setup";
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        if not Setup.Get('') or not Setup."Use Van Stock" then
            Error(VanStockOffErr);
        Mgt.CurrentTechnician(Tech);
        if Tech."Van Location Code" = '' then
            Error(NoVanErr);
        exit(Tech."Van Location Code");
    end;

    var
        VanStockOffErr: Label 'Araç stoğu kapalı. Servis Terminali Kurulumu''nda "Araç Stoğunu Kullan" seçeneğini açın.';
        NoVanErr: Label 'Size bir araç lokasyonu tanımlanmamış. Ofis, Servis Teknisyenleri sayfasında "Araç Lokasyon Kodu" alanını doldurmalı.';
        FromLocationErr: Label 'İkmalin yapılacağı depo tanımlı değil. Servis Terminali Kurulumu''nda "Araç İkmal Lokasyonu" alanını doldurun.';
        SameLocationErr: Label 'Araç lokasyonu (%1) ile ikmal lokasyonu aynı; araca ikmal istenemez. Teknisyene ayrı bir araç lokasyonu tanımlayın.', Comment = '%1 = Lokasyon kodu';
        InTransitErr: Label 'Transfer için transit lokasyonu tanımlı değil. Servis Terminali Kurulumu''nda "Araç Transit Lokasyonu" alanını doldurun (Lokasyonlar sayfasında "Transit Olarak Kullan" işaretli bir lokasyon).';
        NoSeriesErr: Label 'Transfer siparişi numara serisi tanımlı değil. Stok Kurulumu''nda "Transfer Siparişi No." alanını doldurun.';
        QuantityErr: Label 'Miktar sıfırdan büyük olmalıdır.';
        ItemRequiredErr: Label 'Madde seçin.';
        ItemNotFoundErr: Label '%1 numaralı madde bulunamadı.', Comment = '%1 = Madde no';
        ItemBlockedErr: Label '%1 maddesi bloke; ikmal istenemez.', Comment = '%1 = Madde no';
        ItemTypeErr: Label '%1 stok maddesi değil; ikmal istenemez.', Comment = '%1 = Madde no';
        ExternalDocTxt: Label 'SERVIS %1', Comment = '%1 = Teknisyen kaynak no', Locked = true;
        OrderNotFoundErr: Label '%1 numaralı ikmal (transfer siparişi) bulunamadı. Daha önce teslim alınmış olabilir; listeyi yenileyin.', Comment = '%1 = Transfer siparişi no';
        NotYourVanErr: Label '%1 numaralı transfer sizin aracınıza (%2) gelmiyor.', Comment = '%1 = Transfer siparişi no, %2 = Araç lokasyonu';
        NotShippedErr: Label '%1 numaralı ikmal henüz depodan sevk edilmedi. Ofis transferi sevk ettikten sonra teslim alabilirsiniz.', Comment = '%1 = Transfer siparişi no';
        VanWarehouseErr: Label '%1 araç lokasyonunda "Teslim Alma Gerekli" veya "Raf Zorunlu" açık; terminalden teslim alınamaz. Araç lokasyonunda bu seçenekleri kapatın.', Comment = '%1 = Lokasyon kodu';
}
