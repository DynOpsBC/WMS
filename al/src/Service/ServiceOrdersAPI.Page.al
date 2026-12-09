page 72105 "DOPSWHS Service Orders API"
{
    PageType = API;
    APIPublisher = 'dynops';
    APIGroup = 'warehouse';
    APIVersion = 'v2.0';
    EntityName = 'serviceOrder';
    EntitySetName = 'serviceOrders';
    SourceTable = "Service Header";
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Editable = false;
    ApplicationArea = All;
    SourceTableView = where("Document Type" = const(Order));
    layout
    {
        area(Content)
        {
            repeater(General)
            {
                field(id; Rec.SystemId) { Caption = 'id'; }
                field(no; Rec."No.") { Caption = 'no'; }
                field(customerNo; Rec."Customer No.") { Caption = 'customerNo'; }
                field(name; Rec."Name") { Caption = 'name'; }
                field(address; Rec."Address") { Caption = 'address'; }
                field(address2; Rec."Address 2") { Caption = 'address2'; }
                field(city; Rec."City") { Caption = 'city'; }
                field(postCode; Rec."Post Code") { Caption = 'postCode'; }
                field(phoneNo; Rec."Phone No.") { Caption = 'phoneNo'; }
                field(phoneNo2; Rec."Phone No. 2") { Caption = 'phoneNo2'; }
                field(eMail; Rec."E-Mail") { Caption = 'eMail'; }
                field(contactName; Rec."Contact Name") { Caption = 'contactName'; }
                field(shipToCode; Rec."Ship-to Code") { Caption = 'shipToCode'; }
                field(shipToName; Rec."Ship-to Name") { Caption = 'shipToName'; }
                field(shipToAddress; Rec."Ship-to Address") { Caption = 'shipToAddress'; }
                field(shipToCity; Rec."Ship-to City") { Caption = 'shipToCity'; }
                field(description; Rec."Description") { Caption = 'description'; }
                field(status; Rec."Status") { Caption = 'status'; }
                field(orderDate; Rec."Order Date") { Caption = 'orderDate'; }
                field(orderTime; Rec."Order Time") { Caption = 'orderTime'; }
                field(responseDate; Rec."Response Date") { Caption = 'responseDate'; }
                field(responseTime; Rec."Response Time") { Caption = 'responseTime'; }
                field(locationCode; Rec."Location Code") { Caption = 'locationCode'; }
                field(serviceOrderType; Rec."Service Order Type") { Caption = 'serviceOrderType'; }
                field(assignedUserId; Rec."Assigned User ID") { Caption = 'assignedUserId'; }
                field(salesOrderNo; Rec."DOPSWHS Sales Order No.") { Caption = 'salesOrderNo'; }
                field(statusText; statusTextValue) { Caption = 'statusText'; }
                field(priority; priorityValue) { Caption = 'priority'; }
                field(priorityText; priorityTextValue) { Caption = 'priorityText'; }
                field(releaseStatus; releaseStatusValue) { Caption = 'releaseStatus'; }
                field(technicianNames; technicianNamesValue) { Caption = 'technicianNames'; }
                field(allocatedHours; allocatedHoursValue) { Caption = 'allocatedHours'; }
                field(noOfServiceItemLines; noOfServiceItemLinesValue) { Caption = 'noOfServiceItemLines'; }
                field(awaitingPost; awaitingPostValue) { Caption = 'awaitingPost'; }
                // 1.14.0.16 — empty while the feature is switched off in Service Terminal Setup.
                field(slaState; slaStateValue) { Caption = 'slaState'; }
                field(slaDueAt; slaDueAtValue) { Caption = 'slaDueAt'; }
                field(slaRemainingMinutes; slaRemainingMinutesValue) { Caption = 'slaRemainingMinutes'; }
                field(slaResponded; slaRespondedValue) { Caption = 'slaResponded'; }
                field(assignedResourceNo; assignedResourceNoValue) { Caption = 'assignedResourceNo'; }
                field(assignedResourceName; assignedResourceNameValue) { Caption = 'assignedResourceName'; }
                field(assignedDate; assignedDateValue) { Caption = 'assignedDate'; }
                field(assignedToMe; assignedToMeValue) { Caption = 'assignedToMe'; }
                field(locationPath; locationPathValue) { Caption = 'locationPath'; }
                // 1.14.0.21 — prices are sent only while the order is set to show them to the customer.
                field(showPrice; Rec."DOPSWHS Show Price") { Caption = 'showPrice'; }
                field(priceNet; priceNetValue) { Caption = 'priceNet'; }
                field(priceVat; priceVatValue) { Caption = 'priceVat'; }
                field(priceGross; priceGrossValue) { Caption = 'priceGross'; }
                field(priceCurrency; priceCurrencyValue) { Caption = 'priceCurrency'; }
            }
        }
    }
    trigger OnAfterGetRecord()
    var
        ItemLine: Record "Service Item Line";
    begin
        statusTextValue := Rec.Status.Names.Get(Rec.Status.Ordinals.IndexOf(Rec.Status.AsInteger()));
        priorityValue := Rec.Priority.Names.Get(Rec.Priority.Ordinals.IndexOf(Rec.Priority.AsInteger()));
        priorityTextValue := priorityValue;
        releaseStatusValue := Rec."Release Status".Names.Get(Rec."Release Status".Ordinals.IndexOf(Rec."Release Status".AsInteger()));
        technicianNamesValue := Mgt.TechnicianNames(Rec."No.");
        allocatedHoursValue := Mgt.AllocatedHours(Rec."No.");
        ItemLine.SetRange("Document Type", Rec."Document Type");
        ItemLine.SetRange("Document No.", Rec."No.");
        noOfServiceItemLinesValue := ItemLine.Count();
        // Finished on site and still to be posted ("Kayıt bekleyen" on the terminal).
        awaitingPostValue := (Rec.Status = Rec.Status::Finished) and Mgt.HasUnshippedLines(Rec."No.");
        SetOptionalValues();
        Clear(priceNetValue);
        Clear(priceVatValue);
        Clear(priceGrossValue);
        Clear(priceCurrencyValue);
        if Rec."DOPSWHS Show Price" then begin
            Pricing.LiveTotals(Rec, priceNetValue, priceVatValue);
            priceGrossValue := priceNetValue + priceVatValue;
            priceCurrencyValue := Pricing.CurrencyOf(Rec."Currency Code");
        end;
    end;

    local procedure SetOptionalValues()
    var
        Res: Record Resource;
    begin
        if not ContextLoaded then begin
            ContextLoaded := true;
            if not Setup.Get('') then
                Clear(Setup);
            if Mgt.TryCurrentTechnician(Me) then;
        end;
        Clear(slaStateValue);
        Clear(slaDueAtValue);
        Clear(slaRemainingMinutesValue);
        Clear(slaRespondedValue);
        Clear(assignedResourceNoValue);
        Clear(assignedResourceNameValue);
        Clear(assignedDateValue);
        Clear(assignedToMeValue);
        Clear(locationPathValue);
        if Setup."Use SLA" then
            ServiceSla.GetState(Rec, slaStateValue, slaDueAtValue, slaRemainingMinutesValue, slaRespondedValue);
        if Setup."Use Assignment" then
            if Planning.PlannedAssignment(Rec."No.", assignedResourceNoValue, assignedDateValue) then begin
                Res.SetLoadFields(Name);
                if Res.Get(assignedResourceNoValue) then
                    assignedResourceNameValue := Res.Name;
                assignedToMeValue := Me.Active and (Me."Resource No." <> '') and Planning.IsAssignedTo(Rec."No.", Me."Resource No.");
            end;
        if Setup."Use Service Locations" then
            locationPathValue := Planning.OrderLocationPath(Rec."No.");
    end;

    local procedure ResolveLine(serviceItemLineNo: Integer): Integer
    begin
        if serviceItemLineNo = 0 then
            exit(Mgt.FirstServiceItemLineNo(Rec."No."));
        exit(serviceItemLineNo);
    end;

    [ServiceEnabled]
    procedure assignTechnician(serviceItemLineNo: Integer; resourceNo: Code[20]; allocationDate: Date; hours: Decimal): Text
    begin
        exit(Format(Mgt.AssignTechnician(Rec."No.", ResolveLine(serviceItemLineNo), resourceNo, allocationDate, hours), 0, 9));
    end;

    /// <summary>The signed-in technician takes the job for today. Returns his resource no.</summary>
    [ServiceEnabled]
    procedure assignToMe(serviceItemLineNo: Integer): Text
    begin
        exit(Mgt.AssignToMe(Rec."No.", ResolveLine(serviceItemLineNo)));
    end;

    /// <summary>Removes the planned assignment of a job that has not been started.</summary>
    [ServiceEnabled]
    procedure unassignTechnician(serviceItemLineNo: Integer): Text
    begin
        Mgt.UnassignTechnician(Rec."No.", ResolveLine(serviceItemLineNo));
        exit('ok');
    end;

    /// <summary>Technicians for the job as a JSON array: those with the needed skills first, then the least busy.</summary>
    [ServiceEnabled]
    procedure suggestTechnicians(serviceItemLineNo: Integer): Text
    begin
        exit(Mgt.SuggestTechnicians(Rec."No.", ResolveLine(serviceItemLineNo)));
    end;

    [ServiceEnabled]
    procedure startWork(serviceItemLineNo: Integer): Text
    begin
        Mgt.StartWork(Rec."No.", ResolveLine(serviceItemLineNo));
        exit('OK');
    end;

    [ServiceEnabled]
    procedure recordLocation(serviceItemLineNo: Integer; kind: Text; latitude: Decimal; longitude: Decimal; accuracyMeters: Decimal): Text
    begin
        Mgt.RecordLocation(Rec."No.", ResolveLine(serviceItemLineNo), kind, latitude, longitude, accuracyMeters);
        exit('OK');
    end;

    /// <summary>The customer e-mail for this order as it would be sent now (kind: 'started' or 'posted'); sends nothing.</summary>
    [ServiceEnabled]
    procedure notificationPreview(kind: Text): Text
    var
        CustomerNotify: Codeunit "DOPSWHS Service Notification";
    begin
        exit(CustomerNotify.PreviewJson(Rec."No.", kind));
    end;

    [ServiceEnabled]
    procedure setRepairStatus(serviceItemLineNo: Integer; repairStatusCode: Code[10]): Text
    begin
        Mgt.SetRepairStatus(Rec."No.", ResolveLine(serviceItemLineNo), repairStatusCode);
        exit('OK');
    end;

    [ServiceEnabled]
    procedure finishWork(serviceItemLineNo: Integer; faultAreaCode: Code[10]; symptomCode: Code[10]; faultCode: Code[10]; resolutionCode: Code[10]; resolutionNote: Text): Text
    begin
        Mgt.FinishWork(Rec."No.", ResolveLine(serviceItemLineNo), faultAreaCode, symptomCode, faultCode, resolutionCode, resolutionNote);
        exit('OK');
    end;

    [ServiceEnabled]
    procedure finishWorkWithChecklist(serviceItemLineNo: Integer; faultAreaCode: Code[10]; symptomCode: Code[10]; faultCode: Code[10]; resolutionCode: Code[10]; resolutionNote: Text; checklistAnswers: Text): Text
    begin
        Mgt.FinishWorkWithChecklist(Rec."No.", ResolveLine(serviceItemLineNo), faultAreaCode, symptomCode, faultCode, resolutionCode, resolutionNote, checklistAnswers);
        exit('OK');
    end;

    [ServiceEnabled]
    procedure addLabor(serviceItemLineNo: Integer; hours: Decimal; workTypeCode: Code[10]; description: Text): Text
    begin
        exit(Format(Mgt.AddLabor(Rec."No.", ResolveLine(serviceItemLineNo), hours, workTypeCode, description), 0, 9));
    end;

    [ServiceEnabled]
    procedure addPart(serviceItemLineNo: Integer; itemNo: Code[20]; quantity: Decimal; locationCode: Code[10]): Text
    begin
        exit(Format(Mgt.AddPart(Rec."No.", ResolveLine(serviceItemLineNo), itemNo, quantity, locationCode), 0, 9));
    end;

    [ServiceEnabled]
    procedure deleteLine(lineNo: Integer): Text
    begin
        Mgt.DeleteLine(Rec."No.", lineNo);
        exit('OK');
    end;

    /// <summary>Whether the customer is shown the prices of this order (terminal, summary, e-mail).</summary>
    [ServiceEnabled]
    procedure setShowPrice(showPrice: Boolean): Text
    begin
        Mgt.SetShowPrice(Rec."No.", showPrice);
        exit('OK');
    end;

    /// <summary>A further fault (service item line) on the order; returns its line no.</summary>
    [ServiceEnabled]
    procedure addItemLine(serviceItemNo: Code[20]; description: Text): Text
    begin
        exit(Format(Mgt.AddItemLine(Rec."No.", serviceItemNo, description), 0, 9));
    end;

    [ServiceEnabled]
    procedure addComment(serviceItemLineNo: Integer; commentType: Text; text: Text): Text
    begin
        Mgt.AddComment(Rec."No.", ResolveLine(serviceItemLineNo), commentType, text);
        exit('OK');
    end;

    [ServiceEnabled]
    procedure addAttachment(fileName: Text; base64Content: Text; kind: Text): Text
    begin
        exit(Format(Mgt.AddAttachment(Rec."No.", fileName, base64Content, kind), 0, 9));
    end;

    [ServiceEnabled]
    procedure postShipment(consume: Boolean): Text
    begin
        exit(Format(Mgt.PostShipment(Rec."No.", consume), 0, 9));
    end;
    var
        Mgt: Codeunit "DOPSWHS Service Terminal Mgt";
        statusTextValue: Text;
        priorityValue: Text;
        priorityTextValue: Text;
        releaseStatusValue: Text;
        technicianNamesValue: Text;
        allocatedHoursValue: Decimal;
        noOfServiceItemLinesValue: Integer;
        awaitingPostValue: Boolean;
        Setup: Record "DOPSWHS Service Setup";
        Me: Record "DOPSWHS Service Technician";
        ServiceSla: Codeunit "DOPSWHS Service SLA";
        Planning: Codeunit "DOPSWHS Service Planning";
        ContextLoaded: Boolean;
        slaStateValue: Text;
        slaDueAtValue: DateTime;
        slaRemainingMinutesValue: Integer;
        slaRespondedValue: Boolean;
        assignedResourceNoValue: Code[20];
        assignedResourceNameValue: Text;
        assignedDateValue: Date;
        assignedToMeValue: Boolean;
        locationPathValue: Text;
        Pricing: Codeunit "DOPSWHS Service Pricing";
        priceNetValue: Decimal;
        priceVatValue: Decimal;
        priceGrossValue: Decimal;
        priceCurrencyValue: Text;
}
