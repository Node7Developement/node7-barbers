[README.md](https://github.com/user-attachments/files/30724352/README.md)
# node7-barbers


<img width="1920" height="1080" alt="barberrupdateeeee" src="https://github.com/user-attachments/assets/09fa41df-424d-4c51-9b6a-6efd58fb40c9" />

Native RedM barber resource for the Node7 framework.

## Features

- Existing world barber/chair flow; this resource does not spawn duplicate NPCs.
- Native hair and beard previews using the supplied RSG catalog.
- Scrollable standalone Node7 UI positioned at the left-middle, with Hair, Beard, Face, Eyebrows, Eyes, Nose, Mouth, Lips, Jaw, Chin, Cheeks, Ears, and Checkout categories.
- Native eyebrow type, eyebrow palette/color/opacity, and 14 eye-color controls.
- Cash or bank checkout through `node7-core`.
- Hair and beard each save to their own independently verified table; facial values save to a separate face table.
- Full facial changes are also saved into the existing `node7-appearance` skin record so character selection and normal spawning use the same face.
- Prompts and blips initialize only after a Node7 character loads.
- No `ox_lib`, MenuBase, target dependency, or spawned barber ped.

## Start order

```cfg
ensure oxmysql
ensure node7-core
ensure node7-appearance
ensure node7-barbers
```

The tables create automatically. `sql/node7_barbers.sql` is included for manual installation.

- UI uses pure HTML/CSS and contains no PNG or custom-font assets.


## RedM compatibility

Version 1.5.2 uses one supported Node7 appearance-complete handoff. Facial morphs and eyes apply first, hair and eyebrows next, and the purchased beard is always asserted last.


## Permanent beard handling
Purchased barber state is restored after masks, bandanas, outfits, or other clothing rebuilds. Beard uses the full RedM component commit once, then is equipped as the final component without altering the mask or other clothing.


## Permanent beard compatibility
Masks and bandanas remain equipped while the saved beard is reapplied last without a MetaPed variation refresh.

## Permanent purchased beard
The saved beard is applied in immediate native mode and reasserted without a full MetaPed variation refresh, so masks, bandanas, and outfit rebuilds do not leave it removed.


## 1.6.0 beard persistence
- Corrected RedM MP shop-item flags for facial hair.
- Added synchronous `RestoreBeardNow` integration for mask and bandana toggles.
- Purchased barber state now updates the live `node7-appearance` cache.
- Beard restoration no longer removes the beard category before reapplying it.
