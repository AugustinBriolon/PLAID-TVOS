# 98. An Apple TV sign-in is approved from the iPhone app, after naming the screen

Date: 2026-12-14

## Status

Accepted. An exception to the N4 freeze (ADR 0095), on the owner's go of 2026-12-14. No migration, no new secret.
Deploy the Worker before the app builds that use the new routes.

## Context

- An Apple TV signs in by showing a QR code and `PLAID-` plus 4 digits (ADR 0066). The QR opened the web portal,
  where the viewer signed in again and confirmed, even with the iPhone app open and signed in next to them.
- `POST /api/device/confirm` already bound a code to the account of the caller's token. Reading it showed three gaps:
  - no limit: one signed-in account could confirm all 9,000 numbers in a loop. Every TV waiting at that moment then
    signed in to the caller's account and synced what its household watches into it. The limit of ADR 0066 only
    covered `/api/device/poll`;
  - no expiry check: a code past its 10 minutes was « approved » with a success message, and the TV said « expired »;
  - blind approval: `device_name` was stored but never shown, and there was no way to say no. Approving a code
    someone else reads out is the known attack on this kind of flow (RFC 8628, section 5.4).
- A code belongs to no account until it is approved. « Not for another account's code » therefore means two rules:
  an approval binds only to the caller's own account, and a code cannot be found or taken by guessing.
- Workers Free budget (ADR 0063): nothing may poll from the phone.

## Decision

- Server, additions only (shipped apps and the TV web apps keep working unchanged):
  - `POST /api/device/lookup` (signed in) answers `{deviceName, expiresIn}` for a code that is waiting and not
    expired, 404 otherwise. It changes nothing.
  - `POST /api/device/confirm` keeps its shape and now refuses an expired code.
  - `POST /api/device/deny` (signed in) ends a waiting code. The screen's poll then answers
    `{status: 'expired', reason: 'denied'}`: older builds read « expired », newer ones say it was refused.
  - 10 answers to codes that are not waiting, for one account or one address, lock both for 10 minutes on all three
    routes (isolate memory, the gate of ADR 0066).
- iPhone/iPad: Réglages › « Connecter une Apple TV ». Type the 4 digits (looked up at the fourth) or scan the TV's
  QR in the app. The app then names the screen and the account, and only « Approuver » signs the screen in;
  « Refuser » ends the code. Two requests per pairing, none repeated.
- The in-app scanner (VisionKit) takes a code only from `https://<the portal this app talks to>/pair?code=PLAID-NNNN`.
  The scanned address is never opened; frames stay on the device. Purpose string `NSCameraUsageDescription`.
- Apple TV: the sheet names the iPhone path first and says « refusée depuis l'iPhone » when it was.
- Rules live in `PairingApproval` and `PairTVModel` (`Sources/Features/Pairing`), tested without network.

## Options considered

### Option A — Universal link: the iOS Camera opens Plaid on the QR

One gesture fewer and no camera permission. Needs the Associated Domains entitlement, new provisioning profiles and
an `apple-app-site-association` file on `app.plaidtv.com`, and can only be proven after a production deploy on a real
device. Kept for later: it adds to this decision, it does not replace it.

### Option B — In-app approval with code entry and an in-app scanner (chosen)

Provable today on simulators against a local Worker (code entry), with one new permission. The scan itself needs a
real iPhone to be seen working.

### Option C — The phone discovers waiting TVs by network address

No code to type. The server would store addresses, households behind a shared address would see each other's
screens, and the phone would have to poll. Rejected.

## Consequences

### Positive

- A signed-in iPhone connects a TV in two taps after 4 digits, without the web page or a password.
- Random approval stops after 10 misses instead of never; an expired code can no longer be approved; the viewer sees
  which screen they let in and can refuse it.

### Negative

- The lock is per isolate, like ADR 0066: it slows guessing, it does not make it impossible across isolates.
- A viewer who mistypes 10 codes in 10 minutes waits, on the portal too.
- A new permission to explain to App Review (camera), used on one screen.

### Neutral

- The web portal still works and is still the path for someone without the app; it does not show the screen's name
  before confirming yet.
- `pairing_codes.status` gains the value `denied` (free text column, no migration).

## References

- RFC 8628, OAuth 2.0 Device Authorization Grant, section 5 (security considerations).
- ADR 0066 (poll secret and poll rate limit), ADR 0063 (request budget), ADR 0095 (freeze).
- `backend/test/worker.test.ts`: « a signed-in phone sees which screen asks… », « approving codes at random… ».
