/// <summary>
/// "Terminale Gönder" düğmesinin açtığı liste: yalnız açık ve "Üretim Emirlerini Görür" işaretli
/// terminaller. Bir ya da birkaç satır seçilip Tamam denir; emir seçilen terminallere gönderilir.
/// </summary>
page 72328 "DOPSWHS Terminal Send Pick"
{
    PageType = List;
    SourceTable = "DOPSWHS WMS Terminal";
    SourceTableView = where("Shows Production Orders" = const(true), Disabled = const(false));
    Caption = 'Emir hangi terminale gönderilsin?', Locked = true;
    ApplicationArea = All;
    UsageCategory = None;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Terminals)
            {
                field(Code; Rec.Code) { ApplicationArea = All; ToolTip = 'Terminal kodu. Birden fazla terminale göndermek için satırları birlikte seçin.', Locked = true; }
                field(Name; Rec.Name) { ApplicationArea = All; ToolTip = 'Terminale verilen isim.', Locked = true; }
                field(Place; Rec.Place) { ApplicationArea = All; ToolTip = 'Terminalin fabrikada bulunduğu yer.', Locked = true; }
            }
        }
    }

    procedure GetSelected(var Terminal: Record "DOPSWHS WMS Terminal")
    begin
        CurrPage.SetSelectionFilter(Terminal);
    end;
}
