# Guild-bank sorting and Smart Deposit

Guild Bank Organizer helps keep your guild bank tidy with a compact panel beside
your guild bank in **WoW Forever** and **Mists of Pandaria Classic**. Stack
and sort the tab you are viewing, or use Smart Deposit to preview and move
eligible bag items. No required libraries or ElvUI dependency.

## WoW Forever

Choose **1.3.0 for WoW Forever** for the 1.60.1 client (Interface 16001).
The default and minimum sort interval is **1.10 seconds per move**. Set up
categories or exact item IDs for the selected tab and preview your matches
before using **Deposit This Tab**. Forever's item catalog includes Alchemy
vials and oils and Engineering components. The release supports selected-tab
moves, including partial-stack merging where the game permits it.

## Mists of Pandaria Classic

Choose **1.2.1 for MoP Classic** for the 5.5.4 client (Interface 50504).
The detailed Smart Deposit options below describe MoP Classic, including
expansion filters and **Deposit All Tabs**.

## Organize the selected tab

Click **Sort This Tab** to combine matching partial stacks, close gaps, and sort
items using familiar bag-style priorities such as quality, item type, equipment
slot, item level, value, and name. Normal and reverse directions are available.

The panel shows confirmed moves, estimated work remaining, and an approximate
completion time. Sorting respects MoP Classic's guild-bank movement limits and
checks each move before continuing. Large jobs take time; progress stays visible
through preparation, sorting, and final verification.

## Send items to the right tabs

Smart Deposit lets you create a profile for each guild-bank tab. Pick multiple
categories, filter them by expansion, and add exact item IDs for special cases.
For example, assign Cloth and Enchanting to one tab, or Herbs, Alchemy, and
Inscription to another.

Categories include equipment, basic materials, profession supplies, recipes,
bandages, archaeology keystones, and Shared Crafting Reagents. Expansion filters
cover Classic, The Burning Crusade, Wrath, Cataclysm, and Mists.

- **Deposit This Tab** moves eligible items assigned to the tab you are viewing.
- **Deposit All Tabs** routes eligible items to all enabled destination profiles.
- Nothing moves until you click a deposit action.

Scanning is visible as soon as the bank opens. The addon checks destinations
needed by the items in your bags and can reuse a recent, unchanged preview when
you click Deposit, reducing the wait before the first move.

Valid profile edits save automatically and survive `/reload`. Exact item IDs
take priority over category rules; expansion-specific routes take priority over
an All Expansions fallback. If two equally specific routes conflict, the addon
names the tabs and leaves the affected items in your bags.

## Know what is happening

The organizer shows scanning, preparation, movement, waiting, and verification
states. If you move a planned stack in your bags, it stops with an explanation
while allowing any already-issued deposit to settle. Temporary locks or lack of
space show a waiting status. **Stop** prevents further queued deposits and retries.

Operations check observed item state and tab permissions. Interrupted or
unverifiable work is reported as incomplete rather than silently counted as done.
For reliable results, leave your bags and bank alone during an operation and
avoid having another player edit the same destinations.

**Advanced → Category Reference** lets you search classifications, look up exact
item IDs, read category rules, and browse Shared Crafting Reagents.
**Copy Report** provides troubleshooting details, even before the first run.
**Check Again** rechecks the last operation from the current login session
without moving items.

## Getting started

1. Install the addon and fully restart WoW after an update.
2. Open your guild bank. Select a tab and click **Sort This Tab** to organize it.
3. For deposits, open **Set Up** under Smart Deposit, choose a destination tab,
   select categories and expansion filters, and enable the profile.
4. Return to the organizer, let the preview finish, then choose **Deposit This
   Tab** or **Deposit All Tabs**.

Existing Smart Deposit profiles are preserved when updating to 1.2.1.

## Useful commands

- `/gbo` — open the organizer
- `/gbo sort` — sort the selected tab
- `/gbo deposits` — open Smart Deposit setup
- `/gbo scan` — refresh bank and deposit information
- `/gbo stop` — stop the active operation
- `/gbo report` — open the copyable report
- `/gbo verify` — recheck the last operation without moving items
- `/gbo help` — show all commands

## Compatibility and support

Select the file for your client and fully restart WoW after updating.
No required dependencies. ElvUI is optional.

[Source and release downloads](https://github.com/Shabbso/guild-bank-organizer) ·
[Report an issue](https://github.com/Shabbso/guild-bank-organizer/issues)

When reporting a problem, include the addon version, what you were doing, and a
Copy Report if available. Review reports for character or guild details before
posting them publicly.

Guild Bank Organizer is an independent addon and is not affiliated with or
endorsed by Blizzard Entertainment, ElvUI, Overwolf, or CurseForge.
