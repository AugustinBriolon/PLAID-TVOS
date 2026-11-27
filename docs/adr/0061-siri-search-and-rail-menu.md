# 61. Siri searches Plaid; Menu on an arrow-opened rail goes back to the page

Date: 2026-11-26

## Status

Accepted. Amends the rail's Menu behaviour described in RootView (ADR 0010, 0011).

## Context

- The owner wants to search by voice from anywhere in the Apple TV app, not only in the Search tab's keyboard. On
  Apple TV the Siri button belongs to the system: no app can take it over.
- On the rail, Menu leaves the app, as tvOS expects at the top level (page → Menu opens the rail → Menu exits). But
  the rail is often reached by accident with an « up » from the top of a page; a reflex Menu then closed the app.

## Decision

- `SearchInPlaidIntent` (`ShowInAppSearchResultsIntent`, tvOS 17.2+) with the App Shortcut « Rechercher dans Plaid »:
  Siri opens Plaid on the Search tab with the spoken term, closing a playing title first.
- Menu on the rail still exits when the rail was opened with Menu. When it was reached with an arrow, Menu returns
  the focus to the page instead.
- Amended 2026-11-27 (focus audit on the simulator): the rail is reached only with Menu or with « left » that moves
  nothing on the page (`requestRailIfFocusStayed`). Until then it stays disabled, so « up » or « down » with nothing
  above or below no longer lands on it. An empty « Ma liste » hands the focus to the rail.

## Consequences

- Voice search goes through Siri's phrasing (« Dis Siri, rechercher dans Plaid »); Siri asks for the title when the
  phrase does not carry one.
- The way out of the app stays two Menu presses from a page's root; an accidental trip to the rail no longer ends the
  session.
