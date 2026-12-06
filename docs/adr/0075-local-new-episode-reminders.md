# 75. « New episode » reminders are local notifications planned from the release calendar

Date: 2026-12-06

## Status

Accepted. Builds on [ADR 0073](0073-iphone-calendar-as-month-index-and-agenda.md) (release calendar on the iPhone).

## Context

The owner asked to be told when a new episode of a followed series comes out. The release calendar already knows those
dates: TMDB's episode days for every series in Ma liste or in progress, kept on the device and asked again after 12 hours.
Plaid's backend runs on the Workers Free plan (10 ms of CPU, 50 subrequests per request; see the scale budget), so a
server that stores push tokens and fans out one APNs request per device would not fit, and would send a new kind of
data (a device token tied to an account) off the device.

## Decision

- On iPhone and iPad, the reminders are **local notifications** (`UNCalendarNotificationTrigger`), planned on the device
  from the calendar's entries by a pure planner, `EpisodeAlerts.plan` (Sources/Models, unit-tested).
- One reminder per series and day, at 9:00 on the viewer's clock (TMDB gives days, not hours); two episodes of one series
  on one day are one reminder. Films are left out. The 60 nearest are kept: iOS holds 64 pending requests per app.
- Reminders are planned again, replacing every pending one (`episode-alert:` ids), each time the app comes forward, the
  followed titles or the active profile change, or the switch flips. They follow the active profile of this device.
- Off by default. The bell next to the calendar button on Ma liste turns them on; the system permission is asked then,
  never at launch. A refusal shows how to allow them in the iPhone's Settings.
- A tapped reminder opens Ma liste on the series' page, at the episode's season.
- The Apple TV has no reminders: tvOS has no notification banners for apps.

## Consequences

- No server, no token, no new background mode: nothing new leaves the device, and App Privacy is unchanged.
- A date TMDB moves while the app stays closed is corrected at the next opening only; a series followed on another
  device reminds there, not here, until this device opens.
- Editorial notifications (an event film, a popular series) are not covered. The same mechanism can carry them later:
  a small list served by the backend and read at opening, planned as local notifications behind their own opt-in,
  since guideline 4.5.4 forbids promotional notifications without explicit consent.
