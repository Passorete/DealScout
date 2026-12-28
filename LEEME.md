# DealScout — chollos en la Casa de Subastas (WoW Forever y Retail)

*English: [README.md](README.md)*

Lee **todo el mercado de una sola pasada** (el escaneo completo de Blizzard), calcula el valor real de
cada objeto y te saca la lista de chollos ordenada por beneficio. Compra, venta y cancelación en un clic.

## Instalación
Copia la carpeta `DealScout` en `World of Warcraft/_retail_/Interface/AddOns/` y reinicia el juego.
Si sale como "desactualizado", marca **"Cargar addons desactualizados"** en la lista de addons.

## Versiones del juego (comprobado el 22/12/2026)

| Juego | Versión | Archivo | Interfaz |
|---|---|---|---|
| WoW Forever | 1.60.1.71139 | `DealScout_Forever.toc` / `DealScout_Camelot.toc` | 16001 |
| WoW Retail (Midnight) | 12.1.7 | `DealScout.toc` | 120107 |

El juego elige solo el archivo correcto. Classic Era (1.15.9), Mists of Pandaria Classic (5.5.4) y
TBC Anniversary usan el sistema antiguo de casa de subastas y **no son compatibles** con DealScout.
Para ver la interfaz de tu cliente: `/dump select(4, GetBuildInfo())`.

## Antes se llamaba Choyos
Hasta la versión 1.18 se llamaba **Choyos**. Desde su primera versión pública (1.0) se llama **DealScout** y los comandos están en inglés (los antiguos en español siguen valiendo).
Para no perder tus precios e historial:
1. Sal del juego y borra la carpeta antigua `Interface/AddOns/Choyos`.
2. En `WTF/Account/<CUENTA>/SavedVariables/`, copia `Choyos.lua` y llama a la copia `DealScout.lua`.
3. Instala `DealScout` y entra: recupera los datos solo.

## Idioma
DealScout sale en español si tu juego está en español (esES o esMX) y en inglés en cualquier otro idioma.

## WoW Forever
El mismo addon funciona en Forever y en retail. Adaptaciones para Forever:
- **Cada facción tiene su casa de subastas** y **la neutral** (Gadgetzan, Bahía del Botín, Vista Eterna)
  es otra distinta con **15% de comisión**: DealScout guarda precios separados para cada una y calcula
  beneficios con la comisión correcta. Se detecta por la zona; si falla: `/dealscout neutral on|off|auto`.
- **Sufijos aleatorios** ("del oso", "del águila"...): cada variante se valora por su nivel y sus estadísticas (ver
  "Filtro de chollos").
- **Profesiones clásicas (1-300)**: si el cliente no tiene la API moderna de recetas, DealScout lee la
  ventana de oficio clásica (también **Fundición**: abre "Fundición" desde Minería una vez).
- El límite de 1 escaneo completo cada 15 min es por cuenta.
- Encantamiento (ventana antigua de "Encantar") no se lee: sus resultados casi nunca son objetos.

## Lógica anti-"triples"
Para no recomendarte compras que luego te hacen perder oro:
- **Muro de precios**: la reventa se calcula por debajo del anuncio más barato que QUEDA después de
  comprar, no al valor de mercado. Si justo encima hay un muro, no es chollo.
- **Niveles enteros**: si hay 500 uds baratas y solo se venden 70, no compra 70 (las otras 430 serían
  tu competencia al mismo precio). Elige la opción de compra con más beneficio que cumpla el margen.
- **Precio REAL de venta**: se mide con lo que desaparece entre escaneos, no con lo que se pide.
  Anuncios caros que nunca se venden ya no inflan el valor de mercado.
- **Mercado hundido hoy**: si muchos vendedores han bajado precios, se compara con el nivel de hoy.
- **Margen real mínimo 20%** (tras comisión y muro), **3 días de historial** mínimo, nada de chollos
  sin historial, ni en mercados casi vacíos, ni con el precio en caída libre.
- **Aprende de ti**: los objetos con los que perdiste oro o que no vendes en 10 días no se te recomiendan.
- **Aprende de sí mismo**: mide el acierto de sus chollos pasados (Resumen > Ganancias) y exige más
  descuento a los tipos de chollo que fallan.
- **Compra protegida**: si al confirmar el total sube más de un 2%, cancela y vuelve a buscar.
- **Mis subastas**: un "regalo" bajo el suelo ya no cuenta como "superada" (no pierdes el depósito).
- En retail, el equipo se separa por nivel de objeto (no te compra la versión de nivel bajo).

## Filtro de chollos: el equipo, por nivel y estadísticas
El historial de una pieza junta los precios de todas sus variantes, así que la que nadie quiere siempre parecía barata.
Ahora, en Forever, cada arma y cada armadura (y cada variante con sufijo) se compara con lo que hay a la venta:
- **Piezas parecidas**: mismo hueco y tipo, hasta 8 niveles de diferencia y estadísticas que sirven a los mismos jugadores
  (cuerpo a cuerpo, cazadores, lanzadores de hechizos o tanques).
- **Si hay otra igual o mejor más barata, no es un chollo**: nadie compraría la tuya.
- **Estadísticas que casi nadie quiere** (fuerza con espíritu, por ejemplo): fuera.
- El **beneficio** cuenta con la probabilidad de que no se venda y con los depósitos que se pierden mientras tanto.
- Al comprar una variante solo se compra esa, nunca otra del mismo objeto.
- Si el juego no enseña las estadísticas de una pieza verde, no se recomienda.
- El **escaneo rápido** no ve estadísticas: compara las piezas con sufijo con las del último escaneo completo, así que haz
  uno al entrar.

En **Ajustes > Filtro de chollos** se cambian el nivel mínimo (15), la calidad mínima (verde) y si se quitan los objetos sin
salida: grises, de misión, llaves y consumibles de nivel bajo sin ventas medidas. Lo mismo vale para Invertir y para los
materiales de fabricar. En Chollos, el botón **Quitados por el filtro** enseña qué se ha quitado y por qué.

Las piezas azules y moradas de estadísticas fijas siguen con su propio historial. Las verdes también, pero sin pasar del precio
de la igual o mejor más barata.

Antes de buscar chollos, el escaneo completo carga los datos de los objetos que el juego aún no tiene. La primera vez puede
tardar hasta 20 segundos más.

## Interfaz
Azul noche con un acento celeste y todas las páginas en el menú de la izquierda, a un clic:
**Comprar** (Mercado, Chollos, Vigilancia, Invertir) · **Vender** (Mis bolsas, Mis subastas, Fabricar) ·
**Resumen** (Ganancias, Patrimonio, Historial) · **Ajustes**, abajo.
El menú cuenta los chollos y las subastas en las que te han rebajado, y se puede plegar para dejar solo los iconos.
Arriba siempre ves tu oro y en qué casa de subastas estás. El tamaño se cambia en Ajustes > Aspecto.

## Mercado: buscar sin ir a la casa de subastas
Busca por nombre (sin importar acentos ni mayúsculas) o por categorías en el último análisis, estés donde estés. De cada
objeto ves el más barato, las unidades, el valor de mercado, las ventas al día, cuándo se vio y quién lo vio. Clic: su
historial de 30 días. Arriba a la derecha eliges **Todo**, **Mis escaneos** o **Compartido**.
- Al entrar al juego se pide el último escaneo a otros jugadores: hace falta que haya alguno conectado que lo tenga (de
  las últimas 23 h). Tarda unos minutos en llegar entero; lo que más oro mueve llega primero.
- Al abrir la casa de subastas se hace un escaneo completo solo, si han pasado los 15 min (se quita en Ajustes).
- Salen todas las subastas del escaneo, también las que solo admiten puja (pone "puja") y las tuyas. Esas dos no cuentan
  para el valor de mercado, los chollos ni las ventas al día, y no se comparten.
- Al terminar un escaneo completo se revisan también "Mis subastas" y avisa si te han rebajado en alguna.
- También: `/dealscout market nombre`.

## Invertir: lo mejor que puedes comprar con tu oro
Pon tu presupuesto (por defecto, todo tu oro) y elige estrategia:
- **Seguras**: solo objetos estables (poca volatilidad), con mucha salida diaria y sin tendencia bajista.
- **Equilibrada**: buen descuento en objetos con precio fiable.
- **Máximo beneficio**: los mayores descuentos, aunque sean más arriesgados o lentos.
- **Rápidas**: lo que se revende en un día (el oro vuelve enseguida).
- **Fabricar**: materiales baratos para tus recetas.
DealScout reparte el oro entre los mejores lotes (rentabilidad ajustada por riesgo), sin comprar más de lo
que el mercado absorbe y sin meter más de un 20-40% en un solo objeto. Muestra inversión, beneficio
esperado, rentabilidad, días de venta y riesgo. Clic en una fila para quitarla (el oro se reparte de
nuevo) y **COMPRAR PLAN** para ir comprando uno tras otro (un clic por compra).

## Análisis de datos
- **Valor de mercado**: media ponderada de 14 días (los recientes pesan más) que descarta días anómalos.
- **Ventas/día estimadas**: comparando escaneos consecutivos (unidades que desaparecen de cada precio,
  descontando las re-publicaciones). Mejora cuantos más escaneos hagas.
- **Tendencia** (últimos 3 días frente a hace 1-2 semanas), **volatilidad** y **fiabilidad** (alta/media/baja).
- **Beneficio realista** en Chollos: solo cuenta lo que el mercado absorbe en N días (Ajustes) y la compra
  se limita a esa cantidad: no más "comprar 800 de algo que se vende a 20 al día".
- **Precio de venta ÓPTIMO** (no el más bajo): para cada precio posible estima cuántas unidades venderías
  (demanda x días de margen, menos la competencia que va por delante en la cola) y la probabilidad de que
  el comprador lo acepte; elige el que maximiza el beneficio esperado. Ignora "regalos" sueltos baratos,
  se pone justo debajo del muro de precios y avisa si el mercado está saturado o la venta es lenta.
  Compara con tu variante EXACTA del objeto (nivel/sufijo).

## Ficha de análisis y búsqueda (clic derecho)
- **Clic derecho** en cualquier objeto de las listas de DealScout: abre la ficha (precio, ventas/día, tendencia,
  gráfica de 30 días, recetas relacionadas, competencia actual y precio óptimo) y **lo busca en la casa
  de subastas**. Mayús+clic derecho = la acción antigua (descartar / ignorar / quitar).
- **Clic derecho en tus bolsas** con la casa de subastas abierta: además de lo normal de Blizzard
  (ponerlo en "Vender"), se abre la ficha con el precio óptimo.
- **Alt+clic** en cualquier enlace de objeto (bolsas, chat...): ficha + búsqueda.

## Uso rápido
1. Abre la casa de subastas: DealScout se abre al lado (o botón **DealScout** arriba, o `/dealscout`).
2. **Escanear TODO el mercado**: lee las ~100.000+ subastas del reino de golpe (Blizzard deja 1 cada 15 min).
3. Pestaña **Chollos**: clic en uno → busca las subastas reales → **COMPRAR** (las materias piden un
   segundo clic de **CONFIRMAR** con el precio final del servidor; si el precio sube, cancela solo).
4. Pestaña **Vender**: *Leer bolsas* → *Analizar precios* → **PUBLICAR SIGUIENTE** (un clic por publicación).
   Rebaja 1 plata al más barato, pero nunca baja del suelo (80% del mercado ni de lo que te costó + comisión).
5. Pestaña **Mis subastas**: *Revisar* marca las que te han rebajado → **CANCELAR SIGUIENTE SUPERADA**.
6. Pestaña **Ganancias**: lo gastado, lo ingresado (leído de las facturas del buzón) y el beneficio por objeto.

## Profesiones: comprar materia prima y fabricar (ej. mineral → barra)
Pestaña **Profesiones**: tus profesiones con su nivel (y el de cada expansión) de todos tus personajes
del reino, y **todas tus recetas ordenadas por beneficio**: coste de materiales (subasta o tienda, lo
más barato) frente a lo que vale el producto tras la comisión. Muestra el color de dificultad
(naranja/amarilla = sube nivel) y, con "Todas", recetas que aún no has aprendido y lo que darían.
- Blizzard solo da las recetas con la ventana abierta: **abre cada profesión una vez** con cada personaje.
- Los precios de tienda (frascos, hilos...) se apuntan solos al abrir cualquier vendedor.
- En cada escaneo completo, si un material está por debajo de lo que te deja fabricar con él
  (con un 15% de margen, ajustable), sale en **Chollos** con origen **fabricar**.
- **Comprar materiales** (para N veces): manda a Chollos lo que te falta, sin pagar nunca más del
  punto en el que dejas de ganar. **Fabricar / Fabricar máx.** con la ventana de la profesión abierta.

## Historial / base de datos
Cada escaneo guarda un resumen (subastas, chollos, beneficio potencial, los 40 mejores chollos) y una
foto de tus 40 recetas más rentables; además, 30 días de precios por objeto. Pestaña **Historial**:
clic en un escaneo antiguo para recuperar sus chollos (se vuelve a comprobar el precio al comprar).
- Todo está en `WTF/Account/<CUENTA>/SavedVariables/DealScout.lua` (se escribe al salir o con `/reload`).
- **Exportar JSON** / **JSON + precios**: ventana para copiar con Ctrl+C.
- Fuera del juego: `python tools/dealscout_export.py ruta/a/DealScout.lua --json dealscout.json --sqlite dealscout.db`
  crea un JSON completo y una base SQLite con tablas `prices`, `scans`, `scan_deals`, `craft_snapshots`,
  `buys`, `sales`, `recipes` y `professions` para analizar en Excel, Python, etc.

## Comprar "lo que sea"
Pestaña **Vigilancia**: mayús+clic sobre cualquier objeto (o arrástralo), pon tu precio máximo y
*Añadir*. Saldrá en Chollos cada vez que aparezca por debajo, en el escaneo completo o en
*Escanear lista de vigilancia* (rápido, sin esperar 15 min). Sin precio = usa el % de Ajustes.

## Cómo decide qué es un chollo
- Valor de mercado = media ponderada del 15–30% más barato del volumen de cada escaneo, sin valores
  atípicos, promediada 14 días (los recientes pesan más).
- Chollo = precio ≤ 65% del valor de mercado **y** beneficio tras el 5% de comisión ≥ 5 oro (ajustable).
- El primer día, sin historial, compara contra la mediana del propio escaneo (mínimo 5 anuncios).
- Tus propias subastas se ignoran. El tooltip de cualquier objeto muestra su valor de mercado.

## Comandos
`/dealscout` (o `/ds`) abre la ventana. `/dealscout help` muestra todos los comandos:

| Comando | Qué hace |
|---|---|
| `scan [force]` / `scan stop` | escaneo completo (`force` ignora el contador de 15 min) / desatascarlo |
| `watch [enlace] 12g` | añadir a la lista de vigilancia |
| `value [enlace]` | valor de mercado de un objeto |
| `wealth` | tu patrimonio y su evolución |
| `recipes` | diagnóstico de recetas |
| `traps [on\|off\|buy on\|off\|forget]` | bajadas trampa y tramposos conocidos |
| `share [on\|off\|realm on\|off\|guild on\|off\|request\|block\|unblock Nombre]` | escaneos compartidos (`request`: pedir datos ya) |
| `stats [on\|off\|show\|clear]` | estadísticas anónimas (desactivadas de fábrica) |
| `report [clear]` | informe de diagnóstico para copiar |
| `neutral on\|off\|auto`, `skin`, `minimap`, `center`, `diag` | casa neutral, estilo, botón del minimapa, centrar la ventana, estado del escaneo |

Los nombres en español de antes (`escanear`, `vigilar`, `valor`, `patrimonio`, `trampas`, `compartir`, `informe`...) siguen funcionando.

## Escaneos compartidos con otros jugadores
Tras tu escaneo completo, DealScout manda a los demás jugadores con DealScout lo que ha sacado de cada objeto:
precio normal, precio más barato, unidades a la venta, número de anuncios, ventas medidas por día y precio real de
venta (si los ha medido) y si hay una bajada trampa. Por un canal oculto para todo el reino (`DealScoutSync`) y por la
hermandad (solo si alguien de la hermandad no recibe el canal). Al entrar al juego con datos viejos, los pide:
contestan como mucho 2 jugadores, por susurro de addon, con su último escaneo y su historial de 14 días.

- **Lo tuyo manda siempre.** Lo recibido se guarda aparte y solo cuenta donde tú no tienes datos.
- **Regla de los 2,5x:** lo que pase de 2,5 veces tu precio normal (o baje de tu precio normal entre 2,5) se descarta.
- Un solo jugador pesa poco y no cuenta como día de datos. Las ventas medidas por otros solo cuentan si coinciden al
  menos 2, y se toma la más baja. No suben la fiabilidad.
- Solo escaneos de las últimas 24 h, de tu reino y de tu casa de subastas. Quien manda precios absurdos queda ignorado
  7 días; `/dealscout share block Nombre` lo ignora a mano.
- El tooltip y la ficha del objeto dicen qué viene de otros jugadores. Estado: `/dealscout share`.

## Límites (reglas de Blizzard)
Toda compra, publicación o cancelación necesita **un clic tuyo por operación**: la API lo exige y
automatizarlo sería un bot (baneable). En Forever el historial guardado de una pieza de equipo junta todas sus variantes;
los chollos y la venta las valoran por separado. Puedes excluir el equipo en Ajustes.
En recetas con calidades (rango 1-3) se valora el producto base; la multifabricación y la
inventiva no se cuentan (el beneficio real suele ser algo mayor). Mira cuánto producto se vende
antes de comprar materiales en masa: el beneficio supone que vendes todo a precio de mercado.

## Licencia
Copyright (C) 2026 Passorete. DealScout es software libre con licencia **GNU GPL versión 3 o posterior**:
puedes usarlo, modificarlo y repartirlo, pero lo que publiques basado en él tiene que ser también GPL y con
el código a la vista. Se distribuye sin ninguna garantía. Texto completo en [LICENSE](LICENSE).
