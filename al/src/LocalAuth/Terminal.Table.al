table 72321 "DOPSWHS WMS Terminal"
{
    Caption = 'WMS Terminal';
    DataClassification = CustomerContent;
    LookupPageId = "DOPSWHS Local User List";
    fields
    {
        field(1; Code; Code[20]) { Caption = 'Terminal Adı'; NotBlank = true; }
        field(2; Disabled; Boolean) { Caption = 'Devre Dışı'; }
        // DKC'den (3 Ara 2026): terminale gönderilen üretim emirleri yalnız işaretli terminallerde görünür.
        // Hiçbir terminal işaretli değilse gönderilen emirleri bütün terminaller görür.
        field(5; "Shows Production Orders"; Boolean) { Caption = 'Üretim Emirlerini Görür'; }
        // "Terminale Gönder" hangi terminale diye sorar; listede terminalin ismi ve fabrikadaki yeri görünür.
        field(6; Name; Text[50]) { Caption = 'İsim'; }
        field(7; Place; Text[50]) { Caption = 'Konum'; }
        field(3; "Label Printer Code"; Code[20])
        {
            Caption = 'Etiket Yazıcısı';
            TableRelation = "DOPSWHS Printer".Code where(Active = const(true), Format = const(ZPL));
        }
        field(4; "Document Printer Code"; Code[20])
        {
            Caption = 'Belge Yazıcısı';
            TableRelation = "DOPSWHS Printer".Code where(Active = const(true), Format = const(PDF));
        }
    }
    keys { key(PK; Code) { Clustered = true; } }
    trigger OnDelete()
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        LocalUser.SetRange("Terminal Code", Code);
        if not LocalUser.IsEmpty() then
            Error('Önce terminalin kullanıcılarını başka bir terminale taşıyın.');
    end;
}
