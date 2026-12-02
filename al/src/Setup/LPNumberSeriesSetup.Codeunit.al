codeunit 72057 "DOPSWHS LP Series Setup"
{
    Access = Internal;
    Permissions =
        tabledata Item = R,
        tabledata "Item Category" = R,
        tabledata "DOPSWHS Setup" = RIM,
        tabledata "No. Series" = RIM,
        tabledata "No. Series Line" = RIM;

    procedure EnsureLpNoSeries(): Code[20]
    var
        Setup: Record "DOPSWHS Setup";
        SeriesCode: Code[20];
    begin
        if not Setup.Get('') then begin
            Setup.Init();
            Setup."Primary Key" := '';
            Setup.Insert(true);
        end;

        if Setup."LP No. Series" <> '' then
            exit(Setup."LP No. Series");

        SeriesCode := 'AWMS-LP';
        EnsureDefaultLpSeries(SeriesCode);
        Setup.Validate("LP No. Series", SeriesCode);
        Setup.Modify(true);
        exit(SeriesCode);
    end;

    /// <summary>
    /// Seriden kullanılmamış ilk LP numarasını verir. Kopyalanmış/geri yüklenmiş
    /// şirkette LP kayıtları serinin ilerisinde olabilir; dolu numaralar atlanır.
    /// </summary>
    procedure NextFreeLpNo(SeriesCode: Code[20]): Code[20]
    var
        ExistingLP: Record "DOPSWHS LP Header";
        NoSeries: Codeunit "No. Series";
        LpNo: Code[20];
        Attempts: Integer;
    begin
        repeat
            LpNo := NoSeries.GetNextNo(SeriesCode);
            Attempts += 1;
            if Attempts > 10000 then
                Error(
                    '%1 numara serisinde kullanılabilir LP numarası bulunamadı. Numara serisinin son kullanılan değerini kontrol edin.',
                    SeriesCode);
        until not ExistingLP.Get(LpNo);
        exit(LpNo);
    end;

    /// <summary>Üretim çıkışı LP serisi; tanımlı değilse '' (şirketin LP serisi kullanılır).</summary>
    procedure ProdOutputLpNoSeries(): Code[20]
    var
        Setup: Record "DOPSWHS Setup";
    begin
        if Setup.Get('') then
            exit(Setup."Prod. Output LP No. Series");
        exit('');
    end;

    /// <summary>
    /// BADE (2 Ara 2026, Merve): LP serisi madde kategorisine göre seçilir (ör. yarı mamul = YLP).
    /// Maddenin kategorisinde, yoksa üst kategorilerinde tanımlı "LP No. Serisi" döner;
    /// hiçbirinde tanımlı değilse '' (çağıran eski kurala düşer).
    /// </summary>
    procedure ItemLpNoSeries(ItemNo: Code[20]): Code[20]
    var
        Item: Record Item;
        ItemCategory: Record "Item Category";
        CategoryCode: Code[20];
        Depth: Integer;
    begin
        if (ItemNo = '') or not Item.Get(ItemNo) then
            exit('');
        CategoryCode := Item."Item Category Code";
        // Derinlik sınırı: üst kategori zinciri yanlışlıkla döngüye girmişse takılmasın.
        while (CategoryCode <> '') and (Depth < 20) do begin
            if not ItemCategory.Get(CategoryCode) then
                exit('');
            if ItemCategory."DOPSWHS LP No. Series" <> '' then
                exit(ItemCategory."DOPSWHS LP No. Series");
            CategoryCode := ItemCategory."Parent Category";
            Depth += 1;
        end;
        exit('');
    end;

    /// <summary>Üretim çıkışı LP'sinin serisi: önce madde kategorisi, yoksa Üretim Çıkışı LP No. Serisi.</summary>
    procedure ProdOutputLpNoSeries(ItemNo: Code[20]): Code[20]
    var
        SeriesCode: Code[20];
    begin
        SeriesCode := ItemLpNoSeries(ItemNo);
        if SeriesCode <> '' then
            exit(SeriesCode);
        exit(ProdOutputLpNoSeries());
    end;

    /// <summary>
    /// Birden fazla ürün için ortak seri biriktirir: hepsi aynı kategori serisine bağlıysa o seri,
    /// biri bile farklıysa (ya da serisizse) '' kalır. İlk çağrıda Seen = false verilir.
    /// </summary>
    procedure MergeItemLpNoSeries(ItemNo: Code[20]; var SeriesCode: Code[20]; var Seen: Boolean)
    var
        ItemSeries: Code[20];
    begin
        ItemSeries := ItemLpNoSeries(ItemNo);
        if not Seen then begin
            SeriesCode := ItemSeries;
            Seen := true;
            exit;
        end;
        if SeriesCode <> ItemSeries then
            SeriesCode := '';
    end;

    procedure EnsureSsccNoSeries(): Code[20]
    var
        Setup: Record "DOPSWHS Setup";
        SeriesCode: Code[20];
    begin
        if not Setup.Get('') then begin
            Setup.Init();
            Setup."Primary Key" := '';
            Setup.Insert(true);
        end;

        if Setup."SSCC No. Series" <> '' then
            exit(Setup."SSCC No. Series");

        SeriesCode := 'AWMS-SSCC';
        EnsureDefaultSsccSeries(SeriesCode);
        Setup.Validate("SSCC No. Series", SeriesCode);
        Setup.Modify(true);
        exit(SeriesCode);
    end;

    local procedure EnsureDefaultLpSeries(SeriesCode: Code[20])
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if not NoSeries.Get(SeriesCode) then begin
            NoSeries.Init();
            NoSeries.Code := SeriesCode;
            NoSeries.Description := 'LP Numbering';
            NoSeries."Default Nos." := true;
            NoSeries."Manual Nos." := false;
            NoSeries.Insert(true);
        end;

        NoSeriesLine.SetRange("Series Code", SeriesCode);
        if not NoSeriesLine.IsEmpty() then
            exit;

        NoSeriesLine.Init();
        NoSeriesLine."Series Code" := SeriesCode;
        NoSeriesLine."Line No." := 10000;
        NoSeriesLine."Starting No." := 'LP000001';
        NoSeriesLine."Ending No." := 'LP999999';
        NoSeriesLine."Increment-by No." := 1;
        NoSeriesLine."Starting Date" := 0D;
        NoSeriesLine.Insert(true);
    end;

    local procedure EnsureDefaultSsccSeries(SeriesCode: Code[20])
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if not NoSeries.Get(SeriesCode) then begin
            NoSeries.Init();
            NoSeries.Code := SeriesCode;
            NoSeries.Description := 'SSCC Numbering';
            NoSeries."Default Nos." := true;
            NoSeries."Manual Nos." := false;
            NoSeries.Insert(true);
        end;

        NoSeriesLine.SetRange("Series Code", SeriesCode);
        if not NoSeriesLine.IsEmpty() then
            exit;

        NoSeriesLine.Init();
        NoSeriesLine."Series Code" := SeriesCode;
        NoSeriesLine."Line No." := 10000;
        NoSeriesLine."Starting No." := '0000000001';
        NoSeriesLine."Ending No." := '9999999999';
        NoSeriesLine."Increment-by No." := 1;
        NoSeriesLine."Starting Date" := 0D;
        NoSeriesLine.Insert(true);
    end;
}
