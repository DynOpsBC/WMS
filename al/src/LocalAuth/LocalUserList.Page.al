page 72285 "DOPSWHS Local User List"
{
    PageType = List;
    SourceTable = "DOPSWHS Local User";
    SourceTableView = sorting("Operator Code");
    Caption = 'WMS Operatörleri';
    ApplicationArea = All;
    UsageCategory = Lists;
    CardPageId = "DOPSWHS Local User Card";
    Editable = false;
    InsertAllowed = false;
    DeleteAllowed = false;
    AdditionalSearchTerms = 'WMS kullanıcıları, operatör kodu, OP0000, terminal kullanıcıları';

    layout
    {
        area(Content)
        {
            repeater(Group)
            {
                field("Operator Code"; Rec."Operator Code") { ApplicationArea = All; StyleExpr = 'Strong'; ToolTip = 'Etiketlerde ve işlem günlüğünde görünen değişmez kod.'; }
                field("Display Name"; Rec."Display Name") { ApplicationArea = All; ToolTip = 'Operatörün adı.'; }
                field("Department"; Rec."Department") { ApplicationArea = All; ToolTip = 'Operatörün bölümü.'; }
                field("Username"; Rec.Username) { ApplicationArea = All; ToolTip = 'Terminale giriş adı.'; }
                field("Default Location Code"; Rec."Default Location Code") { ApplicationArea = All; ToolTip = 'Çalıştığı lokasyon.'; }
                field("Disabled"; Rec.Disabled) { ApplicationArea = All; ToolTip = 'Kapalı kullanıcı terminale giremez.'; }
                field("Last Login DateTime"; Rec."Last Login DateTime") { ApplicationArea = All; ToolTip = 'Son giriş zamanı.'; }
                field("Failed Login Count"; Rec."Failed Login Count") { ApplicationArea = All; ToolTip = 'Son başarılı girişten sonraki hatalı denemeler.'; }
            }
        }
    }

    actions
    {
        area(Navigation)
        {
            action(Log)
            {
                Caption = 'İşlem Günlüğü';
                Image = Log;
                ApplicationArea = All;
                Promoted = true;
                PromotedCategory = Process;
                ToolTip = 'Seçili operatörün terminalde yaptığı her şeyi gösterir.';
                RunObject = page "DOPSWHS Activity Log";
                RunPageLink = "Operator Code" = field("Operator Code");
            }
        }
    }
}
