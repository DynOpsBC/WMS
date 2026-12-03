page 72217 "DOPSWHS RPT Quality Orders"
{
    PageType = API;
    APIPublisher = 'dynamicsops';
    APIGroup = 'reporting';
    APIVersion = 'v1.0';
    EntityName = 'warehouseQualityOrder';
    EntitySetName = 'warehouseQualityOrders';
    SourceTable = "DOPSWHS Quality Order";
    ODataKeyFields = SystemId;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    DataAccessIntent = ReadOnly;
    DelayedInsert = true;

    layout
    {
        area(Content)
        {
            repeater(Orders)
            {
                field(id; Rec.SystemId) { }
                field(no; Rec."No.") { }
                field(sourceType; Rec."Source Type") { }
                field(sourceNo; Rec."Source No.") { }
                field(sourceTableNo; Rec."Source Table No.") { }
                field(sourceLineNo; Rec."Source Line No.") { }
                field(itemNo; Rec."Item No.") { }
                field(quantity; Rec.Quantity) { }
                field(sampleSize; Rec."Sample Size") { }
                field(locationCode; Rec."Location Code") { }
                field(lotNo; Rec."Lot No.") { }
                field(serialNo; Rec."Serial No.") { }
                field(status; Rec.Status) { }
                field(inspector; Rec.Inspector) { }
                field(inspectedDateTime; Rec."Inspected DateTime") { }
                field(rejectReason; Rec."Reject Reason") { }
                field(decision; Rec.Decision) { }
                field(decisionQuantity; Rec."Decision Qty.") { }
                field(decisionExecuted; Rec."Decision Executed") { }
                field(decisionDocumentNo; Rec."Decision Document No.") { }
                field(decisionDateTime; Rec."Decision DateTime") { }
                field(reinspectionOrderNo; Rec."Re-inspection Order No.") { }
                field(postedDocumentNo; Rec."Posted Document No.") { }
                field(vendorNo; Rec."Vendor No.") { }
                field(dueDate; Rec."Due Date") { }
                field(createdDateTime; Rec."Created DateTime") { }
            }
        }
    }
}

permissionset 72302 "DOPSWHS RPT API"
{
    Assignable = true;
    Caption = 'Warehouse quality Reporting API (read only)';
    Permissions = tabledata "DOPSWHS Quality Order" = R,
                  page "DOPSWHS RPT Quality Orders" = X;
}
