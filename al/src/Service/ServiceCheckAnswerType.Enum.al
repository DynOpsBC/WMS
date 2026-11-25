/// <summary>How a checklist question is answered on the terminal.</summary>
enum 72101 "DOPSWHS Svc Check Answer Type"
{
    Extensible = false;

    value(0; YesNo) { Caption = 'Yes / No'; }
    value(1; Number) { Caption = 'Number'; }
    value(2; Text) { Caption = 'Text'; }
}
