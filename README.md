# BugCompass

**Collects Lua errors of your add-ons as a report you can post on Discord or GitHub.**<br>
**Sammelt Lua-Fehler deiner Addons als Bericht zum Posten im Discord oder auf GitHub.**

World of Warcraft: Midnight · Retail

---

## Features

- Report problems without a Lua error: choose the add-on, describe what happened, class, zone and combat state are added
- Every report shows what happened before (combat, zone, bank, vendor and more)
- Short error ID, so the same error from several players is easy to spot
- Click the chat notice to open the report
- Two tabs: CompassFamily and other add-ons; chat notice names the add-on that caused the error
- Minimap button: red for CompassFamily, yellow for other add-ons
- List grouped by add-on: click an entry to select its text, then Ctrl+C
- Hint when two add-ons appear in the same error
- Tick entries to delete only those, or delete all
- Mute other add-ons or single errors with a right-click; muted entries are listed and restored with a click
- Short report with game version, language and the affected add-on with its version, split into Discord-sized pages
- Repeated errors are counted instead of listed again
- Switch between current session, previous session and all errors (a reload starts a new session)
- Errors that have not occurred for 14 days are removed automatically
- Shift-click an item into the report box; the report shows its name and item ID
- CompassFamily tab: "Report on GitHub" gives you one link with the report already filled in; a CurseForge button shows the comments page. Errors of other add-ons belong to their authors, so these buttons are hidden there
- English and German
- Works on its own or together with BugGrabber
- With BugGrabber installed, its limits apply: errors with protected (secret) messages are not passed on, and error floods are capped
- No local variables are stored, and your character and realm name are removed

Nothing is sent automatically: you copy the report and post it yourself.

## Commands

`/bugc` window · `/bugc report <addon> <text>` report a problem · `/bugc minimap` button on/off · `/bugc clear` empty the list

## Report a problem / Fehler melden

[Open an issue](https://github.com/CompassFamilyDev/BugCompass/issues/new?template=bug.yml) and paste the report. Issues are public.<br>
[Issue anlegen](https://github.com/CompassFamilyDev/BugCompass/issues/new?template=bug.yml) und den Bericht einfügen. Issues sind öffentlich.

## Installation

Download the ZIP from the releases and put the folder `!BugCompass` into `Interface/AddOns`. The `!` makes it load before the other add-ons.

## CompassFamily

BugCompass is part of the CompassFamily, developed by **streamontobi** and **ChriBiss** under the joint name **CompassFamilyDev**.

All projects: [CurseForge](https://www.curseforge.com/members/compassfamilydev/projects) · [GitHub](https://github.com/CompassFamilyDev)

## License

**All Rights Reserved.** See [LICENSE](LICENSE.txt).

---

© 2026 CompassFamilyDev (streamontobi & ChriBiss)
