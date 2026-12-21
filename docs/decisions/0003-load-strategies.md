# ADR 0003. Postgres load strategies

Status: Accepted · 2026-12-18

## Context
Store tables have no `updated_at` column. Orders change status and `delivered_at` after creation,
and returns arrive later. Event logs can receive backdated rows up to 7 days old.

## Decision
| Tables | Strategy | Rationale |
| --- | --- | --- |
| Reference tables, users, products, subscriptions, inventory, etc. | replace | small, updated in place |
| orders, payments, returns | merge on PK, cursor on creation date, 60-day lookback | status changes in the first weeks |
| subscription_events, inventory_movements | merge on PK, 8-day lookback | rows arrive backdated |
| All | weekly full refresh (Sunday) | catches rare changes older than the lookback |

## Why not CDC
Logical replication (Debezium, Supabase Realtime) is more precise, but at the current volume
(tens of thousands of rows) it is unnecessary infrastructure. A lookback window plus a weekly full reload
give the same completeness with simpler code. If volume grows, the next step is `updated_at` plus a trigger in the source.
