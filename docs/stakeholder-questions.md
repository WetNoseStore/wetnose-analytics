# Stakeholder Questions

Questions the data could not answer, the answers from the business and the rule each one led to.
Roles are described in the [charter](charter.md#9-stakeholders).

## SQ-1. Orders of 25 units or more

| | |
| --- | --- |
| To | Head of Operations |
| Date | 2026-12-21 |
| Decision | [D-057](decision-log.md#data-modeling) |

**Question.** 261 valid orders have a line of 25 units or more, and they make up 30.9% of GMV. No line has 6–24
units. For all 265 such lines with a stock movement, the ledger shows exactly 20 units issued. Do we
sell in these quantities? If not, can the real quantity be restored from the ledger?

**Answer.** No, we do not sell wholesale. These are quantity errors. The ledger issues at most 20 units
per line, so the real quantity cannot be taken from it.

**Rule.** Units and amounts of these orders are excluded from all money metrics. The orders still count
for retention, because the purchase took place.

## SQ-2. Failed payments on fulfilled orders

| | |
| --- | --- |
| To | Finance |
| Date | 2026-12-21 |
| Decision | [D-053](decision-log.md#data-modeling) |

**Question.** 110 valid orders ($12,176 of GMV, 0.9%) have a payment with status `failed`. The orders are not
cancelled and carry fulfillment costs. Was the money collected?

**Answer.** Yes. The repeated charge went through, the status in the database was not updated.

**Rule.** The orders stay in revenue and keep the `has_failed_payment` flag.

## SQ-3. Refunds above the amount paid

| | |
| --- | --- |
| To | Finance |
| Date | 2026-12-21 |
| Decision | [D-058](decision-log.md#data-modeling) |

**Question.** 30 of 1,551 refunds (1.9%) are more than 10% above what the customer paid for the returned
units, tax included. Was more money paid out than collected?

**Answer.** No. This is a recording error, we never refund more than the amount paid.

**Rule.** Refunds are capped at the discounted price of the returned units.
