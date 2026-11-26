page 72101 "DOPSWHS Service Technicians"
{
    PageType = List;
    SourceTable = "DOPSWHS Service Technician";
    Caption = 'Service Technicians';
    UsageCategory = Lists;
    ApplicationArea = All;
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(UserName; Rec."User Name") { ApplicationArea = All; Caption = 'User Name';  }
                field(ResourceNo; Rec."Resource No.") { ApplicationArea = All; Caption = 'Resource No.';  }
                field(ResourceName; Rec."Resource Name") { ApplicationArea = All; Caption = 'Resource Name';  }
                field(Location; Rec."Van Location Code") { ApplicationArea = All; Caption = 'Van Location Code';  }
                field(Dispatcher; Rec."Dispatcher") { ApplicationArea = All; Caption = 'Dispatcher'; ToolTip = 'This user may assign jobs to technicians (service board and terminal) while technician assignment is in use.'; }
                field(Active; Rec."Active") { ApplicationArea = All; Caption = 'Active';  }
            }
        }
    }
    actions
    {
        area(Processing)
        {
            action(Skills)
            {
                ApplicationArea = All;
                Caption = 'Skills';
                Image = Skills;
                ToolTip = 'The skills of the selected technician (standard Resource Skills). They decide which technicians are suggested for a job.';

                trigger OnAction()
                var
                    ResourceSkill: Record "Resource Skill";
                begin
                    Rec.TestField("Resource No.");
                    ResourceSkill.SetRange(Type, ResourceSkill.Type::Resource);
                    ResourceSkill.SetRange("No.", Rec."Resource No.");
                    Page.Run(Page::"Resource Skills", ResourceSkill);
                end;
            }
            action(Locations)
            {
                ApplicationArea = All;
                Caption = 'Technician Locations';
                Image = Map;
                RunObject = page "DOPSWHS Technician Locations";
                ToolTip = 'The last position each technician sent while working on a job.';
            }
        }
    }
}
