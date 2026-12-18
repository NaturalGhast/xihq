# Trading, shops and the auction house

XI:HQ has its own windows for trading items to NPCs, trading with players, buying and selling at NPC
shops, bazaars, and the auction house. They look like XIV's and open where the game would open its
own menu.

<!-- screenshot: Auction House, Browse tab, a category open with SINGLE / STACK counts and an item's LAST SALES -->
<!-- screenshot: Shop window on the Buy tab, an item picked and a quantity set -->
<!-- screenshot: player Trade window, both offers filled, one side Confirmed -->

## Trade with an NPC

For quests, trading crystals to a synthesis NPC, and so on.

**Open it**
- Drag an item out of the Inventory and drop it on the NPC.
- Or target the NPC, right-click an Inventory item, then **Trade with** *NPC*. The row only shows while an NPC or a player is targeted.
- Or right-click the NPC's name on the target bar, then **Trade**.

**Use it**
1. Your offer is on the left (8 places and gil), your Inventory on the right.
2. Click an item to offer it. Click an offered item to take it back. Set a stack's amount under the
   offer.
3. Type gil if the NPC wants some.
4. Press **Trade**. The window closes and the NPC answers.

**Clear** empties your offer.

## Trade with a player

**Open it**
- Right-click the player, then **Trade**.
- Or target the player, right-click an Inventory item, then **Trade with** *player*: they're asked, and the item goes in once they accept. Ex items can't go to a player, so the row doesn't show for them.
- When someone asks to trade with you, XI:HQ's window asks first: **Accept** or **Decline**.

**Use it**
1. Your offer and theirs sit side by side, with your Inventory below.
2. Click an item to offer the stack. Click an offered one to change how many or take it back.
3. Type gil and press **Set**.
4. Press **Confirm** when you're happy. Both of you must confirm. Any change to either offer undoes both
   confirms. **Undo confirm** takes yours back.
5. **Cancel trade**, closing the window or **Esc** cancels. Otherwise the window stays up until the trade ends.

## NPC shops

Right-click a shopkeeper (or an AFK bazaar seller that looks like a player) and XI:HQ's **Shop** opens
instead of the game's Buy / Sell menu. The vendor's name is in the title.

- **Buy**: pick an item, set how many, **Buy**. Guild shops show the rank an item needs.
- **Sell**: pick an Inventory item and how many. Its price is asked from the shop at once. Then
  **Sell**. Items no shop buys, or ones up in your bazaar, say so under their name; tick **Hide
  unsellable** to leave them out of the list (remembered).

## Bazaars

From **Social**, **Bazaar** on the [Main Menu](windows.md#the-main-menu):
- **Your bazaar**: type prices for your items, then **Save prices**. You can see who's looking and what
  sold. **Take all off sale** clears it.
- **Browse** another player's bazaar: right-click them, then **View bazaar**. **Buy**, then **Leave** or
  close the window.

## The auction house

**Open it**
- Right-click an **Auction Counter**, or open it from **Social** on the Main Menu anywhere in a zone with an
  Auction House. Elsewhere it's greyed: *No Auction House in this zone.*

**Browse**
1. Pick a category on the left. Items list with how many are for sale, singly (**SINGLE**) and in
   stacks (**STACK**).
2. Narrow the list:
   - **Search this category**, or tick **All browsed** to search every category you've opened.
   - Click a column header (**ITEM**, **LV**, **SINGLE**, **STACK**) to sort by it. Click again to reverse.
   - **For sale only**.
   - For gear: **LV** from and to, **Job** (your job, or pick one) and **My race**. Items that aren't gear
     ignore these.
   - **Reset** puts them all back.

   The filters are kept between sessions.
3. Pick an item to see its **LAST SALES**. Switch between Single and Stack.
4. Type **YOUR BID** and press **Bid**.

**Sell**
1. Pick an item from your Inventory. Its last sales show beside it.
2. Type a **PRICE**, choose single or stack (a stack only when you have a full one).
3. Press **List**. XI:HQ asks the fee, shows it, then lists the item.

**Your sales**
- Your 7 sale slots. **Take back** returns an unsold item.

**On retail**
- The game's own menu opens under XI:HQ's window, and XI:HQ browses through it: one request per category or
  item you pick, the same ones the game's keys make.
- Prices on the **Sell** tab show for items in a category you've browsed.
- **Game's menu** (top right) shows the game's own menu instead.

## Turning them off

In **HUD & Windows > Shops & Trade** of `/xihq`:
- **Shops in XIHQ's window**
- **Auction House in XIHQ's window**
- **Wide Scan in XIHQ's window** (see [Windows](windows.md#wide-scan))
- **Trading in XIHQ's window** (trades with players)

Turn one off to get the game's own menu back for it.

## Limits

- If Ashita can't read the game's item data (names, levels, icons), XI:HQ's Auction House stays off and the
  game's own menu opens instead: at the counter, or from XI:HQ's Auction House entry anywhere in a zone with
  one. XI:HQ's comes back by itself once Ashita can.
- On XI Forever, the auction house's lists come from the game's search server, which XI:HQ asks
  directly. If that server isn't reachable, Browse stays empty.
- **All browsed** searches only the categories already opened. Loading all of them takes about 60
  requests to the search server, so XI:HQ doesn't.
- Trades and bids go through the same requests the game's own menus send. If the game's own `/trade`
  was used first, the two can disagree. Finish or cancel one before starting the other.
