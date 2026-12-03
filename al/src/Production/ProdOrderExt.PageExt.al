pageextension 72308 "DOPSWHS Prod Order Ext" extends "Released Production Order"
{
    // Element 4 (4 Ara 2026, kullanıcı kararı): WMS'de üretim çıktısı kullanılmıyor; alan/düğme gizli. Veri ve API yerinde durur.
    layout
    {
        addlast(General)
        {
            field("DOPSWHS Sent to Terminal"; Rec."DOPSWHS Sent to Terminal") { ApplicationArea = All; Visible = false; ToolTip = 'Emrin el terminaline gönderilip gönderilmediği.', Locked = true; }
            field("DOPSWHS Sent Terminal"; SentTerminalText) { ApplicationArea = All; Visible = false; Caption = 'Gönderilen Terminal', Locked = true; Editable = false; ToolTip = 'Emrin hangi üretim terminallerine gönderildiği. Hepsi: bütün üretim terminalleri.', Locked = true; }
            field("DOPSWHS Sent At"; Rec."DOPSWHS Sent At") { ApplicationArea = All; Visible = false; ToolTip = 'Emrin terminale ne zaman gönderildiği.', Locked = true; }
            field("DOPSWHS Sent By"; Rec."DOPSWHS Sent By") { ApplicationArea = All; Visible = false; ToolTip = 'Emri terminale kimin gönderdiği.', Locked = true; }
        }
        addlast(FactBoxes)
        {
            part("DOPSWHS Production LPs"; "DOPSWHS Prod LP Factbox")
            {
                ApplicationArea = All;
                Caption = 'Mobile Production LPs';
                SubPageLink = "Assigned Document No." = field("No.");
            }
        }
    }

    actions
    {
        addlast(Category_Process)
        {
            actionref("DOPSWHS Terminal Send Ref"; "DOPSWHS Terminal Send") { }
            actionref("DOPSWHS Terminal Recall Ref"; "DOPSWHS Terminal Recall") { }
        }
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
                    CurrPage.SaveRecord();
                    Selected.SetRange(Status, Rec.Status);
                    Selected.SetRange("No.", Rec."No.");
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
                    CurrPage.SaveRecord();
                    Selected.SetRange(Status, Rec.Status);
                    Selected.SetRange("No.", Rec."No.");
                    Changed := TerminalSend.Recall(Selected);
                    CurrPage.Update(false);
                    Message('%1 emir terminalden geri alındı.', Changed);
                end;
            }
            group("DOPSWHS Mobile")
            {
                Caption = 'DOPSWHS Mobile';

                action("DOPSWHS Mobile Consume")
                {
                    ApplicationArea = All;
                    Caption = 'Mobile Consume';
                    Image = ConsumptionJournal;

                    trigger OnAction()
                    begin
                        Message('Use the DOPSWHS mobile app Consume flow for production order %1.', Rec."No.");
                    end;
                }
                action("DOPSWHS Mobile Output")
                {
                    ApplicationArea = All;
                    Caption = 'Mobile Output';
                    Image = OutputJournal;

                    trigger OnAction()
                    begin
                        Message('Use the DOPSWHS mobile app Output flow for production order %1.', Rec."No.");
                    end;
                }
            }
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
