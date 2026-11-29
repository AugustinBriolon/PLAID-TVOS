# 66. A signed-out device learns why, and pairing codes cannot be guessed

Date: 2026-11-27

## Status

Accepted. Needs migration `0014_sign_out_reason_and_pairing_secret.sql` before the Worker is deployed.

## Context

- Going over the plan's device limit signs the least recently used device out (ADR 0036). That device got a plain
  401, found it up to five minutes late, and showed « retiré depuis un autre appareil » (Apple TV) or a bare sign-in
  screen (iPhone). The device that signed in was told nothing.
- Pairing codes are `PLAID-` plus 4 digits: 9,000 numbers. `/api/device/poll` needs no authentication, so polling
  numbers could collect the token of a code that had just been approved. Codes were never deleted: drawing a number
  used before failed the INSERT with a 500, and the numbers would have run out.

## Decision

- `sessions.revoked_reason` is `'limit'` when a sign-in pushed the session out. The 401 of `/api/pulse`,
  `/api/account` and `/api/devices` then carries `{code: 'signed_out', reason: 'device_limit' | 'removed'}`. One
  extra read, on the 401 path only. Older apps ignore the fields.
- Sign-in answers (`login`, `register`, `device/poll`) carry `signedOut`: the names of the screens pushed out. The
  apps show « X a été déconnecté : votre formule limite le nombre d'appareils… ».
- The apps handle a 401 on the pulse at once, and the iPhone sign-in screen says why the device was signed out, as
  the Apple TV welcome screen does.
- Pairing:
  - a build that sends `secure: true` gets a `pollSecret` and must send it with every poll; a wrong or missing
    secret answers like an unknown code;
  - an address that polls 20 unknown codes waits 10 minutes (isolate memory, like the admin login gate);
  - codes dead for more than an hour are deleted when a new code is asked, and a number in use is drawn again;
  - numbers come from `crypto.getRandomValues`.

- Amended 2026-11-29 (owner's request): an Apple TV signed out from the account on 2026-11-26 kept showing every
  profile, « Reprendre » and « Ma liste » as they were, unsynced, after « Continuer sans compte ». A device the account
  signed out now starts from a blank guest profile when it continues without an account
  (`CloudSyncEngine.continueWithoutAccount`, the same reset as signing out); signing in again still merges and restores
  what the account holds. Only what was done on that device after the sign-out is lost. The flag is kept across
  launches. A device that never had an account keeps its profiles.

- Amended again 2026-11-29: an iPhone signed out from the web, then signed in to another account, kept and merged the
  first account's profiles and progress into the new one. The account that signed the device out is now remembered
  (Keychain) until the next sign-in; signing in to another account first clears the household
  (`AuthService.willSignInToAnotherAccount` → `CloudSyncEngine.clearLocalHousehold`). The same account still merges
  and restores. « Se déconnecter » moved from Réglages › Compte to the main Réglages page on iPhone.

## Consequences

- Builds published before this change pair with the code alone: for them only the rate limit applies. The secret
  can become mandatory once the update prompt (roadmap) has moved viewers to newer builds.
- The rate limit lives in one isolate's memory: it slows guessing, it does not make it impossible across isolates.
- A session removed by hand and one that was signed out normally both read `removed`.
