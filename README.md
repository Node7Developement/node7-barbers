[README.md](https://github.com/user-attachments/files/30730069/README.md)
# node7-barbers























<img width="1916" height="1080" alt="barberrrhugeupdate" src="https://github.com/user-attachments/assets/4b36b410-98f2-4980-b643-318a9a7c20d1" />

Hair-only native RedM barber resource for the Node7 framework.

## Included

- Native male and female hairstyles
- Native hair colors
- Chair preview and camera
- Cash or bank checkout
- Character-bound persistence in `node7_barber_hair`
- Automatic restoration after reconnect, resource restart, server restart, respawn, or ped replacement
- Node7 prompts, notifications, callbacks, and payment support

## Start order

```cfg
ensure oxmysql
ensure node7-core
ensure node7-barbers
```

The hair table creates automatically. Manual SQL is included at `sql/node7_barbers.sql`.

## Persistence

A purchase writes one row to `node7_barber_hair` and reads the row back before reporting success. If the save or verification fails, the payment is refunded.

The client reloads the saved haircut after the Node7 player-loaded event and when the resource starts while a character is already online. Restoration waits for a stable MetaPed and repeats during the initial spawn settling window.

## Debug

`/node7barberdebug` prints the active character and saved haircut state, then requests a fresh persistence load.
