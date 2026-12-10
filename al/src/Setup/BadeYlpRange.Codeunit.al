/// <summary>
/// BADE (10 Ara 2026, Merve onayı): BS Üretim ve BS Group aynı depoyu kullanıyor; yarı mamul
/// LP'leri iki şirkette de YLP serisinden numara alır. Numara serileri şirkete özel olduğu için
/// aralık bölünür: BS Üretim YLP000001-YLP499999, BS Group YLP500001-YLP999999. YARI MAMUL ve
/// YARI MAMUL FASON kategorilerine YLP serisi yazılır (boşsa ya da zaten YLP ise).
/// Yalnız bu iki şirkette çalışır; diğer şirket ve müşterilerde hiçbir şey yapmaz.
/// </summary>
codeunit 72441 "DOPSWHS BADE YLP Range"
{
    Permissions =
        tabledata "No. Series" = rim,
        tabledata "No. Series Line" = rim,
        tabledata "Item Category" = rm;

    var
        SeriesCodeTok: Label 'YLP', Locked = true;
        BsUretimCompanyTok: Label 'Academy Kozmetik San.Tic.A.Ş.', Locked = true;
        BsGroupCompanyTok: Label 'BS İlaç Kozmetik San.Tic.A.Ş.', Locked = true;
        SeriesDescriptionTxt: Label 'Yarı mamul LP', Locked = true;

    procedure Apply()
    begin
        case CompanyName() of
            BsUretimCompanyTok:
                EnsureSeries('YLP000001', 'YLP499999');
            BsGroupCompanyTok:
                EnsureSeries('YLP500001', 'YLP999999');
            else
                exit;
        end;
        SetCategorySeries('YARI MAMUL');
        SetCategorySeries('YARI MAMUL FASON');
    end;

    local procedure EnsureSeries(StartingNo: Code[20]; EndingNo: Code[20])
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if not NoSeries.Get(SeriesCodeTok) then begin
            NoSeries.Init();
            NoSeries.Code := SeriesCodeTok;
            NoSeries.Description := SeriesDescriptionTxt;
            NoSeries."Default Nos." := true;
            NoSeries."Manual Nos." := false;
            NoSeries.Insert();
        end;

        NoSeriesLine.SetRange("Series Code", SeriesCodeTok);
        if not NoSeriesLine.FindSet() then begin
            NoSeriesLine.Init();
            NoSeriesLine."Series Code" := SeriesCodeTok;
            NoSeriesLine."Line No." := 10000;
            NoSeriesLine."Starting No." := StartingNo;
            NoSeriesLine."Ending No." := EndingNo;
            NoSeriesLine."Increment-by No." := 1;
            NoSeriesLine.Open := true;
            NoSeriesLine.Insert();
            exit;
        end;

        repeat
            // Aralığın altında kalan bir kullanım (ör. BS Group'ta YLP000005) diğer şirketin
            // numarasıyla çakışırdı; o zaman sayaç aralığın başına alınır. Aralık içindeki
            // kullanım korunur, sadece bitiş numarası daraltılır.
            if (NoSeriesLine."Last No. Used" = '') or (NoSeriesLine."Last No. Used" < StartingNo) then begin
                NoSeriesLine."Starting No." := StartingNo;
                NoSeriesLine."Last No. Used" := '';
            end;
            if NoSeriesLine."Last No. Used" <= EndingNo then begin
                NoSeriesLine."Ending No." := EndingNo;
                if NoSeriesLine."Increment-by No." = 0 then
                    NoSeriesLine."Increment-by No." := 1;
                NoSeriesLine.Open := true;
                NoSeriesLine.Modify();
            end;
        until NoSeriesLine.Next() = 0;
    end;

    local procedure SetCategorySeries(CategoryCode: Code[20])
    var
        ItemCategory: Record "Item Category";
    begin
        if not ItemCategory.Get(CategoryCode) then
            exit;
        if ItemCategory."DOPSWHS LP No. Series" = SeriesCodeTok then
            exit;
        if ItemCategory."DOPSWHS LP No. Series" <> '' then
            exit;
        ItemCategory."DOPSWHS LP No. Series" := SeriesCodeTok;
        ItemCategory.Modify();
    end;
}
