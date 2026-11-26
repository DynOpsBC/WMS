/// <summary>Customer portal links: one per customer. Create it, hand the link to the customer, switch it off when needed.</summary>
page 72132 "DOPSWHS Svc Portal Access"
{
    PageType = List;
    SourceTable = "DOPSWHS Svc Portal Access";
    Caption = 'Service Portal Access';
    ApplicationArea = DOPSWHSService;
    UsageCategory = Administration;
    DelayedInsert = true;

    layout
    {
        area(Content)
        {
            repeater(Links)
            {
                field("Customer No."; Rec."Customer No.") { ApplicationArea = All; ToolTip = 'The customer who gets a portal link. A link is created as soon as the line is entered.'; }
                field("Customer Name"; Rec."Customer Name") { ApplicationArea = All; ToolTip = 'The name of the customer.'; }
                field(Active; Rec.Active) { ApplicationArea = All; ToolTip = 'Switch off to close the link at once; the customer then sees that the link is no longer valid.'; }
                field(Link; LinkText) { ApplicationArea = All; Caption = 'Link'; Editable = false; ExtendedDatatype = URL; ToolTip = 'The link to send to the customer. Whoever has it sees the service orders of this customer, so send it only to the customer.'; }
                field("Created At"; Rec."Created At") { ApplicationArea = All; ToolTip = 'When the current link was created.'; }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(ShowLink)
            {
                ApplicationArea = All;
                Caption = 'Show Link';
                Image = Link;
                ToolTip = 'Show the link of the selected customer so that you can copy it.';

                trigger OnAction()
                begin
                    Rec.TestField("Customer No.");
                    Message(LinkMsg, Rec."Customer No.", LinkOrToken());
                end;
            }
            action(RenewLink)
            {
                ApplicationArea = All;
                Caption = 'Renew Link';
                Image = Refresh;
                ToolTip = 'Create a new link for the selected customer. The old link stops working.';

                trigger OnAction()
                begin
                    Rec.TestField("Customer No.");
                    if not Confirm(RenewQst, false, Rec."Customer No.") then
                        exit;
                    Rec.NewToken();
                    Rec.Modify(true);
                    CurrPage.Update(false);
                end;
            }
            action(Setup)
            {
                ApplicationArea = All;
                Caption = 'Service Terminal Setup';
                Image = Setup;
                RunObject = page "DOPSWHS Service Setup";
                ToolTip = 'Switch the customer portal on or off and enter the address of the portal.';
            }
        }
        area(Promoted)
        {
            group(Category_Process)
            {
                Caption = 'Process';
                actionref(ShowLink_Promoted; ShowLink) { }
                actionref(RenewLink_Promoted; RenewLink) { }
            }
        }
    }

    trigger OnAfterGetRecord()
    begin
        LinkText := LinkOrToken();
    end;

    trigger OnNewRecord(BelowxRec: Boolean)
    begin
        LinkText := '';
    end;

    local procedure LinkOrToken(): Text
    var
        Portal: Codeunit "DOPSWHS Service Portal";
        Link: Text;
    begin
        Link := Portal.LinkOf(Rec);
        if Link <> '' then
            exit(Link);
        // No portal address in the setup yet: the token is what the link ends with.
        exit(Rec.TokenText());
    end;

    var
        LinkText: Text;
        LinkMsg: Label 'Portal link of customer %1:\\%2', Comment = '%1 = customer no., %2 = link';
        RenewQst: Label 'Create a new link for customer %1? The link the customer has now stops working.', Comment = '%1 = customer no.';
}
