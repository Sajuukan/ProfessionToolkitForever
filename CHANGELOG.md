# Profession Toolkit Forever Changelog

## 1.3.0-beta-10

- Fixed: with debug recording on, clicking while a unit or nameplate was
  under the mouse gave "attempt to compare local 'name' (a secret string
  value)". Secret frame names are now noted as secret, not compared.

## 1.3.0-beta-9

- A floating Where to get it now goes with the queue window: it shows while
  the queue window is open or at the auction house, and closes with the
  queue window, when the auction house closes, and on Escape or its X.
  After a reload it stays closed until one of those opens. Re-attach puts
  it back in the queue window.

## 1.3.0-beta-8

- Fixed: with Where to get it detached, a reload gave "attempt to index
  upvalue 'window'" errors until the queue window was opened.

## 1.3.0-beta-7

- Fixed: dragging Where to get it out of the queue window left the new
  window stuck to the mouse. The drag now ends when you let go of the
  mouse button.

## 1.3.0-beta-6

- Where to get it can be its own window: drag its title out of the queue
  window. Re-attach (or the X) puts it back. Its position is remembered.
- At the auction house, Where to get it always appears as its own window
  beside it, and goes back when the auction house closes.
- Not on any character: each item now has its own line, and at the auction
  house a Search button, with Search all on the heading. With Auctionator,
  these search its Shopping tab by exact name (Search all sends the whole
  list). Without it, Blizzard's search box is used, one item at a time.
- With Auctionator, each missing item shows its last seen auction price,
  with a total.

## 1.3.0-beta-5

- A queue's own Craft button (Craft-it / Craft N) now handles the
  "Replace enchant?" box the same way as Craft All. The setting is renamed
  "Enchanting: Craft buttons also accept 'Replace enchant?'".

## 1.3.0-beta-4

- The game blocks addons from accepting "Replace enchant?" without a press
  ("Interface action failed because of an AddOn"), so nothing accepts it
  automatically any more. The setting is now "Craft All also accepts
  'Replace enchant?'": with it on, pressing Craft All while the box is
  showing accepts it. With it off (the default), Craft All leaves the box
  for you to answer and says so, instead of trying to enchant again.

## 1.3.0-beta-3

- Craft All and the Replace enchant setting now recognise the profession
  window's own "Replace enchant?" box (REPLACE_TRADESKILL_ENCHANT on
  Forever), so a press accepts it, or the setting does, instead of trying
  to enchant again.

## 1.3.0-beta-2

- Sub-crafts now use the crafter's own materials first. If the crafter can
  make a missing material from what's in their own bags, bank or mail
  (following their own recipes down, such as copper ore to copper bars to
  bronze bars), a sub-craft queue makes it, even when an alt holds some.
  Only what the crafter can't make is left for alts to mail. Alts' mail
  panels, Gather, Buy Reagents and Where to get it no longer ask for what
  the crafter's sub-craft queue is making.

## 1.3.0-beta-1

- Craft All: a button at the bottom of the queue window that works through
  this character's queues, sub-crafts first, then oldest first. Each press
  does the next step: opens the next recipe, crafts what's left of it, or
  accepts a "Replace enchant?" box. The game needs a press for each craft,
  so it can't run the whole queue by itself.
- New setting, off by default: "Automatically accept 'Replace enchant?' when
  crafting". With it on, the box is accepted as soon as it appears (handy
  when levelling Enchanting on your own gear). If the game won't allow that,
  the next Craft All press accepts it.

## 1.2.1-beta-1

- Report a problem: a button at the top right of the settings page (and
  /ptf report) shows the GitHub Issues address, selected and ready to copy.
- Unknown reagents: opening a profession now quietly notes any reagent that
  Forever Categories doesn't know yet (a new material after a game patch).
  /ptf unknown lists them. Needs Forever Categories, which comes with
  Mailbox Forever and Bank-it Forever.

## 1.2.0

- Sub-crafts: when a queue needs something one of your characters can
  craft and no character has enough (Bolts of Woolen Cloth for Woolen
  Bags), a linked queue for the shortfall is added on whoever can craft
  it ("for Woolen Bag"). Gather, Buy Reagents and Where to get it then
  cover its materials too (the Wool Cloth). It shrinks as the items turn
  up, goes away when nothing is left to craft or its parent queue goes,
  and its count follows the parent (no arrows). Remove it with the X to
  stop it coming back for that queue.
- Craft-it crafts: with the recipe showing in the profession window
  (after clicking Craft-it, or by picking it yourself) and everything in
  your bags, the button reads "Craft N" and crafts exactly the number
  still queued.

## 1.1.2

- The Style page checkbox now reads "Use this skin in all Profession Toolkit
  addons" (was "all Forever addons"). Your setting is unchanged.

## 1.1.1

- Skins now come from **Skin-it Forever** (folder `SkinItForever`), the
  new name of the Forever Skins library. Another author's addon uses the
  old `ForeverSkins` folder name, so the two could overwrite each other.
  Your skin choice is kept.

## 1.1.0

- Where to get it is one card for every crafter whose queues are
  showing, so an alt (a bank alt buying at the Auction House) sees
  everything still needed. It starts with "Needed for all queues": each
  reagent's total, how many are already in the crafters' bags, and how
  many are still to get. The groups below name each crafter's bank and
  mail, show you as "You", and count each item once, so stock on one
  character is never promised to two crafters. Not on any character is
  the Auction House list. The card scrolls when it is very long.
- Mail panel: a crafter with two or more queues that still need
  something gets an "All queues · for <crafter>" card. Its Mail-it sends
  the totals for all their queues in one mail, in full stacks, with the
  subject "Profession Toolkit: N recipes". The per-recipe cards stay for
  sending just one recipe.
- Making or adding to a queue while the bank or a vendor is open shows
  Gather or Buy Reagents straight away, without reopening the window.
- Queue window summary: when all your recipes are in the same group it
  says so once, e.g. "1 recipe queued and ready to craft".

## 1.0.3

- Profession window: the button now comes before the number box and says
  what it does: "Create queue of [ 5 ]" for a recipe you haven't queued,
  "Add to queue [ 5 ]" when you have.
- Queue window summary counts recipes and matches the cards: ready to
  craft, to gather from the bank, missing materials, and queued by other
  characters. Parts with nothing to count are left out.
- Hover a reagent amount to see where each character keeps it.
- Hover the count box: crafts left to make, and items in all for recipes
  that make more than one.
- A greyed-out Craft-it explains what is still in the bank or missing.
- Removing a queue takes a second click on the X.
- Your own queues no longer say "queued by" you; multi-item recipes say
  how many each craft makes. Other characters' queues still say who
  queued them.
- Other characters' queues: "you have" shows how many of yours are in the
  bank, and the status says Mail-it straight away when the items are
  already in your bags.
- When the last queue finishes or is removed, the window counts down from
  5 and closes. Queue something during the countdown to keep it open.

## 1.0.2

- The number box beside the Queue button goes back to 1 after you click
  Queue and when you pick another recipe, so a count no longer carries
  over from one recipe to the next.
- Craft-it fills the profession window's craft count box with the number
  still queued, so Create makes exactly that many. The profession window
  sets that box back to 1 every few seconds on its own; the queued number
  is kept until you click Create or Create All, change the box yourself,
  or pick another recipe.

## 1.0.1

- Queueing no longer depends on C_TradeSkillUI.GetTradeSkillLineForRecipe,
  which isn't on the WoW Forever allowlist: it is called only if it exists,
  and a queue still works without the profession name if it doesn't.

## 1.0.0

First release. Everything from the betas below, tested in game:

- Queue any recipe from the profession window, with a count, and see each
  queue's reagents with what you have and what you need.
- "Where to get it" lists every missing reagent by where it is: your bank,
  your mail, another character, a vendor, a recipe you or an alt can craft,
  or nowhere yet.
- Gather at the bank and Buy Reagents at a vendor take or buy the exact
  amounts your queues still need. Both buttons explain themselves when
  greyed out.
- Mail-it panels on your alts send the crafter what they still need.
- Craft-it opens the profession on the recipe; Track Recipe follows the
  queue.
- Tooltips show who needs an item and which characters hold it.
- Skins (with ForeverSkins, included): six built-in skins, your own skins in
  an in-game editor, and one skin across all Forever addons if you want.
- Minimap button, Window Scale, and English text ready for translation.

## Beta history

Earlier betas (1 to 17) built the queue, Gather, Buy Reagents, the Mail-it
panels, tooltips, Craft-it and the "Where to get it" list.

## 1.0.0-beta-34

- Window Scale no longer changes where the windows sit: the queue window's
  gap beside the profession window and the mail panel's gap beside the
  mailbox stay the same on screen at any scale.

## 1.0.0-beta-33

- Recipe names on the queue cards and Mail-it cards use their own Recipe
  names colour (ForeverSkins 1.12.0) instead of the window Title text, so
  changing one addon's title colour no longer changes them.

## 1.0.0-beta-32

- Style page: Edit skins and the preview open the skin editor on
  Profession Toolkit's sample (ForeverSkins 1.5.0).

## 1.0.0-beta-31

- Mail-it rows no longer show "on the way": mail between your own
  characters is instant, and the mailbox is open while the row shows.

## 1.0.0-beta-30

- Mail-it rows show items in your mailbox and mail on its way, not just
  your bank: "you have 0 (+4 bank, +1 mail)".

## 1.0.0-beta-29

- Gather and Buy Reagents show their tooltip even when greyed out, starting
  with the reason (nothing in this bank or at this vendor, you already have
  everything, or another job is running), then where each missing item is:
  your bank or mail, another character, vendors, a crafter, or nowhere.
- When they can act, the tooltip also lists what they can't cover here under
  "Elsewhere".

## 1.0.0-beta-28

- Buy Reagents buys exact amounts of items a vendor sells in bundles (Mild
  Spices: needing 1 buys 1 for about 2 copper, not 5). The game allows it
  even though the vendor window only offers whole bundles.
- Buy Reagents' "done." message goes through the locale table.

## 1.0.0-beta-27

- Ready for translation: every window, tooltip, button and chat message
  goes through a locale table (Locale.lua), English by default, the same
  system as Mailbox Forever and Bank-it Forever.
- The Style page moved to its own file (StylePanel.lua).
- The skin dropdown's list no longer shares its frame name with Mailbox
  Forever's.
- Text shadows under skins use ForeverSkins' shared helper.

## 1.0.0-beta-26

- Options pages line up with Mailbox Forever's: same divider, 25-pixel left
  margin, and the skin dropdown in the same column.
- The anvil in the icon and logo has a gold "PT" monogram.

## 1.0.0-beta-25

- Own logo and icon (an anvil and hammer in the Forever gold frame): shown in
  the AddOns list, on the minimap button and as the header of both Options
  pages ("- Style" on the Style page), like Mailbox Forever's.

## 1.0.0-beta-24

- **Preview** on the Style page (click it to open the skin editor).
- The Default choice is labelled "Default (own look)" so it fits the box.

## 1.0.0-beta-23

- The Style page uses the same skin dropdown (with arrows) as Mailbox
  Forever's settings.

## 1.0.0-beta-19 to beta-22

- Skins: a Style page (Options > AddOns > Profession Toolkit Forever >
  Style) to pick a skin, share it with the other Forever addons and open
  the skin editor. Needs the ForeverSkins folder, which comes in the same
  download.
- Disabled skinned buttons are faded; the queue arrow uses each skin's
  heading colour; Parchment drops the text shadow and uses darker text.

## 1.0.0-beta-18

- **Window scale** slider (same as Bank-it Forever's and Mailbox Forever's).
- The queue window comes to the front when clicked instead of always staying
  on top.
