page 72128 "DOPSWHS Svc Checklist API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceChecklistQuestion';
    EntitySetName = 'serviceChecklistQuestions';
    SourceTable = "DOPSWHS Service Check Question";
    SourceTableView = sorting("Service Item Group Code", "Line No.") where(Blocked = const(false));
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Editable = false;
    ApplicationArea = All;
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { Caption = 'id'; }
                field(serviceItemGroupCode; Rec."Service Item Group Code") { Caption = 'serviceItemGroupCode'; }
                field(lineNo; Rec."Line No.") { Caption = 'lineNo'; }
                field(question; Rec.Question) { Caption = 'question'; }
                field(answerType; answerTypeValue) { Caption = 'answerType'; }
                field(required; Rec.Required) { Caption = 'required'; }
            }
        }
    }
    trigger OnAfterGetRecord()
    begin
        answerTypeValue := Rec."Answer Type".Names.Get(Rec."Answer Type".Ordinals.IndexOf(Rec."Answer Type".AsInteger()));
    end;

    var
        answerTypeValue: Text;
}
