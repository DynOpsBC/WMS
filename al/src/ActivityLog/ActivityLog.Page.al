page 72300 "DOPSWHS Activity Log"
{
    Caption = 'WMS İşlem Günlüğü';
    PageType = List;
    SourceTable = "DOPSWHS Activity Log";
    SourceTableView = sorting("Entry No.") order(descending);
    ApplicationArea = All;
    UsageCategory = History;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    AdditionalSearchTerms = 'WMS İşlem Günlüğü, terminal log, operator log, kim ne yaptı';

    layout
    {
        area(Content)
        {
            repeater(Lines)
            {
                field("Logged At"; Rec."Logged At") { ApplicationArea = All; ToolTip = 'İşlemin Business Central''a yazıldığı zaman.'; }
                field(Source; Rec.Source) { ApplicationArea = All; ToolTip = 'Terminalden gönderilen işlem ya da BC''de deftere işlenen hareket.'; }
                field("Operator Name"; Rec."Operator Name") { ApplicationArea = All; ToolTip = 'El terminalinde oturum açmış operatör.'; }
                field(Operator; Rec.Operator) { ApplicationArea = All; ToolTip = 'Operatörün WMS kullanıcı kodu.'; }
                field("Terminal Code"; Rec."Terminal Code") { ApplicationArea = All; ToolTip = 'İşlemin yapıldığı el terminali.'; }
                field("Action"; Rec."Action") { ApplicationArea = All; ToolTip = 'Operatörün yaptığı işlem.'; }
                field("Document No."; Rec."Document No.") { ApplicationArea = All; ToolTip = 'İşlemin yapıldığı belge ya da kayıt.'; }
                field("Item No."; Rec."Item No.") { ApplicationArea = All; ToolTip = 'İşlemdeki ürün.'; }
                field("Lot No."; Rec."Lot No.") { ApplicationArea = All; ToolTip = 'İşlemdeki lot.'; }
                field("From Bin"; Rec."From Bin") { ApplicationArea = All; ToolTip = 'Kaynak raf.'; }
                field("To Bin"; Rec."To Bin") { ApplicationArea = All; ToolTip = 'Hedef raf.'; }
                field(Quantity; Rec.Quantity) { ApplicationArea = All; ToolTip = 'İşlemdeki miktar.'; }
                field("Unit of Measure"; Rec."Unit of Measure") { ApplicationArea = All; ToolTip = 'Miktarın birimi.'; }
                field("LP No."; Rec."LP No.") { ApplicationArea = All; ToolTip = 'İşlemdeki LP.'; }
                field("Source Entry No."; Rec."Source Entry No.") { ApplicationArea = All; BlankZero = true; ToolTip = 'Depo, stok ya da LP hareketinin kayıt numarası.'; }
                field(Screen; Rec.Screen) { ApplicationArea = All; ToolTip = 'Terminal işlevinin teknik adı.'; Visible = false; }
                field(Details; Rec.Details) { ApplicationArea = All; ToolTip = 'İşlemle gönderilen diğer bilgiler.'; }
                field("BC User ID"; Rec."BC User ID") { ApplicationArea = All; ToolTip = 'Terminalin Business Central''a bağlandığı hesap; BC hareketinde işlemi yapan BC kullanıcısı.'; }
                field("App Version"; Rec."App Version") { ApplicationArea = All; ToolTip = 'Terminal uygulama sürümü.'; Visible = false; }
                field("Entry No."; Rec."Entry No.") { ApplicationArea = All; ToolTip = 'Kayıt numarası.'; Visible = false; }
            }
        }
    }

    views
    {
        view(Terminal) { Caption = 'Terminal işlemleri'; Filters = where(Source = const(Terminal)); }
        view(Warehouse) { Caption = 'Depo hareketleri'; Filters = where(Source = const(Warehouse)); }
        view(Item) { Caption = 'Stok hareketleri'; Filters = where(Source = const(Item)); }
        view(LP) { Caption = 'LP hareketleri'; Filters = where(Source = const(LP)); }
    }
}
