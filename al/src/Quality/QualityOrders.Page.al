page 72205 "DOPSWHS Quality Orders"
{
    Caption = 'Kalite Kayıtları', Locked = true;
    PageType = List;
    ApplicationArea = All;
    UsageCategory = Lists;
    SourceTable = "DOPSWHS Quality Order";
    SourceTableView = sorting("No.") order(descending);
    InsertAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Lines)
            {
                field(Status; Rec.Status) { ApplicationArea = All; StyleExpr = StatusStyle; ToolTip = 'Geçti dışındaki durumlarda lot yalnız karantina rafına taşınabilir ve sevk edilemez.', Locked = true; }
                field("No."; Rec."No.") { ApplicationArea = All; Editable = false; ToolTip = 'Kalite kaydı numarası.', Locked = true; }
                field("Source Type"; Rec."Source Type") { ApplicationArea = All; Editable = false; ToolTip = 'Kaydı açan işlem.', Locked = true; }
                field("Source No."; Rec."Source No.") { ApplicationArea = All; Editable = false; ToolTip = 'Mal kabul ya da çıktı belge numarası.', Locked = true; }
                field("Order No."; Rec."Order No.") { ApplicationArea = All; ToolTip = 'Satınalma siparişi ya da üretim emri.', Locked = true; }
                field("Item No."; Rec."Item No.") { ApplicationArea = All; Editable = false; ToolTip = 'Ürün.', Locked = true; }
                field("Item Description"; Rec."Item Description") { ApplicationArea = All; Editable = false; ToolTip = 'Ürün açıklaması.', Locked = true; }
                field("Lot No."; Rec."Lot No.") { ApplicationArea = All; Editable = false; ToolTip = 'Lot.', Locked = true; }
                field(Quantity; Rec.Quantity) { ApplicationArea = All; Editable = false; ToolTip = 'Gelen miktar (temel birim).', Locked = true; }
                field("Unit of Measure Code"; Rec."Unit of Measure Code") { ApplicationArea = All; ToolTip = 'Birim.', Locked = true; }
                field("Location Code"; Rec."Location Code") { ApplicationArea = All; Editable = false; ToolTip = 'Lokasyon.', Locked = true; }
                field("Result Notes"; Rec."Result Notes") { ApplicationArea = All; ToolTip = 'Kalite notu. Reddetmeden önce nedeni buraya yazın.', Locked = true; }
                field(Inspector; Rec.Inspector) { ApplicationArea = All; Editable = false; ToolTip = 'Kararı veren.', Locked = true; }
                field("Inspected DateTime"; Rec."Inspected DateTime") { ApplicationArea = All; Editable = false; ToolTip = 'Karar zamanı.', Locked = true; }
                field("Created DateTime"; Rec."Created DateTime") { ApplicationArea = All; Editable = false; ToolTip = 'Kaydın açıldığı zaman.', Locked = true; }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(PassAction)
            {
                Caption = 'Onayla', Locked = true;
                ToolTip = 'Seçilen lotlar serbest kalır: istenen rafa taşınabilir ve sevk edilebilir.', Locked = true;
                ApplicationArea = All;
                Image = Approve;
                trigger OnAction()
                begin
                    Decide(true);
                end;
            }
            action(FailAction)
            {
                Caption = 'Reddet', Locked = true;
                ToolTip = 'Seçilen lotlar yalnız karantina rafında kalabilir ve sevk edilemez. Önce Not alanına nedeni yazın.', Locked = true;
                ApplicationArea = All;
                Image = Reject;
                trigger OnAction()
                begin
                    Decide(false);
                end;
            }
        }
        area(Promoted)
        {
            actionref(PassRef; PassAction) { }
            actionref(FailRef; FailAction) { }
        }
    }

    views
    {
        view(OpenView) { Caption = 'Bekleyenler', Locked = true; Filters = where(Status = filter(Open | InProgress)); }
        view(FailedView) { Caption = 'Reddedilenler', Locked = true; Filters = where(Status = const(Failed)); }
    }

    trigger OnAfterGetRecord()
    begin
        case Rec.Status of
            Rec.Status::Passed, Rec.Status::Closed:
                StatusStyle := 'Favorable';
            Rec.Status::Failed:
                StatusStyle := 'Unfavorable';
            else
                StatusStyle := 'Ambiguous';
        end;
    end;

    local procedure Decide(Pass: Boolean)
    var
        Selected: Record "DOPSWHS Quality Order";
        Mgmt: Codeunit "DOPSWHS Quality Mgmt";
        Inspector: Code[50];
    begin
        CurrPage.SaveRecord();
        CurrPage.SetSelectionFilter(Selected);
        Inspector := CopyStr(UserId(), 1, MaxStrLen(Inspector));
        if Selected.FindSet(true) then
            repeat
                if Pass then
                    Mgmt.Pass(Selected, Inspector, Selected."Result Notes")
                else begin
                    if Selected."Result Notes" = '' then
                        Error('%1: red nedenini Not alanına yazın.', Selected."No.");
                    Mgmt.Fail(Selected, Inspector, '', Selected."Result Notes", '');
                end;
            until Selected.Next() = 0;
        CurrPage.Update(false);
    end;

    var
        StatusStyle: Text;
}
