# LitPlanz task inputs

Input files for my LitPlanz backend task recordings. Everything in this repo is released under [CC0 1.0](LICENSE) (public domain).

## Task 1: Prove the holes, clean up the ledger and close the first two

| Input | File | Source |
|---|---|---|
| Input 1 | [`task-1/20260515_bolt_tokens.sql`](task-1/20260515_bolt_tokens.sql) | My own earlier work: two of the LitPlanz app's real Supabase migrations joined into one file, unchanged: `20260114_bolt_tokens.sql` (14 Jan 2026) and `20260515_bolt_tokens_consolidated.sql` (15 May 2026). The old `BoltTokens` tables, policies, grants and functions. |
| Input 2 | [`task-1/seed_legacy_bolt_tokens.sql`](task-1/seed_legacy_bolt_tokens.sql) | AI-generated before recording |

Input 2 is 979 rows of made-up token history for 248 fake users (`seed001@example.test` …) and two test accounts. It contains no real user data.

To load them into a local Supabase database, run Input 1, then Input 2, with `psql`.
