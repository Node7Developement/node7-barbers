# Node7 Barbers Recipe

Start order:

```cfg
ensure oxmysql
ensure node7-core
ensure node7-barbers
```

The resource automatically creates and owns only:

- `node7_barber_hair`

Manual SQL is available at `sql/node7_barbers.sql`.
