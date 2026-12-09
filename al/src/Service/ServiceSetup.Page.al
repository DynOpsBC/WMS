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
                field(ShowPrices; Rec."Show Prices by Default")
                {
                    ApplicationArea = All;
                    ToolTip = 'New service orders show unit prices and totals to the customer (terminal, service summary, e-mail). Each order can be changed: some services are shown with a price, others are invoiced later without one.';
                }
            }
            group(TechnicianLocation)
            {
                Caption = 'Location';
                field(RecordLocation; Rec."Record Location")
                {
                    ApplicationArea = All;
                    ToolTip = 'The terminal records where it is when the technician starts and finishes a job. The position is written to the service log; the technician is not tracked in between.';
                }
                field(TrackLocation; Rec."Track Location While Working")
                {
                    ApplicationArea = All;
                    ToolTip = 'While a job is in progress the terminal sends its position every few minutes. Only the last position of each technician is kept (Technician Locations page and the service board); nothing is recorded before the job is started or after it is finished. Inform the technicians before you switch this on.';
                }
                field(TrackInterval; Rec."Track Interval (Minutes)")
                {
                    ApplicationArea = All;
                    ToolTip = 'How often the terminal sends its position while a job is in progress.';
                }
            }
            group(Planning)
            {
                Caption = 'Planning';
                field(UseAssignment; Rec."Use Assignment")
                {
                    ApplicationArea = All;
                    ToolTip = 'The office assigns jobs to technicians on the service board (Assign button and Calendar view), and the terminal shows each technician his own jobs first. While this is off every technician sees every job and nothing is assigned.';
                }
                field(UseSkillMatching; Rec."Use Skill Matching")
                {
                    ApplicationArea = All;
                    ToolTip = 'When a job is assigned, technicians who have the skills of the equipment are listed first. Skills are the standard Resource Skills of Business Central: enter them for the service item or its service item group, and for the resource of the technician.';
                }
            }
            group(SLA)
            {
                Caption = 'SLA (Response Target)';
                field(UseSla; Rec."Use SLA")
                {
                    ApplicationArea = All;
                    ToolTip = 'Shows on the board and on the terminal how much time is left until the response date and time of each service order, and marks the orders that are late.';
                }
                field(SlaWarning; Rec."SLA Warning (Hours)")
                {
                    ApplicationArea = All;
                    ToolTip = 'An order is shown as at risk when less than this many hours are left until its response time.';
                }
                field(SlaHigh; Rec."SLA Response Hours (High)")
                {
                    ApplicationArea = All;
                    ToolTip = 'Response time in hours for a high priority order opened on the terminal, by a device alert or on the customer portal. A response time from a service contract, the service item or its group comes first. 0 = no target.';
                }
                field(SlaMedium; Rec."SLA Response Hours (Medium)")
                {
                    ApplicationArea = All;
                    ToolTip = 'Response time in hours for a medium priority order opened on the terminal, by a device alert or on the customer portal. 0 = no target.';
                }
                field(SlaLow; Rec."SLA Response Hours (Low)")
                {
                    ApplicationArea = All;
                    ToolTip = 'Response time in hours for a low priority order opened on the terminal, by a device alert or on the customer portal. 0 = no target.';
                }
                field(SlaMail; Rec."SLA Alert E-Mail")
                {
                    ApplicationArea = All;
                    ToolTip = 'The office address that is e-mailed when an order misses its response time. Leave blank to only write it to the service log.';
                }
            }
            group(ServiceLocations)
            {
                Caption = 'Service Locations';
                field(UseServiceLocations; Rec."Use Service Locations")
                {
                    ApplicationArea = All;
                    ToolTip = 'Service items are placed in the sites and lines of the customer (Service Locations page). The board and the terminal show where the equipment stands.';
                }
            }
            group(VanStock)
            {
                Caption = 'Van Stock';
                field(UseVanStock; Rec."Use Van Stock")
                {
                    ApplicationArea = All;
                    ToolTip = 'Technicians see the stock of their van on the terminal and ask the warehouse for parts. The van is the location entered as Van Location Code on the Service Technicians page.';
                }
                field(VanFrom; Rec."Van Replenish From Location")
                {
                    ApplicationArea = All;
                    ToolTip = 'The warehouse the vans are filled from. A part a technician asks for becomes a transfer order from this location to his van.';
                }
                field(VanInTransit; Rec."Van In-Transit Code")
                {
                    ApplicationArea = All;
                    ToolTip = 'The in-transit location of the transfer orders to the vans. Used when no transfer route is set up between the warehouse and the van.';
                }
            }
            group(CustomerPortal)
            {
                Caption = 'Customer Portal';
                field(UseCustomerPortal; Rec."Use Customer Portal")
                {
                    ApplicationArea = All;
                    ToolTip = 'Customers who were given a link (Service Portal Access page) see the status of their service orders and can ask for service. While this is off no link works.';
                }
                field(PortalUrl; Rec."Portal URL")
                {
                    ApplicationArea = All;
                    ToolTip = 'The address of the portal gateway, for example https://servis.example.com. Only used to show the full customer link on the Service Portal Access page.';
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
            action(Locations) { ApplicationArea = All; Caption = 'Service Locations'; Image = Warehouse; RunObject = page "DOPSWHS Service Locations"; ToolTip = 'The sites and lines of the customers where the equipment stands.'; }
            action(PortalAccess) { ApplicationArea = All; Caption = 'Service Portal Access'; Image = Web; RunObject = page "DOPSWHS Svc Portal Access"; ToolTip = 'Create or switch off the portal link of a customer.'; }
            action(TechnicianLocations) { ApplicationArea = All; Caption = 'Technician Locations'; Image = Map; RunObject = page "DOPSWHS Technician Locations"; ToolTip = 'The last position each technician sent while working on a job.'; }
            action(RunSlaCheck)
            {
                ApplicationArea = All;
                Caption = 'Check SLA Now';
                Image = Timesheet;
                ToolTip = 'Find the open service orders that missed their response time now. Each one is written to the service log once and the office is e-mailed when an address is entered.';

                trigger OnAction()
                var
                    ServiceSla: Codeunit "DOPSWHS Service SLA";
                begin
                    Rec.TestField("Use SLA", true);
                    Message(SlaCheckedMsg, ServiceSla.CheckBreaches());
                end;
            }
            action(ScheduleSlaCheck)
            {
                ApplicationArea = All;
                Caption = 'Schedule SLA Check';
                Image = Timesheet;
                ToolTip = 'Check the response times automatically every 15 minutes through the job queue.';

                trigger OnAction()
                var
                    ServiceSla: Codeunit "DOPSWHS Service SLA";
                begin
                    ServiceSla.Schedule();
                end;
            }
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
        SlaCheckedMsg: Label '%1 service order(s) newly found past their response time.', Comment = '%1 = Number of orders';
}
