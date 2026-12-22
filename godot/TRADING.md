# Camp trade · Stage 30C.2

The selected carrier owns the pack and pays from their own purse. The treasury shows the value carried by present characters. It cannot fund an exchange. Each physical coin weighs 5 g. One gold equals 100 silver or 10,000 copper. Round each unit in the original gold schedule before multiplying by quantity and 10,000.

| Fresh Alpha 1A session | Gold | Silver | Copper | Total in copper |
| --- | ---: | ---: | ---: | ---: |
| Bera | 89 | 99 | 100 | 900,000 |
| Daro | 44 | 98 | 200 | 450,000 |
| Iven | 14 | 99 | 100 | 150,000 |

Opening counts apply once. Returning to Camp, Settings or a shop does not replenish funds. The separate gold, silver and copper fields in each live trader record are the physical counts.

Use GameState.packing.quote and exchange for Camp. Review the selected owner, prices, actual coins paid and returned, projected purse and load before confirming. Either side can give change using its own coins. Do not mint, convert, pool or embed a money swap. Where several plans are possible, first discard those that leave the carrier over capacity, including pure sales. Prefer exact payment, then the smallest change value, then the fewest coins moved, then more high denominations in tender and change. Preparation transfers may overload temporarily. Stale or failed confirmations move nothing.

The payment service and the payment writer tests use integer copper and grams. The legacy table below documents historical Stage 25 behavior and the retained whole-gold prices. Its original shared bag and starting gold apply only to legacy controls. Use the repository test runner for trading, empty-start and identity regression pairs. It explicitly selects the original opening balances for those six standalone scripts in editor builds. Production exports ignore that fixture setting. All other scripts use the live Alpha profile.

# Trading · Stage 25

Approved design for Camp Services (06) and Dialogue (08). This branch implements session trading. All starting amounts, prices, lists and service lines below are tuning choices for review. See [the playtest](README-PLAYTEST.md) and [the executable rules](scripts/trade.gd).

## Player flow

Camp → Blacksmith, Supplies or Potions → short service conversation → Trade → conversation → Camp. The blacksmith’s Weapons and Equipment replies preview current eligible stock. Back to dialogue, Esc or B cancels a pending selection. Back to Camp restores the originating plaque. Confirmation keeps the exchange open. Leaving never undoes a completed sale.

The left column shows the shared party bag, gold and per-unit offers. The right shows the speaker’s own stock, asking prices and gold. Filter independently. Select once per unit and remove single units in the centre. The centre shows purchases, sales, the net transfer and any shortfall. A disabled confirmation cannot transfer anything.

## Rules for authors

- A character without a trade profile cannot trade. Register the speaker by stable ID in PROFILES. CAMP only maps Camp destinations. Other scenes can open the same TradeScreen with configure(id) and listen for finished to resume dialogue. Check willing first.
- can_trade grants capability. Separately, dialogue_allows must be true, reputation must meet minimum_reputation, and an optional requires expression must evaluate true in the current FactStore. Missing or invalid required facts refuse trade. Set the session fields in market.traders[id] from story or dialogue events. The three initial speakers start willing. No existing MG01 choice changes these terms.
- Keep story objects out of VALUES. A new item needs a catalogue entry, an explicit value and a speaker’s goods permission in both directions. To suspend a priced type during a quest, add its ID to protected_items and erase the key only on release. Protection covers all copies because bags use counts. Give a unique story object its own ID. Equipped items stay outside the bag.
- The market lives alongside party inventory in GameState. New Game creates both once. Opening a shop, switching scenes, completing a battle or revisiting Camp grants nothing. No restock, payout, debt, passive income or disk save. The party starts with zero gold and an empty shared bag. All 12 protagonist slots start empty, including clothing and Main Hand. Clothing visible in the artwork grants no item. The merchants hold all 150 circulating gold. The sample bag and 40 gold exist only in funded regression fixtures. Review supply before adding any new grant.
- The player pays the base value times the trader’s selling percentage rounded up to whole gold. The player receives the buying percentage rounded down. All bids stay below base, all asks at or above it. Zero means unavailable. A sale puts the item back on the market at the standard asking price. No special buyback discount.
- Validate quantities, eligibility, type protection, ownership, prices and both balances immediately before committing. Reject empty trades, invalid counts, an ID on both sides or a shortfall. Only the net amount needs funding. Transfer the entire exchange or nothing. Total gold and each item count across both parties remain constant during a trade.

## Initial balance

| Speaker | Gold | Buys / sells | Stock at New Game | Other accepted goods |
|---|---:|---|---|---|
| Bera · Blacksmith | 90 | 50% / 100% | Shortsword, Greatsword, Iron Helm, Round Shield, Chain Shirt | Dagger, Warhammer, Heavy Crossbow, Leather Armor |
| Daro · Supplies | 45 | 40% / 110% | Shortbow, Leather Armor, Swift Boots, Iron Ring, Healing Potion | Dagger |
| Iven · Potions | 15 | 50% / 100% | 3 Healing Potions | None |

One each unless specified. Base gold by catalogue ID follows.

| ID | Gold | ID | Gold |
|---|---:|---|---:|
| dagger | 12 | shortsword | 32 |
| greatsword | 80 | warhammer | 58 |
| shortbow | 37 | crossbow | 75 |
| chainShirt | 65 | ironHelm | 34 |
| roundShield | 28 | leatherArmor | 42 |
| swiftBoots | 54 | ironRing | 16 |
| healingPotion | 10 | | |

## Continuity and review

Bera, Daro and Iven introduce only their service. Keep the underlying Camp labels and music. No story reveal, recruitment, MG01 replay, completed quest, or assumption about the player’s class. This lightweight conversation does not advance MG06, MG07 or MG08. Use the approved development portraits portrait.bera and portrait.daro from the West Refuge cast. Iven uses an initial pending registered art. His personal history of extending credit does not grant the player a loan.

Intellect persuasion is future work. Define the classless player’s check source, attempt limits, duration and safe price boundaries before enabling it. Keep cross-merchant resale unprofitable.

Run tests/trade_writer_test.gd with Godot 4.7.2. Independently check revoked access between selection and confirmation, sold-out stock, gold conservation, filters, cancelled purchases and resuming after battle. Stage 24 has a separate profile implementation. Recheck both Camp pages after integration.
