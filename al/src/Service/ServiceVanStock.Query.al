/// <summary>Stock per item at one location (open item ledger entries): the technician's van.</summary>
query 72100 "DOPSWHS Svc Van Stock"
{
    QueryType = Normal;
    Caption = 'Service Van Stock';
    OrderBy = ascending(ItemNo);

    elements
    {
        dataitem(Entry; "Item Ledger Entry")
        {
            DataItemTableFilter = Open = const(true);
            filter(LocationCode; "Location Code") { }
            column(ItemNo; "Item No.") { }
            column(RemainingQuantity; "Remaining Quantity") { Method = Sum; }
        }
    }
}
