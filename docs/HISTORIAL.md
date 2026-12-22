# Historial de desarrollo (antes de la primera versión pública)

DealScout se publicó por primera vez como **1.0.0** el 22/12/2026. Antes hubo versiones privadas:
Choyos 1.x (hasta la 1.18.0) y DealScout 2.0.0 a 3.0.3. Sus notas siguen aquí tal cual.

### Build privada 3.0.3 (2026-12-22)

- CurseForge project ID and GitHub link in the `.toc`. Published as 1.0.0.

### Build privada 3.0.2 (2026-12-22)

- DealScout is now free software under the **GNU General Public License v3** (GPL-3.0-or-later). See `LICENSE`.

### Build privada 3.0.1 (2026-12-22)

- English: the "manual price: are you sure?" warning in Sell no longer gets cut off (now "manual price: sure?").
- Ready for GitHub and CurseForge: CurseForge description and publishing guide in `docs/` (not included in the addon).

### Build privada 3.0.0 (2026-12-22)

**A completely new look.**
- **Side menu**: every page is one click away, grouped into Buy, Sell and Summary. It can be collapsed to icons only.
- **Counters** in the menu: deals in the list and auctions where you have been undercut.
- New flat style: night blue, rounded cards and buttons, a single light-blue accent and its own icon set. Gold is now only
  used for money. The Auction House window, the mailbox button and the minimap button match.
- Item names and icons show their quality color. List columns use all the available width.
- **Window size** (80% to 115%), collapsed menu and the other display options are together in Settings > Appearance.
- Long explanations in Settings are no longer cut off, and the item card grows with its text instead of covering the chart.

**Fixes**
- A confirmed commodity purchase is now recorded in Earnings even if you pick another item before the server answers.
- Picking another item while a price is waiting for your confirmation cancels that request.
- Sorting a column that mixes numbers and text can no longer raise an error.
- Invest keeps the budget you typed when you switch pages.
- The selected item (Sell) and recipe (Craft) stay selected when the list refreshes; a listing waiting for confirmation
  is no longer dropped after your bags are read again.

### Build privada 2.1.0 (2026-12-18)

**Price sharing now sends whole full scans.**
- For each item DealScout now shares everything its full scan found, not just the normal price: lowest price,
  quantity for sale, number of listings, measured sales per day, real sale price and bait-and-switch traps.
  Tooltips and the item card say when a value comes from other players.
- **Catch-up on login**: if your data is more than 2 hours old (or you have less than a week of your own scans),
  DealScout asks for the latest scan and the last 14 days of history. At most 2 players answer, by addon whisper,
  so the realm channel isn't flooded. `/dealscout share request` asks right away.
- **Leaner messages**: self-delimiting compact numbers, items sorted and delta-encoded inside each message, lowest
  and sale price as fractions of the normal price. About 17 items with all their data fit in one message.
- **Smarter sending**: most valuable items first; nothing is resent if 2 other players already sent a similar
  price, or if you sent it less than 6 hours ago unchanged; a new scan replaces what was still queued from the
  previous one; the guild only gets the data if a guildmate with DealScout doesn't get the realm channel.
  Total traffic stays under 800 bytes per second.
- **Anti-fake rules**: the 2.5x rule also applies to received history and sale prices; other players' sales only
  count when 2 of them agree (the lowest is used) and never raise the confidence level; whispers are only accepted
  from the (at most 2) players who answered your own request.
- New message format (protocol 2). DealScout 2.1.0 still reads prices sent by 2.0.0, but 2.0.0 ignores 2.1.0.

### Build privada 2.0.0 (2026-12-13)

**Choyos is now DealScout.**
- New name: **DealScout**. Main command `/dealscout`, short form `/ds`.
- **English version**: the whole interface, messages, tooltips and reports are in English. Spanish clients
  (esES and esMX) still see everything in Spanish.
- **Commands in English**: `scan`, `watch`, `value`, `wealth`, `recipes`, `traps`, `share`, `stats`,
  `report`, `skin`, `minimap`, `center`. The old Spanish names still work as aliases.
- **Keeps your data**: copy `SavedVariables/Choyos.lua` to `DealScout.lua` and DealScout picks up your prices,
  history and settings by itself.
- Retail interface 120107 (patch 12.1.7) added to the `.toc`.
- Anonymous statistics no longer mention a companion app that doesn't exist yet: they are only stored on your PC.
- Price sharing channel and addon message prefix renamed to `DealScoutSync` (not compatible with Choyos 1.18).
- Packaging for GitHub and CurseForge (`.pkgmeta` and a GitHub Actions release workflow).


## Versiones anteriores (en español)

Hasta la v1.18.0 el addon se llamaba **Choyos**.

### Novedades v1.18.0 (precios compartidos entre jugadores)

**Qué hace:** cuando haces un escaneo completo, DealScout manda el precio normal de cada objeto y la hora del escaneo
a los demás jugadores que tienen DealScout, y recibe los suyos. Así tienes precios al día aunque no escanees tú.
- **Todo el reino:** por un canal propio (`DealScoutSync`) al que DealScout entra solo. No sale en tu chat, ni sus avisos.
- **Hermandad:** por el canal interno de addons de la hermandad.
- Cada vía tiene su ajuste (Ajustes > Compartir precios). Las dos vienen activadas. `/dealscout compartir` enseña el estado.
- El juego solo deja mandar mensajes de addon pequeños (255 bytes) y pocos seguidos, así que va poco a poco: unos
  20-25 objetos por mensaje. Un escaneo entero tarda unos minutos por la hermandad y unos 15-20 por el canal.
- Al entrar al juego, si tus datos tienen más de 2 horas, DealScout pide precios más recientes. Contesta solo un jugador.

**Contra precios falsos** (el canal es abierto, cualquiera podría mandar precios inventados):
- **Lo tuyo manda siempre.** Lo recibido se guarda aparte y solo cuenta en los días en que tú no escaneaste.
- **Regla de los 2,5x:** si un precio recibido es más de 2,5 veces tu precio normal (o menos de tu precio normal
  entre 2,5), se descarta. Entre varios jugadores, lo que se aleje así de la mediana tampoco cuenta.
- **Varios jugadores pesan más que uno.** El precio de un solo jugador pesa poco y no cuenta como "día de datos"
  (para dar un chollo hacen falta precios de varios días, así que un tramposo solo no puede inventarte un chollo).
  Cuando coinciden dos o más, pesa más. Lo tuyo siempre pesa más.
- Solo escaneos de las **últimas 24 h**, de tu reino (o reinos conectados) y de tu casa de subastas (en Forever,
  la de tu facción o la neutral).
- Quien manda muchos precios absurdos queda **ignorado 7 días**. También puedes ignorar a alguien a mano:
  `/dealscout compartir bloquear Nombre` (y `desbloquear`).
- En el tooltip y en el análisis del objeto se ve cuántos días de precio vienen de otros jugadores.

**Límites del juego:**
- **WoW Forever:** los mensajes de addon por canales propios estuvieron bloqueados hasta la actualización del
  07/11/2026, y algunos addons todavía ven que el servidor los acepta pero no los reparte. DealScout solo usa el canal
  después de comprobar que le llega el eco de su propio mensaje. Si no llega, deja el canal y vuelve a probar más tarde
  (a los 5 min, 10, 20... hasta cada hora). La hermandad funciona igual.
- **Retail (Midnight):** durante jefes, Míticas+ y JcJ los addons no pueden mandar mensajes. DealScout espera a que acabe.
- Las cuentas de prueba y veteranas no pueden mandar mensajes de addon: reciben precios, pero no mandan los suyos.
- Quien mire la lista del canal (`/chatlist`) puede ver que usas DealScout.

### Novedades v1.17.0 (revisión completa)

**Arreglos importantes**
- **Modo de precio de los montones**: con escaneos que dan el tiempo restante, DealScout podía confundir
  cantidades de la foto del mercado con precios y pasar a leer las subastas de objetos baratos como "precio del
  montón entero" (comprar y publicar con precios equivocados). Corregido.
- **Búsquedas atascadas**: si algo fallaba al procesar una búsqueda, la cola se quedaba parada (y "Revisar
  vigilancia" no terminaba nunca). Ahora un fallo se apunta en el informe y la cola sigue.
- **Mis subastas**: las variantes con sufijo ("del oso", "del águila") se revisan cada una contra su propia
  competencia. Si el juego no deja cancelar una subasta, ya no se marca como cancelada.
- **Recoger correo**: la bolsa de componentes y las de profesión ya no cuentan como hueco libre (antes no
  detectaba "bolsas llenas" y reintentaba en vano).

**Regla de los 2,5x (ventas a bots)**
- El tope de venta de fábrica pasa de 300% a **250%** del mercado: por encima solo compran bots. Si lo habías
  cambiado a mano, se respeta tu valor.
- Un precio puesto a mano a más de 2,5 veces el mercado avisa siempre.
- "¿Acertó DealScout?" (lo que endurece los tipos de chollo que fallan) ya no cuenta como acierto un día con precios
  de bots.

**Rendimiento**
- Vender: el precio óptimo solo se recalcula en lo que cambia (cantidad, compras, precios nuevos, duración).
  Antes se recalculaba todo en cada actualización de bolsas, y al publicar con multiventa eran decenas.

**Comodidad**
- La ventana de DealScout recuerda dónde la dejaste entre sesiones. `/dealscout centrar` la devuelve al centro.
- El aviso de "escaneo completo disponible" suena aunque tengas la ventana de DealScout cerrada (con la casa de
  subastas abierta), y ya no suena por error al volver a la subasta.
- Ajustes: nueva sección **Bajadas trampa** (detectarlas y proponer comprar el cebo), antes solo por comando.
- Botón del minimapa: la hora del último escaneo sale bien aunque solo hayas hecho escaneos rápidos.

### Novedades v1.16.0 (bajadas de precio trampa)

**La trampa:** alguien pone unas pocas unidades muy por debajo de lo normal. Quien vende con Auctionator (o
cualquier addon que iguala al más barato) publica a ese precio o 1 cobre menos. Luego el tramposo compra todo
ese tramo barato, el suyo y el de quienes le siguieron, y lo vuelve a poner al precio normal.

**Cómo la reconoce DealScout** (escaneo completo, que da el nombre de cada vendedor):
- un tramo barato (por debajo del 85% del precio normal de los días anteriores), poca cantidad, un hueco claro
  y encima el muro de siempre intacto. Si casi todo el mercado ha bajado, o baja poco a poco, no es trampa;
- otros vendedores que aparecen pegados a ese precio (igualan o rebajan 1%/1 plata), que antes no estaban;
- aparece de repente y dura poco: si el tramo barato desaparece de golpe y el muro sigue, es un **barrido**;
  si sigue ahí más de un día, era un precio de verdad y se acepta;
- **tramposos conocidos:** con cada barrido DealScout apunta quién puso el cebo (y quién lo revendió). A la
  siguiente le reconoce al primer cebo. A los que le siguieron no se les culpa;
- "sospecha" (indicios) y "trampa" (clara). Sin nombres de vendedor nunca pasa de sospecha.

**Qué hace:**
- **Vender:** no iguala ni rebaja al tramo trampa, ni lo usa como referencia. En la pestaña Vender sale
  "ignorada bajada trampa de X: no la sigas".
- **Mis subastas:** una trampa no cuenta como "superada": no te pide cancelar ("no canceles").
- **Precio de mercado y ventas medidas:** el valor del día se calcula sin el tramo de una trampa clara, y lo
  que se lleva el tramposo al barrer no cuenta como ventas ni hunde el "precio real de venta".
- **Contraataque:** en una trampa clara, si el margen da, DealScout propone **comprar el cebo** antes que él
  (hasta el 85% de la reventa prudente; el margen mínimo de Ajustes sigue mandando) y revenderlo justo por
  debajo del muro cuando el precio vuelva. La ficha del chollo dice de quién es la trampa.
- **Avisos:** en el chat, al terminar el escaneo, si afecta a algo que tienes o vendes; y en el tooltip del
  objeto ("BAJADA TRAMPA... No la sigas"), que también ves al vender con Auctionator o con la ventana de Blizzard.
- `/dealscout trampas`: trampas activas y tramposos conocidos. `on|off` activa la detección,
  `comprar on|off` el contraataque y `olvidar` borra la lista. `/dealscout informe` añade una línea con el resumen.

**Optimización:** cada objeto se ordena por precio una sola vez por escaneo (antes, cuatro); el historial se
recorre una vez en vez de tres; el precio normal de cada objeto se calcula una vez al día. Con esto, el escaneo
tarda lo mismo que antes aunque ahora analiza las trampas.

### Novedades v1.15.5 (anuncios cebo para bots de oro)

En Forever hay vendedores que anuncian cosas carísimas (25 oro algo que vale 2) porque bots que compran
oro se las compran: es oro pasado de una cuenta a otra, no un precio de mercado. Ahora DealScout no se deja
engañar:
- **Ventas medidas:** si desaparece un anuncio a más de 2,5 veces el precio normal del objeto (la mediana
  de los días anteriores), no cuenta como venta: ni sube las ventas/día ni el "precio real de venta".
  Antes una sola venta cebo entre seis normales subía ese precio de 2 a 9 platas.
- **Valor de mercado:** un día a más de 2,5 veces lo normal ya no contaba con 3 días o más de historial;
  ahora tampoco cuenta con solo 2 días (se queda el más barato) ni en el "nivel reciente" del precio.
  Las bajadas de precio de verdad se siguen respetando.
- **Gráfica del historial:** los días cebo salen en morado y no aplastan las demás barras.
- **Informe:** línea "Ventas cebo ignoradas".
- Lo medido antes de esta versión se olvida solo (pesa la mitad cada 4 días).

### Novedades v1.15.4

- **Aviso de precio a mano sospechoso.** Si escribes un precio que parece un cero de más o de menos, DealScout
  avisa en el chat y en la ficha del objeto (no lo cambia: el precio es el tuyo). Salta si es más de 2,5 veces
  el precio de mercado (o el tope de Ajustes, si es menor), menos de la mitad, menos de lo que te costó o menos de lo que paga
  un vendedor NPC tras la comisión. En tus datos había un objeto publicado a 20 veces su precio de mercado:
  no se vendió y perdió el depósito.

### Novedades v1.15.3 (DealScout se examina a sí mismo)

- Al publicar con el precio y la duración que calcula DealScout, apunta qué parte de las unidades espera vender
  en esa publicación. Cuando termina, la compara con lo que se vendió de verdad según las facturas del correo.
- `/dealscout informe` muestra la línea **Acierto al vender**: lo previsto frente a lo vendido, en total y por tramos
  (previsión baja, media y alta). Así se ve con tus propias ventas si DealScout es optimista o prudente.
- Solo cuentan las publicaciones ya terminadas y anteriores a la última vez que abriste el buzón (las ventas
  llegan por correo). Si el buzón tiene más cartas de las que muestra el juego, se espera a que lo vacíes.
  Los precios puestos a mano no cuentan.

### Novedades v1.15.2 (comprobado en tu propio juego)

- Comprobado con tus ventas reales: la probabilidad de venta que usa DealScout para cada precio cuadra con lo que se vendió de verdad (detalle en docs, sección 12).
- **Arreglado:** con el cliente nuevo (1.60.1, build 71309), al venderse algo estando en una mazmorra, banda o
  JcJ salía un error de Lua (`Ledger.lua:402 … secret string value`). En esas zonas el juego no deja a los addons
  leer el chat. Ahora DealScout lo detecta (`issecretvalue`) y no falla. Ahí no sale el aviso "¡Vendido!", pero la
  venta se apunta igual al recoger el correo.
- **Comprobado con tus datos del 05/12/2026:**
  - publicar varias unidades del mismo objeto: cada una a su precio por unidad (2 "Diseño: aguijones de mitril"
    → 2 subastas a 3g 98s);
  - duraciones medidas en tus subastas: 2,0 h, 8,0 h y 24,0 h;
  - depósito: la fórmula de DealScout da al cobre lo que cobró el juego en 10 publicaciones;
  - comisión: floor(5%) en las 80 facturas;
  - tiempo restante del escaneo: de 1 a 4, detectado solo;
  - entrega por correo: 0 s.
- Todo está en `docs/CASA_DE_SUBASTAS_FOREVER.md`, marcado como **[medido]**.

### Novedades v1.15.1 (comprobado con el código y los textos de Blizzard de Forever 1.60.1)
Se ha revisado DealScout contra el código y los textos de la propia interfaz de la casa de subastas del cliente
1.60.1 (71139). Cada regla, con su fuente, está en `docs/CASA_DE_SUBASTAS_FOREVER.md`.
- **Publicar objetos de varias unidades:** se manda el precio **por unidad**, como la ventana de Blizzard.
  - El juego crea una subasta de 1 unidad por cada una (multiventa).
  - Antes DealScout mandaba el precio del montón la primera vez, así que quedaba caro hasta aprenderlo.
  - Publica todas las unidades que el juego deja de golpe (`GetAvailablePostCount`), aunque estén en varios montones.
- **Confirmación del juego:** si el juego pide confirmar una publicación, el botón grande pasa a
  **CONFIRMAR PUBLICACIÓN**.
  - El motivo es el aviso del juego: la casa de subastas se actualiza en el **mantenimiento semanal** y lo que
    no se haya vendido para entonces vuelve antes y **pierde el depósito**. No tiene que ver con el precio.
  - El chat te enseña ese aviso con el depósito en juego y cuántas horas faltan. El juego da el tiempo hasta el
    reinicio semanal, que es cuando empieza el mantenimiento. DealScout lo contrasta con los propios avisos (el
    objeto vuelve "antes" del final de la subasta avisada; lo aceptado sin aviso termina antes) y, si no cuadra,
    no lo usa.
  - Hasta esa hora, la **duración automática lo tiene en cuenta**: lo que cruza la actualización solo vende hasta
    entonces y pierde el depósito, y lo que termina antes no se ve afectado. Si cambia la mejor duración o el
    precio, DealScout te lo dice y el siguiente clic lo publica así.
  - Si cambias la Duración a mano (una más corta arriesga menos), la pendiente se descarta y el siguiente clic la
    pide con la nueva.
  - Hasta que confirmas no se apunta nada. La ficha de cada objeto dice cuántas horas faltan.
  - El aviso de Blizzard no servía para lo publicado desde DealScout: ahora se cierra solo.
  - Justo antes de la actualización el juego no deja publicar: DealScout te lo dice así.
- **Rechazos y esperas:**
  - si el juego rechaza la publicación (sin oro para el depósito, objeto dañado…), te dice por qué y no se
    apunta;
  - si la multiventa se corta a medias, se apunta solo lo publicado;
  - no se publica ni se cancela mientras la casa está ocupada.
- **Precios al cobre solo si el juego los admite** (`SupportsCopperValues`). Si no, todo va en platas enteras,
  como hace Blizzard.
- **Suelos exactos:** nunca se vende ni un cobre por debajo de lo que te costó (+2%) ni de lo que paga el NPC.
  El suelo se redondea hacia arriba.
- **Comisión al cobre, medida en tus facturas reales:** es floor(5% de cada factura), redondeada hacia abajo; las
  62 ventas de tu archivo cuadran así.
  - En los objetos, DealScout la calcula exacta: al vender, en los chollos de equipo y en el patrimonio. Por
    ejemplo, un objeto que el NPC paga a 15c ya no se sube a 16c para no perder.
  - En los materiales sigue siendo prudente, porque una compra puede llevarse varias unidades en una factura.
  - El "+2%" sobre lo que te costó es ahora lo que te queda de verdad tras la comisión.
- **Chollos más finos:**
  - el beneficio descuenta el depósito que se pierde si la reventa tarda varios días;
  - la reventa se calcula con un precio limpio, como el que publicarías.
- **Mis subastas:**
  - usa el coste de cancelar que da el juego (`GetCancelCost`);
  - no propone cancelar lo que el juego no deja cancelar, lo que tiene una puja ni lo que caduca en menos de
    2h (el depósito se pierde igual).
- **Límite de Blizzard de 100 búsquedas por minuto:** DealScout se queda en 90.
- **Tiempo restante de las subastas:** los tramos de Forever son <30 min, 30 min–2 h, 2–12 h y más de 12 h (lo
  dicen los textos del cliente; antes DealScout suponía 2–8 h y 8–24 h).
  - Entre dos escaneos, de lo que estaba en el tramo 2–12 h solo cuenta como posible caducado la parte que llega
    a 0 en ese tiempo. Antes lo contaba todo y se quedaba corto con las ventas.
  - Se interpreta bien tanto si el juego lo da como 0-3 como si lo da como 1-4.
- El patrimonio cuenta el depósito que te devuelven con lo ya vendido.

### Novedades v1.14 (la casa de subastas de WoW Forever, al detalle)
Todo lo que sabemos de la casa de subastas de Forever y cómo lo usa DealScout está en
`docs/CASA_DE_SUBASTAS_FOREVER.md`.
- **Duraciones reales: 2h, 8h y 24h.** En Forever no hay 48h.
  - Antes DealScout usaba los nombres de retail, así que "24h" publicaba en realidad 8h.
  - Ahora lee las horas del juego y, la primera vez que usas cada duración, comprueba cuántas da el servidor.
- **Duración automática** para cada objeto: compara las tres contando cuánto se vende y el depósito, que se
  pierde si caduca. Lo que se vende bien va a 24h. Lo que tiene salida pero un depósito alto, a 2h u 8h.
  Puedes fijarla con el botón **Duración** de Vender o en Ajustes.
- **Precio en oro, plata y cobre** en Vender (casillas como las de Blizzard; Intro o "Fijar") y en
  Vigilancia. "Auto" vuelve al precio de DealScout.
- **Precios al cobre** en lo barato:
  - el precio óptimo ya no se redondea a 1 plata por debajo de 1 oro;
  - la rebaja frente al siguiente vendedor es proporcional (unos cobres en lo que vale cobres).
- **Depósito exacto del juego** en cada cálculo y en cada publicación ("Publicado ... (24h, depósito 3s)").
  El margen solo cuenta el depósito que se espera perder, porque al vender se devuelve.
- **Mis subastas:**
  - ya no marca como "superada" una subasta que se va a vender igual (hay poca competencia delante para lo
    que se vende en las horas que le quedan);
  - cuando compensa cancelar, te dice cuánto depósito pierdes.
- **Ventas medidas más finas:** usa los tramos de tiempo restante del propio cliente para no contar como venta
  lo que caduca (v1.15 corrige los tramos: 2–12 h y más de 12 h).
- `/dealscout informe` muestra duraciones, tramos, comisión y de dónde sale el depósito.

### Novedades v1.13 (mercado realista y ajustes fáciles)
- **Perfiles de un clic** en Ajustes: **Prudente**, **Normal** (recomendado) y **Arriesgado**. Cada opción tiene
  una explicación en lenguaje llano; lo menos usado está en **Más opciones**. Si cambias algo a mano el perfil
  pasa a "Personalizado" (pulsa un perfil para volver).
- **Todo se ajusta a tu oro:** como mucho un % de tu oro en un objeto (Normal: 1/4), beneficio mínimo automático
  (1,5% de tu oro, entre 5 plata y 10 oro) y lo mismo para los chollos de vendedor. Ya no salen compras que no
  puedes pagar.
- **Ventas por día de verdad:**
  - una subasta que desaparece puede ser una venta, una cancelación o que ha **caducado**; DealScout ya no cuenta
    como venta lo que iba a caducar (lee el tiempo restante de cada subasta);
  - solo mide entre escaneos separados de 10 min a 12 h;
  - descuenta re-publicaciones;
  - distingue "aún no se sabe" de "no se vende".
  - Las ventas medidas con la versión anterior se han **borrado** porque estaban infladas. Haz 2 o más escaneos
    completos separados 15-30 min en cada sesión para que se midan rápido.
- **Compras que se venden:** solo compra lo que se vende en los días que aceptas esperar, contando que compartes
  las ventas con otros vendedores. Sin ventas medidas compra muy poco y lo avisa.
- **Precio bajando:** usa el precio de los últimos días para revender y no compra si se ha hundido. Tampoco compra
  si el precio es caótico (un día 18 plata, otro 8 oro).
- **Sin muro:** si te quedarías con todo lo que hay a la venta, solo cuenta con el precio vendido de verdad.
- **Chollos de vendedor:** al menos un 10% de margen (antes valía un 2% que se iba en nada).
- **Arreglado:** el patrimonio podía guardarse como 0 al salir del juego.
- `/dealscout informe` muestra el perfil, tu presupuesto por objeto y cuántas ventas hay medidas.

### Novedades v1.12 (registro de compras y arreglo de precios en WoW Forever)
- **Arreglado (grave, solo Forever):** el precio de las subastas de OBJETOS con varias unidades (p. ej. Libranzas)
  se dividía otra vez entre la cantidad, así que "más barato" y el precio óptimo salían hasta 37 veces más bajos.
  Comprobado con datos reales: el escaneo completo da 1g 24s 84c por unidad y la búsqueda ya daba ese precio por
  unidad. DealScout lo vuelve a comprobar solo en cada búsqueda por si un parche lo cambia.
- **Compras de una en una en Forever:** esos "montones" son subastas sueltas de 1 unidad agrupadas; cada clic en
  COMPRAR compra 1 unidad y DealScout busca la siguiente (antes apuntaba 55 uds cuando se compraba 1).
  Si compras desde la ventana de Blizzard, DealScout aprende cómo lo hace y se adapta.
- **Publicar montones:** tras publicar, DealScout mira cómo lo ha guardado el servidor y te avisa si quedó caro.
- **Registro de compras (lotes):** cada compra con su precio por unidad, fecha y origen. Las **facturas del correo**
  confirman cantidad y precio exactos, y también apuntan lo que compras desde la ventana de Blizzard u otro addon.
  Las ventas gastan los lotes por orden de llegada: DealScout sabe tu **stock y lo que te costó**.
- **Vender con el coste en cuenta:** columna "Te costó", ganancia por unidad y aviso "a pérdida". Por defecto
  nunca propone vender por debajo de lo que pagaste (Ajustes > Vender para permitirlo).
- **Mercado hinchado:** si hoy todo está muy por encima de lo normal, no vende por debajo de lo que se paga de
  verdad y te dice por qué no sigue a esos anuncios.
- Resumen: columna "En stock"; Mayús+clic en un objeto excluye/incluye sus compras si el registro está mal.
- Arreglo automático de datos antiguos: ventas apuntadas dos veces y compras con el precio mal leído.
- Arreglado `/dealscout informe`, que fallaba con la fiabilidad guardada como texto.

### Novedades v1.11 (estadísticas anónimas, preparado para producción)
- **Opcional y desactivado por defecto**: `Ajustes > Privacidad` o `/dealscout datos on|off|ver|borrar`.
- Si lo activas, DealScout apunta eventos estructurados (errores, escaneos, cada intento de compra y el **resultado real**
  de lo comprado) con un identificador aleatorio de instalación. Sin nombres de personaje ni de objetos.
- El addon **no envía nada**: lo dejará en `SavedVariables` para la futura app DealScout Companion. Formato en
  `docs/TELEMETRIA.md`.
- `/dealscout datos ver` enseña exactamente lo guardado; `borrar` lo vacía y cambia el identificador.
- Si en el futuro cambia lo que se recoge, se vuelve a pedir permiso.
- Las compras guardan lo que prometía el chollo (tipo, fiabilidad, valor esperado) para medir aciertos.

### Novedades v1.10 (registro e informe de errores)
- **Registro interno**: DealScout apunta lo que hace (mensajes, fases del escaneo, cada clic de COMPRAR y la respuesta
  del servidor, errores de la casa de subastas y errores de Lua del propio addon). Guarda las últimas 600 líneas.
- **/dealscout informe** (o el botón **Informe de errores** en Ajustes): abre un texto listo para copiar (Ctrl+C) con la
  versión del juego, qué funciones de la casa de subastas tiene tu cliente, tus ajustes cambiados, el estado del
  escaneo y de la compra, los mejores chollos del último escaneo, tus resultados reales y el registro.
  `/dealscout informe borrar` vacía el registro.
- No incluye datos de tu cuenta. Sí salen el reino, la facción y, en Profesiones, el nombre de tus personajes (puedes borrarlos antes de enviarlo).
- Si a un módulo le falla un evento, los demás lo siguen recibiendo (antes un fallo podía cortar la cadena).
- Al abrir la casa de subastas, avisa una vez si tu cliente no tiene alguna función necesaria (útil en WoW Forever).

### Novedades v1.9.1 (más bonito)
- Degradados suaves en fondos, cabeceras, botones y pestañas; sombra difuminada alrededor de las
  ventanas; línea dorada que se desvanece arriba de cada ventana y de cada recuadro de datos;
  botones con relieve (dorados los principales, rojos los de peligro); resplandor dorado en la
  pestaña activa; bordes dobles finos (dorado fuera, negro dentro).
- El mismo estilo en la ventana de DealScout y en la casa de subastas (Style.lua).

### Novedades v1.9 (estilo de la casa de subastas)
- La ventana de la casa de subastas de Blizzard pasa a tener el estilo de DealScout: fondo oscuro,
  bordes y acentos dorados, botones, buscador, filtros y pestañas planos (también las pestañas de
  otros addons como Auctionator) y la pestaña activa marcada en dorado.
- Solo cambia el aspecto: comprar, vender y buscar siguen siendo de Blizzard.
- Si un parche cambia la ventana, lo que no encaje se queda con su aspecto original (sin errores).
- Desactivar: Ajustes o `/dealscout piel` (y `/reload` para volver al aspecto de Blizzard).

### Novedades v1.8.3 (compras)
- Comprar es más fiable: si el servidor aún está ocupado con la búsqueda anterior te pide volver a
  pulsar (antes la compra se perdía en silencio); si no contesta en unos segundos vuelve a dejarlo
  listo; los objetos sueltos solo se dan por comprados cuando el servidor lo confirma.
- Los errores de la casa de subastas (oro insuficiente, ya vendido...) se muestran.
- Botón "Ver en la subasta" para comprarlo con la ventana de Blizzard si alguna vez hiciera falta.
- `/dealscout diag` también muestra el estado de la compra y el último error.

### Novedades v1.8.2 (Invertir)
- "Comprar plan" funciona también sin escaneo completo: el escaneo rápido comprueba hasta 60
  candidatos con su búsqueda real y con eso prepara el plan de inversión.
- El botón "COMPRAR PLAN" siempre responde: si no puede comprar dice por qué (sin datos, subasta
  cerrada, escaneo en curso o estrategia sin compras).
- Al arrancar el plan explica qué hacer: pulsar COMPRAR (y CONFIRMAR) en cada objeto, porque
  Blizzard exige un clic por compra; el botón COMPRAR parpadea y pasa solo al siguiente.

### Novedades v1.8.1
- El escaneo completo ya no se queda en "Esperando los datos del servidor": mira cada segundo si
  los datos han llegado (algunos clientes no avisan) y, si no llegan, explica por qué.
- Aprovecha el escaneo completo que pida otro addon (p. ej. Auctionator al abrir la subasta), que
  gasta el mismo límite de 15 min por cuenta (se puede desactivar en Ajustes).
- El escaneo rápido ahora también guarda precios (precio más barato y cantidad) y estima ventas,
  así DealScout funciona aunque el escaneo completo no esté disponible. Si un objeto tiene datos de
  escaneos completos, esos mandan.
- El buscador de las listas ya no tapa la última columna.

### Novedades v1.8
- **Escaneo rápido sin límite**: recorre la lista de la casa de subastas página a página (como al
  buscar a mano), elige los candidatos más prometedores y comprueba cada uno con su búsqueda real
  (mismas comprobaciones anti-"triples"). Úsalo cuando quieras; el completo (1 cada 15 min, límite
  de Blizzard) sigue siendo el que actualiza el historial de precios y las ventas/día.
- **El escaneo ya no se queda pillado**: una subasta rara se salta; un fallo grave detiene el
  escaneo limpio y dice el motivo; un vigilante lo desatasca si no avanza; si cierras la subasta
  mientras lee, para sin guardar datos a medias; si otro addon pide otro escaneo, lo detecta.
- **Parar a mano**: Mayús+clic en el botón mientras escanea, o `/dealscout scan parar`.
- **Diagnóstico**: `/dealscout diag` (estado, fase, último error).

### Novedades v1.7
- **Progreso del escaneo**: barra con porcentaje, fase (esperando al servidor, leyendo subastas,
  buscando chollos, plan de inversión, guardando precios) y segundos; también en el botón.
- **Abre DealScout en cualquier sitio** (botón del minimapa o `/dealscout`): los chollos del último
  escaneo se guardan y se recuperan aunque cierres la casa de subastas o hagas `/reload`. Para
  escanear o comprar sí hay que estar en la casa de subastas.
- **Ficha del último escaneo** en Chollos: fecha, hace cuánto, subastas, objetos, chollos,
  beneficio posible y cuánto tardó. También en el tooltip del botón del minimapa.

### Novedades v1.6.1 (Fabricar)
- La pestaña **Fabricar ya no sale vacía**: muestra todas tus recetas aunque falte algún precio,
  primero las que tienen todos los precios (por beneficio) y después las demás, diciendo qué falta
  ("sin precio producto" / "falta material") y cómo conseguirlo (escaneo completo o abrir la tienda
  del vendedor de materiales). Arriba ves cuántas recetas tienes y cuántas tienen precio completo.
- Productos que no se venden en la subasta se valoran por lo que paga un vendedor NPC.
- Lectura de recetas más robusta: reintenta si el juego aún no las ha cargado, no se bloquea si una
  receta falla y prueba la vía clásica si la moderna no da resultados.
- `/dealscout recetas`: diagnóstico de tus recetas por personaje y profesión.

### Novedades v1.6
- **Chollos de vendedor (riesgo cero)**: subastas más baratas de lo que paga cualquier vendedor NPC.
  Compras y se lo vendes al NPC: no depende del mercado. Salen en Chollos como "tienda (NPC)".
  Los demás chollos muestran su "red de seguridad" (lo que pagaría el NPC si no se vende).
- **Vender**: nunca propone un precio por debajo de lo que paga el NPC, y si el NPC te da más que la
  subasta (tras comisión y depósito) te dice "véndelo al NPC" y "Publicar siguiente" se lo salta.
- **Patrimonio** (Resumen > Patrimonio o `/dealscout patrimonio`): oro de todos tus personajes, valor de
  lo que llevas en las bolsas y en subastas, ganancia de la sesión, variación de 7 días y gráfica de 30.
- **Recoger correo de subastas** con un botón en el buzón: oro de ventas, compras, caducadas y
  canceladas. Nunca toca correos de jugadores ni con contra reembolso, apunta antes las ventas en
  Ganancias y se para si las bolsas están llenas.
- **Listas**: clic en una cabecera para ordenar por esa columna (otro clic invierte) y buscador.
- **Botón en el minimapa** (arrástralo para moverlo; `/dealscout minimapa` para ocultarlo) y **aviso**
  (parpadeo + sonido) cuando el escaneo completo vuelve a estar disponible.

