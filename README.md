![Supplies Restocker](artwork/SuppliesRestocker-banner.png)

**Restock potions, food, and other consumables at the WoW Forever auction house.** Set how many to keep and buy only what you’re missing from the cheapest listings.

[Download the latest release](https://github.com/LaurenCloud/SuppliesRestocker/releases/latest) | [Release notes](CHANGELOG.md) | [Report an issue](https://github.com/LaurenCloud/SuppliesRestocker/issues)

![Supplies tab showing five Poached Sunscale Salmon needed to reach 25, two elixirs to restock, and a paused Mightfish row](artwork/SuppliesRestocker-supplies.png)

## Install

Download the add-on ZIP attached to the release. Extract its **SuppliesRestocker** folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart WoW. The file `SuppliesRestocker.toc` should sit directly inside that folder.

Supplies Restocker runs on its own and works alongside Auctionator.

## Your first shopping trip

1. Open **Supplies** at the auction house. New characters start with an empty list. Search by name and click a result to add it. Click **×** to remove an item.
2. Drag **Stacks** to choose up to six full stacks. New items start at one stack. Left-click the gold stack count to add a stack or right-click to remove one. Zero pauses the item.
3. For an exact quantity, click the **Target** icon and type how many items to keep, up to six stacks. **Total** updates as you type. Press **Enter** to save or **Esc** to cancel. A gold border marks a custom quantity. Drag **Stacks** or enter a full stack multiple to return to stacks. If you set a target of three potions and have one, **Need** shows two and **Cost** prices the cheapest two.
4. Drag an item's icon or name to move it. The blue row shows where it will land. Hold near the top or bottom to scroll, or release outside the list to cancel. Each character keeps their own order.
5. **Stock Up** goes from top to bottom, skipping stocked and unavailable items. Click once per commodity. The row turns gold while the purchase is in progress.
6. Collect your purchases at a mailbox. The bag warning accounts for partial stacks and compatible specialty bags.

## Weapon oils

Search for **Wizard Oil**, **Mana Oil** or **weapon oil** even when none are listed. For oils sold individually, **Need** counts bottles and **Cost** estimates the cheapest buyouts. **Stock Up** opens **Buy**. Check the price and remaining charges, then choose and confirm one bottle at a time. A matching receipt takes you back to **Supplies**.

## Prices and orders

Opening **Supplies** checks prices and available quantities for the whole list, including stocked and paused items. Reopen within ten minutes to reuse that scan. **Total** updates as you drag the slider and stays visible at zero. Release to save the target and update **Need** and **Cost** without another auction search.

**Total** is an estimate. For commodities, each click accepts a live price up to **20% above the item’s displayed cost**, rounded down to whole copper. Hover over the button for the precise limit. An increase within the limit is reported in chat after purchase. Above the limit, the order is canceled and the tab shows both prices and the limit.

If WoW blocks the price request, the add-on opens the standard **Buy** tab for manual review. The same limit applies to the suggested quantity. You control the final quantity and price in that window.

Hover over the **mailbox icon** beside an item to see how many are on the way. Supplies Restocker tracks its own orders and never reads your inbox. Matching items added to your bags while a mailbox is open reduce the count, so other deliveries of the same item can affect it. A **?** marks an unconfirmed order. Check your mail before right-clicking the icon to reset an incorrect count.

## Credits and license

Supplies Restocker is released under the [MIT License](LICENSE). It includes [LibAHTab](https://github.com/TheMouseNest/LibAHTab) by plusmouse under its [MIT license](SuppliesRestocker/Libs/LibAHTab/LICENSE) and [LibStub](SuppliesRestocker/Libs/LibStub/LibStub.lua) in the public domain.
