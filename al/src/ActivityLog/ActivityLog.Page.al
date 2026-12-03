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
                field("Logged At"; Rec."Logged At") { ApplicationArea = All; ToolTip = 'BC saatiyle işlem zamanı.'; }
                field("Operator Code"; Rec."Operator Code") { ApplicationArea = All; ToolTip = 'Operatörün değişmez kodu; etiketlerde de bu kod yazar.'; StyleExpr = 'Strong'; }
                field("Operator Name"; Rec."Operator Name") { ApplicationArea = All; ToolTip = 'Operatörün adı.'; }
                field("Terminal Code"; Rec."Terminal Code") { ApplicationArea = All; ToolTip = 'İşlemin yapıldığı terminal.'; }
                field("Source"; Rec."Source") { ApplicationArea = All; ToolTip = 'Tuş, terminal işlemi, etiket, ShopFloor ya da BC hareketi.'; }
                field("Screen Title"; Rec."Screen Title") { ApplicationArea = All; ToolTip = 'Operatörün bulunduğu terminal ekranı.'; }
                field("Action Text"; Rec."Action Text") { ApplicationArea = All; ToolTip = 'Operatörün bastığı tuş ya da yaptığı işlem.'; StyleExpr = RowStyle; }
                field("Result"; Rec."Result") { ApplicationArea = All; ToolTip = 'İşlemin sonucu.'; StyleExpr = RowStyle; }
                field("Error Text"; Rec."Error Text") { ApplicationArea = All; ToolTip = 'İşlem hata aldıysa operatörün gördüğü hata.'; StyleExpr = RowStyle; }
                field("Document No."; Rec."Document No.") { ApplicationArea = All; ToolTip = 'Belge ya da kayıt.'; }
                field("Item No."; Rec."Item No.") { ApplicationArea = All; ToolTip = 'Ürün.'; }
                field("Lot No."; Rec."Lot No.") { ApplicationArea = All; ToolTip = 'Lot.'; }
                field("From Bin"; Rec."From Bin") { ApplicationArea = All; ToolTip = 'Kaynak raf.'; }
                field("To Bin"; Rec."To Bin") { ApplicationArea = All; ToolTip = 'Hedef raf.'; }
                field("Quantity"; Rec."Quantity") { ApplicationArea = All; ToolTip = 'Miktar; baskıda kopya sayısı.'; }
                field("Unit of Measure"; Rec."Unit of Measure") { ApplicationArea = All; ToolTip = 'Birim.'; }
                field("LP No."; Rec."LP No.") { ApplicationArea = All; ToolTip = 'LP.'; }
                field("Printer Code"; Rec."Printer Code") { ApplicationArea = All; ToolTip = 'Baskının gönderildiği yazıcı.'; }
                field("BC Location Code"; Rec."BC Location Code") { ApplicationArea = All; ToolTip = 'Hareketin lokasyonu.'; }
                field("Details"; Rec."Details") { ApplicationArea = All; ToolTip = 'İşlemle gönderilen diğer bilgiler.'; }
                field("BC User ID"; Rec."BC User ID") { ApplicationArea = All; ToolTip = 'BC oturumu; terminalde ortak hesaptır.'; }
                field("Source Entry No."; Rec."Source Entry No.") { ApplicationArea = All; ToolTip = 'Hareketin kayıt numarası.'; BlankZero = true; }
                field("Device Time"; Rec."Device Time") { ApplicationArea = All; ToolTip = 'Terminalin saati.'; Visible = false; }
                field("Operator"; Rec."Operator") { ApplicationArea = All; ToolTip = 'Terminale giriş adı.'; Visible = false; }
                field("Action"; Rec."Action") { ApplicationArea = All; ToolTip = 'Teknik işlem adı.'; Visible = false; }
                field("Screen"; Rec."Screen") { ApplicationArea = All; ToolTip = 'Teknik ekran adı.'; Visible = false; }
                field("App Version"; Rec."App Version") { ApplicationArea = All; ToolTip = 'Uygulama sürümü.'; }
                field("Entry No."; Rec."Entry No.") { ApplicationArea = All; ToolTip = 'Kayıt numarası.'; Visible = false; }
            }
        }
    }

    views
    {
        view(Terminal) { Caption = 'Terminal işlemleri'; Filters = where(Source = const(Terminal)); }
        view(Buttons) { Caption = 'Basılan tuşlar'; Filters = where(Source = const(Button)); }
        view(Labels) { Caption = 'Basılan etiketler'; Filters = where(Source = const(Label)); }
        view(Errors) { Caption = 'Hata alan işlemler'; Filters = where(Result = const('HATA')); }
        view(ShopFloor) { Caption = 'ShopFloor'; Filters = where(Source = const(ShopFloor)); }
        view(Warehouse) { Caption = 'Depo hareketleri'; Filters = where(Source = const(Warehouse)); }
        view(Item) { Caption = 'Stok hareketleri'; Filters = where(Source = const(Item)); }
        view(LP) { Caption = 'LP hareketleri'; Filters = where(Source = const(LP)); }
    }

    trigger OnAfterGetRecord()
    begin
        RowStyle := 'Standard';
        if Rec.Result = 'HATA' then
            RowStyle := 'Unfavorable';
    end;

    var
        RowStyle: Text;
}
