# simpler-mac

Read `README.md` first for what the app is and how to build it.

## Product rules

- The app's name is **Simpler Mac**. The repo, package and executable are `simpler-mac`, and
  the bundle ID is `dev.lubelski.simpler-mac`. Until 2026-11-29 all of them were
  `mac-simplifying-tweaks` (owner's direction to rename, 2026-11-29).
- The built app is `Simpler Mac.app`, its `CFBundleName` plus `.app`. Keep it that way. An
  installed copy from before the rename finds its update in the zip by that name, so a
  different file name breaks updates for those copies.
- `SettingsCarryOver` copies settings from the old bundle ID once, on first launch. Keep it
  until no copy from before the rename (0.1.x) is left.
- Its user is not technical. Every word on screen is plain: no "Accessibility API", no "event
  tap", no "AX". A tweak's sentence says what the person will notice.
- A tweak is one kind of thing. Every tweak is a type that conforms to `Tweak`, has a name,
  one sentence, an on and off switch, and `start()` and `stop()`. The list holds only tweaks,
  and every row works the same way. Do not add a second kind of row.
- The Apps Menu is a tweak with one exception: its page also holds the editor for its list
  of things to open. It is still one row with one switch, and the switch is its whole setup:
  on puts its icon in the Dock, off takes it out. The owner's words: "it can be just another
  simplification. it doesn't disable anything in its own right, but it simplifies 'opening
  the thing'" (owner's direction, 2026-12-09). It starts off, which is the session's
  reading. Do not take it as leave to add other pages with editors.
- The Apps Menu's panel cannot be edited: nothing in it is dragged, removed, renamed or
  reordered. The owner's words: "they are _not_ editable from the menu itself. it has no
  drag mechanics" (2026-12-09). Its search field filters the menu's own things and shows
  nothing else from the Mac.
- Things are added to the Apps Menu from lists the app reads off the Mac, not typed in:
  every app in the Applications folders and every page of System Settings. The owner's
  words: "we can just auto-index all of applications and all of user applications and all
  of settings (web is different)", with a file picker kept as "an escape hatch"
  (2026-12-09). A web page is typed in. A list offers only what works on this Mac, under
  the name this Mac uses, which is the session's rule from a trial where "CDs & DVDs" was
  offered on a Mac with no such page.
- Sections in the Apps Menu are optional labels over groups of things: "optional labeled
  sections" in the owner's words (2026-12-09). A menu with no sections is a complete menu
  and shows no headings. Once it has a section, things in none sit under "Unfiled", last:
  "any unfiled item should go into an Unfiled section and that should sort to the bottom"
  (owner, 2026-12-10). Sections are made and changed only in Settings, like everything else
  in the menu. There a thing can be dragged from one section to another.
- An app in the Apps Menu can open a new window or a new tab on each click, a choice made
  per app in Settings. The owner's words: "one-of per kind", and for Chrome "a new window vs
  new tab distinction" (2026-12-10). Each app is asked in its own way. None is asked in a
  way that makes macOS show the person a permission prompt, which is the session's rule.
- The Dock is written and restarted only when the person flips the Apps Menu's switch,
  never at launch or on a timer. That is the session's rule, from a restart making the Dock
  vanish for a moment.
- To add a tweak: one file with the type, and one line in `TweakRegistry`. Its rules go in
  `SimplerMacCore` with tests, and its system calls stay in the app target.
- A tweak's switch is on unless the person turned it off, so a tweak starts working as soon
  as the access it needs is allowed. Switches persist in `UserDefaults` as
  `TweakEnabled.<id>`. Never change a shipped tweak's `id`.
- Accessibility access is asked for only from the **Allow…** button, never at launch. While it
  is missing, the menu says so plainly, and each tweak that needs it shows as waiting, not
  broken. The app reads the access state every two seconds, since macOS sends no notice.
- Block full screen has three layers: the event tap turns a click on the green button
  (`AXFullScreenButton`) into a zoom, the same tap drops Control-Command-F and Globe-F, and the
  backstop sets `AXFullScreen` back to false on any window that gets there anyway. Every
  decision is in `FullscreenEventFilter` and `FullscreenRestorePolicy`, tested.
- The event tap runs on its own thread, because finding what is under the pointer waits on
  the app there. Keep slow work out of the tap's callback: the system turns off a tap that
  answers slowly (the callback turns it back on).
- Never send an Accessibility request that can reach this app's own process from the tap's
  thread. macOS answers it inside this process on that thread, which runs SwiftUI views off
  the main thread and crashes the app (0.1.0 did). The tap checks the window server's list
  first and passes a click on this app's own windows untouched.
- Native full screen is what this tweak avoids, for two reasons: it moves the window to a
  Space of its own, and it takes over the whole display with no visible way back. No
  exceptions for video yet. When video gets one, it should fill the display on the current
  Space, not open a new Space.
- The app is not sandboxed and has no entitlements: a sandboxed app cannot use the
  Accessibility API on other apps, and the hardened runtime needs no entitlement for it.
- Settings has General, Tweaks, Experiments, and Debugging. A new section goes above
  Experiments. Debugging is always last. Keep font weight constant across hover and
  selection.
- Experiments are switches in Settings, off by default, backed by the `Experiment` enum.
  There are none yet.
- Debugging lists recent activity: each time a tweak stepped in. It lives in memory only.
- Target the current macOS only. SwiftUI first, AppKit only where needed. No third-party
  dependencies beyond Sparkle.
- Use placeholder names in fixtures, samples, and renders. No real names or emails.

## Working here

- Someone may be using this Mac. Do not launch the app, open a window, take focus, or change
  system settings. Use `scripts/render-previews.sh` for evidence, and look at the PNGs in
  `build/renders`. It runs the bundle's binary with `--render-previews`, which sets the
  activation policy to prohibited, draws offscreen, and starts no tweak.
- In renders the switches draw without the accent color, since an app that is never active
  draws its switches that way. The knob's side shows on or off.
- `scripts/bundle.sh` builds `build/Simpler Mac.app` and installs nothing. It
  signs with `SIMPLER_MAC_SIGNING_IDENTITY`, else a Developer ID, else a
  `simpler-mac development` certificate, else ad hoc. An ad hoc build loses its
  Accessibility grant on every rebuild, which a development certificate would fix. Do not
  create certificates unless the owner asks.
- Run `swift build` and `swift test` before committing.
- The Accessibility calls and the event tap can only be tried on a real screen. A pull
  request lists what is left to try there.

## Branches, checks and merging

Agents may merge their own pull requests autonomously in this project (owner's direction,
2026-11-29). This includes implementation subagents.

- Work on task branches in worktrees. Never push to `main` directly.
- Review the diff and run `swift build` and `swift test` before merging. The pull request
  says what passed, what was not run, and what is left to try on screen.
- Squash-merge by default. The permission to merge is not a duty to merge a change with
  unresolved risks or failing checks.
- A pull request that changes this file is not covered. The owner approves it, and a session
  that changes agent rules deploys it (owner's direction, 2026-11-29).

## Updates and releases

- `Sources/simpler-mac/AppUpdater.swift` is the only file that imports Sparkle.
  Views ask `AppUpdater.isAvailable` and show no update UI when it is false.
- Only a build from `scripts/release.sh` has a feed URL and public key, so only it updates.
  An update installs and relaunches as soon as it is downloaded, since the tweaks keep
  nothing in memory that matters.
- `scripts/release.sh --check` and `--dry-run` change nothing. Run a real release only when
  the owner asks. Do not generate Sparkle keys or touch the Keychain.
- Never push to `main`. A push to `main` may ship a release.
