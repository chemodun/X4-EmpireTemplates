# Empire Templates

Save the trade rules, blacklists and fire authorisation overrides of one game as a template and load them, in full or in part, in any other game of yours.

## Features

- **Templates of your rules**: one press saves every trade rule, blacklist and fire authorisation override of the current game, together with the defaults set for them.
- **Several templates per game**: every save is a new template with its own date and game time, so an earlier state of the rules stays available.
- **Autosave**: every chosen number of minutes. A template is written only when the rules have changed since the newest one.
- **Available in every game**: templates are stored outside the saves, in `uidata.xml`, so a template saved in one game is listed in every other game, new or old.
- **Compare before loading**: each rule of a template is shown as **New**, **Identical** or **Different** against the rules of the current game; the values of both rules show in the mouseover or in rows under the rule.
- **Load in full or in part**: tick the rules and the defaults to load; nothing else is touched.
- **Load or Replace**: **Load** keeps the rules and defaults that only this game has, **Replace** also deletes the ticked rules and clears the ticked defaults, so the game ends up with the rules of the template.
- **Your choice for a rule the game already has**: **Overwrite**, **Merge** or **Add as a copy**, per rule or for a whole group at once.
- **Any target rule**: a template rule can go into any rule of the game of the same kind, not only into the one with the same name.
- **Grouped list**: the templates are listed per game, each game as a row that expands to its templates.
- A new **Empire Templates** page in the Player Info sidebar, with or without UI Extensions installed.

## Limitations

- A game holds a limited number of manually saved templates, 5 by default and 10 at most. When the limit is reached, saving is blocked until one of them is deleted.
- Only the newest autosaves of a game are kept: 1, 5 or 10. Manually saved templates are never removed by an autosave.
- A template holds trade rules, blacklists, fire authorisation overrides and their defaults only. The other Player Info settings are not saved.
- A faction or a sector that the game does not have is left out of a loaded rule, and out of the comparison; a message says how many were left out.
- **Load** never removes a rule from the game and never clears a default. **Replace** deletes only the ticked rules and clears only the ticked defaults marked **Only in this game**.
- Templates are stored in `uidata.xml`, the file of the game's UI settings in the user's X4 folder, not in a save.

## Requirements

- **X4: Foundations**: Version **8.00** or higher.
- **Mod Support APIs**: Version **1.95** or higher by [SirNukes](https://next.nexusmods.com/profile/sirnukes?gameId=2659).
  - Available on Steam: [SirNukes Mod Support APIs](https://steamcommunity.com/sharedfiles/filedetails/?id=2042901274)
  - Available on Nexus Mods: [Mod Support APIs](https://www.nexusmods.com/x4foundations/mods/503)
- **Options Helper**: Version **1.10** or higher by [Chem O`Dun](https://next.nexusmods.com/profile/ChemODun/mods?gameId=2659).
  - Available on Steam: [Options Helper](https://steamcommunity.com/sharedfiles/filedetails/?id=3715253556)
  - Available on Nexus Mods: [Options Helper](https://www.nexusmods.com/x4foundations/mods/2089)
- **Print Extension List**: Version **1.00** or higher by [Chem O`Dun](https://next.nexusmods.com/profile/ChemODun/mods?gameId=2659).
  - Available on Steam: [Print Extension List](https://steamcommunity.com/sharedfiles/filedetails/?id=3770927339)
  - Available on Nexus Mods: [Print Extension List](https://www.nexusmods.com/x4foundations/mods/2191)
- **Lua Log API**: Version **1.00** or higher by [Chem O`Dun](https://next.nexusmods.com/profile/ChemODun/mods?gameId=2659).
  - Available on Steam: [Lua Log API](https://steamcommunity.com/sharedfiles/filedetails/?id=3823580916)
  - Available on Nexus Mods: [Lua Log API](https://www.nexusmods.com/x4foundations/mods/2473)

Optional:

- [UI Extensions and HUD](https://www.nexusmods.com/x4foundations/mods/552) by [kuertee](https://www.nexusmods.com/profile/kuertee?gameId=2659). The extension works with it and without it.

## Installation

You can download the latest version via Steam client - [Empire Templates](https://steamcommunity.com/sharedfiles/filedetails/?id=3857457118)
Or you can do it via the Nexus Mods - [Empire Templates](https://www.nexusmods.com/x4foundations/mods/2674)

## Save state

**No** (removing the extension does not break saves).

## Usage

Open the **Player Info** menu and pick **Empire Templates** in its left sidebar, right under **Global Orders**.

The page has two parts: the list of templates on the left, the content of the selected template on the right.

![The Empire Templates page: the templates grouped per game on the left, the selected template compared with the current game on the right, one Different rule opened with +](docs/images/page.png)

The list is grouped per game. A game row shows the game start and the pilot name, for example **Emergence - Nobu Johansen**, and the number of its templates; the button at its left expands and collapses it. The current game is marked **(this game)**, listed first and expanded from the start. Each template under a game shows the date and time it was saved and the game time of that moment, the newest first.

![The list of templates: three games, each with manually saved templates and autosaves](docs/images/list.png)

In the example three games hold four templates each: two saved manually and two autosaves. The current game and The Unworthy Entrepreneur game are expanded, the Emergence game is collapsed. The Save button is blocked, because the rules have not changed since the latest manually saved template.

### Saving a template

1. Open the page in the game whose rules you want to keep.
2. Press **Save the rules of this game**.

What you get:

- **A new template** - every press adds one to the current game.
- **Its mark** - the date and time of the save and the game time of that moment.
- **One per minute** - a second save within the same minute replaces the newest manually saved template of the game, as the list could not tell the two apart.
- **No changes, no save** - while the rules are the same as in the latest manually saved template of the game, the button is blocked and a line under it says so.
- **No rules, no save** - while the game has no trade rules, blacklists or fire authorisation overrides, the button is blocked and a line under it says so.
- **The limit** - when the game has as many manually saved templates as the **Manually saved templates per game** option allows, the button is blocked and a line under it says so. Delete a template of the game to save again. A save within the same minute as the newest one is not blocked, as it replaces that one.

![The Save button blocked at the limit of manually saved templates](docs/images/save_limit.png)

In the example the limit is set to 2: the rules have changed, but the game already holds two manually saved templates, so the button is blocked. Its two autosaves are not counted.

### Autosave

Autosave is off until the **Save every** option is set, and it is set per game. The rules are then checked each time that many minutes of game time have passed.

A check compares the rules of the game with its newest template, saved manually or automatically. Nothing is written when they hold the same or the game has no rules; otherwise a new template is saved and marked **(autosave)** in the list, replacing the newest autosave when that one was saved within the same minute. When a game has more autosaves than the **Autosaves kept per game** option allows, the oldest ones are removed. Manually saved templates are not counted and are never removed.

### Loading a template

1. Open the page in another game, expand the game the template comes from and select the template. The line under its name says when it was saved, in real time and in game time.
2. Read the list on the right: every rule of the template, grouped as trade rules, blacklists and fire authorisation overrides.
3. Tick what to load. Rules that are **New** or **Different** are ticked from the start; the tick of a group title switches the whole group.
4. For each **Different** rule choose under **On load** what happens to the rule of the game.
5. Press **Load the ticked items into this game**, or **Replace the rules of this game** to load the same and then clear the ticked defaults and delete the ticked rules that only this game has. Each button shows how many items it changes, and the confirmation counts the rules created, overwritten, merged and deleted and the defaults set and cleared.

The line above the list says when there is nothing to load: every rule and default of the template is already in the game. It also says when **Replace** still has rules to delete or defaults to clear.

The columns of a rule row:

- **Rule in the template** - the name of the rule. The mouseover lists what the rule holds.
- **Rule of this game** - where the template rule goes: **Create a new rule**, or any rule of the same kind this game already has. Rules with the same name are paired from the start.
- **Compared** - **New**: the game has no such rule, the mouseover lists what the template rule holds; **Identical**: the two rules hold the same; **Different**: the mouseover lists what each of the two rules holds, then what only the template holds and what only this game holds. The **+** button before **New** or **Different** opens one row per setting under the rule: the template's value under **Rule in the template**, this game's value under **Rule of this game**, and the values that differ in orange. **Only in this game** marks a rule of this game that no template rule goes into, or a default this game sets and the template does not; these are listed at the end of their group.
- **On load** - what the load does with the row: **Create**, **Nothing to load**, **Skip** for an unticked row, or your choice for a **Different** rule. For a rule only in this game: **Deleted by Replace** while it is ticked, **Kept** otherwise; for a default only in this game: **Cleared by Replace** or **Kept**. **Load** keeps both either way.

![A template of another game compared with the current one, with the value rows and the mouseover of a Different rule](docs/images/compare.png)

In the example a template of the Emergence game is opened in another game:

- **Trade Rule: Internal Only** is **Identical** and already the default for station supply: nothing to load.
- **Trade Rule: Allies Only** is **Different** and opened with **+**: **Restrict all factions** is the same in both rules, the faction lists differ and show in orange. The mouseover lists the factions of both rules, then the factions only the template holds and the factions only this game holds.
- **Trade Rule: No Pirates** is **New**: the load creates it.
- **Default for Station Trades** is held by another rule in this game: the load sets it for **Trade Rule: Allies Only**.
- **Trade Rule: Others Only**, **Everyone** and **Nobody** are only in this game: **Load** keeps them, **Replace** deletes them.

The choices for a **Different** rule:

- **Overwrite** - the rule of this game takes the content of the template rule and keeps its own name. Everything that uses the rule follows.
- **Merge** - the rule of this game keeps its content and gets the entries of the template rule it lacks. The entries are listed under the rule as lines like **Add faction: ...** or **Add sector: ...**, each with its own tick.
- **Add as a copy** - the rule of this game stays untouched. The template rule is created next to it, with **(template)** added to its name.

When two or more rules of a group are **Different**, the group title offers one choice for all of them.

![Merge with its entries, Overwrite and Add as a copy chosen for three rules, and the confirmation of the load](docs/images/load.png)

In the example **Trade Rule: Allies Only** is merged and gets three factions, **Blacklist Trade: Min only** is overwritten, **Fire Override: Spare Civilians** is added as a copy, and the confirmation sums the load up.

### Replace

**Replace** does what **Load** does, then clears the defaults and deletes the rules ticked as **Only in this game**. Untick one to keep it. Both are listed at the end of their group.

- **A rule only in this game** - no template rule goes into it. Stations and ships that use a deleted rule go back to the default, as when a rule is deleted in the Player Info menu.
- **A default only in this game** - this game sets it, the template does not; **Now: ...** names the rule that holds it. Once cleared, the default is not set, as in the game the template comes from.
- **A default left without its rule** - a default held by a deleted rule is no longer set unless the load sets it. The confirmation of **Replace** names each such default.

![The confirmation of Replace: the rules only in this game marked Deleted by Replace, a default only in this game marked Cleared by Replace, and the default left without its rule named](docs/images/replace.png)

In the example four trade rules and five blacklists exist only in this game, and all of them are ticked. **Default for Sale of Ships** is set in this game and not in the template, so **Replace** clears it. **Default for Station Trades** is unticked, so the load leaves it alone; its current holder, **Trade Rule: Everyone**, is deleted, and the confirmation names that default as left unset.

### Defaults

A rule that was a default in the saved game, for example the default trade rule for station trades, carries that default in the template. It is shown under the rule:

- **Default for ...** - which default it is.
- **Now: ...** - the rule that holds this default in the current game, or **Now: not set**.
- **Set as default**, **Already the default** or **Skip** - what the load does; each default has its own tick.

Defaults are set after all the rules are loaded, and only for a rule that is in the game by then.

### Deleting a template

1. Select the template on the left. A game row is not a template: expand it and select one of its templates.
2. Press **Delete the selected template** and confirm.

The rules of the current game stay as they are.

## Options

An options page is available via the `Extension Options` menu:

- **Manually saved templates per game** - from 1 to 10, 5 by default. Saving is blocked when a game has that many.
- **Save every** - minutes of game time between two autosave checks, from 0 to 180 in steps of 10. 0, the default, switches it off.
- **Autosaves kept per game** - 1, 5 or 10; 5 by default.
- **Debug Level** - the detail of the extension's log.

The options are kept in the save, so each game has its own.

![The options page, with the mouseover of the Save every option](docs/images/options.png)

## Credits

- Author: Chem O`Dun, on [Nexus Mods](https://next.nexusmods.com/profile/ChemODun/mods?gameId=2659) and [Steam Workshop](https://steamcommunity.com/id/chemodun/myworkshopfiles/?appid=392160)
- *"X4: Foundations"* is a trademark of [Egosoft](https://www.egosoft.com).

## Acknowledgements

- [EGOSOFT](https://www.egosoft.com) - for the X series.
- [kuertee](https://www.nexusmods.com/profile/kuertee?gameId=2659) - for the UI Extensions callbacks the sidebar entry uses.
- [SirNukes](https://next.nexusmods.com/profile/sirnukes?gameId=2659) - for the Mod Support APIs that power the UI hooks.

## Changelog

### [1.00] - 2026-12-18

- **Added**
  - Initial version.
