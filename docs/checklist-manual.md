# Lista de comprobación manual

Qué probar a mano después de cada ronda de cambios, con la app instalada con `scripts/install.sh`.
Copia la lista, marca lo que pase y anota lo que falle en el commit o en la memoria del proyecto.

## Instalación

- [ ] `scripts/install.sh` con Taller abierta: avisa y no toca la app instalada.
- [ ] Con Taller cerrada: instala, dice dónde (`/Applications` o `~/Applications`) y la versión, y esa app arranca.
- [ ] Tras arrancarla, `~/Library/Application Support/Taller/claude-settings.json` apunta al `taller-hook` de la app instalada.
- [ ] Con el certificado (`scripts/crear-certificado.sh`), `install.sh` dice *Firmando con "Taller (firma local)"…* y `codesign -dr - /Applications/Taller.app` muestra `certificate leaf = H"…"`, no un `cdhash`.
- [ ] Tras instalar otra vez, macOS no vuelve a pedir el permiso de Spotify o Música (solo la primera vez con la firma nueva).

## Permisos desde fuera de la terminal

- [ ] Claude Code pide permiso para un `Bash` (p. ej. `git push --dry-run`): la fila enseña `Bash · git push…` con *Permitir* y *Denegar*.
- [ ] *Permitir* en la fila: el diálogo de Claude Code elige "Yes" (solo esta vez), la herramienta se ejecuta y los botones desaparecen.
- [ ] *Denegar*: el diálogo se cierra con "No" y Claude Code pide qué hacer en su lugar.
- [ ] Con Taller en segundo plano, el aviso del sistema trae *Permitir* y *Denegar* (en *Opciones* o al pasar el ratón) y responden sin traer la ventana delante.
- [ ] Contestar en la terminal quita los botones de la fila y retira el aviso del Centro de Notificaciones.
- [ ] Aprobar un plan (modo plan) o una pregunta de Claude Code no saca botones.
- [ ] Con dos herramientas a la vez (p. ej. un subagente), la fila enseña el texto de Claude Code y no un comando.

## Ficheros e imágenes en la terminal

- [ ] Arrastrar un fichero de Finder escribe su ruta; con espacios, entre comillas.
- [ ] ⌘C en Finder y ⌘V en la terminal pega la ruta, no solo el nombre.
- [ ] Captura al portapapeles (⌃⇧⌘4) y ⌘V: pega `/var/folders/…/Taller/imagenes/imagen-….png` y Claude Code lo adjunta como imagen.
- [ ] Arrastrar la miniatura de una captura o una imagen desde Safari hace lo mismo.
- [ ] ⌘V con texto normal sigue pegando el texto.

## Sesiones y estado

- [ ] ⌘N: salen los recientes y las subcarpetas de la carpeta de proyectos elegida en Ajustes (por defecto `~/Desarrollo`); ↵ abre la sesión; "Otra carpeta…" abre el Finder en esa carpeta.
- [ ] Ajustes › Carpeta de proyectos: "Elegir…" cambia la carpeta y el siguiente ⌘N ya lista sus subcarpetas, sin reiniciar; "Restablecer" vuelve a `~/Desarrollo`; con una carpeta que ya no existe, ⌘N solo muestra los recientes.
- [ ] Ajustes › Carpeta de proyectos con una ruta larga: la fila sigue en una línea, con la ruta recortada por el medio y completa en el tooltip.
- [ ] ⌘N con el buscador vacío: una carpeta que no es un repo muestra una flecha a la derecha; → la despliega (sus subcarpetas salen debajo, más adentro), otra → baja a la primera hija, ← la pliega y ← sobre una hija sube a su carpeta. El resaltado no salta al desplegar. Los repos no tienen flecha y → no hace nada sobre ellos.
- [ ] ⌘N con las carpetas de primer nivel también en recientes (abre antes una sesión en cada una): siguen saliendo bajo la carpeta de proyectos con su flecha y se despliegan; al desplegarlas, un repo que está en recientes también sale dentro. Un repo de primer nivel reciente sale solo en "Recientes". Al escribir, ninguna carpeta sale dos veces.
- [ ] ⌘N: clic en la flecha despliega y pliega sin abrir sesión; clic en el resto de la fila abre la sesión. Una carpeta sin subcarpetas pierde la flecha y dice "sin subcarpetas".
- [ ] ⌘N: ↵ sobre una carpeta de cualquier nivel (repo o no) abre la sesión ahí; ⌘↵ sobre un repo de un nivel interior con sesión abierta abre la hoja de worktree.
- [ ] ⌘N escribiendo: primero salen los recientes y el primer nivel como antes, y debajo, en "Más adentro", los repos de niveles interiores con su ruta relativa y su rama; se puede buscar por un trozo de la ruta (`ios tienda`). ← y → mueven el cursor del texto. Al borrar el texto vuelve el árbol tal como estaba.
- [ ] ⌘N con una carpeta de proyectos grande (por ejemplo la de usuario): escribir no bloquea la ventana y esc cierra al momento aunque la búsqueda no haya acabado.
- [ ] ⌘K: ← y → siguen moviendo el cursor del campo de búsqueda.
- [ ] Barra lateral, primera vez: debajo de las sesiones sale solo el título con la ruta de la carpeta de proyectos (`~/Desarrollo`), plegado. Un clic lo despliega y lista el primer nivel; plegarlo y reabrir Taller lo recuerda.
- [ ] Proyectos en la barra lateral: un clic en una carpeta que no es un repo la despliega y otro la pliega, sin abrir sesión; una carpeta sin subcarpetas pierde la flecha. Al cuarto o quinto nivel los nombres siguen leyéndose (la sangría deja de crecer) y los largos se recortan.
- [ ] Proyectos en la barra lateral: un clic sobre un repo sin sesión no hace nada; doble clic abre una sesión nueva ahí y la terminal recibe el teclado. El botón + (al pasar el ratón) y clic derecho › *Nueva sesión aquí* hacen lo mismo, también en una carpeta que no es un repo; un doble clic sobre el + abre una sola sesión.
- [ ] Proyectos en la barra lateral: un repo con sesión abierta lleva un punto; un clic va a esa sesión y doble clic abre otra (`Nombre · 2`). Al cerrar la sesión el punto desaparece. Clic derecho › *Mostrar en Finder* señala la carpeta.
- [ ] Proyectos en la barra lateral: los repos muestran la rama cuando cabe junto al nombre. Crear una carpeta fuera de Taller y volver a la app (o plegar y desplegar su carpeta) la hace aparecer.
- [ ] Proyectos en la barra lateral con muchas filas desplegadas: la lista se desplaza junto con las sesiones, que siguen arriba; el reproductor y el pie no se mueven ni se encogen.
- [ ] Ajustes › Carpeta de proyectos con la sección desplegada: al elegir otra carpeta cambian el título y el árbol al momento; con una carpeta que no existe dice "Sin carpetas".
- [ ] Con la sección de proyectos plegada o desplegada, ⌘1…⌘9, ⌘K, ⌘N y arrastrar filas de sesiones funcionan como antes.
- [ ] ⌘N sobre una carpeta que ya tiene sesión: abre otra y la barra lateral muestra `Nombre · 2`.
- [ ] ⌘1…⌘9 cambian de sesión; el número sale solo al pasar el ratón por la fila.
- [ ] Arrastrar una fila reordena la lista y los atajos.
- [ ] ⌘W con Claude Code trabajando pide confirmación; parada, cierra sin preguntar.
- [ ] Salir y reabrir Taller: cada sesión retoma su conversación.
- [ ] Una sesión cuya carpeta ya no existe lo explica en vez de abrir una terminal.

## Estado en vivo, avisos y Dock

- [ ] Cuando Claude Code pide permiso o termina, la sesión pasa a "Necesitan tu atención" con "· hace N min".
- [ ] Con Taller en segundo plano llega la notificación; un clic en ella abre esa sesión.
- [ ] ⌘⇧A salta a la siguiente sesión que espera y da la vuelta al final.
- [ ] El icono del Dock muestra cuántas sesiones esperan y se vacía al atenderlas.
- [ ] `/compact` en una sesión: la fila dice "Compactando" y, al acabar, vuelve a parada con el % de contexto ya bajado.
- [ ] Un error de la API (p. ej. sin red al enviar un prompt) lleva la sesión a "Necesitan tu atención" con el motivo.
- [ ] Clic derecho › *Renombrar…*: el nombre nuevo sale en la fila, la barra superior, ⌘K, la barra de menús y los avisos; la ayuda de la fila dice la carpeta.
- [ ] Renombrar una de dos sesiones de la misma carpeta: la otra pierde el `· 2`. Vaciar el nombre lo devuelve.
- [ ] El nombre se conserva al cerrar y reabrir Taller.

## Barra de menús

- [ ] El icono de terminal sale en la barra de menús; con una sesión esperando se rellena y muestra el número.
- [ ] El menú lista las sesiones (las que esperan primero) con su actividad; elegir una con Taller cerrada o detrás trae la ventana y va a esa sesión.
- [ ] *Nueva sesión…* abre el buscador de ⌘N; *Estadísticas…* trae Taller delante con las estadísticas; *Salir de Taller* sale como ⌘Q.
- [ ] Ajustes › *Mostrar icono en la barra de menús* lo quita y lo vuelve a poner al momento.

## Terminal

- [ ] ⌘F busca en el scrollback: ↵ y ⌘G más arriba, ⇧↵ y ⌘⇧G más abajo, esc cierra.
- [ ] Con el teclado en la shell de ⌘J, ⌘F busca en ella (la barra sale sobre la shell) y esc le devuelve el teclado; un clic en la otra terminal con la barra abierta pasa la búsqueda a esa y quita el resaltado de la anterior.
- [ ] ⌘+ ⌘− ⌘0 cambian el tamaño del texto en todas las terminales, también en una shell de ⌘J ya abierta.
- [ ] "Usar ⌥ como Meta" (Ajustes) se aplica sin reabrir, también en una shell de ⌘J ya abierta.
- [ ] Con más de 500 líneas de salida (`seq 1 3000` en la shell de ⌘J) se puede subir hasta la primera y ⌘F la encuentra.
- [ ] Ajustes › *Historial de la terminal* se aplica sin reabrir; al bajarlo a 1.000 se pierden las más antiguas.
- [ ] ⌘D divide la pantalla; ⌘[ ⌘] y ⌘⌥← ⌘⌥→ cambian de panel.
- [ ] ⌘J abre una shell debajo de Claude Code en la carpeta de la sesión.
- [ ] `echo $TERM_PROGRAM` en la shell de ⌘J imprime `Taller`, también si la app se lanzó desde Xcode o desde otra terminal (`ITERM_SESSION_ID`, `KITTY_WINDOW_ID`, `TMUX`… salen vacías).
- [ ] Un clic en cada terminal le da el teclado.
- [ ] Ocultar la shell con ⌘J no la cierra (al volver sigue su scrollback); `exit` sí la cierra.
- [ ] ⌘clic en una ruta relativa que cita Claude Code (`Taller/TallerApp.swift`): con ⌘ se subraya y sale la mano; el clic la abre en el editor por defecto. En una sesión de worktree, abre el fichero del worktree.
- [ ] ⌘clic en una ruta con línea (`Taller/TallerApp.swift:20` y `:20:5`): se abre en esa línea con VS Code, Cursor, Zed, Xcode o un IDE de JetBrains como editor por defecto de ese tipo (probar los que haya instalados; VS Code y Cursor pueden pedir confirmación la primera vez); con otro editor (TextEdit) se abre sin la línea.
- [ ] ⌘clic en una ruta con puntuación detrás (`…/TallerApp.swift:20.` al final de una frase) y en una de `git diff` (`b/Taller/TallerApp.swift`) abre el fichero.
- [ ] ⌘clic en una ruta que no existe (`Taller/NoExiste.swift:3`): no sale la mano (aunque se subraye) y el clic no hace nada (ni alerta).
- [ ] ⌘clic en un ejecutable (`scripts/` + un script con permiso de ejecución), en un `.command`, en un `.app` y en una carpeta: se señala en Finder, no se ejecuta ni se abre.
- [ ] ⌘clic en una URL `https://…` la abre en el navegador; en una con otro esquema (`ssh://host`) pide confirmación.
- [ ] En la shell de ⌘J: `ls Taller/*.swift` y `git status` dan rutas que se abren con ⌘clic; `grep -n` da `ruta:línea:` y abre en la línea. Tras `cd` a una subcarpeta, las rutas relativas a ella solo se abren si la shell anuncia su carpeta (OSC 7; zsh no lo hace por defecto en Taller); las relativas a la carpeta de la sesión siguen abriéndose.
- [ ] Con Claude Code en pantalla completa (`/tui fullscreen`, que captura el ratón): ⌘clic en una ruta la abre una sola vez (la abre Taller; Claude Code no la abre también en Finder) y no deja a Claude Code con una selección a medias.

## Prompts rápidos

- [ ] ⌘K con Claude Code abierto ofrece `/compact`, `/clear`, `/cost` y los prompts de Ajustes; elegir uno lo envía.
- [ ] Con Claude Code cerrado no se ofrecen.
- [ ] Con Claude trabajando, abrir ⌘K y bajar hasta un prompt propio; al acabar el turno aparecen `/compact`, `/clear`, `/cost` por delante, el resaltado sigue en el mismo prompt y ↵ envía ese.

## Worktrees

- [ ] Clic derecho › *Nueva sesión en un worktree…* con `feat/x`: crea `Repo-feat-x` y abre una sesión con los mismos argumentos.
- [ ] *Nueva sesión en un worktree…* con una rama que solo está en el remoto (`origin/feat/y`, sin rama local): el worktree tiene sus commits y la rama sigue a `origin/feat/y`.
- [ ] *Cerrar y eliminar worktree…* con cambios sin commitear: se niega y la sesión sigue abierta.
- [ ] Con solo ficheros nuevos sin `git add`: se niega igual, dice cuántos hay y la sesión sigue abierta.
- [ ] Sin cambios: cierra la sesión, quita la carpeta y la rama se conserva.

## Git

- [ ] Editar un fichero hace aparecer `●` junto a la rama.
- [ ] Un commit sin subir muestra `↑1`.

## Retomar conversaciones

- [ ] ⌘⇧R (o ⌘K › Retomar conversación, o clic derecho en una sesión) abre la lista de conversaciones de esa carpeta, la más reciente primero, con título, último prompt y fecha.
- [ ] Elegir una (↵ o doble clic) abre una sesión nueva `Repo · N` que retoma esa conversación.
- [ ] Una conversación ya abierta sale marcada "abierta" y el botón dice "Ir a la sesión": lleva a esa sesión sin abrir otra.
- [ ] Una carpeta sin conversaciones guardadas lo dice.
- [ ] Al cerrar y reabrir Taller, la sesión retomada sigue con su conversación.

## Panel de cambios

- [ ] ⌘⇧D (o clic en `+N −M · K ficheros`) abre el panel a la derecha; la terminal se estrecha y sigue teniendo el teclado.
- [ ] La lista muestra M / A / D / ? con sus `+/−`; un clic enseña el diff, con añadidas en verde y quitadas en rojo.
- [ ] Cuando Claude edita un fichero, el panel se actualiza solo (o con ↻).
- [ ] Al cambiar de sesión (⌘1…⌘9 o de panel en pantalla dividida) el panel pasa a la nueva.
- [ ] Doble clic (o clic derecho › Abrir) abre en su editor un fichero de texto o de código (`.swift`, `.md`, `.json`); clic derecho › Mostrar en Finder lo señala.
- [ ] Doble clic en un `setup.command`, un `.sh`, un `.app`, un `.html` o un `.txt` con permiso de ejecución (`chmod +x`) NO lo ejecuta ni lo abre: lo señala en Finder.
- [ ] Un enlace simbólico nuevo (`ln -s /etc/hosts enlace`) enseña "Enlace simbólico; su destino:" y la ruta, no el contenido del destino; doble clic lo señala en Finder.
- [ ] Un FIFO nuevo (`mkfifo tubo`), si aparece en la lista, dice que no es un fichero y el panel no se queda en "Leyendo diff…".
- [ ] Tras un "No se pudo leer el diff", elegir otro fichero quita el mensaje (se ve "Leyendo diff…" o el diff nuevo).
- [ ] Una carpeta que no es repo dice "La carpeta no es un repositorio git"; sin cambios, "Sin cambios respecto a HEAD".
- [ ] Un fichero binario dice "Fichero binario"; uno enorme se corta con aviso.

## Contexto y tokens

- [ ] La barra superior muestra el % de contexto: amarillo desde el 50 %, naranja desde el 70 %, rojo desde el 85 %.
- [ ] Desde el 70 % también sale en la fila de la barra lateral.
- [ ] La ayuda del % da el desglose de entrada, salida y caché.
- [ ] Desde el 70 % el chip de la barra superior abre un menú con *Compactar*; al elegirlo se escribe `/compact` en Claude Code.
- [ ] Desde el 85 % el menú añade *Guardar un handoff* (si existe la skill) y *Empezar conversación nueva*, que pide confirmación antes de enviar `/clear`.
- [ ] Con Claude Code cerrado el chip no es un menú.
- [ ] Mientras Claude trabaja o pide permiso, el menú dice "Disponible cuando Claude termine" y sus entradas están deshabilitadas.
- [ ] Con un permiso a la vista, ⌘K no ofrece prompts (el ↵ aprobaría el permiso).
- [ ] Abrir la confirmación de `/clear`, cambiar a otra sesión con ⌘2 y confirmar: el `/clear` va a la sesión del diálogo, no a la nueva.
- [ ] Una sesión con título automático (`ai-title`) lo muestra en la fila en vez del último prompt.

## Tema de la sesión y uso del día

- [ ] Al enviar un prompt, la fila muestra debajo del nombre ese prompt; cuando Claude Code pone título a la conversación, sale el título.
- [ ] La ayuda de la fila muestra el título y el último prompt completos.
- [ ] Tras `/clear` el tema desaparece hasta el siguiente prompt.
- [ ] El pie muestra `Hoy N` y su ayuda el desglose y los proyectos; sube al terminar cada respuesta.

## Estadísticas

- [ ] Clic en `Hoy N`, Ver › *Estadísticas* (⌘⇧U), ⌘K › *Estadísticas* y la barra de menús › *Estadísticas…* las muestran en la ventana principal, en lugar de las terminales (no abren otra ventana). La barra lateral sigue ahí.
- [ ] Vuelven a las sesiones: la ✕, Esc, ⌘⇧U otra vez, clic en `Hoy N` otra vez, elegir una sesión en la barra lateral, ⌘1…⌘9 o ⌘N. Al volver, Claude Code sigue igual (no se ha redimensionado ni perdido texto) y tiene el teclado.
- [ ] Con las estadísticas delante, escribir no llega a ninguna terminal y un clic en la zona no da foco a un panel de debajo.
- [ ] La primera vez sale "Leyendo los transcripts de Claude Code…" y la interfaz de Taller sigue respondiendo mientras tanto; luego aparecen las cifras.
- [ ] Tras eso existe `~/Library/Application Support/Taller/usage-stats-cache.plist` (permisos `-rw-------`). Salir, reabrir Taller y abrir Estadísticas: las cifras salen al momento y cuadran con las de antes más lo nuevo.
- [ ] Borrar esa caché con Taller cerrada: al reabrir, Estadísticas vuelve a leerlo todo y enseña las mismas cifras.
- [ ] Hoy / 7 días / 30 días / Año cambian las seis cifras, las barras (24 por hora, 7 o 30 por día, 12 por mes) y las tarjetas de proyecto, modelo y herramientas; el heatmap anual y "Cuándo trabajas" no cambian.
- [ ] `Tokens nuevos` de Hoy coincide con `Hoy N` de la barra lateral; el % frente al periodo anterior sale verde si sube y rojo si baja.
- [ ] Pasar el ratón por un día del heatmap, una celda de "Cuándo trabajas" o una barra enseña el día o la hora y los tokens o prompts.
- [ ] El heatmap acaba en la semana actual, con los días que aún no han llegado vacíos; las rachas y el día récord cuadran con lo que se ve.
- [ ] Con Claude Code trabajando en una sesión, el bloque de 5 h muestra desde cuándo y cuánto falta; las cifras se actualizan solas cada minuto (o con el botón de actualizar).
- [ ] Doble clic (o clic derecho › *Retomar en una sesión*) en una fila de "Conversaciones más grandes" la abre en una sesión de Taller y vuelve a las sesiones; si ya estaba abierta, va a esa sesión.
- [ ] Con apariencia Clara se lee bien (heatmaps, barras y colores del contexto).
- [ ] Nada en `~/.claude` cambia al abrir las estadísticas (fecha de modificación de los transcripts) y no hay tráfico de red.

## Música (Spotify y Apple Music)

- [ ] Con Spotify y Música cerrados no hay tarjeta en la barra lateral.
- [ ] Con la app abierta y sin permiso sale la invitación; "Conectar con Spotify" o "Conectar con Apple Music" muestra el aviso de Automatización de macOS.
- [ ] La ✕ de la invitación la quita y no vuelve al reabrir Taller ni la app de música.
- [ ] Ajustes › Música: «Ninguno» quita la tarjeta al momento; cada servicio muestra su estado y permite conectar.
- [ ] Apple Music: canción, portada (si la pista la tiene), progreso y botones funcionan.
- [ ] Con los dos conectados, la tarjeta muestra el que suena; si suenan ambos, el último que empezó.
- [ ] La tarjeta muestra la canción y la portada; los botones reproducen, pausan y cambian de canción.
- [ ] Un clic en la tarjeta no quita el foco a la terminal.
- [ ] Cerrar Spotify o Música no los vuelve a abrir.

## Ajustes y apariencia

- [ ] Apariencia oscura, clara y del sistema cambian al momento.
- [ ] Clic derecho › *Argumentos de Claude Code…* (p. ej. `--model opus`) se aplica la próxima vez que se abre Claude Code.
- [ ] Ajustes › Mostrar en Finder abre la carpeta de `taller.log`.

## Actualizaciones

- [ ] Ajustes muestra la versión instalada (`Versión 1.8 (8)`).
- [ ] *Taller › Buscar actualizaciones…* responde: o "estás al día" o el aviso con las novedades, en español.
- [ ] El aviso no ofrece instalar automáticamente las siguientes versiones.
- [ ] Ajustes › *Buscar actualizaciones automáticamente* se conserva al reabrir.
- [ ] Con sesiones activas, *Instalar y volver a abrir* pasa por el aviso de salida; si se cancela, Taller sigue abierta.
- [ ] Tras actualizar, Taller se reabre sola en la versión nueva y las sesiones se retoman.
- [ ] Sin red, *Buscar actualizaciones…* muestra un error y la app sigue funcionando.
