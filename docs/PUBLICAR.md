# Cómo publicar DealScout en GitHub y CurseForge

## Una sola vez

1. **Repositorio:** créalo en GitHub con el nombre `DealScout`, sin README, y sube todo el contenido de esta
   carpeta con git o GitHub Desktop (si lo arrastras en la web, la carpeta oculta `.github` se suele quedar fuera).
2. **Licencia:** GPL-3, ya incluida en el archivo `LICENSE`. Al crear el proyecto en CurseForge elige "GNU General Public License version 3 (GPLv3)".
3. **Proyecto en CurseForge:** en la consola de autores de CurseForge (https://authors.curseforge.com) crea un proyecto de World of Warcraft llamado
   DealScout. Copia los textos de `docs/curseforge-description.md`. Apunta el **Project ID** que sale en la
   ficha del proyecto.
4. **ID en los .toc:** añade `## X-Curse-Project-ID: <número>` debajo de `## Author` en los 3 archivos
   `DealScout.toc`, `DealScout_Forever.toc` y `DealScout_Camelot.toc`.
5. **Token de CurseForge:** en https://www.curseforge.com/account/api-tokens crea un token. En el
   repositorio de GitHub, ve a Settings > Secrets and variables > Actions > New repository secret, nombre
   `CF_API_KEY`, y pega el token.

## Cada versión

1. Sube la versión en los 3 .toc y añade su entrada al principio de `CHANGELOG.md`.
2. Haz commit y push.
3. Publica. **Desde la web (sin git):** en la pestaña Actions del repositorio elige "Release" a la izquierda,
   pulsa "Run workflow", deja la rama `main` y pulsa el botón verde. La acción crea la etiqueta `v<versión>`
   con la versión de los .toc. Si esa etiqueta ya existe, se para sin subir nada.

   **Con git**, crea una etiqueta anotada y súbela:

   ```
   git tag -a v1.0.0 -m "DealScout 1.0.0"
   git push origin v1.0.0
   ```

4. La acción "Release" empaqueta el addon (sin `docs/` ni `tools/`), lo sube a CurseForge para Retail y
   Forever y crea la release en GitHub. Mira el resultado en la pestaña Actions del repositorio.

## Notas

- `DealScout_Camelot.toc` tiene que quedarse: el empaquetador reconoce `_Camelot` como WoW Forever, pero no `_Forever`.
- La primera versión que se publique conviene probarla antes en el juego, en Forever y en retail.
- Las capturas para CurseForge, mejor hechas en el juego y con el cliente en inglés.
