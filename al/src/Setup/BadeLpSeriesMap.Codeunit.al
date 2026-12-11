/// <summary>
/// BADE (11 Ara 2026, Merve): madde kategorisi → LP numara serisi eşlemesi, şirkete göre.
///   Kategori          BS Üretim   BS Group
///   FİNAL ÜRÜN        UMLP        GMLP
///   HAMMADDE          HLP         GHLP
///   PRİMER AMBALAJ    ULP         LP
///   SARF MALZEME      USLP        GSLP
///   SEKONDER AMBALAJ  ULP         LP
///   YARI MAMUL        UYLP        GYLP
///   YARI MAMUL FASON  UYLP        GYLP
/// Numara serisi yoksa KOD+000001'den başlayan seri açılır (aralıkları müşteri belirler; var olan
/// seriye dokunulmaz). Kategori yoksa atlanır. Yalnız bu iki şirkette çalışır.
/// </summary>
codeunit 72441 "DOPSWHS BADE LP Series Map"
{
    Permissions =
        tabledata "No. Series" = rim,
        tabledata "No. Series Line" = rim,
        tabledata "Item Category" = rm;

    var
        BsUretimCompanyTok: Label 'Academy Kozmetik San.Tic.A.Ş.', Locked = true;
        BsGroupCompanyTok: Label 'BS İlaç Kozmetik San.Tic.A.Ş.', Locked = true;

    procedure Apply()
    begin
        case CompanyName() of
            BsUretimCompanyTok:
                begin
                    Map('FİNAL ÜRÜN', 'UMLP');
                    Map('HAMMADDE', 'HLP');
                    Map('PRİMER AMBALAJ', 'ULP');
                    Map('SARF MALZEME', 'USLP');
                    Map('SEKONDER AMBALAJ', 'ULP');
                    Map('YARI MAMUL', 'UYLP');
                    Map('YARI MAMUL FASON', 'UYLP');
                end;
            BsGroupCompanyTok:
                begin
                    Map('FİNAL ÜRÜN', 'GMLP');
                    Map('HAMMADDE', 'GHLP');
                    Map('PRİMER AMBALAJ', 'LP');
                    Map('SARF MALZEME', 'GSLP');
                    Map('SEKONDER AMBALAJ', 'LP');
                    Map('YARI MAMUL', 'GYLP');
                    Map('YARI MAMUL FASON', 'GYLP');
                end;
        end;
    end;

    local procedure Map(CategoryCode: Code[20]; SeriesCode: Code[20])
    var
        ItemCategory: Record "Item Category";
    begin
        if not ItemCategory.Get(CategoryCode) then
            exit;
        EnsureSeries(SeriesCode);
        if ItemCategory."DOPSWHS LP No. Series" = SeriesCode then
            exit;
        ItemCategory."DOPSWHS LP No. Series" := SeriesCode;
        ItemCategory.Modify();
    end;

    local procedure EnsureSeries(SeriesCode: Code[20])
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if not NoSeries.Get(SeriesCode) then begin
            NoSeries.Init();
            NoSeries.Code := SeriesCode;
            NoSeries.Description := CopyStr(SeriesCode + ' LP', 1, MaxStrLen(NoSeries.Description));
            NoSeries."Default Nos." := true;
            NoSeries."Manual Nos." := false;
            NoSeries.Insert();
        end;
        NoSeriesLine.SetRange("Series Code", SeriesCode);
        if not NoSeriesLine.IsEmpty() then
            exit;
        NoSeriesLine.Init();
        NoSeriesLine."Series Code" := SeriesCode;
        NoSeriesLine."Line No." := 10000;
        NoSeriesLine."Starting No." := CopyStr(SeriesCode + '000001', 1, MaxStrLen(NoSeriesLine."Starting No."));
        NoSeriesLine."Increment-by No." := 1;
        NoSeriesLine.Open := true;
        NoSeriesLine.Insert();
    end;
}
