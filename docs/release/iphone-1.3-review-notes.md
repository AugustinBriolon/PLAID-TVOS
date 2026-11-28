# iPhone 1.3: review notes to submit

The iPhone 1.3 store version does not exist yet. When it is created, paste the paragraph below into its App Review
notes, after the demo-account paragraph, and check the App Privacy answers are published first
(`docs/release/app-privacy.json`: Other Diagnostic Data). The same text is already in the TestFlight beta review
notes since 2026-11-29.

Why (App Review gate, `.claude/CLAUDE.md`): builds from 202611282355 send each cast's diagnostic to the server
without anything on screen saying so (ADR 0060). Guideline 2.3.1 asks for such a feature to be described to the
reviewer, and 5.1.1 for the data to be declared.

> Cast diagnostics (iPhone/iPad): when playback is sent to a Chromecast (player > TV icon > Lire sur…), the app
> records what its player reports about that cast (device name, formats, errors; source addresses cut to their
> domain) and sends it to our server when the cast ends, for signed-in accounts only, so we can fix casts that fail.
> It is declared as Other Diagnostic Data in App Privacy and in the privacy policy. The same log can be exported in
> Réglages > Lecture > Exporter le diagnostic du cast.
