page 72100 "DOPSWHS Service Setup"
{
    PageType = Card;
    SourceTable = "DOPSWHS Service Setup";
    Caption = 'Service Terminal Setup';
    UsageCategory = Administration;
    ApplicationArea = All;
    InsertAllowed = false;
    DeleteAllowed = false;
    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'General';
                field(Enabled; Rec."Enabled") { ApplicationArea = All; Caption = 'Enabled';  }
                field(HideWarehouse; Rec."Hide Warehouse Modules") { ApplicationArea = All; Caption = 'Hide Warehouse Modules';  }
                field(WorkType; Rec."Default Work Type Code") { ApplicationArea = All; Caption = 'Default Work Type Code';  }
                field(Location; Rec."Default Location Code") { ApplicationArea = All; Caption = 'Default Location Code';  }
                field(Posting; Rec."Allow Terminal Posting") { ApplicationArea = All; Caption = 'Allow Terminal Posting';  }
                field(Signature; Rec."Require Signature") { ApplicationArea = All; Caption = 'Require Signature';  }
                field(Rounding; Rec."Labor Rounding (Hours)") { ApplicationArea = All; Caption = 'Labor Rounding (Hours)';  }
            }
            group(TechnicianLocation)
            {
                Caption = 'Location';
                field(RecordLocation; Rec."Record Location")
                {
                    ApplicationArea = All;
                    ToolTip = 'The terminal records where it is when the technician starts and finishes a job. The position is written to the service log; the technician is not tracked in between.';
                }
            }
            group(Maintenance)
            {
                Caption = 'Periodic Maintenance';
                field(MaintenanceLeadDays; Rec."Maintenance Lead Days")
                {
                    ApplicationArea = All;
                    ToolTip = 'Service orders are created for the service contract visits that are due. Enter how many days before the planned service date the order should already be created; 0 creates it on the day itself.';
                }
            }
            group(CustomerNotification)
            {
                Caption = 'Customer Notification';
                field(NotifyStart; Rec."Notify Customer on Start")
                {
                    ApplicationArea = All;
                    ToolTip = 'Sends the customer an e-mail when the technician starts the job. Uses the e-mail address of the service order and the e-mail account set up in Business Central.';
                }
                field(NotifyPost; Rec."Notify Customer on Post")
                {
                    ApplicationArea = All;
                    ToolTip = 'Sends the customer an e-mail with the summary of the service (work done, labor, parts, checklist) when the technician posts the service on the terminal. Internal notes are left out. A service posted in Business Central is sent with Send Summary to Customer on the service order.';
                }
                field(NotifyCopy; Rec."Notification Copy E-Mail")
                {
                    ApplicationArea = All;
                    ToolTip = 'Receives a copy of every customer notification. In a sandbox environment the customer is never e-mailed: only this address receives the message.';
                }
            }
        }
    }
    actions
    {
        area(Processing)
        {
            action(Technicians) { ApplicationArea = All; Caption = 'Service Technicians'; RunObject = page "DOPSWHS Service Technicians"; }
            action(Checklist) { ApplicationArea = All; Caption = 'Service Checklist'; Image = CheckList; RunObject = page "DOPSWHS Service Checklist"; }
            action(CreateMaintenanceOrders)
            {
                ApplicationArea = All;
                Caption = 'Create Maintenance Orders';
                Image = ServiceAgreement;
                ToolTip = 'Create the service orders that are due on the service contracts now. They appear on the board and on the terminals like any other job.';

                trigger OnAction()
                var
                    Maintenance: Codeunit "DOPSWHS Service Maintenance";
                begin
                    Message(MaintenanceCreatedMsg, Maintenance.CreateDueOrders());
                end;
            }
            action(ScheduleMaintenance)
            {
                ApplicationArea = All;
                Caption = 'Schedule Daily Maintenance Orders';
                Image = Timesheet;
                ToolTip = 'Create the due maintenance orders automatically every day through the job queue.';

                trigger OnAction()
                var
                    Maintenance: Codeunit "DOPSWHS Service Maintenance";
                begin
                    Maintenance.ScheduleDaily();
                end;
            }
            action(Dispatch) { ApplicationArea = All; Caption = 'Service Management'; RunObject = page "DOPSWHS Service Board"; }
            action(CreateDefaults)
            {
                ApplicationArea = All;
                Caption = 'Create Default Service Codes';
                Image = Setup;
                trigger OnAction()
                var
                    Defaults: Codeunit "DOPSWHS Service Defaults";
                begin
                    Defaults.CreateMissingDefaults();
                end;
            }
        }
    }
    trigger OnOpenPage()
    var
        AppArea: Codeunit "DOPSWHS Service App Area";
    begin
        Rec.GetSetup();
        AppArea.Sync();
    end;

    trigger OnClosePage()
    var
        AppArea: Codeunit "DOPSWHS Service App Area";
    begin
        // Shows or hides the Service links on the role centers after "Enabled" changes.
        AppArea.Sync();
    end;

    var
        MaintenanceCreatedMsg: Label '%1 maintenance service order(s) created.', Comment = '%1 = Number of orders';
}
