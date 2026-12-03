codeunit 72007 "DOPSWHS Posting Control Mgt"
{
    // Master switch for the custom release / posting controls of sales and
    // purchase documents and their warehouse receipts/shipments. The controls
    // only run when "Enforce Posting Controls" is on in Advanced WMS Setup; the
    // default (also after install/upgrade, or without a setup row) is off.
    Access = Public;

    [InherentPermissions(PermissionObjectType::TableData, Database::"DOPSWHS Setup", 'R')]
    procedure PostingControlsEnabled(): Boolean
    var
        Setup: Record "DOPSWHS Setup";
    begin
        Setup.SetLoadFields("Enforce Posting Controls");
        if not Setup.Get('') then
            exit(false);
        exit(Setup."Enforce Posting Controls");
    end;
}
