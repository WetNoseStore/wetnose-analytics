{% docs col_source_file %}
File or sheet tab the row was loaded from (`sheet:<tab>` for Google Sheets).
{% enddocs %}

{% docs col_source_row %}
Row number in the source file, starting at 1. Points to the exact source record for any data quality finding.
{% enddocs %}

{% docs col_loaded_at %}
Load time, UTC. Used for source freshness checks.
{% enddocs %}

{% docs col_order_id %}
Order ID from the store database.
{% enddocs %}

{% docs col_customer_id %}
Customer ID, equal to `users.user_id` in the store database.
{% enddocs %}

{% docs col_order_status %}
Current order status: `processing`, `shipped`, `completed`, `cancelled`, `returned`.
{% enddocs %}

{% docs col_is_valid_order %}
True for every status except `cancelled`. Only valid orders count as customer orders; cancelled orders still carry costs (D-015).
{% enddocs %}

{% docs col_acquisition_channel %}
Canonical acquisition channel: `google`, `instagram`, `tiktok`, `organic`, `direct`, `offline_store` or `unknown`.
Mapped from the raw signup value through the `channel_aliases` seed; last-touch attribution (D-018).
{% enddocs %}

{% docs col_net_revenue %}
Merchandise value − discount + shipping paid by the customer, USD, excluding sales tax (D-016).
{% enddocs %}

{% docs col_cm1 %}
Net revenue − customer refunds − COGS (net of restocked units), USD.
{% enddocs %}

{% docs col_cm2 %}
CM1 − carrier shipping − pick and pack − payment processing − return logistics, USD.
{% enddocs %}
