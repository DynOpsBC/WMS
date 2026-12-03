page 72285 "DOPSWHS Local User List"
{
    PageType = List;
    SourceTable = "DOPSWHS WMS Terminal";
    Caption = 'WMS Terminaller ve Kullanıcılar';
    AdditionalSearchTerms = 'Local WMS Users,terminal,kullanıcı';
    ApplicationArea = All;
    UsageCategory = Lists;
    CardPageId = "DOPSWHS Terminal Card";
    layout
    {
        area(Content)
        {
            repeater(Terminals)
            {
                field(Code; Rec.Code) { ApplicationArea = All; }
                field(Name; Rec.Name) { ApplicationArea = All; Visible = false; ToolTip = 'Terminale verilen isim (örn. Pres Hattı 1). Terminale Gönder penceresinde terminal kodunun yanında görünür.'; }
                field(Place; Rec.Place) { ApplicationArea = All; Visible = false; ToolTip = 'Terminalin fabrikada bulunduğu yer (örn. Üretim holü, paketleme). Terminale Gönder penceresinde görünür.'; }
                field("Label Printer Code"; Rec."Label Printer Code") { ApplicationArea = All; }
                field("Document Printer Code"; Rec."Document Printer Code") { ApplicationArea = All; }
                field("Shows Production Orders"; Rec."Shows Production Orders") { ApplicationArea = All; Visible = false; ToolTip = 'Terminale gönderilen üretim emirleri yalnız bu işaretin açık olduğu terminallerde listelenir. Hiçbir terminalde açık değilse gönderilen emirleri bütün terminaller görür.'; }
                field(Disabled; Rec.Disabled) { ApplicationArea = All; }
            }
        }
    }
    actions
    {
        area(Processing)
        {
            action(CreateManager)
            {
                Caption = 'Yönetici Oluştur';
                ApplicationArea = All;
                Image = New;
                Promoted = true;
                PromotedCategory = Process;
                Enabled = CanManageUsers;
                trigger OnAction()
                var
                    UserDialog: Page "DOPSWHS Create PIN User";
                begin
                    UserDialog.SetManager();
                    if UserDialog.RunModal() = Action::OK then begin
                        UserDialog.CreateUser();
                        ShowManagers();
                    end;
                end;
            }
            action(Managers)
            {
                Caption = 'Yöneticiler';
                ApplicationArea = All;
                Image = Users;
                Promoted = true;
                PromotedCategory = Process;
                trigger OnAction()
                begin
                    ShowManagers();
                end;
            }
            action(ExistingUsers)
            {
                Caption = 'Tüm Kullanıcılar';
                Promoted = true;
                PromotedCategory = Process;
                ApplicationArea = All;
                Image = Users;
                RunObject = page "DOPSWHS Terminal Users";
                ToolTip = 'Mevcut kullanıcıları bir terminale atayın; kullanıcı kodları ve geçmiş işlemleri korunur.';
            }
        }
    }
    trigger OnOpenPage()
    var
        AuthMgt: Codeunit "DOPSWHS Local Auth Mgmt";
    begin
        CanManageUsers := AuthMgt.CanManageLocalUsers();
    end;

    var
        CanManageUsers: Boolean;

    local procedure ShowManagers()
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        LocalUser.SetRange("Terminal Admin", true);
        Page.Run(Page::"DOPSWHS Terminal Users", LocalUser);
    end;
}
