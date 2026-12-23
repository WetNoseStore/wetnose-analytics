# Analysis

One notebook per analysis task. First cell: the question and the conclusion. Last cell: the recommended
action and what it is worth. Notebooks 01–12 read only from `marts`.

`00_eda.ipynb` comes earlier (Phase 2, D-063): after the staging models for file exports and the marketing
workbook, before the remaining marts. It reads `staging`, `fct_orders` and `dim_customers`, never raw. Each section goes
question → chart → finding → next step; the last section lists 5–7 hypotheses for the notebooks below.

```bash
uv run --group analysis jupyter nbconvert --to notebook --execute --inplace analysis/00_eda.ipynb
```

The `analysis` group is enough for the EDA. Notebooks with models (LTV, MMM, segmentation, churn risk) run with `--group modeling`, which includes `analysis` (D-069). Saved outputs hold aggregates only.

Carried over from the EDA:

- 01: why cohorts since November 2025 order less in M2–M3, with the same channel and subscription mix; segment shares follow D-077.
- 05: CM3 as recorded and adjusted (D-076), refunds by delay, reason and fulfillment center.
- 11: sample size and window of the pilot (O-005).

| Notebook | Task | Charter question |
| --- | --- | --- |
| `00_eda.ipynb` | Exploratory analysis: trends and seasonality, order value and purchase intervals, unprofitable orders, channels, open data questions | All |
| `01_retention_diagnostics.ipynb` | 4.1 Retention drop diagnostics | Q1 |
| `02_churn_drivers.ipynb` | 4.2 Churn drivers | Q2 |
| `03_subscriptions.ipynb` | 4.3 Subscriptions | Q1, Q2 |
| `04_logistics_impact.ipynb` | 4.4 Logistics | Q2 |
| `05_unit_economics_ltv.ipynb` | 4.5 Unit economics and LTV | Q3, Q4 |
| `06_marketing_attribution.ipynb` | 4.6 Marketing and attribution | Q3 |
| `07_crm.ipynb` | 4.7 CRM | Q2 |
| `08_segmentation.ipynb` | 4.8 Segmentation | Q1 |
| `09_voice_of_customer.ipynb` | 4.9 Voice of the customer | Q2 |
| `10_churn_model.ipynb` | 4.10 Churn risk model | Q5 |
| `11_ab_test_design.ipynb` | 5.1 A/B test design | Q5 |
| `12_intervention_impact.ipynb` | 5.3 Pilot impact assessment | Q5 |
