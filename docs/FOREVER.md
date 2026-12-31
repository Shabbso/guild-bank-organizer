# Guild Bank Organizer for WoW Forever

Guild Bank Organizer 1.3.0 supports **WoW Forever 1.60.1** (Interface 16001).
The Smart Deposit item catalog uses Forever's launch ruleset.

## Install

Choose the **Forever** file in CurseForge or extract
`GuildBankOrganizer-1.3.0-forever.zip` into
`World of Warcraft/_forever_/Interface/AddOns/`. Fully restart WoW and confirm
that Guild Bank Organizer appears in the AddOns list. Existing Forever profiles
carry forward.

## Sort and deposit

1. Open the guild bank, select a purchased tab, and click **Sort This Tab**.
   Sorting combines matching partial stacks, fills gaps, and shows confirmed
   moves and an estimate of the time remaining.
2. For Smart Deposit, open **Set Up**, select the categories or exact item IDs
   for that tab, and enable the profile. Profiles use Forever item categories
   without expansion filters.
3. Review the preview, then click **Deposit This Tab**. Forever writes to the
   selected tab. Exact item IDs take priority over category rules.

The default and minimum sort cadence are **1.10 seconds per move**. Slower
custom settings can be set in **Settings** and carry forward. Earlier Forever
settings below 1.10 seconds are raised to the new minimum.

Bank rank permissions and the game's item restrictions still apply. If WoW
reports a realm mismatch while splitting a stack, that particular bank
transaction is restricted by the client. Use **Stop** to stop queuing moves,
`/gbo verify` to recheck a result without moving items, and `/gbo report` to
copy a timeline for an [issue report](https://github.com/Shabbso/guild-bank-organizer/issues).

## Live validation

Testing on one purchased tab confirmed a 55-move sort at 1.10 seconds, a
partial-stack merge of 15 and 12 into 20 and 7 at the same cadence, and Smart
Deposit for Alchemy and Engineering. The release scope is selected-tab
operations.

## Forever item ID audit

The audit joins the client `Item` and `ItemSparse` tables and validates class
and subclass against `ItemClass` and `ItemSubClass`. The tables come from the
[WoW Forever DB2 export on Wago Tools](https://wago.tools/db2/ItemSparse?build=1.60.1.71542).

The pinned pass evaluates 32,080 item IDs and admits 6,769 Smart Deposit
candidates. Of the other rows, 12,610 lack an ItemSparse record, 10,799 have
ineligible binding, 1,557 are flagged by the name rules, 343 fall outside the
supported item classes, and two lack a recognized subclass. Each ID receives one
decision in the audit export.

- A candidate needs both table records, a usable name and a known subclass.
  The generator excludes explicit test and placeholder names, obsolete entries,
  and NPC equipment rows named with the `Monster -` prefix.
- The audit admits unbound, bind-on-equip and bind-on-use records to the
  index. It excludes quest and battle-pet item classes and still checks each
  actual stack's binding, lock, link, permissions and available destination.
- Category rules use Forever item metadata. The bundled examples each have a
  matching Forever item ID, name, class, and subclass. An audited item without
  a built-in category can use an exact-ID route.
- The profession pass joins Forever trade skills, recipe outputs, and reagent counts. It
  adds 16 Alchemy IDs and 111 Engineering IDs beyond class-based routing.
  Alchemy includes vials, oils and recipe-backed reagents such as Oily
  Blackmouth. Engineering includes schematics, parts, bombs and devices.
  Herbs, ore, and equipment retain their own categories. Shared generic items
  such as Goblin Rocket Fuel stay exact-ID only. Reviewed exceptions include
  standard Alchemy vials and crafted Alchemy oils.
- Client table presence establishes eligibility for the audit. Actual source
  and obtainability can differ from client records. Smart Deposit requires a
  matching stack in a real bag slot before a move. An item missing from the
  pinned export, including a possible hotfix-only item, stays in bags.

`scripts/generate_forever_items.py` pins each raw input SHA-256. Download
`Item.csv`, `ItemSparse.csv`, `ItemClass.csv`, `ItemSubClass.csv`, `SkillLine.csv`,
`SkillLineAbility.csv`, `SpellName.csv`, `SpellEffect.csv`, and `SpellReagents.csv` from
`https://wago.tools/db2/<Table>/csv?build=1.60.1.71542&locale=enUS` into a
temporary directory. Regenerate with
`python3 scripts/generate_forever_items.py <inputs> GuildBankOrganizer/ForeverItems.lua --audit <audit.csv>`.
Include a new build or hotfix source only after reviewing its precise item
and availability evidence. The audit index feeds only Forever's Smart Deposit.
