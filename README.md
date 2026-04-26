# Takkada Assignment — Tally Integration: Real Problem, Real Solution

**Author:** Nitin · **Repo:** [github.com/<your-username>/takkada-demo](https://github.com/Nitinjiwnani/takkada-demo)

## Executive summary

Tally's HTTP-XML import does not give a connector a strong, per-voucher idempotent
acknowledgement. When a Takkada-style connector retries after a lost response, a
restart, or a momentary Tally outage, it can silently create duplicate Receipt
vouchers — corrupting the customer's books. The fix has to live in the connector.

I'm a Flutter developer with about three years of production experience (10+ apps
shipped), offline-first sync background using Supabase + PowerSync and Hive,
Razorpay payment integration, and production debugging. So I treated this as a
sync correctness problem rather than a Tally domain problem — and built a working
two-machine demo to prove the core idempotency property end-to-end.

## 1. Problem (30%)

When a customer pays via Takkada through UPI, card, or netbanking, the connector
has to create a Receipt voucher in Tally and allocate it against the right
invoice. The write happens locally — the Electron connector posts XML to Tally's
HTTP gateway on port 9000.

That write is **not idempotent**. Tally's response carries only aggregate counts
(`<CREATED>`, `<ALTERED>`, `<IGNORED>`, `<ERRORS>`) plus a single `<LASTVCHID>` —
no per-voucher acknowledgement. If Tally commits the voucher and the response is
lost (TCP drop, Tally hangs after multi-day uptime, connector crashes mid-read),
a naive retry creates a second voucher. The customer's ledger is now wrong, and
auto-reconciliation silently breaks. From a product engineering perspective this
is the worst kind of bug: nothing visibly fails, the books just slowly drift.

**Proof:**

- [Tally Import Data FAQ](https://help.tallysolutions.com/import-data-faq/) —
  Tally itself instructs integrators to "generate unique Voucher ID for each
  and every voucher" and warns that re-importing duplicates transactions.
- [Tally Sample XML / Import Response](https://help.tallysolutions.com/sample-xml/)
  — Documents the response schema: aggregate counts plus a single LASTVCHID,
  no per-voucher ack.
- [Voucher Numbering Methods](https://help.tallysolutions.com/use-voucher-numbering-methods/)
  — "Prevent creating duplicate Voucher Nos" is per-voucher-type and can only
  be enabled when no transactions exist for that type. Cannot be retrofitted
  on customer Tallys.
- [Pre-requisites for Integrations](https://help.tallysolutions.com/pre-requisites-for-integrations/)
  — Tally must be running, on a known port, with a company loaded; none is
  guaranteed at write time.
- [Synchronisation Errors in TallyPrime](https://help.tallysolutions.com/tally-prime/data-exchange-tally-prime/synchronisation-errors-tally/)
  — Real "Voucher Number already exists" errors against vouchers carrying
  REMOTEIDs, confirming both the failure mode and Tally's identifier surface.
- [dhananjay1405/tally-database-loader](https://github.com/dhananjay1405/tally-database-loader)
  — Production Tally connector documenting the "specified company is not loaded"
  race and stale-data behavior after multi-day Tally uptime — exactly the
  conditions that drive retries.

## 2. Why It's Hard (20%)

Tally was built as a desktop accounting application, not a cloud-first API.
Three things follow.

**Tally isn't always there.** It must be running, on a known port, with the
right company loaded. Customer machines guarantee none of this. "Tally isn't
ready" is a normal case, not an error.

**The XML response isn't strongly idempotent.** A request can succeed inside
Tally and the connector can still time out before reading the response.
Aggregate counters don't tell you which voucher landed in a multi-voucher
envelope.

**Native dedup hooks don't fit production.** "Prevent Duplicate Voucher Nos"
requires the voucher type to be empty when toggled — impossible on existing
customer data. The "Overwrite when same GUID exists" import option silently
overwrites human-edited vouchers, which is unacceptable for accounting books.

REMOTEID looks like a tempting idempotency key. It appears in Tally's XML
samples and in synchronisation error logs, and integrators commonly set it
from outside. But Tally's official documentation discusses *removing*
externally-supplied REMOTEIDs from third-party XML, not *authoring* them —
so external REMOTEID-as-idempotency is integrator practice rather than fully
specified behavior. The safer design uses REMOTEID as one signal and anchors
correctness in a local mapping table plus read-after-write verification.

Naive approaches that fail in production: blind retries duplicate; pre-checking
voucher number races against Tally's automatic numbering; trusting response
counters leaves you blind on lost responses; matching parties by ledger name
breaks on rename.

## 3. My Solution (40%)

The connector is the right place for idempotency — it sits next to Tally and
survives cloud-side retries.

**Architecture.** A durable SQLite queue inside the Electron connector receives
reconciliation events, each keyed by `takkada_payment_id`. A local `voucher_map`
table holds `(takkada_payment_id PK, tally_master_id, voucher_guid,
voucher_number, status, payload_hash, attempts, last_error)`. The Takkada cloud
is the source of intent; the local map is the source of truth for what has
actually landed in Tally.

**Step by step:**

1. **Pre-flight.** Tally reachable on the configured port? A company loaded?
   Does its company GUID match the one pinned for this Takkada org? Any
   failure → job stays queued, no Create attempt, and the Flutter app shows
   "Tally Unreachable" or "Wrong Company" — never silently sync.
2. **Mapping check.** If status is "created", skip — duplicate prevented. If
   a prior attempt timed out, look up the voucher in Tally before creating.
3. **Create.** Post the Receipt voucher XML with `REMOTEID = "takkada-" + payment_id`;
   record `payload_hash` locally.
4. **Read-after-write.** Parse `LASTVCHID`, read the voucher back, confirm
   payload hash. Only then mark `created` and write the mapping atomically.
5. **Notify cloud** with the confirmed Tally MasterID; Flutter UI flips from
   "Pending Sync" to "Reconciled".
6. **Retry safely.** Transport errors back off; every attempt re-runs steps
   1–2 first, so the same `payment_id` can never produce two vouchers.
7. **Dead-letter queue** for classified-unsafe errors. Surfaced in the admin
   UI as "Needs Review" — books are never silently corrected.

**User-visible states.** Every payment shows one of: Pending Sync · Reconciled
· Tally Unreachable · Wrong Company · Needs Review · Duplicate Prevented.
A payment is never shown as fully reconciled until read-after-write succeeds.
Hiding sync failures from users is how trust in accounting software dies.

**What could still go wrong, and how it's caught.**
- Backup-restore changes the company GUID → pre-flight catches it.
- Tally hangs after multi-day uptime → connector watchdog surfaces a restart
  prompt instead of silent retries.
- Mid-flight payload change between attempts → payload hash mismatch on
  read-back.
- Ledger renames, bill-wise edges (Agst Ref, On Account, Advance, multi-invoice
  partial settlements), and ALTERID-based incremental-pull drift genuinely need
  human review — that's what the DLQ exists for.

**Trade-offs.** More engineering than fire-and-forget: durable queue, mapping,
read-after-write, classified retries, DLQ. More local state on customer
Windows machines. Read-after-write adds extra round trips per payment. Some
edges still need human review. The alternative is duplicate Receipt vouchers
in customer books, which is the one thing Takkada absolutely cannot ship.

## 4. Signal of Effort (10%)

Beyond the write-up, I built a working two-part demo to validate the core
property end-to-end:

- A **Node.js + Express connector** running on a Windows laptop alongside a
  fresh TallyPrime install. The connector probes Tally's HTTP-XML gateway on
  port 9000, posts real Receipt voucher XML, parses Tally's import response,
  and maintains a file-backed `voucher_map.json` so even a connector restart
  preserves idempotency.
- A **Flutter app** on macOS, connected to the connector over Wi-Fi. Two
  screens: live Connector + Tally health, and a reconciliation demo with three
  sample customer payments, six honest sync states, a "Reconcile" button, and
  a "Simulate Lost Response" button that exercises the worst case.

**End-to-end test confirmed:** tapping Reconcile on Mac creates a real Receipt
voucher in TallyPrime's Day Book on Windows, with a custom narration. Tapping
Reconcile twice for the same payment results in exactly one voucher in Tally —
the connector blocks the duplicate locally before it ever reaches Tally.

I researched the problem through Tally's official documentation (XML
integration, import-data FAQ, sample XML, voucher numbering, synchronisation
errors and FAQ, MasterID developer-reference FAQs), the most active
open-source Tally connector (`dhananjay1405/tally-database-loader`), exported
XML samples on developer forums, and Tally partner support write-ups. I did
not complete direct developer conversations within the time window, so I'm
not claiming any.

**What I'd build first in 48 hours at Takkada:** a vertical slice of exactly
what I built here, but production-grade — SQLite instead of JSON, payload
hashing on every create, full read-after-write verification, classified
retries with backoff, a DLQ admin console, and the six sync states surfaced
cleanly in the existing Takkada Flutter app.
<img width="3024" height="1964" alt="Screenshot 2026-04-26 at 6 40 59 PM" src="https://github.com/user-attachments/assets/81f07301-24f8-4729-8917-c0dad3877fdb" />
