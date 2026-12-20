# CENG 301 – Coworking Space Bookings (Card D78-FC125A)

Group G04, Section 1. PostgreSQL 18.

## Files

| File | Content |
|---|---|
| `schema.sql` | 12 tables, keys and CHECK constraints (drops and recreates) |
| `data.sql` | Deterministic data generator (`setseed(0.301)`) |
| `queries.sql` | Q01–Q11 |
| `indexes.sql` | Index analysis: EXPLAIN (ANALYZE, BUFFERS) before/after for Q06 and Q10 |
| `index_analysis.txt` | Output of `indexes.sql` |
| `report/` | Report, English and Turkish (PDF) |

## Run order

```
psql -U postgres -d <db> -f schema.sql
psql -U postgres -d <db> -f data.sql
psql -U postgres -d <db> -f queries.sql
psql -U postgres -d <db> -f indexes.sql
```
