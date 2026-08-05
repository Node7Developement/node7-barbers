# Node7 Barbers Recipe

Start after `node7-appearance`:

```cfg
ensure oxmysql
ensure node7-core
ensure node7-appearance
ensure node7-barbers
```

The resource auto-creates:

- `node7_barber_hair`
- `node7_barber_beard`
- `node7_barber_face`

Manual SQL is available at `sql/node7_barbers.sql`.
