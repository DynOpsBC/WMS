/// <summary>Office setup of the checklist asked on the terminal when a job is finished.</summary>
page 72127 "DOPSWHS Service Checklist"
{
    PageType = List;
    SourceTable = "DOPSWHS Service Check Question";
    Caption = 'Service Checklist';
    UsageCategory = Administration;
    ApplicationArea = All;
    DelayedInsert = true;

    layout
    {
        area(Content)
        {
            repeater(Questions)
            {
                field(ServiceItemGroupCode; Rec."Service Item Group Code")
                {
                    ApplicationArea = All;
                    ToolTip = 'Leave blank to ask the question on every job, or pick a service item group to ask it only for those items.';
                }
                field(Question; Rec.Question) { ApplicationArea = All; ToolTip = 'The question shown to the technician.'; }
                field(AnswerType; Rec."Answer Type") { ApplicationArea = All; ToolTip = 'Yes / No, a number (e.g. a measurement) or free text.'; }
                field(Required; Rec.Required) { ApplicationArea = All; ToolTip = 'The job cannot be finished without an answer.'; }
                field(Blocked; Rec.Blocked) { ApplicationArea = All; ToolTip = 'The question is no longer asked.'; }
            }
        }
    }
}
