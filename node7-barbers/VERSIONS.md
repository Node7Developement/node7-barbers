## 1.6.1

- Corrected RedM `ApplyShopItemToPed` calls to use the build-safe final flag `false`, preventing masks and clothing compatibility passes from suppressing saved beard components.

# Versions

## 1.5.3
- Fixed `/mask` beard loss by restoring the exact RedM component commit sequence before the final beard-only equip.
- Removed the unreliable `LocalPlayer.state.isLoggedIn` gate from beard restoration.
- Added staged full/native beard restore passes after appearance and clothing rebuilds.
- Beard remains the final component without changing the equipped mask, bandana, neckwear, hat, or outfit.

## 1.5.2
- Fixed permanent beard restore to use RedM immediate component application.
- Added cache recovery when clothing requests a beard restore before barber data is loaded.
- Added a lightweight beard-only keeper with no MetaPed inspection or full variation refresh.
- Corrected the resource manifest back to `fx_version 'cerulean'`.

## 1.4.3
- Beard is now the final MetaPed component after masks/bandanas.
- Removed the post-beard variation refresh that caused masks to remove it.
- Added staggered beard-only restore passes for delayed clothing rebuilds.


## 1.5.0

- Fixed the complete restore order: facial morphs and eye color first, hair second, beard third, eyebrow overlay last.
- Removed the continuous MetaPed category polling guard.
- Consolidated clothing/appearance integration onto the supported `node7-appearance:client:applied` completion event.
- Added `RestoreAll` event/export while retaining the targeted `RestoreBeard` export used by `node7-clothing`.
- Removed duplicate native refreshes during checkout.
- Preserves masks, bandanas, hats, neckwear, and outfits while restoring barber-owned state.

## 1.4.2

- Replaced the eyebrow preview routine with the complete native RedM overlay sequence and original overlay dataset.
- Fixed eyebrow palette/color validation and persistent reload.

## 1.4.1

- Removed the crashing `0xA9C28516A6DC9D56` component-inspection native.
- Reapplied barber data from supported Node7 completion events.

## 1.4.0

- Moved the barber panel to the left-middle.
- Added eyebrow type, palette, color, opacity, and native eye-color controls.

## 1.2.1

- Rebuilt the UI without image/font assets.
- Added scrollable category and control areas.
- Added independent hair, beard, and facial persistence tables.
