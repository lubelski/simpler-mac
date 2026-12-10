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

The first simplification, **Put an Apps Menu in the Dock**, adds rather than turns off: see
[The Apps Menu](#the-apps-menu) below. It simplifies opening the things a person uses, now that
Launchpad is gone and the Applications folder shows every app there is.

**Block full screen** stops windows from filling the whole screen by accident. macOS has no setting for that, so it works in three layers:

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

## The Apps Menu

<p><img src="docs/apps-menu-icon.png" width="64" alt="The Apps Menu's icon: a grid of four squares"></p>

One icon in the Dock, beside the Finder, that opens a small panel holding a fixed set of things
to open: apps, web pages, and pages of System Settings. It is like Launchpad without the full
screen and without every app. The panel shows the things as a grid of four across, with
icons large enough that a name such as "Google Chrome" fits under its own, or as a list. A
small search field at the top filters only what is in the menu. It does not have the keyboard
focus when the panel opens: typing a letter moves the focus into it with that letter, and so
does a click in it. The arrow keys move one highlight between the things, up and down in the
list and all four ways in the grid, and Return opens it. A search highlights its first match;
while text is typed, left and right move in the text and up and down step through the
matches. A click on a thing opens it and closes the panel. Escape, a click elsewhere or a
second click on the Dock icon close it, and hand the keyboard back to the app that was in
front. Nothing in the panel can be dragged, removed, renamed
or reordered, and it has no right-click menu. Whoever sets up the Mac chooses the things in
Settings.

- **The switch is the whole setup.** Turning it on puts the icon first among the Dock's kept
  apps (`com.apple.dock` `persistent-apps`) and restarts the Dock once. Turning it off takes the
  icon out, restarts the Dock once, and quits the Apps Menu. Simpler Mac writes the Dock and
  restarts it only when the switch is flipped, never at launch or on a timer. It works with the
  Dock locked by "Keep the Dock as it is", whose lock keys it never touches, and the lock then
  keeps the icon from being dragged out.
- **If the icon leaves the Dock** while the switch is on, such as when it is dragged out of an
  unlocked Dock, the person's change wins, as with the settings above: within about ten seconds
  the switch turns itself off, without restarting the Dock. A launch with the switch on and the
  icon gone does the same.
- **The panel is a second app,** `Simpler Mac.app/Contents/Helpers/Apps Menu.app`, bundle ID
  `dev.lubelski.simpler-mac.apps-menu`, with no menu bar or window of its own (`LSUIElement`).
  The Dock starts it on the first click, and it shows its panel then and on every later click.
  It keeps running between clicks, and works whether or not Simpler Mac is running. When
  Simpler Mac starts, it asks an Apps Menu of another build to quit, so after an update the next
  click starts the new one.
- **Where the list lives:** one file, `~/Library/Application Support/dev.lubelski.simpler-mac/Apps Menu/apps-menu.json`,
  with the pictures fetched for web pages beside it in `Site Pictures/`. The two apps have
  different bundle IDs, so their preferences are in two places; neither is sandboxed, so both
  reach this folder. Settings saves the whole file on each change, and the panel reads it each
  time it opens, so a change shows on the next click.
- **The three kinds of thing.** An app shows its own icon. A web page has a name, an address,
  and the browser it opens in, which may differ from the default browser. Its icon is the
  site's picture on a white tile, with a small badge of the browser at the lower right, or the
  name's first letter on a plain tile when the site has no usable picture. A page of System
  Settings is any page the Mac has, with the System Settings icon and a small badge.
- **A new window or tab each time.** A click on an app brings it forward, or launches it.
  For an app that can, a right-click on it in Settings has **When Clicked**, with "Open the
  App" (the default), and the choices that app has, "Open a New Window" and "Open a New Tab";
  the list view then says "App, new window each time" or "App, new tab each time". Two apps
  have it, each asked its own way, and neither way makes macOS ask the person for permission,
  since none is AppleScript or an Apple Event to the other app:
  - **Google Chrome:** a new tab opens the address `chrome://newtab` with Chrome. A new window
    launches Chrome again with `--new-window`, which the running Chrome takes over (as
    `open -na "Google Chrome" --args --new-window` does). With more than one Chrome profile,
    Chrome would show its "Who's using Chrome?" picker instead, so the profile used last, from
    Chrome's `Local State` file, is named with `--profile-directory`.
  - **iTerm2:** its own macOS services, "New iTerm2 Window Here" and "New iTerm2 Tab Here",
    with the home folder.

  When the app is not running, a click opens it the plain way, and it shows a window by
  itself. When a request fails, the click opens the app the plain way, so it always opens
  something. The choice is stored on the app as `whenClicked`, only when it is not the
  default; 0.11 and earlier ignore it. The table of apps is `AppsMenuNewWindowApps`, so a third
  app is one more entry.
- **Sections.** A thing may sit in one labeled section, or in none. A menu with no sections
  shows its things as one run, with no headings. Once it has a section, the panel and the
  Settings page show each section's name as a small grey heading over its things, in the
  person's order, and the things in no section last, under "Unfiled". "Unfiled" is a fixed
  label, not a section: it cannot be renamed, removed or moved, shows only while it holds
  something, and is never taken as a section's name (typed as one, in any letter case, it is
  refused with a plain line; a section of that name in a file reads as no section). Headings
  cannot be clicked, and the arrow keys pass over them. A search shows its matches as one run,
  without headings. **Edit Sections…**, in the page's "…" menu, lists the sections: drag a row
  or press Option-Command-Up or -Down to put them in order, double-click or press Return to
  rename, "+" to add, and "−", Delete or the row's right-click to remove. Removing a section
  moves its things to Unfiled and never removes a thing. A section stays until it is removed,
  even with nothing in it; the panel leaves an empty section out, and Settings shows it so
  things can be dragged into it. In Settings, and never in the panel, a thing dragged onto
  another section's heading or things, or onto Unfiled, moves there; things keep the order
  they were added in. A thing's right-click keeps "Move to Section", with "New Section…".
- **Names in the grid** wrap to two lines at the same size, centered, breaking between words.
  Every cell keeps room for two lines, so icons in a row line up. A name too long for two
  lines is cut with "…" in the middle of the second line, as the Finder does, so its end
  stays, and hovering shows it whole.
- **Adding.** One **Add…** button in Settings opens "Add to the Apps Menu", with three parts.
  **Apps** lists every app in `/Applications`, `/System/Applications` and `~/Applications`,
  and one level of folders in them such as Utilities, found when the sheet opens by reading
  those folders. Several can be ticked at once. Where two or more rows have the same name,
  such as an app in Applications and a web app of that name in Chrome Apps, each of them
  shows its folder in a quiet second line; a row whose name is its own shows only the name.
  **Choose Another App…** opens the open panel for an app somewhere else, and puts the
  chosen apps in the list, ticked. **Settings** lists the pages of System Settings this Mac
  shows, read from the System Settings extensions in `/System/Library/ExtensionKit/Extensions`
  that say they open from an `x-apple.systempreferences:` address, by the names System
  Settings shows on this Mac: "Energy", not "Battery", on a Mac without a battery, no "CDs
  & DVDs" without a disc drive, and no "Trackpad" without a trackpad. A few are left out: the ones for schools, for managed Macs, and
  two that are not pages of their own. **Web Page** takes an address, a name and the browser;
  the name fills in from the address, with the page's title when it comes back within a few
  seconds, until a name is typed. Each list has its own search, and things already in the menu
  are grey and say so. The **Add** button adds everything ticked in Apps and Settings, and the
  web page when its address is a web address, whichever part is showing, and its number says
  how many that is ("Add 5").
- **The network.** When a web page is added, or its address changes, Simpler Mac fetches the
  site's picture once: the page's own `apple-touch-icon` or `icon` link, else
  `/apple-touch-icon.png` or `/favicon.ico` on the site. It keeps it on disk and never fetches
  it again for that page. While a web page's address is typed in the Add sheet, it also reads
  the start of the page for its title, to fill in the name. Those are the only times Simpler
  Mac goes to a web site. The panel never fetches anything.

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
  opens System Access and starts the helper. The other six need no access.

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
- The Apps Menu has three parts. Its rules are in `SimplerMacCore` (`AppsMenu.swift`,
  `AppsMenuDock.swift`, `AppsMenuPanelGeometry.swift`, `SiteIconLinks.swift`), tested in
  `Tests/SimplerMacCoreTests/AppsMenuTests.swift` with an in-memory `DockAppsStore`, never the
  real Dock. What both apps draw is in `Sources/AppsMenuKit`. The panel app is
  `Sources/apps-menu/main.swift`; the switch's system side and the Settings page are in
  `Sources/simpler-mac/AppsMenu*.swift`.
- The Apps Menu renders to `build/renders/settings-simplification-apps-menu-*.png` (grid light
  and dark, `-list`, `-sections`, `-sections-list`, `-unfiled`, `-unfiled-list`, `-many`
  (enough things to fill the area, an empty section, long names), `-many-list`, `-empty`,
  `settings-window-minimum-apps-menu-*` and `settings-window-large-apps-menu-many`),
  `build/renders/apps-menu-panel-*.png` (grid, a highlight, list, filtered, nothing matches,
  empty, `sections-*`, and `unfiled-*`), `build/renders/apps-menu-add-*.png` (the Add sheet's
  three parts, each with ticks in two parts so the button's count shows, and `same-name`,
  made-up apps that share a name), and `build/renders/apps-menu-edit-sections-*.png`. The
  renders use apps that
  come with macOS, web pages at `example.com`, which have no picture, and Google Chrome, for
  its long name, where it is installed. The Add sheet's renders get their lists from
  `AppsMenuSamples.sources`, never from this Mac.
- The menu's file (`AppsMenuContents`) keeps `sections`, the names in the person's order, and
  each thing's `section`. Change the things only through `AppsMenuContents`' own methods
  (`add`, `move`, `addSection`, `moveSections`, `drop` and the rest), which keep the list of
  sections true to the things. A section with nothing in it stays until it is removed; a copy
  from before this (0.11 and earlier) drops it on reading, which is harmless. A known
  settings page is written by its short name (`"wifi"`), as 0.8.0 wrote it, so that copy still
  reads it; any other by its extension's bundle ID.
- A System Settings extension's `Info.plist` says whether its page opens from the address
  (`EXAppExtensionAttributes`, `SettingsExtensionAttributes`,
  `allowsXAppleSystemPreferencesURLScheme`), and `Bundle.localizedInfoDictionary` gives the
  name System Settings shows, from `InfoPlist.loctable`. The plain `CFBundleDisplayName` is often
  the program's name ("PowerPreferences"), so `SettingsPageIndex` uses it last. To see what the
  rules keep on this Mac without running the app, compile `Sources/SimplerMacCore/*.swift` and
  `Sources/simpler-mac/SettingsPageConditionsReader.swift` (with its `import SimplerMacCore`
  taken out) with a small `main.swift` that calls `SettingsPageIndex.page` on each extension
  (`xcrun swiftc`). Compiling the Core of `origin/main` the same way gives the list before a
  change, to compare.
- Which pages System Settings shows, and under which name, is in the same place:
  `SettingsExtensionAttributes.representations` lists forms of the page, each with a
  `predicate` such as `powersource.battery == YES`, an optional `hidden`, and an optional
  `sidebar-name`, a key in the extension's `Localizable.loctable` ("ENERGY_SAVER_PREF_TITLE" is
  "Energy") or the name itself ("Login Password"). A form may name a preference to read
  (`values_from_preferences`), as Game Controllers does with `com.apple.GameController`
  `showGCPrefsPane`. `SettingsPageIndex.showing` takes the first form that holds.
  `SettingsPageConditionsReader` checks the battery (`IOPSCopyPowerSourcesInfo`), a disc drive
  (`IOCDBlockStorageDevice` and its kin in the I/O Registry), a trackpad, and the guest user. On
  macOS 27.2 the facts named are `powersource.battery`, `device.cddvd`, `device.mouse`,
  `device.trackpad`, `device.touchID` and `user.isguest`; the mouse and Touch ID are not
  checked, so those pages stay as before. A trackpad counts as there when the Mac has a battery
  (every Mac laptop has a trackpad), when a device in the I/O Registry is marked as one by its
  driver (`HIDDefaultBehavior` or `Accessory Category` "Trackpad", or `TrackpadEmbedded`; see
  `AppleBluetoothMultitouch.kext` and `AppleTopCaseDriverV2.kext`), or when a HID device's
  `DeviceUsagePairs` has the Digitizer Touch Pad usage (0x0D, 0x05). Reading the registry asks
  for nothing. Headphones (`com.apple.HeadphoneSettings`) has no forms: it has
  `hasPersonalities`, and System Settings shows an entry for each pair of Apple headphones
  connected. Which are connected is Bluetooth, which a person would be asked to allow, so the
  page stays in the list. `LAContext.biometryType` says Touch ID on a Mac mini with no Touch ID
  keyboard, so it does not answer `device.touchID`. Extensions marked
  `providesAvailabilityCheck` (Family, Classroom) also ask their own code, which cannot be read
  from disk. To list every page's attributes:
  `for e in /System/Library/ExtensionKit/Extensions/*.appex; do plutil -extract EXAppExtensionAttributes.SettingsExtensionAttributes json -o - "$e/Contents/Info.plist"; done`.
  System Settings' own sidebar order is in `/System/Applications/System Settings.app/Contents/Resources/Sidebar124.plist`.
- The Add sheet's rules are in `SimplerMacCore`, tested in `AppsMenuAddSheetTests.swift`:
  `AppsMenuAddPlan` for what the button adds and says, `AppsMenuAppLocations` for the folder
  shown under rows that share a name, and `SettingsPageIndex.showing` for the pages.
- Sections and Unfiled are grouped in one place, `AppsMenuSections.groups` (Settings passes
  `includingEmptySections: true`); the panel's arrow keys, search and size all follow it. What
  a drag onto a section does is `AppsMenuSectionDrop`, and how a name fits under its icon is
  `AppsMenuGridName`, which takes a measuring function so its tests need no fonts.
  `AppsMenuGridNameLabel` (in `AppsMenuKit`) measures with `NSFont` and keeps a point spare.
  All are tested in `AppsMenuSectionsTests.swift`.
- In Swift Testing, `#expect(contents.addSection("A") == "A")` does not compile for a mutating
  method (the macro captures the value as a constant). Call it first, then `#expect` the result.
- The Settings page's things area takes the window's free height from the page `Form`'s
  `onScrollGeometryChange`: the gap between the visible height and the content height is added
  to the area, down to its minimum. It works in the offscreen renders too, so
  `settings-window-large-apps-menu-many` shows it.
- Dragging a thing between sections, the Edit Sections list's drag and its inline rename, and
  scrolling to a new thing after an Add cannot be seen in a render; try them on screen.
- What a click on an app does is decided in `SimplerMacCore` (`AppsMenuNewWindow.swift`, tested
  in `AppsMenuNewWindowTests.swift`): the table `AppsMenuNewWindowApps`, the decision
  `AppsMenuClickPlan.plan(for:isRunning:chromeLocalState:)`, and `ChromeProfiles` for the
  arguments. Only `AppsMenuOpener.openApp` in `AppsMenuKit` calls the system. None of those
  calls can be tried without opening a window in Chrome or iTerm2, so a pull request lists them
  as left to try on screen. Test Chrome's `Local State` handling with made-up JSON, never the
  real file. A synthesized `Codable` struct ignores keys it does not name, which is why 0.11
  reads an app with `whenClicked`; an enum decoded straight from an unknown string would throw
  and lose the thing, so `whenClicked` is read as a string first.
- To see what this Mac says about trackpads without running the app, a small program that
  calls `IOServiceGetMatchingServices` with `IOPropertyMatch` dictionaries (as
  `SettingsPageConditionsReader` does) can be compiled with `xcrun swiftc`. `ioreg -r -c
  IOHIDDevice -l` shows each HID device's `DeviceUsagePairs`.
- The app list is read from the folders, not from Spotlight: three folders and their
  subfolders take well under a second, and it works on a Mac where Spotlight is off or still
  indexing. `/Applications/Safari.app` is a link into the system's own volume; the app is listed
  at that path.
- The panel's keys are handled by a local key monitor in the Apps Menu app, before the search
  field sees them (`AppsMenuPanelModel.handleKeyDown`, rules in `AppsMenuPanelKey` and
  `AppsMenuHighlight`). A key left only to the field's delegate (`doCommandBy`) did not reach it
  on screen: the delegate saw Escape in a test window but not on the real Mac.
- Key and focus handling can be tried in a test without a screen: put the panel's
  `NSHostingView` in an `NSPanel` subclass whose `isKeyWindow` is true, never order it front,
  and send it `NSEvent.keyEvent(...)` with `window.sendEvent`. `NSApp.sendEvent` does not
  deliver to such a window, so call the monitor's handler, then `sendEvent`, as the app would.
  A throwaway test target that depends on `AppsMenuKit` is enough; do not keep it.
- On macOS 27, `NSSearchField` draws its magnifier and cancel buttons in a SwiftUI view of its
  own that sits over the field, so a hit test on the field lands on that view, not on the field.
- To see the bundle's layout without running it: `ls -R "build/Simpler Mac.app/Contents/Helpers"`
  and `codesign -dv "build/Simpler Mac.app/Contents/Helpers/Apps Menu.app"` after
  `scripts/bundle.sh`. Reading the Dock is safe: `defaults read com.apple.dock persistent-apps`.
  Writing it, or `killall Dock`, changes the Mac someone is using.
- The System Settings page addresses are `x-apple.systempreferences:<extension bundle ID>`. The
  IDs on this macOS are in the `Info.plist` of each `/System/Library/ExtensionKit/Extensions/*.appex`
  whose `EXExtensionPointIdentifier` is `com.apple.Settings.extension.ui`.
- In Swift Testing, `#expect(rect.minX == 89 + 30)` fails for a `CGFloat` though the values
  are equal: the macro types the literals apart. Write `CGFloat(89 + 30)`.
- In `scripts/*.sh`, which run with `set -o pipefail`, `cmd | grep -q` can fail when grep exits
  early and `cmd` gets a broken pipe. Capture the output into a variable and match that.

## Build

```sh
swift build && swift test
scripts/bundle.sh            # builds "build/Simpler Mac.app" with the Apps Menu inside, launches nothing
scripts/render-previews.sh   # draws the panel and Settings to build/renders, no window
scripts/render-icon.sh       # redraws the app's and the Apps Menu's icons from Sources/SimplerMacCore/AppIconDrawing.swift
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
- `Sources/AppsMenuKit`: what Simpler Mac and the Apps Menu app both show of the Apps Menu:
  its file, each thing's icon, opening a thing, and the panel.
- `Sources/apps-menu`: the Apps Menu app, which `scripts/bundle.sh` nests at
  `Contents/Helpers/Apps Menu.app` and signs before the outer app, with the same identity and
  options, so a release notarizes it with the rest.

To add a simplification, write one type that conforms to `Simplification` in a file of its
own, and add one line to `SimplificationRegistry`. A simplification whose switch is its whole
setup does that setup in `switchedOn()`, which the controller calls only when the person turns
the switch on, never at launch. One that only changes macOS settings is a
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
  then its explanation and picture. The Apps Menu's page has, in place of those, its things:
  whether the panel shows a grid or a list, the things under their sections' headings in an
  area that takes the window's free height and scrolls when full, a "…" menu for the page's
  own view and **Edit Sections…**, and one **Add…** button. After an Add, the area scrolls to
  the first new thing. A right-click on a thing opens it, changes it, sets what a click does
  for an app that can open a new window or tab ("When Clicked"), moves it to a section
  ("Move to Section", with "New Section…"), or removes it, and the Delete key removes the
  selected one. A thing can be dragged onto another section. Things stay in the order they
  were added, and sections in the person's order, with Unfiled last.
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
