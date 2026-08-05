# 3.0.0

- Rebuilt the resource as a hair-only barber.
- Removed all unrelated appearance editing and persistence systems.
- Uses only the `node7_barber_hair` table.
- Replaced the multi-table transaction with one direct hair upsert and read-back verification.
- Refunds the player automatically when the haircut cannot be saved.
- Retains resource-restart, server-restart, reconnect, respawn, and ped-replacement restoration.
- Added hair-only restore events and exports.
