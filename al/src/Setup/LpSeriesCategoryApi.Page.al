/// <summary>
/// Salt okunur: madde kategorilerinin LP numara serisi ve o serinin açık satırı
/// (başlangıç / bitiş / son kullanılan). Kurulumun uzaktan doğrulanması için.
/// </summary>
page 72443 "DOPSWHS LP Series Category API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'lpSeriesCategory';
    EntitySetName = 'lpSeriesCategories';
    SourceTable = "Item Category";
    ODataKeyFields = SystemId;
    Caption = 'WMS LP Series by Item Category API';
    ApplicationArea = All;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    DataAccessIntent = ReadOnly;

    layout
    {
        area(Content)
        {
            repeater(Records)
            {
                field(id; Rec.SystemId) { }
                field(code; Rec.Code) { }
                field(parentCategory; Rec."Parent Category") { }
                field(lpNoSeries; Rec."DOPSWHS LP No. Series") { }
                field(seriesStartingNo; SeriesStartingNo) { }
                field(seriesEndingNo; SeriesEndingNo) { }
                field(seriesLastNoUsed; SeriesLastNoUsed) { }
            }
        }
    }

    var
        SeriesStartingNo: Code[20];
        SeriesEndingNo: Code[20];
        SeriesLastNoUsed: Code[20];

    trigger OnAfterGetRecord()
    var
        NoSeriesLine: Record "No. Series Line";
    begin
        Clear(SeriesStartingNo);
        Clear(SeriesEndingNo);
        Clear(SeriesLastNoUsed);
        if Rec."DOPSWHS LP No. Series" = '' then
            exit;
        NoSeriesLine.SetRange("Series Code", Rec."DOPSWHS LP No. Series");
        NoSeriesLine.SetRange(Open, true);
        if NoSeriesLine.FindFirst() then begin
            SeriesStartingNo := NoSeriesLine."Starting No.";
            SeriesEndingNo := NoSeriesLine."Ending No.";
            SeriesLastNoUsed := NoSeriesLine."Last No. Used";
        end;
    end;
}
