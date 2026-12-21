# Intermediate

Business logic shared by marts: `int_<entity>__<transformation>.sql`, views in the `intermediate` schema, grouped by domain. Not read by notebooks or the app.

| Model | Grain | Purpose |
| --- | --- | --- |
| `finance/int_order_items__deduplicated` | order line | Order lines without duplicates, reconciled to the order header |
| `finance/int_orders__economics` | order | Margin waterfall: net revenue, refunds, COGS, CM1, fulfillment costs, CM2 ([metrics §4](../../../docs/metrics.md#4-revenue-and-unit-economics)) |
