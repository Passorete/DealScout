# Estadísticas anónimas de DealScout (formato v1)

Contrato entre el **addon** (que escribe), la **app DealScout Companion** (que lee y sube) y el **servidor**.

## Cómo viajan los datos

1. El addon **no envía nada** (WoW no deja a los addons usar la red). Solo apunta eventos en
   `DealScoutDB.telemetry`, y **solo si el jugador lo ha activado** (`Ajustes > Privacidad` o `/dealscout datos on`).
2. El juego escribe `WTF/Account/<CUENTA>/SavedVariables/DealScout.lua` al salir o con `/reload`.
3. La app lee **solo** `DealScoutDB.telemetry` de ese archivo, se queda con los eventos cuyo `s` sea mayor que el
   último que subió para ese `installId`, y los envía.
4. La app **no debe modificar nunca** `DealScout.lua`: el juego lo sobrescribe al salir, así que cualquier cambio se
   perdería o podría corromperlo. El cursor (último `s` enviado) lo guarda la app en su propia configuración.

## Bloque `DealScoutDB.telemetry`

| Campo | Tipo | Significado |
|---|---|---|
| `schema` | int | Versión del formato (ahora `1`). |
| `installId` | string (32 hex) | Identificador aleatorio de la instalación. No deriva de la cuenta ni del personaje. Cambia con `/dealscout datos borrar`. |
| `consent` | int o nil | Versión de consentimiento aceptada (ahora `1`). **Si no coincide o es nil, la app no debe subir nada.** |
| `consentAt` | int | Fecha (epoch) en la que se aceptó. |
| `seq` | int | Último número de secuencia asignado. |
| `dropped` | int | Eventos descartados por el tope de 2000 (la app no los subió a tiempo). |
| `events` | lista | Eventos pendientes (ver abajo), en orden de `s`. Máximo 2000. |
| `reported`, `asked`, `apiBuild` | - | Uso interno del addon. No subir. |

Reglas para la app:
- Si `installId` cambia, es otra identidad: empezar el cursor de cero.
- Si el primer `s` disponible es mayor que `cursor + 1`, hubo pérdida: informarlo al servidor como `gap`.
- Los errores repetidos en una sesión incrementan `d.n` **del mismo evento**; si ya se subió tras un `/reload`,
  el incremento posterior se pierde (los contadores son un mínimo, no un total exacto).

## Evento

```json
{ "s": 41, "t": 1764500000, "k": "buy", "d": { ... } }
```
`s` = secuencia, `t` = epoch (hora del PC del jugador, no fiable al segundo), `k` = tipo, `d` = datos.

### `session` - al entrar al juego (y al activar)
`av` versión del addon · `cv` versión del cliente · `b` build · `toc` interfaz · `fl` `retail`/`forever`/`other` ·
`loc` idioma · `reg` región (1 US, 2 KR, 3 EU, 4 TW, 5 CN) · `realm` reino · `fac` facción ·
`addons` lista de addons de subasta cargados · `set` ajustes cambiados respecto a los de fábrica (solo números/booleanos).
`prof` perfil de compra (1 prudente, 2 normal, 3 arriesgado, 0 personalizado).
`durh` horas de las 3 duraciones de subasta · `durl` cuántas se han comprobado al publicar · `cu` si el juego admite cobres en
los precios (`true`/`false`) · `ipm` cómo se publican los objetos de varias unidades (0 sin comprobar, 1 precio
por unidad, 2 precio del montón).

### `api` - una vez por build del cliente
`b` build · `fl` tipo de cliente · `miss` funciones de `C_AuctionHouse` que faltan · `ev` eventos no reconocidos.

### `error` - error de Lua de DealScout (uno por error distinto y sesión)
`w` dónde (`lua`, `tarea` o nombre del evento) · `m` mensaje (ruta recortada a `DealScout/...`) · `st` traza (máx. 600) ·
`av` versión · `n` veces en la sesión.

### `scan`
`kind` `full`/`quick` · `ok` · si `ok`: `dur` segundos, `a` subastas, `i` objetos, `dl` chollos, `chk` comprobados
(rápido), `err` subastas raras ignoradas, `tl` si el cliente da el tiempo restante de las subastas, `vk` objetos
con ventas por día ya medidas · si no: `why` = `user`, `ah_closed`, `other_addon`, `stalled`,
`no_response`, `lua_error`, `other`.

### `buy` - cada intento de compra
`r` resultado: `ok`, `failed`, `price_up`, `unavailable`, `timeout_price`, `timeout_item`, `timeout_confirm`,
`api_fail`, `throttled`, `ah:<código Enum.AuctionHouseError>` ·
`id` itemID · `sp` especie (mascotas) · `src` tipo de chollo (`mercado`, `escaneo`, `fabricar`, `vigilancia`,
`tienda`...) · `q` cantidad · `u` precio por unidad (cobre) · `lim` precio máximo que aceptaba DealScout ·
`mv` valor de mercado · `v` venta realista esperada · `cf` fiabilidad 0-1 · `cm` material (true) u objeto ·
`neu` casa neutral.

### `result` - resultado real de lo comprado (se emite cuando cambia)
`st` `gana`/`pierde`/`atascado` · `id` · `src` · `cf` · `mv` · `v` (lo que prometía al comprar) ·
`bq` unidades compradas · `sq` vendidas · `cost` coste medio/u · `sold` neto medio/u vendido ·
`age` horas desde la primera compra · `realm` · `fac`.

Este evento es el que permite medir, con datos de muchos jugadores, qué tipos de chollo aciertan y ajustar la lógica.

## Qué NO hay nunca
Nombres de personaje, cuenta, BattleTag, nombres de objetos, compradores o vendedores, mensajes de chat, rutas del PC.
Única excepción posible: el texto de un error de Lua (`error.m`/`error.st`) es el que da el juego y, en un caso raro,
podría incluir un texto de la partida. El servidor debería guardarlo con acceso restringido.
El servidor debe rechazar campos desconocidos y textos largos (defensa ante archivos editados a mano).

## Cambiar el formato
- Añadir campos opcionales: sin cambiar nada.
- Cambiar o quitar campos: subir `T.SCHEMA` en `Telemetry.lua`.
- Recoger algo **nuevo** de otro tipo: subir `T.CONSENT_VERSION`; el addon desactiva las estadísticas hasta que
  el jugador vuelva a aceptarlas.
