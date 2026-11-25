# 55. Bug reports, ideas and crash reports

Date: 2026-11-25

## Status

Accepted.

## Context

- Before the public launch nothing told the owner that the app crashed for someone, and a viewer had no way to
  report a problem or ask for a feature except an e-mail address on the support page.
- The owner will not pay for another service (ADR 0051), and the apps ship no third-party SDK.

## Decision

- One table, `reports` (migration 0009), holds three kinds: `bug`, `idea`, `crash`. `POST /api/reports` accepts
  them signed in or not. Each one is announced in the owner's chat through the existing sale-alert webhook
  (never with an e-mail address) and listed in the admin, where it gets a status (new, in progress, done).
- Rate limit per sender, counted in the table itself: 5 written reports an hour, 10 crash reports a day. The
  sender is the account id, or a salted hash of the IP address; the address is never stored.
- An answer is opt-in: a signed-in sender is answered at the account's address (joined at read time, not copied);
  a signed-out sender types one. Deleting the account keeps the report and detaches it (`ON DELETE SET NULL`).
- iPhone and iPad: Réglages → « Signaler un problème » and « Proposer une idée », a text field; the app adds its
  version, the device model and the OS version.
- Apple TV: typing a long text with the remote is painful, so Réglages shows a QR code to the same form on the
  support page (`/support?kind=bug|idea`).
- Crashes: MetricKit (`MXDiagnosticPayload`), Apple's own crash diagnostics, delivered at the next launch. The app
  sends the exception, the termination reason and the top frames (binary + offset, not symbolicated).

- Follow-up (2026-11-25): the admin shows the reports as a board (to handle, in progress, solved); a card opens
  as a sheet with everything known about it. A report whose sender wants an answer carries a « Réponse envoyée »
  check (`replied`, migration 0010) and the Worker refuses to mark it solved until that check is on.
- Spam: a hidden field on the support form that only robots fill, 300 reports a day for all senders together, and
  3 000 app events an hour for all senders together (events have no per-sender limit: signed-out apps send them).

## Consequences

- No new service, secret or SDK. The Worker cost is one insert and one webhook call per report.
- MetricKit does not exist on tvOS: Apple TV crashes are only visible in Xcode Organizer / App Store Connect, for
  users who share diagnostics. Crash frames from iPhone need the build's dSYM (`atos`) to be read.
- No screenshots, no public voting on ideas: left out until someone asks.
- The App Store privacy answers must list « Diagnostics → Crash data » and « User content → Customer support »
  before the build that sends them is submitted.
