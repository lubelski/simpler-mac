<p align="center"><img src="docs/icon.png" width="128" alt="Simpler Mac icon: a switch turned on"></p>

# Simpler Mac

A menu bar app that switches off the confusing parts of macOS, for someone who wants the Mac
to stay put. Each change it makes is a **simplification**: one switch, one plain sentence
that says what it does, and a short explanation in Settings of what used to happen, what
happens now, and how to get the old behavior back, with a picture where one helps. Each
simplification has its own starting point: Block full screen starts on, and one that changes
a macOS setting starts off until you turn it on. You turn each one on or off on its own page in
Settings. They are meant to be set once and left alone, so the menu bar panel has no switches:
it says in one line how many are on, such as "4 simplifications are on.", and how many more
wait for permission, and has Settings…, Check for Updates… and Quit.

The first simplification is **Block full screen**: it stops windows from filling the whole
screen by accident. macOS has no setting for that, so it works in three layers:

1. A click on a window's green button zooms the window instead of taking it into full screen,
   as Option-clicking it does. In most apps that fills the screen's free area. A second click
   puts the window back to its earlier size.
2. The full screen shortcuts, Control-Command-F and Globe-F, do nothing.
3. A window that goes full screen another way, such as from the View menu or a video's full
   screen button, is brought straight back out.

Five more each change a macOS setting that is easy to change by accident, hard to find
again, or not in System Settings at all. Each starts off, says what the macOS feature does, and changes nothing until you turn
it on:

- **Keep windows put when you click the desktop**: a click on the desktop picture no longer
  sweeps every window off the screen (`com.apple.WindowManager`
  `EnableStandardClickToShowDesktop`).
- **Keep Stage Manager off**: turns Stage Manager back off within a second if anything turns it
  on, such as its button in Control Center (`com.apple.WindowManager` `GloballyEnabled`).
- **Keep the Dock as it is**: locks the Dock's apps, size and position (`com.apple.dock`
  `contents-immutable`, `size-immutable`, `position-immutable`). The Dock restarts.
- **Turn off screen corners**: the four Hot Corners do nothing (`com.apple.dock`
  `wvous-*-corner` and `wvous-*-modifier`). The Dock restarts.
- **Hide Ask Siri in right-click menus**: on macOS 27 with Siri's AI features on, "Ask Siri"
  no longer heads every context menu. System Settings has no switch for it. This is a
  workaround people found, not one Apple supports: it sets the global Apple menu filter
  (`-g` `NSAppleMenuAllowedItems`) to a list that allows every Apple menu item, so the Apple
  menu looks the same and macOS stops adding Ask Siri while the filter is set. It shows after
  logging out and back in, and a macOS update may undo it. It does not hide the floating
  "Write with Siri" buttons, which would need admin rights.

Turning one off puts back each value it found, and deletes a key that was not set. Those
values are saved in Simpler Mac's own preferences, so a quit, crash or update in between still
puts back the right ones. Quitting leaves the settings as they are. If you change one of
these settings yourself while its switch is on, your change wins: the switch turns itself off
and puts back the other settings it changed. Stage Manager is the exception, since keeping it
off is the point of that switch. None of the five needs Accessibility access.

## What it needs

- macOS 27.
- Accessibility access, in System Settings, Privacy & Security. On macOS 27 that page is
  called Device Control and Data Access. Settings, System Access shows whether it is given,
  with the app's icon and one sentence, and has one button, **Show Me Where**. The button
  asks macOS once, which puts Simpler Mac in the list with its switch off, opens System
  Settings at that list, and shows a small floating helper beside the System Settings window.
  The helper shows a picture of Simpler Mac's row with its switch turning on, and the app's
  icon to drag into the list if it is not there. It follows the window, closes when System
  Settings closes, and when access is given shows a check mark, closes, and brings Settings
  back showing the green status. The app asks only from that button, never at launch. Until
  then each simplification that needs it, which today is Block full screen, shows as waiting,
  and **Show Me How…**, in the menu bar panel's permission callout and on that simplification's page in Settings,
  opens System Access and starts the helper. The other five need no access.

The menu bar item is the app icon's switch. It shows on (knob at the right, like the icon)
while at least one simplification is working, and off (a hollow knob at the left) while
none is, such as while the app waits for access.

## Working in this repo

- Make a worktree from `origin/main` (`git worktree add .wt/wt-NN -b <branch> origin/main`).
  `swift build && swift test` takes under a minute and needs no screen.
- `AX.timeout` (0.25 s) is set on the system-wide element, so it applies to every Accessibility
  call this app makes. An app answers only once its main thread is free: a zoom, for one, is
  answered after its slide of up to 0.35 s, so the call reports no answer though it worked.
- To see what AppKit does with an Accessibility action without touching a window,
  `dyld_info -disassemble /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit` reads
  it from the shared cache. Calls show as stub addresses. A small program that loads AppKit
  and reads the `adrp`/`add` pair at a stub (plus AppKit's slide) gets the selector's name.
- Each simplification's Settings page renders to
  `build/renders/settings-simplification-<id>-{light,dark}.png`, with a mix of switches so
  the sidebar shows both state lines, and the menu bar panel to `panel-*.png`, one per form
  of its status line. `scripts/render-previews.sh` rebuilds the bundle first, so it takes a
  minute.
- The sidebar uses the system's own label style, which sets the icon beside the first line
  of a two-line row, at the sidebar icon size chosen in System Settings. A custom
  `LabelStyle` that centers the icon loses that size and misaligns the text column, so it
  was tried and dropped. Check the sidebar in the renders after picking a symbol.
- The words the panel and the sidebar show live in `SimplerMacCore`, tested:
  `PanelStatusLine` for the panel's line, and `SimplificationInfo.stateText(for:)` for each
  sidebar row's second line.
- The setting simplifications' tests are all in `Tests/SimplerMacCoreTests/PreferenceChangerTests.swift`,
  with an in-memory `FakePreferenceStore`.

## Build

```sh
swift build && swift test
scripts/bundle.sh            # builds "build/Simpler Mac.app", launches nothing
scripts/render-previews.sh   # draws the panel and Settings to build/renders, no window
scripts/render-icon.sh       # redraws the app icon from Sources/SimplerMacCore/AppIconDrawing.swift
```

Run the built bundle, not `swift run`. The bundle carries the Info.plist that keeps the app out
of the Dock and the SDK stamp that gives it the current look.

Releases are signed with a Developer ID, notarized, and published as GitHub Releases that the
app updates from with Sparkle. `scripts/release.sh --check` says whether a Mac can release.

## The rename

Up to version 0.1.1 the app was `mac-simplifying-tweaks`, with the bundle ID
`dev.lubelski.mac-simplifying-tweaks`. It is now `simpler-mac`, with the bundle ID
`dev.lubelski.simpler-mac`. macOS sees a new bundle ID as a new app, so a copy that updates
across the rename:

- keeps its settings: the first launch copies them from the old preferences, once
  (`SettingsCarryOver`);
- asks for Accessibility access again, since macOS keys that grant on the bundle ID;
- registers its own login item if the old app was set to open at login;
- keeps its old file name, `mac-simplifying-tweaks.app`, because Sparkle installs an update
  where the old copy was. Renaming it to `Simpler Mac.app` in Finder is safe.

## How it is built

- `Sources/SimplerMacCore`: the `Simplification` protocol, the `SimplificationController`
  that starts and stops simplifications from their switches and the Accessibility state, and
  the rules each simplification follows, such as which clicks and keys Block full screen
  drops, and the steps and placement of the System Access helper (`AccessHelperFlow`,
  `AccessHelperPlacement`). No UI and no system calls, so it is all tested.
- `Sources/simpler-mac`: the app. The menu bar panel, Settings, the updater, the drawings
  for each simplification's picture, and each simplification's system side: event taps,
  Accessibility calls, `CFPreferences` writes, and restarting the Dock.

To add a simplification, write one type that conforms to `Simplification` in a file of its
own, and add one line to `SimplificationRegistry`. One that only changes macOS settings is a
`PreferenceChangeSpec` in `SimplerMacCore` (`SettingSimplifications.swift`) and a three-line
subclass of `PreferenceSimplification` that names it. `PreferenceChanger` holds its rules, with
tests against a preference store in memory. A value can be a Boolean, number, string, or
an array of those, and `PreferenceKey.globalDomain` names the global domain (`defaults -g`). Its `SimplificationInfo` gives its name,
the short name and SF Symbol its Settings page is listed under, its sentence, explanation,
optional picture (a case of `SimplificationPicture`, drawn in `SimplificationPictureView`),
the few words the Settings sidebar shows under its short name while it is on and while it is
off (`stateWhileOn`, `stateWhileOff`, such as "Locked" and "Not changed"), and whether it
starts on. Its Settings page and sidebar item come from that, with no other
change.

Switches are saved under `TweakEnabled.<id>`. "Tweak" was the app's earlier word for a
simplification, and the key keeps it because installed copies already saved switches under
it.

## Settings

The Settings window can be resized, down to a smallest size at which every page and picture
still fits, and it remembers its size. Its sidebar has three headings:

- **General**: General, and System Access.
- **Simplifications**: one page for each simplification, in `SimplificationRegistry`'s order.
  Each row has its icon and two lines: its short name, and under it where it stands in its
  own words, such as "Dock" over "Locked" or "Not changed", or "Waiting for permission" while
  it waits for access. A simplification's page has its name, sentence and switch at the top,
  then its explanation and picture.
- **Other**: Debugging, which is always last.

The headings depart from the other Mac apps in this family, whose Settings sidebar is one
fixed list of sections with no headings. Here a list of one page per simplification needs a
heading of its own to sit under, and General and Debugging are grouped around it so every
item sits under a heading.

This app has no Experiments section and no `Experiment` enum, which the other Mac apps in
this family share. It was removed on the owner's direction, to keep Settings to what the
person using the Mac needs.

## Thanks

The System Access helper, a panel that follows System Settings and offers the app to drag into
its list, follows the pattern of [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow)
(MIT License). Simpler Mac has its own smaller version and does not depend on it.
