pageextension 72200 "DOPSWHS Quarantine Bins" extends Bins
{
    layout
    {
        addlast(Control1)
        {
            field("DOPSWHS Quarantine"; Rec."DOPSWHS Quarantine") { ApplicationArea = All; ToolTip = 'Kalite onayı bekleyen ya da reddedilen lotların taşınabileceği raf.', Locked = true; }
        }
    }
}
