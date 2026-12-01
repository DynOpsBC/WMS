pageextension 72326 "DOPSWHS Prod Order List Ext" extends "Released Production Orders"
{
    layout
    {
        addafter(Description)
        {
            field("DOPSWHS Sent to Terminal"; Rec."DOPSWHS Sent to Terminal") { ApplicationArea = All; ToolTip = 'Emrin el terminaline gönderilip gönderilmediği.', Locked = true; }
            field("DOPSWHS Sent At"; Rec."DOPSWHS Sent At") { ApplicationArea = All; ToolTip = 'Emrin terminale ne zaman gönderildiği.', Locked = true; }
            field("DOPSWHS Sent By"; Rec."DOPSWHS Sent By") { ApplicationArea = All; ToolTip = 'Emri terminale kimin gönderdiği.', Locked = true; }
        }
    }

    actions
    {
        addlast(Processing)
        {
            action("DOPSWHS Terminal Send")
            {
                ApplicationArea = All;
                Caption = 'Terminale Gönder', Locked = true;
                ToolTip = 'Seçilen emirler el terminalinde Üretim Çıktısı ekranında görünür.', Locked = true;
                Image = SendTo;

                trigger OnAction()
                var
                    Selected: Record "Production Order";
                    TerminalSend: Codeunit "DOPSWHS Terminal Send";
                    Changed: Integer;
                begin
                    CurrPage.SetSelectionFilter(Selected);
                    Changed := TerminalSend.Send(Selected);
                    CurrPage.Update(false);
                    Message('%1 emir terminale gönderildi.', Changed);
                end;
            }
            action("DOPSWHS Terminal Recall")
            {
                ApplicationArea = All;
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
}
