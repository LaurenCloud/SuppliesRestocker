# Supplies Restocker

Keep your bags stocked for your next adventure in **World of Warcraft Forever**. Set a target for each consumable and the **Supplies** tab at the auction house calculates what you’re missing and how much it will cost.

[Download the latest release](https://github.com/LaurenCloud/SuppliesRestocker/releases/latest) | [Release notes](CHANGELOG.md) | [Report an issue](https://github.com/LaurenCloud/SuppliesRestocker/issues)

![Supplies tab showing five Poached Sunscale Salmon needed to reach 25, two elixirs to restock, and a paused Mightfish row](artwork/SuppliesRestocker-supplies.png)

## Install

Download the add-on ZIP attached to the release. Extract its **SuppliesRestocker** folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart WoW. The file `SuppliesRestocker.toc` should sit directly inside that folder.

Supplies Restocker runs on its own and works alongside Auctionator.

## Your first shopping trip

1. Open **Supplies** at the auction house. Each character starts with six consumables. Search by name to add more, or click **×** to remove one.
2. Set **Keep** with the slider or type a number and press Enter. A target of zero pauses the item.
3. Check the **Need** and **Cost** columns. If you keep 20 potions and have nine, the tab prices the cheapest eleven. If only three are available, it shows **3/11** and the cost for three.
4. Click **Stock Up** once per highlighted item type. The counter advances after each receipt. Stocked and unavailable items are skipped.
5. Collect your purchases at a mailbox. The bag warning accounts for partial stacks and compatible specialty bags.

## Prices and orders

**Total** is an estimate. Each click accepts a live price up to **20% above the highlighted row’s cost**, rounded down to whole copper. Hover over the button for the precise limit. An increase within the limit is reported in chat after purchase. Above the limit, the order is canceled and the tab shows both prices and the limit.

If WoW blocks the price request, the add-on opens the standard **Buy** tab for manual review. The same limit applies to the suggested quantity. You control the final quantity and price in that window.

**Ordered** counts purchases made through this add-on. It never reads your inbox. Matching items added to your bags while a mailbox is open reduce the count, so other deliveries of the same item can affect it. A **?** marks an unconfirmed order. Check your mail before right-clicking the number to reset it.

## Credits and license

Supplies Restocker is released under the [MIT License](LICENSE). It includes [LibAHTab](https://github.com/TheMouseNest/LibAHTab) by plusmouse under its [MIT license](SuppliesRestocker/Libs/LibAHTab/LICENSE) and [LibStub](SuppliesRestocker/Libs/LibStub/LibStub.lua) in the public domain.
