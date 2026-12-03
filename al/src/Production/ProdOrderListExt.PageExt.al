pageextension 72326 "DOPSWHS Prod Order List Ext" extends "Released Production Orders"
{
    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; alan/düğme gizli. Veri ve API yerinde durur.
    layout
    {
        addafter(Description)
        {
            field("DOPSWHS Sent to Terminal"; Rec."DOPSWHS Sent to Terminal") { ApplicationArea = All; Visible = false; ToolTip = 'Emrin el terminaline gönderilip gönderilmediği.', Locked = true; }
            field("DOPSWHS Sent Terminal"; SentTerminalText) { ApplicationArea = All; Visible = false; Caption = 'Gönderilen Terminal', Locked = true; Editable = false; ToolTip = 'Emrin hangi üretim terminallerine gönderildiği. Hepsi: bütün üretim terminalleri.', Locked = true; }
            field("DOPSWHS Sent At"; Rec."DOPSWHS Sent At") { ApplicationArea = All; Visible = false; ToolTip = 'Emrin terminale ne zaman gönderildiği.', Locked = true; }
            field("DOPSWHS Sent By"; Rec."DOPSWHS Sent By") { ApplicationArea = All; Visible = false; ToolTip = 'Emri terminale kimin gönderdiği.', Locked = true; }
        }
    }

    actions
    {
        addlast(Processing)
        {
            action("DOPSWHS Terminal Send")
            {
                ApplicationArea = All;
                Visible = false;
                Caption = 'Terminale Gönder', Locked = true;
                ToolTip = 'Seçilen emirler el terminalinde Üretim Çıktısı ekranında görünür. Birden fazla üretim terminali varsa terminal listesi açılır; bir ya da birkaç terminal seçilir, emir yalnız onlarda görünür. Yeniden gönderince terminal değişir.', Locked = true;
                Image = SendTo;

                trigger OnAction()
                var
                    Selected: Record "Production Order";
                    TerminalSend: Codeunit "DOPSWHS Terminal Send";
                begin
                    CurrPage.SetSelectionFilter(Selected);
                    TerminalSend.SendOrRecall(Selected);
                    CurrPage.Update(false);
                end;
            }
            action("DOPSWHS Terminal Recall")
            {
                ApplicationArea = All;
                Visible = false;
                Caption = 'Terminalden Geri Al', Locked = true;
                ToolTip = 'Seçilen emirler el terminalinde görünmez ve terminalden çıktı bildirilemez.', Locked = true;
                Image = Undo;

                trigger OnAction()
                var
                    Selected: Record "Production Order";
                    TerminalSend: Codeunit "DOPSWHS Terminal Send";
                    Changed: Integer;
                begin
                    CurrPage.SetSelectionFilter(Selected);
                    Changed := TerminalSend.Recall(Selected);
                    CurrPage.Update(false);
                    Message('%1 emir terminalden geri alındı.', Changed);
                end;
            }
        }
        addlast(Category_Process)
        {
            actionref("DOPSWHS Terminal Send Ref"; "DOPSWHS Terminal Send") { }
            actionref("DOPSWHS Terminal Recall Ref"; "DOPSWHS Terminal Recall") { }
        }
    }

    trigger OnAfterGetRecord()
    var
        TerminalSend: Codeunit "DOPSWHS Terminal Send";
    begin
        SentTerminalText := TerminalSend.TargetText(Rec);
    end;

    var
        SentTerminalText: Text;
}
