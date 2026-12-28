# Supplies Restocker

## 0.3.0

- Search for **Wizard Oil**, **Mana Oil** or **weapon oil** even when none are listed. For individual auctions, **Stock Up** opens **Buy** so you can check the price and charges before confirming each bottle.
- Drag an item's icon or name to change the order **Stock Up** follows. Hold near either end of the list to scroll. Each character keeps their own order.

## 0.2.0

- New characters start with an empty Supplies list. Existing characters keep their saved items and outstanding orders.
- Choose up to six full stacks with a single larger **Stacks** slider. **Target** shows the item count as you drag. Zero pauses the item. New items start at one stack.
- Click the **Target** icon to keep an exact quantity up to six stacks. The icon brightens on hover. Press **Enter** to save or **Esc** to cancel. A gold border marks a custom quantity. Drag **Stacks** to return to full stacks.
- Legacy StockUp imports round up to the next full stack, capped at six. Stock Up still buys only the missing units.
- The bar fills from zero to six stacks. The gold number shows stacks, and the **Target** icon shows the item count in its lower-right corner. Left-click the stack count to add a stack or right-click to remove one.
- Supplies saves prices and available quantities for ten minutes, including stocked and paused items. The total updates as you drag and stays visible at zero.
- Fixed missing stack counts when WoW is slow to load item data.
- Hover over an item icon in Supplies or search results for its normal WoW tooltip.
- Made the row controls easier to click and shortened the Stock Up footer.
- The gold row highlight appears only while a purchase is in progress.
- A mailbox icon marks incoming purchases. Hover for the count or right-click to correct it.

## 0.1.1

- The Keep slider now reaches both ends of the track. Set it all the way left to pause an item at zero.

## 0.1.0

First release for WoW Forever. Download **SuppliesRestocker-0.1.0.zip** and extract the enclosed folder into `_forever_/Interface/AddOns/`.

- Add a **Supplies** tab to the auction house, with or without Auctionator.
- Save a shopping list for each character and set a target for every item.
- Price the missing quantities across the cheapest available listings. Click **Stock Up** once per highlighted item type.
- See the estimated total, outstanding orders, and any extra bag space needed for pickup.
- Hover over Stock Up for the maximum price. Each order allows up to a 20% increase over the displayed cost.
