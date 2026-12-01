/// <summary>
/// El terminalinde yapılan her işlemin kaydı: hangi operatör, hangi terminalde,
/// ne zaman, hangi belgede, hangi ürün/lot/raf/miktarla ne yaptı. Terminal her
/// başarılı işlemden sonra activityLogs API'sine bir satır yazar. Kayıtlar
/// değiştirilemez ve silinemez (kilit: codeunit 72304). BC'de deftere işlenen her
/// depo, stok ve LP hareketi de kaynağı ne olursa olsun buraya yazılır.
/// </summary>
table 72300 "DOPSWHS Activity Log"
{
    Caption = 'WMS İşlem Günlüğü';
    DataClassification = CustomerContent;
    LookupPageId = "DOPSWHS Activity Log";
    DrillDownPageId = "DOPSWHS Activity Log";
    // ShopFloor (ayrı uygulama, bağımlılık yok) başlat/durdur/bitir satırı ekleyebilsin.
    InherentPermissions = I;
    InherentEntitlements = I;

    fields
    {
        field(1; "Entry No."; BigInteger) { Caption = 'Kayıt No.'; AutoIncrement = true; }
        field(2; "Logged At"; DateTime) { Caption = 'Tarih ve Saat'; Editable = false; }
        field(3; Operator; Code[20]) { Caption = 'Operatör'; DataClassification = EndUserIdentifiableInformation; }
        field(4; "Operator Name"; Text[100]) { Caption = 'Operatör Adı'; DataClassification = EndUserIdentifiableInformation; }
        field(5; "Terminal Code"; Code[20]) { Caption = 'Terminal'; }
        field(6; "BC User ID"; Code[50]) { Caption = 'BC Kullanıcısı'; DataClassification = EndUserIdentifiableInformation; Editable = false; }
        field(10; "Action"; Text[80]) { Caption = 'İşlem'; }
        field(11; Screen; Text[50]) { Caption = 'Ekran'; }
        field(12; "Document No."; Code[40]) { Caption = 'Belge No.'; }
        field(13; "Item No."; Code[20]) { Caption = 'Ürün No.'; TableRelation = Item; ValidateTableRelation = false; }
        field(14; "Lot No."; Code[50]) { Caption = 'Lot No.'; }
        field(15; "From Bin"; Code[20]) { Caption = 'Kaynak Raf'; }
        field(16; "To Bin"; Code[20]) { Caption = 'Hedef Raf'; }
        field(17; Quantity; Decimal) { Caption = 'Miktar'; DecimalPlaces = 0 : 5; }
        field(18; "Unit of Measure"; Code[10]) { Caption = 'Birim'; }
        field(19; "LP No."; Code[20]) { Caption = 'LP No.'; }
        field(20; Details; Text[250]) { Caption = 'Ayrıntı'; }
        field(21; "App Version"; Text[30]) { Caption = 'Uygulama Sürümü'; }
        field(22; "Device Time"; DateTime) { Caption = 'Cihaz Saati'; }
        field(23; Source; Enum "DOPSWHS Activity Log Source") { Caption = 'Kaynak'; Editable = false; }
        field(24; "Client Id"; Guid) { Caption = 'Terminal Kayıt Kimliği'; Editable = false; }
        field(26; "Operator Code"; Code[6]) { Caption = 'Operatör Kodu'; }
        field(27; Result; Text[10]) { Caption = 'Sonuç'; }
        field(28; "Error Text"; Text[250]) { Caption = 'Hata'; }
        field(29; "Action Text"; Text[150]) { Caption = 'Ne Yaptı'; }
        field(30; "Screen Title"; Text[50]) { Caption = 'Terminal Ekranı'; }
        field(31; "Printer Code"; Code[20]) { Caption = 'Yazıcı'; }
        field(32; "BC Location Code"; Code[10]) { Caption = 'Lokasyon'; }
        field(25; "Source Entry No."; Integer) { Caption = 'Kaynak Hareket No.'; Editable = false; }
    }

    keys
    {
        key(PK; "Entry No.") { Clustered = true; }
        key(ByTime; "Logged At") { }
        key(ByOperator; Operator, "Logged At") { }
        key(ByDocument; "Document No.", "Logged At") { }
        key(ByOperatorCode; "Operator Code", "Logged At") { }
        key(BySource; Source, "Logged At") { }
        key(ByClient; "Client Id") { }
        key(ByItem; "Item No.", "Logged At") { }
    }

    trigger OnInsert()
    var
        LocalUser: Record "DOPSWHS Local User";
    begin
        // Operatör kodu cihazdan alınmaz; kullanıcı adından BC'de bulunur.
        if Operator <> '' then
            if ReadOperator(LocalUser) then begin
                "Operator Code" := LocalUser."Operator Code";
                "Operator Name" := LocalUser."Display Name";
            end else
                "Operator Code" := '';
        "Logged At" := CurrentDateTime();
        "BC User ID" := CopyStr(UserId(), 1, MaxStrLen("BC User ID"));
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Local User", 'R')]
    local procedure ReadOperator(var LocalUser: Record "DOPSWHS Local User"): Boolean
    begin
        exit(LocalUser.Get(Operator));
    end;
}
