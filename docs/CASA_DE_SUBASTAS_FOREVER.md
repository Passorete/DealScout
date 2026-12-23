# La casa de subastas de WoW Forever y cómo la usa DealScout

Resumen de cómo funciona la casa de subastas en WoW Forever (cliente 1.60.1, build 71139, interfaz 16001) y
qué hace DealScout con cada regla. Revisado el 05/12/2026 con el cliente 1.60.1 (71309) y con datos de tu propio juego.

Cada dato lleva una etiqueta según de dónde sale:
- **[código]**: lo dice el código o los textos (`GlobalStrings`) de la propia interfaz de Blizzard del cliente
  1.60.1. Es la fuente más fiable. Lo que hace la ventana de Blizzard es lo que el servidor espera.
- **[confirmado]**: coinciden varias fuentes (guías, foros de Blizzard, tu propio juego).
- **[probable]**: lo dicen las guías, pero no Blizzard.
- **[medido]**: DealScout lo comprueba en tu propio juego, así que no depende de nadie.

## 1. Casas de subastas y comisión
- Hay una casa por facción y una neutral. **[confirmado]**
  - La neutral es la misma en Bahía del Botín, Gadgetzan y Vista Eterna.
  - DealScout detecta en qué casa estás y guarda los precios de cada una por separado.
- La comisión sobre la venta es del **5% en la de facción** y del **15% en la neutral**. **[confirmado]**
  - En tus propias facturas (80 ventas reales en la casa de la Horda, datos del 04 y 05/12/2026) la comisión es
    exactamente **floor(5% del importe de cada factura)**, redondeada hacia abajo. Es la única fórmula que cuadra con
    las 80. **[medido]** Por eso, por debajo de 20 cobres no se paga comisión.
  - DealScout la calcula así al cobre en los objetos, que se venden de uno en uno, una factura por unidad. En los
    materiales una compra puede llevarse varias unidades en una sola factura, así que usa el 5% sin redondear:
    es lo prudente, y como mucho es 1 cobre menos por factura.
  - Los suelos (lo que te costó +2% y lo que paga el NPC) son lo que te **llega** tras la comisión.
  - DealScout la descuenta en todas sus cuentas: chollos, precio de venta y beneficio.
  - Se puede cambiar en Ajustes > Más opciones.

## 2. Duraciones: 2 h, 8 h y 24 h (no hay 48 h)
- La ventana de vender ofrece **tres duraciones**, que el juego pide como índice 1, 2 o 3 al publicar. **[código]**
  - La ventana de Blizzard recuerda la última que usaste.
- En Forever son **2, 8 y 24 horas**, como en el WoW clásico. **[código]**
  - Los textos del cliente 1.60.1 lo dicen: `AUCTION_DURATION_ONE/TWO/THREE` = "2 horas", "8 horas", "24 horas".
  - Lo dicen también las guías y lo has comprobado tú en el juego.
  - Una guía antigua de la beta hablaba de 12/24/48 h, como retail, pero no es lo que hay.
- DealScout nombra cada duración con sus horas reales. Las saca, por orden de fiabilidad, de:
  1. **lo que aprende al publicar**: la primera vez que usas cada duración, mira cuántos segundos le quedan a
     tu subasta recién puesta (`timeLeftSeconds`) **[medido]**. En tu juego (05/12/2026) midió 2,0 h, 8,0 h y
     24,0 h;
  2. el texto del propio cliente ("24 horas"), si es coherente;
  3. lo documentado: 2/8/24 h en Forever y 12/24/48 h en retail.

## 3. Depósito
- Al publicar pagas un depósito. **[confirmado]**
  - **Se devuelve si se vende** (llega con el oro de la venta).
  - **Se pierde si caduca o la cancelas.**
- El juego lo calcula con `CalculateItemDeposit(objeto, duración, cantidad)` y
  `CalculateCommodityDeposit(id, duración, cantidad)`. **[código]**
  - Es lo que enseña la ventana de Blizzard.
  - **DealScout usa ese mismo número** en cada cálculo y en cada publicación.
  - Solo si el juego no puede calcularlo usa una estimación y la marca como "estimado".
- La estimación sale del **precio de venta al vendedor (NPC)** del objeto y de la duración.
  - En la casa de facción es exactamente **floor(precio NPC × cantidad × 5% / 20% / 60%)** en 2 h / 8 h / 24 h.
    **[medido]** En 10 publicaciones de tu juego (05/12/2026), el depósito que cobró el juego coincide al cobre;
    por ejemplo, 4 Carne misteriosa (NPC 87c) a 24 h dieron 2s 8c.
  - En la neutral es unas 5 veces más.
- El depósito mínimo bajó de 1 plata a 1 cobre con las correcciones de noviembre de 2026. **[probable]**
  - El cambio se retrasó y algunas fuentes dudan de que ya esté activo.

### Duración automática
Para cada objeto, DealScout compara las tres duraciones y elige la que más gana. Hace estas cuentas:
- **Tiempo a la venta.**
  - Supone que vuelves a publicar lo que no se vende una vez al día, cuando juegas.
  - Una subasta de 24 h está a la venta todo el día.
  - Una de 2 h solo 2 h al día, aunque son las horas en que más gente juega, así que cuenta con algo más que
    su parte del día: unos 18% (2 h) y 46% (8 h) de las ventas.
- **Ventas.** La demanda del plazo (Ajustes > Días para vender) se reparte entre las publicaciones.
  Primero se la llevan las unidades más baratas de la competencia y luego las tuyas.
- **Depósito perdido.** Cada vez que caduca, pierdes el depósito de lo que no se ha vendido.

Lo que suele salir:
- **Cosas que se venden y con depósito pequeño:** 24 h, que da menos trabajo y empata en beneficio.
- **Cosas con salida pero depósito alto** (el NPC paga mucho por ellas): 2 h u 8 h. Arriesgas menos depósito
  en cada intento.
- **Cosas que casi no se venden:** DealScout avisa de que te conviene más venderlas al NPC.

El botón **Duración** de Vender cambia entre auto, 2h, 8h y 24h. La duración elegida aparece en la columna
"Dur." y, al pasar el ratón por el objeto, ves la comparación de las tres.

### El depósito también cuenta al comprar
Un chollo que tardarás días en revender pierde depósitos por el camino.
- La subasta de 24 h que no se vende caduca, y la vuelves a publicar pagando otro depósito.
- DealScout lo descuenta del beneficio de cada chollo, con la duración de 24 h (lo peor) y lo que se vende de
  verdad.
- Con q unidades y v ventas tuyas al día, cada unidad falla de media (q/v − 1)/2 veces.
- En la ficha del chollo verás "Ya descontado: X de depósito…".

## 4. Publicar: materiales y objetos
- **Materiales** (lo que se apila: tela, mineral, hierbas…): se publican con
  `PostCommodity(lugar, duración, cantidad, precio por unidad)`. **[código]**
  - Comprobado con tus ventas: 49 publicaciones de DealScout se cobraron exactamente al precio por unidad publicado
    (por ejemplo, 3 Jade a 7 platas → factura de 21 platas). **[medido]**
  - Los anuncios de todos se juntan y el comprador se lleva los más baratos primero.
  - Un anuncio puede venderse por partes.
- **Objetos** (equipo y lo demás): se publican con `PostItem(lugar, duración, cantidad, puja, compra)`. **[código]**
  - El precio es **por unidad**: la ventana de Blizzard muestra "por unidad" y el total es cantidad × precio.
    En `Shared/Blizzard_AuctionHouseItemSellFrame.lua` (cargado en Forever), `GetTotalPrice` es
    `cantidad × precio` y `PostItem` recibe ese mismo precio, sin multiplicar (`GetPostDetails` → `StartPost`).
    **[código]** Comprobado en tu juego (05/12/2026): 2 "Diseño: aguijones de mitril" publicados a 3g 98s dieron
    2 subastas de 1 unidad, cada una a 3g 98s. **[medido]** DealScout lo comprueba solo la primera vez y, si un
    servidor lo hiciera distinto, avisa y lo corrige.
  - Con cantidad mayor que 1, el juego crea **una subasta de 1 unidad por cada una** ("multiventa").
    - Va una a una, con una barra de progreso.
    - Si se corta a medias, solo quedan publicadas las que se crearon.
  - La cantidad máxima la da el juego (`GetAvailablePostCount`) y puede juntar varios montones de tus bolsas.
  - La puja es opcional. Si la pones, el precio de compra tiene que ser mayor.
  - DealScout publica solo con precio de compra (sin puja).
- **Confirmación:** al publicar, el juego puede pedir que confirmes (aviso `AUCTION_HOUSE_POST_WARNING`).
  **[código]**
  - El motivo no tiene que ver con el precio. Es el texto `CONFIRM_AUCTION_POSTING_TEXT`: "La casa de subastas
    recibirá una actualización importante durante el **mantenimiento semanal** programado. Si un objeto que tienes
    en subasta no se vende para entonces, recibirás el objeto antes y **perderás el depósito**."
  - Hasta que confirmas con lo mismo (`ConfirmPostItem` o `ConfirmPostCommodity`) no se publica nada.
  - En DealScout, el botón grande pasa a **CONFIRMAR PUBLICACIÓN** y el chat te enseña ese texto, el depósito en
    juego y la duración.
  - En la ventana de Blizzard, ese aviso (`StaticPopupDialogs["AUCTION_HOUSE_POST_WARNING"]` en
    `Shared/Blizzard_AuctionHouseFrame.lua`) solo enseña ese texto fijo, y "Aceptar" llama a `ConfirmPost` con lo
    mismo. **[código]** El aviso no dice la hora.
  - **Cuándo es:** DealScout no lo da por supuesto, lo contrasta:
    - el cliente dice cuánto falta para el reinicio semanal (`C_DateAndTime.GetSecondsUntilWeeklyReset`), que es
      cuando empieza el mantenimiento semanal **[código]**;
    - el aviso dice que el objeto "vuelve **antes**": la actualización llega antes del final de la subasta que
      lo pidió;
    - una subasta que el juego acepta **sin** aviso mientras tanto termina antes de la actualización.
    - Si el reinicio cae dentro de lo que dicen los avisos, se usa esa hora. Si no cuadra, el reinicio no es la
      hora: DealScout toma la mitad del hueco posible, lo apunta en el registro y lo dice en `/dealscout informe`
      ("no cuadra con el reinicio semanal"). **[medido]**
    - Si los avisos se contradicen, manda el último.
  - DealScout apunta esa hora la primera vez que sale el aviso y, hasta entonces, la **duración automática** cuenta
    que lo que siga a la venta a esa hora solo vende hasta entonces y pierde el depósito:
    - una duración que termina antes (p. ej. 2 h si faltan 5 h) no se ve afectada;
    - las que la cruzan solo están a la venta hasta esa hora, pero con todo su depósito en juego;
    - las publicaciones de los días siguientes (después de la actualización) cuentan normal.
  - Si con eso cambia la mejor duración o el precio, DealScout descarta la publicación pendiente, te dice la nueva y
    el siguiente clic la publica así. Con la hora ya apuntada no se recalcula otra vez: confirmas o cambias tú.
  - Con precio a mano o duración fija no se toca nada: solo se avisa.
  - Si cambias la duración, la publicación pendiente se descarta: el siguiente clic la pide otra vez con la nueva
    duración (y su depósito). Una más corta arriesga menos depósito.
  - La ficha de cada objeto en Vender dice cuántas horas faltan. `/dealscout informe` también.
  - El aviso de Blizzard solo sabe confirmar lo publicado desde su ventana, así que DealScout lo cierra.
- **Publicar bloqueado:** justo antes de esa actualización, el juego no deja publicar (evento
  `AUCTION_HOUSE_POST_ERROR`, texto `AUCTION_POSTING_ERROR_TEXT`: "No se pueden registrar objetos ahora mismo. La
  casa de subastas está a punto de recibir una actualización importante"). **[código]** DealScout te lo dice así
  y no apunta nada.
- **Ocupado:** la ventana de Blizzard no deja publicar mientras el sistema de mensajes de la casa está ocupado
  (`IsThrottledMessageSystemReady`). **[código]** DealScout tampoco: te pide que pulses otra vez en un segundo.
- **Precio que sugiere Blizzard** a un objeto sin referencia: 1,5 veces su precio de venta al NPC, redondeado
  hacia arriba a la plata. **[código]** DealScout usa el mercado y tus costes, no esto.
- Si el juego rechaza la publicación (sin oro para el depósito, objeto dañado, ligado…), DealScout te dice por qué
  y no la apunta. **[código]** (lista de errores `Enum.AuctionHouseError`)

## 5. Comprar
- **Objetos:** la ventana de Blizzard compra con `PlaceBid(subasta, precio de compra)`, usando el precio de
  compra de esa fila. **[código]**
  - En Forever, una fila con "x37" son 37 subastas de 1 unidad agrupadas: cada compra se lleva una.
  - DealScout hace lo mismo.
- **Materiales:** `StartCommoditiesPurchase(id, cantidad)`. El juego responde con el precio final y se confirma
  con `ConfirmCommoditiesPurchase(id, cantidad)`. **[código]**
- Cada compra necesita un clic tuyo: Blizzard no deja comprar sin él.

## 6. Tiempo restante de las subastas
- El juego no da el tiempo exacto de las subastas de otros, solo el tramo en que está: corto, medio, largo o
  muy largo. **[código]**
  - Los tramos van numerados de 0 a 3 en el juego.
  - Lo que dura cada tramo lo dice `GetTimeLeftBandInfo` (segundos mínimos y máximos).
  - En el escaneo completo, `GetReplicateItemTimeLeft` devuelve un número sin más. **[código]** DealScout
    comprueba en cada escaneo si va de 0 a 3 o de 1 a 4, como en el clásico. **[medido]** En tu juego va de
    1 a 4.
- De tus propias subastas sí da los segundos exactos (`timeLeftSeconds`). **[código]**
- En Forever los tramos son: **menos de 30 min, 30 min–2 h, 2–12 h y más de 12 h** (hasta 24 h, la duración
  más larga). **[código]**
  - Lo dicen los textos del cliente 1.60.1 (`AUCTION_TIME_LEFT1..4_DETAIL`): "Menos de 30 min", "Entre 30 minutos
    y 2 horas", "Entre 2 y 12 horas", "Más de 12 horas".
  - Son los mismos que en retail, donde el último llega a 48 h.
  - Si el cliente da `GetTimeLeftBandInfo`, DealScout usa lo que diga.
- Para qué sirve: una subasta que desaparece puede ser una venta o puede haber caducado. DealScout no cuenta como
  venta lo que pudo caducar entre dos escaneos:
  - **Menos de 2 h:** todo pudo caducar.
  - **2–12 h:** solo la parte que llega a 0 en el hueco entre escaneos. Lo de 24 h pasa por el tramo entero,
    pero lo de 8 h entra ya por debajo de las 8 h. DealScout toma el caso más prudente (repartido entre 2 y 8 h):
    con un hueco de 5 h cuenta que pudo caducar la mitad. Antes contaba todo el tramo y se quedaba corto con las
    ventas.
  - **Más de 12 h:** nada caduca en huecos de hasta 12 h, que es lo más largo que DealScout usa para medir.

## 7. Escaneo completo y búsquedas
- `ReplicateItems` lee todo el mercado de golpe. **[código]**
  - Blizzard dice que se use en lugar de la antigua consulta de "todo".
  - Como mucho **una vez cada 15 minutos por cuenta**. **[confirmado]**
  - DealScout avisa cuando vuelve a estar disponible y aprovecha el escaneo completo que pida otro addon.
- Las búsquedas de un objeto están **limitadas a 100 por minuto**. **[código]**
  - DealScout se queda en 90 y pone a la cola el resto.
- Para medir bien lo que se vende cada día hacen falta **2 o más escaneos completos separados 15–30 min** en cada
  sesión. Entre escaneos de más de 12 h no se mide nada, porque ya no se sabe qué pasó.

## 8. Correo
- El oro de una venta llega por correo **una hora después** de venderse, con el depósito. **[confirmado]**
  - Lo que compras y lo que caduca o cancelas también llega por correo.
  - El juego avisa del retraso de lo comprado y lo cancelado (`AUCTION_HOUSE_ITEM_DELIVERY_DELAY_UPDATE`).
    En tu juego dijo 0 s para las dos cosas. **[medido]**
    **[código]** DealScout lo guarda y lo enseña en `/dealscout informe`. **[medido]**
- DealScout lee las facturas del correo para apuntar las compras y ventas exactas (registro de compras).
  - Desde la 1.1.0, las compras hechas en la ventana de Blizzard se apuntan en el momento y la factura las confirma.
    El objeto exacto (sufijo) sale del adjunto de la carta (`GetInboxItemLink`), porque la factura solo trae el nombre.
- Mientras ese oro no llega, el patrimonio cuenta lo ya vendido (y su depósito) como subastas.

## 9. Cancelar
- Si cancelas, **pierdes el depósito** y el objeto vuelve por correo. **[confirmado]**
- Antes de cancelar, la ventana de Blizzard enseña un coste (`GetCancelCost`) cuando es mayor que 0. **[código]**
  - Es **aparte del depósito**: "Si cancelas esta subasta te costará tu depósito y:" seguido de ese coste
    (`CANCEL_AUCTION_CONFIRMATION_MONEY`). Sin coste, solo "Perderás tu depósito inicial". **[código]**
  - En el clásico era una parte de la puja que tuviera la subasta. **[probable]**
  - DealScout lo suma al depósito para avisarte de lo que pierdes.
- Hay subastas que el juego no deja cancelar (`CanCancelAuction`). **[código]**
- Cómo decide DealScout en "Mis subastas":
  - **Se va a vender igual:** no la marca como superada. Pasa cuando lo que se vende en las horas que le quedan
    (a medias con otros vendedores) cubre lo que hay más barato más la tuya.
  - **Tiene una puja:** al caducar se vende a esa puja, así que no la canceles.
  - **Le quedan menos de 2 h:** espera. Si caduca sin venderse, el depósito se pierde igual; cancelar solo
    adelanta un rato el volver a publicar.
  - **El juego no deja cancelarla:** no la propone.
  - **Compensa cancelar:** te dice cuánto pierdes (depósito + coste de cancelar del juego).
- No se cancela mientras la casa está ocupada.

## 10. Precios al cobre
- El juego dice si admite cobres en los precios de subasta (`SupportsCopperValues`). **[código]**
  - Si no, la ventana de Blizzard esconde la casilla de cobre y redondea los precios hacia arriba a la plata.
  - DealScout hace lo mismo: el precio óptimo, la rebaja y el precio escrito a mano van en platas enteras.
- La economía de Forever es la del clásico: muchas cosas valen unas pocas platas o cobres.
- Si el juego admite cobres:
  - Puedes poner el precio en **oro, plata y cobre** en Vender y en Vigilancia.
  - El precio óptimo va al cobre por debajo de 1 oro; por encima se redondea a la plata.
  - La rebaja frente al siguiente vendedor es la de Ajustes (1 plata) en lo caro y un 2% en lo barato, como
    mínimo 1 cobre. Bajar 1 plata algo que vale 30 cobres sería regalarlo.
- Los suelos (lo que te costó +2% y lo que paga el NPC) se redondean **hacia arriba**: nunca se vende ni un
  cobre por debajo.

## Fuentes
**Principal: el código de la interfaz de Blizzard del cliente de Forever**
- [Gethe/wow-ui-source, rama `forever`, commit `d9c22e3` "1.60.1 (71139)"](https://github.com/Gethe/wow-ui-source/tree/d9c22e32cb240afb82bb2ecefbb78ef935333f59)
  - `Interface/AddOns/Blizzard_AuctionHouseUI/Shared/` (ventana de vender, comprar y cancelar), en especial
    `Blizzard_AuctionHouseItemSellFrame.lua` (precio por unidad) y `Blizzard_AuctionHouseFrame.lua` (avisos al
    publicar)
  - `Interface/AddOns/Blizzard_APIDocumentationGenerated/AuctionHouseDocumentation.lua` (funciones, eventos y
    estructuras)
  - `AuctionHouseEnumsDocumentation.lua` (tramos de tiempo y errores) y `AuctionHouseConstantsDocumentation.lua`
  - `DateAndTimeDocumentation.lua` (`GetSecondsUntilWeeklyReset`: tiempo hasta el reinicio semanal)
- [Ketho/BlizzardInterfaceResources, rama `forever`, commit `bac2728` "1.60.1 (71139)"](https://github.com/Ketho/BlizzardInterfaceResources/tree/bac27281b3eefc8d1cce526c96ad63a2039d41ad)
  - `Resources/GlobalStrings/esES.lua` y `enUS.lua`: los textos del cliente (duraciones, tramos de tiempo,
    aviso de mantenimiento, publicar bloqueado y coste de cancelar)

**Guías de la comunidad y foros**
- [Power Up Gaming: tasas, depósitos y precios](https://powerupgaming.co.uk/2026/11/24/wow-forever-auction-house-fees-deposits-and-price-checks/)
- [ConquestCapped: guía de la casa de subastas de Forever](https://conquestcapped.com/guides/wow-forever/wow-forever-auction-house/)
- [Forever Guide Hub: depósito, comisión y trampas](https://foreverguidehub.com/blog/wow-forever-auction-house/)
- [AHledger: casa neutral](https://ahledger.com/guides/neutral-auction-house)
- [Blizzard: correcciones del 10 de noviembre de 2026](https://us.forums.blizzard.com/en/wow/t/wow-forever-hotfixes-november-10-2026/2403040/1)
- [WoW Forever News: retraso del cambio de depósito mínimo](https://wow-forever.news/articles/wow-forever-auction-house-minimum-deposit-delay-november-2026-6b3396c97747)
- [wowfah: materiales y objetos](https://wowfah.com/guides/wow-forever-commodities-and-items)
- [warcraft.wiki.gg: C_AuctionHouse.ReplicateItems](https://warcraft.wiki.gg/wiki/API:C_AuctionHouse.ReplicateItems)
- [warcraft.wiki.gg: buzón (retraso de 1 h)](https://warcraft.wiki.gg/wiki/Mailbox)
- [Blizzard: retraso del correo](https://eu.battle.net/support/en/article/98485)

## 11. Mensajes del chat "secretos" (cliente 1.60.1)
- En mazmorras, bandas, encuentros y JcJ, el cliente entrega los mensajes del chat como **valores secretos**: un
  addon no puede leerlos (`SecretInChatMessagingLockdown`; se detectan con `issecretvalue`). **[código]**
- Con la versión 1.15.0 eso daba un error de Lua al venderse algo estando en una mazmorra (`Ledger.lua:402`, visto
  en tu juego el 05/12/2026). Desde la 1.15.2, DealScout ignora esos mensajes sin error. En esas zonas no sale el
  aviso "¡Vendido!", pero la venta se apunta igual al recoger la factura del correo.
- La actualización 71309 del cliente solo cambia la navegación y los permisos de unidades: nada de la casa de
  subastas. **[código]**

## 12. ¿Se vende al precio que pone DealScout? [medido]

Comprobado con tus 73 publicaciones de más de 26 h (datos del 5 de diciembre), comparando
el precio con el valor de mercado que calcula DealScout ese día (media de 14 días sin los días anómalos).
"Modelo" es la probabilidad de que un comprador acepte ese precio según la curva que usa DealScout;
"vendidas" es lo que pasó de verdad, que además depende de la cola de competidores, así que debería
quedar igual o un poco por debajo.

| precio / mercado | publicaciones | modelo | vendidas |
|---|---|---|---|
| < 0,9 (mediana 0,82) | 11 | 0,95 | 0,73 |
| 0,9–1,0 (0,96) | 20 | 0,89 | 0,80 |
| 1,0–1,1 (1,06) | 18 | 0,82 | 0,72 |
| 1,1–1,3 (1,18) | 11 | 0,67 | 0,64 |
| 1,3–1,6 (1,38) | 7 | 0,31 | 0,29 |
| ≥ 1,6 (1,65) | 6 | 0,11 | 0,50 |

La curva cuadra con lo medido: en cada tramo se vende algo menos que la aceptación (la cola de
competidores), y por encima de 1,6 veces el mercado se queda corta, es prudente.
Con tan pocas publicaciones no está justificado cambiarla, así que se mantiene igual.

Desde la v1.15.3 DealScout lo mide solo, con la previsión completa de cada publicación (no solo la
aceptación del precio, sino también la cola de competidores y la demanda de esa duración): la línea
"Acierto al vender" de `/dealscout informe`. Si con muchas publicaciones lo vendido se aparta de lo previsto,
ese es el dato para recalibrar.

## 13. Anuncios cebo para bots que compran oro

Hay vendedores que anuncian objetos muy por encima de su precio (25 oro algo que vale 2) porque bots
que compran oro se los compran: es una forma de pasar oro, no un precio de mercado. DealScout (v1.15.5):

- ventas medidas: lo que desaparece a más de 2,5 veces la mediana de los días anteriores no es una
  venta (necesita 2 días de historial; con menos no se puede saber);
- valor de mercado: el día que pasa de 2,5 veces lo normal no cuenta (con 2 días, el caro; con 3 o
  más, lo que se aleja de la mediana), tampoco para el nivel reciente; las bajadas sí cuentan;
- el precio de cada escaneo ya salía del 15-30% más barato del volumen, así que un anuncio caro suelto
  no lo movía; el problema era solo cuando hoy no quedaba nada más que el cebo.

En tus datos del 5 de diciembre: 25 objetos con 2 días de historial donde uno era más de 2,5 veces el
otro, y 1803 con algún día así entre 3 o más (estos ya se quitaban).

## 14. Bajadas de precio trampa (DealScout v1.16.0)

Jugada: un vendedor pone pocas unidades muy por debajo de lo normal; quien vende con Auctionator iguala ese
precio (o 1 cobre menos); el tramposo compra todo el tramo barato y lo revende al precio normal.

Lo que usa DealScout (todo sale del escaneo completo, `C_AuctionHouse.GetReplicateItemInfo`, que da el
vendedor de cada subasta; las búsquedas sueltas dan `owners` en sus resultados):

| Señal | Puntos |
|---|---|
| Tramo por debajo del 85% del precio normal (mediana de los días anteriores), hueco de al menos un 12% y el muro intacto (el tramo no pasa de 1,5 veces el muro) | obligatorio, 1 |
| Otros vendedores pegados al precio de arriba del tramo (como mucho 1% o 1 plata), con precios nuevos | +1,5 |
| Tramposo conocido en el tramo (barridos confirmados; lo de hace 30 días pesa la mitad) | +2 (+1 si solo indicios) |
| Ese objeto ya tuvo barridos | +1 |
| Nuevo: el escaneo anterior (menos de 12 h) no tenía nada tan barato | +1 |
| Barato de barrer (poco para lo que se vende) | +0,5 |
| Sigue ahí y aún es joven (menos de 24 h) | +0,5 |
| Un solo vendedor con mucha mercancía y nadie siguiéndole | -1 |
| Más de 24 h seguida | -1,5 (y a las 36 h, o al caer de la lista tras 24 h, se acepta como precio real 3 días) |

1,5 puntos = sospecha; 3 = trampa. **Barrido:** entre dos escaneos de menos de 12 h desaparece al menos
el 80% del tramo (sin contar lo que caducaba en menos de 2 h) y el muro sigue. Solo cuenta si era trampa clara o
si había al menos dos vendedores en el tramo (un anuncio barato suelto que se vende es un chollo cazado).

Efectos: sospecha = al vender no se sigue ni se usa de referencia. Trampa = además no cuenta como unidades por
delante de las tuyas, no entra en el valor del día ni en las ventas medidas, y se propone comprar el cebo.

Comprobado fuera del juego con un mercado simulado de 60.000 subastas al azar (8.000 objetos): ninguna
"trampa" falsa; un 14% de "sospechas", que solo hacen que DealScout no las siga al vender.

