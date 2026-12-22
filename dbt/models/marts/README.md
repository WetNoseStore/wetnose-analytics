# Marts

Facts and dimensions for analysis and the web app. Notebooks and the app read only from here; the exploratory notebook also reads `staging` (D-063).
Metric definitions: [docs/metrics.md](../../../docs/metrics.md).

| Model | Grain | Status |
| --- | --- | --- |
| `core/fct_orders` | order | built |
| `core/dim_customers` | signup | built |
| `fct_order_items` | order line | planned |
| `fct_subscriptions` | subscription | planned |
| `fct_subscription_events` | subscription event | planned |
| `fct_marketing_spend` | day × channel × campaign | planned |
| `fct_crm_events` | CRM event | planned |
| `fct_support_tickets` | ticket | planned |
| `fct_reviews` | review | planned |
| `dim_products` | product | planned |
| `dim_channel` | acquisition channel | planned |
| `dim_date` | day | planned |
| `mart_cohort_retention` | cohort × month of life | planned |
| `mart_customer_ltv` | customer | planned |
| `mart_channel_unit_economics` | channel × month | planned |
