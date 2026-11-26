/// <summary>
/// Runs an assignment from the Service Management board through Codeunit.Run, so a validation
/// error is returned to the board instead of breaking the page, and nothing is kept of a failed
/// assignment.
/// </summary>
codeunit 72103 "DOPSWHS Svc Board Assign"
{
    Access = Internal;

    trigger OnRun()
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
    begin
        if ItemLineNo = 0 then
            ItemLineNo := Mgt.FirstServiceItemLineNo(OrderNo);
        if Unassign then
            Mgt.UnassignTechnician(OrderNo, ItemLineNo)
        else
            Mgt.AssignTechnician(OrderNo, ItemLineNo, ResourceNo, AllocationDate, AllocatedHours);
    end;

    procedure SetAssign(NewOrderNo: Code[20]; NewItemLineNo: Integer; NewResourceNo: Code[20]; NewAllocationDate: Date; NewHours: Decimal)
    begin
        OrderNo := NewOrderNo;
        ItemLineNo := NewItemLineNo;
        ResourceNo := NewResourceNo;
        AllocationDate := NewAllocationDate;
        AllocatedHours := NewHours;
        Unassign := false;
    end;

    procedure SetUnassign(NewOrderNo: Code[20]; NewItemLineNo: Integer)
    begin
        OrderNo := NewOrderNo;
        ItemLineNo := NewItemLineNo;
        Unassign := true;
    end;

    var
        OrderNo: Code[20];
        ItemLineNo: Integer;
        ResourceNo: Code[20];
        AllocationDate: Date;
        AllocatedHours: Decimal;
        Unassign: Boolean;
}
