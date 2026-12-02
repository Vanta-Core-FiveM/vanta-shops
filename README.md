# vanta-shops

Shops for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core), built on vanta-inventory's shops. Forked
from qb-shops.

- **Shops:** 24/7s, LTDs, Rob's Liquor, hardware stores, eleven Ammu-Nations, the weed shop, Sea Word, the leisure
  shop, EMS and mechanic supply shops and the black market, each with a shopkeeper, a blip and a vanta-target
  option (or an `[E]` prompt with `setr UseTarget false`). Buying happens in the vanta-inventory shop screen.
- **Licences and jobs:** Ammu-Nation sells guns and ammo only to characters with a weapon licence
  (`metadata.licences.weapon`). Job shops (EMS, mechanics) open only for that job, on duty. Single products can
  need a job, a job grade, a gang or a licence too.
- **Stock:** shops with `useStock` run out of what they sell, and refill when **vanta-truckerjob** delivers to
  them. Stock is saved in `data/stock.json`, so it survives restarts.

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core)
- [vanta-inventory](https://github.com/Vanta-Core-FiveM/vanta-inventory) (the shop screen and the purchase)
- [vanta-target](https://github.com/Vanta-Core-FiveM/vanta-target), optional (without it: `[E]` prompts)
- [vanta-truckerjob](https://github.com/Vanta-Core-FiveM/vanta-truckerjob), optional (restocks the shops)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core` and `vanta-inventory`:

```cfg
ensure vanta-shops
```

It also answers to the `qb-shops` name. General settings are in `config.lua`; the shops, products and prices are
in `server/config.lua`, which only the server loads. The police armory is part of vanta-policejob and the prison
canteen part of vanta-prison, so they are not here.

### For other resources

Restock a store from **server** code (this is what vanta-truckerjob does after a delivery). It adds
`Config.Restock` to each product of a shop with `useStock`, up to its full amount:

```lua
TriggerEvent('qb-shops:server:RestockShopItems', '247supermarket')
```

The store names are the keys of `Config.Locations` in `server/config.lua`; they match vanta-truckerjob's store list.

## Security

Every shop is registered with vanta-inventory by the server, from server-only config. A client can only ask to
open a shop by name:

- **Opening:** the server checks you stand at that shop, and its job (on duty), gang or item.
- **Buying:** vanta-inventory takes the price from the registered shop, and this resource's `ItemBought` hook checks
  every purchase again: still at the shop, still allowed, the product's job, grade, gang and licence, the price is the
  config price, and there is enough stock.
- **Stock:** kept on the server. Only server code can restock.
- Clients get the shops' places, peds and blips, never products, prices or stock.

### Changes from qb-shops

- **Anyone could print money with the delivery job:** `qb-shops:server:PaySlip` paid `$500 ×` whatever number of drops
  the client sent, and `qb-shops:server:RestockShopItems` paid $500 (and sometimes a cryptostick) to any client that
  sent it near a store. The delivery job is removed: vanta-truckerjob does store deliveries, checked and paid on its
  server, and the restock event is now server-only and pays nothing.
- **Anyone could change any shop's stock:** `qb-shops:server:UpdateShopItems` was a net event that took the amount from
  the client (a negative amount added stock). Stock now changes only after a real purchase, on the server.
- **Job shops were only hidden on the client:** the server opened the EMS shop (or the police armory, with free guns)
  for anyone who asked from the counter. The shop's job, duty, gang and item are now checked on the server.
- **Licences were only checked when the shop was opened:** the shop was re-registered for each player who opened
  it, so a player without a weapon licence could buy guns from the list registered for the last licensed player.
  The licence, job, grade and gang are now checked on every purchase.
- Saving stock wrote only the current shop to the file, wiping every other shop's stock; shops that shared a
  product list in the config also shared (and corrupted) one stock. Each shop now has its own stock, all saved.
- Restocking had no upper limit; it now stops at the product's full amount.
- The black market sold `advanced_lockpick`, which isn't an item (it is `advancedlockpick`), so it never showed.
- The police shop and prison canteen are dropped: vanta-policejob's armory and vanta-prison's canteen replace them
  (the canteen had a second shopkeeper on the same spot).
- No PolyZone or qb-target: vanta-target, with `[E]` prompt fallbacks. Shopkeepers are local peds.

## Testing

```sh
lua tools/test_server.lua
```

Runs the server code against fake natives and a fake vanta-inventory that buys the way the real one does
(77 checks: opening and distance, job shops and duty, licences on every purchase, product jobs, config prices,
per-shop stock, saving and reloading it, restocking and its cap, that the restock and stock events can't be sent by
clients, that vanta-truckerjob's store names exist here, that clients get no prices, and that every client file and
locale compiles).

## Credits

Based on qb-shops by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-shops (see LICENSE).
