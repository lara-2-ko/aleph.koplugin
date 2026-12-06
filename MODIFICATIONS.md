## 1.4.0

Aleph modification, 2026-12-06 (primera versión estable desde la 1.3.0):

- Solo con el «Registro de problemas» (Ajustes → Acerca de → Registro de problemas): el vigilante de repintados (`aleph_redraw_watch.lua`: `Watch.wanted`, `Watch.install`, `Watch.uninstall`, `Watch.sync`) y el cronómetro de cada cambio de página (`aleph_turn_timing.lua`: `Timing.wanted`; `Board:onPageUpdate`; `View.paintTo` en `aleph_reader_paint.lua`) funcionan únicamente con ese interruptor encendido. Apagado, no se instala ningún envoltorio de `UIManager`, no se mide nada al pasar de página y el pintado de la página va por el camino normal sin relojes. Al encender o apagar el interruptor el vigilante se pone o se quita al momento (`Watch.sync`, desde la acción `debug-log` de `aleph_settings_page.lua`); no hace falta reiniciar. Prueba nueva: test259; test101, test109 y test199 adaptadas.
- «Poner de nuevo las estadísticas» (Herramientas → Aleph sync) ya no aparece en el menú mientras la herramienta esté apagada (`StatsSync.RESTORE_ENABLED = false`, `main.lua`).
- La versión pasa a 1.4.0 (`_meta.lua`, cabeceras de las traducciones). Notas de la versión, wiki, capturas y enlace de Buy Me a Coffee en el repositorio.

## 1.3.971

Aleph modification, 2026-12-06 (auditoría de Codex de la 970):

- Actualizar un libro con dos autores o más fallaba aunque dispositivo y catálogo coincidieran (si no había un identificador de Calibre igual): los puntos que piden la descarga pasaban a la comprobación estricta solo el PRIMER autor. Ahora todos pasan la lista completa de autores (`CW.creators`, `aleph_cweb.lua`): la biblioteca (descarga y actualización), la página de Calibre-Web (descarga y actualización) y «Reparar libros»; también la comprobación de «ya hay un archivo con ese nombre» de las descargas nuevas. La comprobación estricta no se afloja: un catálogo que nombra solo al traductor sigue sin poder sobrescribir, y un identificador de Calibre igual sigue permitiéndolo. Pruebas: test258 (la descarga real con dos autores), test255, test161 y test194 adaptadas.

## 1.3.970

Aleph modification, 2026-12-06 (segunda auditoría de Codex, de la 969):

- Sustituir un libro (`aleph_bookcheck.lua`: `Check.sameAuthorStrict`, `sameBookStrict`; `aleph_cweb.lua`: `CW.mayReplace`, `CW.match`; `aleph_cweb_library.lua`: `CL.download`): hallar el libro y permitir sobrescribirlo ya son cosas distintas. `sameAuthor` (un nombre de la lista corta está en la larga) sigue sirviendo para encontrar y marcar «En este dispositivo»; para sobrescribir hace falta el mismo identificador de Calibre, o las MISMAS personas (cada lista dentro de la otra). Un catálogo que solo nombra al traductor («Pat Translator») ya no autoriza reemplazar el libro del dispositivo («Pat Translator, Alice Writer»), aunque el título coincida y el catálogo sea más nuevo. En ese caso el libro se ve como del dispositivo, no se ofrece «Actualizar» y, si se intenta, se rechaza como «diferente». La comprobación de «Actualizar» comparaba solo el primer autor de cada lado; ahora compara todos. Vale para la actualización individual, Actualizar todo y la comprobación final del proceso. Sin autor en ningún lado sigue valiendo el título.
- Metas (`aleph_goal_sync.lua`): (a) una hora futura guardada aquí por un reloj mal puesto ahora SE CORRIGE de verdad: la corrección se guarda al terminar la sincronización mientras la hora siga siendo la que había al empezar (una meta cambiada mientras tanto conserva la suya); antes solo se guardaba si no había hora; (b) con las dos horas ya corregidas, el ganador se elige UNA vez y de él salen lo que se envía, lo que se toma y la corrección: antes podía tomarse la meta del archivo mientras se enviaba la local.
- Pruebas: test255 (nombres de traductor), test257 y test154 (la meta, con el manejador de `Goals.run` real: hora futura contra remota más vieja, casi igual y algo futura; edición hecha durante la sincronización); test219 adaptada.

## 1.3.969

Aleph modification, 2026-12-06 (auditoría de Codex de la 968, «release-review»):

- R1, libro equivocado (`aleph_bookcheck.lua`: `Check.sameAuthor`): un solo nombre en común ya no basta. Los nombres de la lista más corta tienen que estar todos en la más larga: «Hiro Arikawa» está en «Philip Gabriel, Hiro Arikawa» (el traductor aparece también), pero «Alice Writer, Pat Translator» y «Bob Novelist, Pat Translator» (mismo título, el traductor en común) no son el mismo libro. Vale para marcar «En este dispositivo», para la descarga, para las actualizaciones (individual y Actualizar todo, y la comprobación final del proceso), para reparar y para duplicados. Dos listas de coautores en que cada una tiene un nombre que la otra no tiene («A, B» y «A, C») tampoco se dan por iguales: un libro sin emparejar se descarga aparte; uno mal emparejado puede sustituir otro.
- R2, estadísticas (`aleph_stats_sync.lua`): «Poner de nuevo las estadísticas» (`StatsSync.restore`) queda APAGADA (`StatsSync.RESTORE_ENABLED = false`): sustituía `statistics.sqlite3` y borraba `-wal` y `-shm` en un proceso aparte mientras se podía abrir un libro, y la copia no era una transacción. Solo servía para los libros unidos por 1.3.43–1.3.49, que la versión publicada nunca tuvo (los dos lectores del autor lo hicieron en noviembre). Tampoco se ofrece ni bloquea la sincronización de estadísticas. Para volver a encenderla hará falta cerrar la base a todos los usuarios y un cambio atómico.
- R3, papelera de duplicados (`aleph_duplicates.lua`): la lista pasó de los ajustes de KOReader (cuyo `flush` no dice si escribió) a un diario propio `settings/aleph_dup_trash.lua`, escrito entero y comprobado. Cada traslado se anota ANTES (estado «moving») y se confirma después; si no se puede anotar, no se mueve. Al leer la papelera: un «moving» cuyo archivo está en la papelera se confirma; uno cuyo archivo no salió se borra del diario; un archivo en una carpeta de papelera conocida que no está en la lista se añade (sin perder libros por un corte entre mover y anotar). La lista antigua de los ajustes se toma una vez. Prueba nueva: test256.
- R4, ventana de elegir (`aleph_choice.lua`, `Browser:choices`): la altura del panel se calcula antes (título, píldoras, Cancelar) y, si no cabe en la pantalla (letra grande, apaisado), se usa el menú de KOReader, que se desplaza.
- Metas (`aleph_goal_sync.lua`): una hora de más de un día en el futuro guardada AQUÍ (por un reloj mal puesto) cuenta como «ahora», se guarda así y el archivo la recibe; antes se subía una y otra vez sobre ediciones posteriores.
- Descarga de la nube (`aleph_cloud_sync.lua`): un archivo que no se puede leer, es demasiado grande o no es JSON válido se cuenta y el aviso final dice «sin terminar» (el archivo no se da por visto: se lee en la siguiente).
- Pruebas: test255 (negativos del traductor), test256, test257; test148, test174, test161 y test223 adaptadas.

## 1.3.968

Aleph modification, 2026-12-06:

- Calibre-Web: un libro cuyo archivo lista primero a otra persona (p. ej. el traductor: «Philip Gabriel», luego «Hiro Arikawa») no se marcaba «En este dispositivo» aunque estuviera, y al descargarlo decía que ya estaba. Causa (del crash.log): los libros del dispositivo se archivaban solo por su primer autor. Ahora se archivan por cada uno de sus autores (hasta 6; `CW.localIndex`, `CW.authorList`), el catálogo prueba cada uno de los suyos (hasta 4; `CW.match`) y la comprobación de la descarga (`CL.haveOnDevice`) acepta cualquiera de los autores del archivo. El título, el volumen y el nombre completo se siguen comprobando. Prueba nueva: test255.

## 1.3.967

Aleph modification, 2026-12-06:

- Olympus, incubadora: al tocar un hueco vacío, la biblioteca de Aleph para elegir libro salía detrás de Olympus cuando Inicio de Aleph ya estaba abierto debajo (se reutilizaba esa ventana tapada): al pulsar Atrás se veía, y otra vez Atrás llevaba al explorador de archivos de KOReader. Ahora el selector (`Board:pickBook`, main.lua) es siempre una ventana propia, encima de todo, y el Inicio abierto no se toca: Atrás en el selector vuelve a Olympus, y al salir de Olympus queda el Inicio de Aleph. Prueba nueva: test254.

## 1.3.966

Aleph modification, 2026-12-06:

- Sincronización (`aleph_cloud_sync.lua`, `Cloud.pull`): lo que trae la nube ya no se aplica de golpe, sino libro a libro en tandas de unos 20 ms, cediendo la pantalla entre tandas (`Cloud.APPLY_MS`); el resultado y el aviso final siguen siendo uno solo.
- Lector de metadatos compartido (`aleph_bookcheck.lua`: `Check.entriesFor`): el índice del zip de un libro se lee una vez y se reutiliza para el número de páginas, la identidad y los detalles (caché de los últimos 3 libros y 6000 entradas, con la fecha y el tamaño del archivo como sello; solo se guardan lecturas correctas; el límite de tamaño sigue comprobándose en cada petición). `aleph_pages.lua` y `Cloud.readIdentity` lo usan.
- Disparadores de sincronización automática (`Cloud.autoSync`): si llega uno (cerrar un libro, Wi-Fi) mientras otra sincronización está en marcha, se recuerda y se ejecuta una sola vez al terminar, a los 5 segundos, solo si la anterior terminó bien.
- Al iniciar Home, a los 30 segundos se borran las carpetas de trabajo de sincronizaciones interrumpidas (`cache/aleph/cloud/in` y `out`) con más de un día (`Cloud.cleanOldWork`).
- Pruebas nuevas: test252 (caché del lector de metadatos), test253 (comprobación del texto de los disparadores pendientes y la limpieza; no ejecuta una sincronización real).

## 1.3.965

Aleph modification, 2026-12-06:

- Ajustes → Biblioteca: la sección del servidor se titula «Calibre-Web / BookOrbit» mientras no se elija uno (y «BookOrbit» cuando se elige), para que se encuentre la opción de BookOrbit.
- Las listas cortas de elegir una opción (Servidor, Formato, Estantería…) usan una ventana al estilo de Aleph (`aleph_choice.lua`: panel redondeado, botones de contorno, el actual en oscuro, Cancelar) en lugar del menú de KOReader; las largas (géneros) siguen con el menú de KOReader (`Browser:choices`).

## 1.3.964

Aleph modification, 2026-12-06:

- X-Ray, «El libro anterior» (`aleph_xr_story.lua`, `aleph_xr_page.lua`): el resumen salía solo de los primeros capítulos del libro anterior, porque el relato guardado solo cubre los capítulos leídos con X-Ray. Ahora el relato guarda cuántos capítulos tiene el libro (`total`); si los resúmenes no llegan al 85 % del libro (o no se sabe, en relatos antiguos), se le pide a la IA el libro entero: lo guardado para el principio y lo que ella sepa del resto, final incluido, avisando de que puede equivocarse. Con el libro completo resumido se usa solo lo guardado, como antes. «Preguntar de nuevo» rehace el resumen con esta regla.
- Ajustes: «Button navigation» (navegación con botones) pasa de Acerca de a Inicio (`aleph_settings_page.lua`: `homeBody`).

## 1.3.963

Aleph modification, 2026-12-06 (auditoría de Codex de la 962):

- Goodreads (`aleph_gr_legacy.lua`): las direcciones se analizan por partes: solo HTTPS, solo `www.goodreads.com` o `goodreads.com`, puerto 443 y sin parte de usuario (`@`), así que `goodreads.com@otro-sitio` ya no pasa; también se comprueba la primera dirección, no solo las redirecciones.
- Valoración y estado (`aleph_local.lua`, `aleph_goodreads_import.lua`): el cambio se hace sobre una copia; KOReader responde «nada» cuando no pudo escribir, y eso cuenta como fallo: no se cambia el libro, ni los ajustes cargados, ni se envía a Goodreads; la importación de Goodreads también lo respeta.
- Sync (`aleph_cloud_sync.lua`): un libro que el manejador no pudo actualizar (sin copia de seguridad, no se pudo guardar, o abierto) ya no da la sync por completa; el aviso final se da una sola vez en cualquier camino; el error al guardar dentro de la fusión también devuelve los ajustes cargados a su estado anterior.
- Índice de la biblioteca (`aleph_local.lua`): el proceso que escribe deja un acuse con su número; solo con ese acuse se da por escrito (la hora del archivo ya no sirve); un cambio hecho mientras se escribe provoca una escritura más, y un fallo se reintenta hasta 4 veces con espera creciente.
- Papelera de duplicados (`aleph_duplicates.lua`): no se mueve el libro abierto en el lector; si no se puede anotar en la lista, el libro vuelve a su sitio.
- Estadísticas (`aleph_stats_sync.lua`): sin copia de la estadística unida no se reemplaza la base; una copia diaria apartada por una rotación interrumpida (`.old`) se recupera al empezar; si no se puede apartar la copia anterior, se conserva.
- EPUB (`aleph_pages.lua`, `aleph_bookcheck.lua`): un tamaño desconocido no se da por pequeño (no se extrae); la validación de descargas también limita el directorio del zip (8 MB).

## 1.3.962

Aleph modification, 2026-12-06 (auditoría de Codex de la 958, «otras limitaciones»):

- Metas (`aleph_goal_sync.lua`): una hora de más de un día en el futuro (un dispositivo con la fecha mal) cuenta como «ahora», para que no venza a todas las ediciones posteriores; el archivo se corrige con esa hora.
- Estadísticas (`aleph_stats_sync.lua`): para no subir una copia, además de los recuentos se compara una suma de inicios y páginas, no solo cuántas filas hay.
- Archivos de datos propios (`aleph_file.lua`): se leen como datos, sin acceso a funciones ni módulos.
- Comentarios desfasados de `aleph_local.lua` corregidos.

## 1.3.961

Aleph modification, 2026-12-06 (auditoría de Codex de la 958, tercera parte):

- Búsqueda de libros (`aleph_local.lua`): cede la pantalla según el tiempo real (100 ms), no según el tiempo de procesador, así que una lectura lenta del almacenamiento ya no bloquea la pantalla (`Local.nowMs`).
- Lectura de EPUB (`aleph_pages.lua`): un directorio de zip enorme o un OPF/container de más de 4 MB no se carga en memoria (usa los tamaños del directorio del zip).
- Sync (`aleph_cloud_sync.lua`): los archivos de otros dispositivos leídos en una descarga suman como máximo 16 MB; el resto espera a la siguiente (se marca como sin terminar).
- Sync: si el archivo de datos de un libro se rechaza (sin copia de seguridad) o no se puede guardar, los ajustes cargados en memoria vuelven a su estado anterior en vez de quedar a medio fusionar.

## 1.3.960

Aleph modification, 2026-12-06 (auditoría de Codex de la 958, segunda parte):

- Copia diaria de estadísticas (`aleph_stats_sync.lua`): la copia anterior se aparta antes de poner la nueva y se devuelve a su sitio si la nueva no se puede colocar; ya no se borra primero.
- Estadísticas: si no se puede hacer la copia limpia para enviar, no se envía una copia del archivo en uso (podía estar a medio escribir); se avisa del error.
- Restaurar estadísticas: no se inicia si ya hay una sincronización o restauración en marcha.
- Sync (`aleph_cloud_sync.lua`): cada descarga usa su propia carpeta de archivos temporales (antes compartían `in/`), y se borra al terminar; si algún libro no se pudo actualizar, la descarga ya no se da por buena y se marca como sin terminar (también si algún libro se dejó para la próxima).

## 1.3.959

Aleph modification, 2026-12-06 (auditoría de Codex de la 958):

- Copias de seguridad de libros (`aleph_safety.lua`): un error de lectura ya no se toma por el final del archivo; la copia se hace a un archivo temporal, se comprueba el tamaño y solo entonces se renombra; el original no se borra si la copia no está completa.
- Papelera de duplicados (`aleph_duplicates.lua`): un nombre repetido nunca sobrescribe un archivo ya enviado a la papelera; al vaciarla, lo que no se pudo borrar sigue en la lista.
- Goodreads (`aleph_gr_legacy.lua`): una redirección a otro sitio, o de HTTPS a HTTP, no se sigue, así que la cookie de sesión solo viaja a goodreads.com por HTTPS.
- Valoración y estado (`aleph_local.lua`): si el archivo de datos del libro no se pudo guardar, no se muestra como hecho ni se envía a Goodreads.
- Índice de la biblioteca (`aleph_local.lua`): queda «pendiente» hasta comprobar que el archivo se escribió; si falla la escritura en segundo plano, se reintenta.
- Sync (`aleph_cloud_sync.lua`): una descarga que espera a otro trabajo avisa una sola vez al terminar (antes podía avisar dos veces).

## 1.3.958

Aleph modification, 2026-12-06:

- Sync: lo leído de los libros (identidades) se guarda cada 10 libros durante la descarga; si se detiene por tiempo o memoria no se pierde.
- Sync: si hay otro trabajo pesado en marcha (por ejemplo el catálogo de Calibre-Web) o poca memoria, la descarga espera 30 s y lo vuelve a intentar (hasta 6 veces) en lugar de dar «no terminó».

## 1.3.957

Aleph modification, 2026-12-06:

- Lectura de EPUB: se usa la lista de archivos del zip ya leída en lugar de recorrer el archivo otra vez (menos memoria y menos lecturas por libro).
- Los archivos de estado del otro lector de más de 4 MB no se leen (se avisa en el registro).
- El registro dice una vez si el límite de tiempo duro de los trabajos en segundo plano está activo en el dispositivo.

## 1.3.956

Aleph modification, 2026-12-05 (auditoría de Codex de la 948):

- Sync: si la lectura de un EPUB falla en segundo plano, su actualización espera (antes KOReader volvía a leer el libro en la propia pantalla). Tras tres intentos fallidos se empareja solo por su archivo.
- Un libro cambiado entre la lectura y la aplicación también espera.
- Sync avisa de que queda trabajo cuando se detiene en el límite de 12 rondas.
- Lectura de EPUB: la lista de archivos del zip queda limitada a 2 MB, y un archivo de tamaño desconocido no se descomprime.
- Un listado de Dropbox detenido por poca memoria ya no pide otro token ni vuelve a listar.

## 1.3.955

Aleph modification, 2026-12-05 (un informe en GitHub: en Android los libros no aparecían):

- El escaneo de la biblioteca guarda y muestra los libros encontrados mientras sigue: la primera vez a los 15 s, luego cada minuto, y al pararlo o cerrar la biblioteca. Antes no guardaba nada hasta terminar, y si se interrumpía volvía a empezar.
- Los libros borrados se quitan al terminar el escaneo completo.

## 1.3.954

Aleph modification, 2026-12-05:

- Calibre-Web: cuando hay libros nuevos se piden solo esos y se añaden a la lista guardada (antes se volvía a leer entera: 494 s para 8.286 libros en el Colorsoft).
- La lectura completa se hace al tocar «Check Calibre-Web now» y una vez por semana (antes, a diario). También cuando no hay una lista completa, cuando hay demasiados libros nuevos (más de 25 páginas), cuando han desaparecido muchos o cuando el servidor no tiene lista de novedades.
- El registro (crash.log) dice por qué empieza cada lectura y qué se ha añadido.
- Los cambios y borrados hechos en el servidor a libros antiguos se ven con la lectura completa.

## 1.3.953

Aleph modification, 2026-12-05:

- Página del libro: la pestaña «Más de (autor)» ya no desaparece cuando la página va justa de espacio; las dos pestañas se dibujan más compactas.

## 1.3.952

Aleph modification, 2026-12-05 (ruso, pedido por una persona usuaria):

- Traducción al ruso de todos los textos de Aleph (l10n/ru/aleph.po; en el kit, tools/l10n/ru/). Primera versión, sin revisar por alguien que hable ruso.
- Plurales rusos (tres formas) en aleph_gettext.lua y tools/l10n/build.py.
- Las iniciales de los días en los widgets ya no cortan por la mitad una letra cirílica.

## 1.3.951

Aleph modification, 2026-12-05 (funciones del plugin de BookOrbit que faltaban):

- Página del libro: bajo la barra, el tiempo que queda y el día en que lo terminarías; en una serie, "Siguiente: libro N".
- Biblioteca: ordenar por año de publicación. La primera vez pregunta antes de abrir todos los libros para leer las fechas.
- Biblioteca: se pueden ocultar los títulos bajo las portadas (Ajustes → Biblioteca → Vista en cuadrícula). Siguen visibles salvo que lo apagues.
- Widgets nuevos: "Hace un año", "Estado de la sincronización", estante "Seguir leyendo" (el título de ese estante era "En curso") y "Estante de tu biblioteca" (una colección, género, serie o autor).
- Calibre-Web: descargar varios libros a la vez (hasta 50). Mantener pulsado un libro ahora lo selecciona; un toque sigue abriendo su página.
- Estados nuevos: "Releyendo" (cuenta como Leyendo para KOReader) y "Leído por encima" (cuenta como Terminado).
- Ajustes → Acerca de → "Buscar actualizaciones": solo al tocarlo, mira en GitHub si hay una versión más nueva. No instala nada.
- Aleph sync → "Estado de la sincronización": cuándo funcionó cada cosa por última vez y qué queda pendiente.

## 1.3.950

- Página del libro: «Libros similares» y «Más de (autor)» son ahora dos pestañas, como en BookOrbit; en la del autor, «Todos» lista sus libros. También en Calibre-Web.
- Página del libro: se muestra el año de publicación en lugar de la fecha en que se añadió; si no se encuentra el año, la fecha de añadido como antes.

## 1.3.949

- Inicio aparece antes: con memoria libre de sobra, Aleph ya no limpia la memoria antes de mostrar la página (la limpieza sigue 2 segundos después; con poca memoria, al momento como antes).
- Goodreads: al cerrar un libro o suspender, no se vuelve a enviar un porcentaje que Goodreads ya tiene. «Enviar el progreso ahora» lo envía siempre, y un porcentaje pendiente de enviar se sustituye por el actual.
- README: Inicio vuelve a buscar libros al cabo de una hora, no de diez minutos.

## 1.3.948

- Aleph sync: ningún libro se lee ya en el hilo de la pantalla al comparar por título o al aplicar los cambios; todo eso ocurre en la tarea de fondo, con el control de memoria.
- Leer un libro tiene límites (los desmesurados se comparan solo por el archivo), el listado de Dropbox se corta si falta memoria, y la tarea de fondo se cierra sola pasado su plazo aunque la pantalla esté parada.
- Sync ya no dice "al día" si quedan libros sin comprobar: lo indica, y al tocarlo sigue con ellos.
- Una lectura de memoria que no llega ya no hace fallar la búsqueda de cambios.

## 1.3.947

- La búsqueda de cambios del otro lector (Aleph sync) ya no agota la memoria. Leía los datos internos de hasta 300 libros de una vez y se llevaba unos 250 MB: el Kindle se quedaba congelado minutos (una vez 33). Ahora lee como mucho 60 por vez, para antes si la memoria libre baja, y KOReader detiene esa tarea si quedan menos de 60 MB. Lo que no se lee ahora se lee en otra ocasión.

## 1.3.946

Aleph modification, 2026-12-05:

- Márgenes de la página: nueva opción "Tiempo total en este libro" (de las estadísticas de KOReader).

## 1.3.945

Aleph modification, 2026-12-05:

- "Retomar" ya no muestra una segunda copia con la portada en blanco de un libro que está en este lector (una entrada antigua del otro lector).

## 1.3.944

Aleph modification, 2026-12-05 (revisión de Codex: recuperación y sincronización):

- Si no se puede buscar el archivo de datos de un libro, no se borra el libro.
- Un cambio sincronizado que no se pudo guardar no cuenta como recibido: se avisa y se vuelve a intentar.
- Los subrayados recibidos guardan la hora en el reloj de este lector, no en el del otro.
- Dos versiones de una nota se conservan aunque una esté dentro de la otra.

## 1.3.943

Aleph modification, 2026-12-05:

- Una descarga nueva que no se pudo comprobar se conserva y se dice en pantalla: "Descargado, pero no se ha podido comprobar."
- README: BookOrbit como biblioteca y qué puede salir del dispositivo.

## 1.3.942

Aleph modification, 2026-12-05 (revisión de Codex sobre 1.3.940):

- Un libro que ya está no se sustituye por una descarga que no se pudo comprobar. Una descarga nueva sin comprobar se conserva y se anota en el registro.
- Los archivos de más de 32 MB sin comprimir dentro del zip se comprueban a trozos; los comprimidos de ese tamaño cuentan como "sin comprobar".
- Un PDF u otro formato con el mismo tamaño ya no cuenta como el mismo libro.
- El emparejamiento con los libros del dispositivo distingue volúmenes.
- La ficha de un libro del catálogo cabe en horizontal y con interfaz grande.
- Cuatro plurales que faltaban en francés e italiano.

## 1.3.941

Aleph modification, 2026-12-05: BookOrbit como biblioteca (nivel 1), por su catálogo OPDS.

- Ajustes > Biblioteca > Calibre-Web > Servidor: "BookOrbit". La dirección sola recibe /api/v1/opds; usa una cuenta OPDS de BookOrbit.
- Explorar, buscar, portadas, series y descargas como con Calibre-Web (uno de los dos a la vez).
- No sincroniza progreso ni subrayados, no ofrece "Actualizar" en libros de BookOrbit y no lista audiolibros.
- No probado contra un servidor BookOrbit real.

## 1.3.940

Aleph modification, 2026-12-05 (segunda revisión de Codex, sobre 1.3.939):

- Descargas: se comprueba el contenido y la suma (CRC) de cada archivo dentro de un EPUB o CBZ; uno dañado se rechaza. La prueba `aleph_zip_probe.lua` ya no hace falta y se ha eliminado.
- Identidad: "(1)"/"(2)" y "Volume One"/"Volume Two" son libros distintos; todas las palabras del nombre de autor más corto deben estar en el más largo; duplicados, "ya en el dispositivo" y emparejamiento comparan el nombre completo.
- Actualizar no sustituye un EPUB que no se puede leer. Un archivo con el mismo nombre solo cuenta como "ya descargado" si se confirma que es ese libro.
- Duplicados: un archivo ilegible nunca se ofrece para borrar.
- Catálogo: se rechazan entradas sin cerrar, se leen feeds Atom con prefijo, un fallo al guardar se informa como error y sin respuesta no se descarta lo ya leído.
- Portadas: solo cuentan como fallo las que se llegaron a pedir.
- Una descarga que termina tras cambiar de cuenta ya no se anota en la nueva.

## 1.3.939
- Para reemplazar un archivo, un autor que solo aparece en un lado ya no basta (salvo mismo identificador de Calibre).
- Más rápido: índice por título al comprobar si un libro ya está; un solo escaneo tras las descargas desde la página de Calibre-Web; una portada se abandona tras dos intentos y las que no se llegaron a pedir se piden después.
- La lectura interrumpida del catálogo solo continúa si la primera página no ha cambiado.
- aleph_zip_probe.lua: prueba única que anota en crash.log si el lector de archivos del dispositivo detecta un capítulo dañado.

## 1.3.938
- La reparación no veía el archivo con título más largo de otro cuando los autores del nombre no eran idénticos ("Fantastic Beasts" - Newt Scamander & J. K. Rowling).

## 1.3.937
- Aleph ya no colorea los personajes del Olympus gris (a petición del usuario): fuera aleph_olympus_paint*.lua y aleph_olympus_colour.lua (unos 10 MB; siguen en tools/olympus-paint del kit). Con la copia en color de Olympus se ve igual; con el original se ve en gris.

## 1.3.936
- «No se pudo conectar con Calibre-Web» salía también al pedir la lista mientras se hacían las portadas. Ahora dice que Aleph está ocupado.

## 1.3.935
- «Corregir libros actualizados mal» se saltaba los archivos cuyo autor lleva guion ("Chang-Rae Lee"): nunca se revisaban (aleph_repair.nameParts). Los falsos duplicados del Paperwhite eran esos archivos, que de verdad contienen otro libro.
- También detecta el archivo que contiene el título con subtítulo de otro archivo que sí existe ("Captive Prince" con el volumen dos).
- Buscar duplicados no ofrece esos archivos y avisa en pantalla. Prueba nueva: test218.

## 1.3.934
- Corrige un fallo grave de 1.3.932 y 1.3.933: ninguna conexión segura funcionaba (aleph_https.lua, «calling 'settimeout' on bad self»): Calibre-Web, descargas, Aleph sync, Goodreads, X-Ray y estadísticas. La prueba test216 usa ahora un sustituto estricto que reproduce el fallo.
- crash.log anota los datos de un libro que ya estaba en el dispositivo sin marcarse.

## 1.3.933

- Buscar duplicados: los títulos guardados en la biblioteca solo indican qué archivos mirar; cada candidato EPUB se juzga por el título y autor que lleva dentro (aleph_duplicates.lua). Un archivo cuyo nombre dice un libro y contiene otro no se ofrece para la papelera (queda en crash.log). Dos volúmenes distintos no son duplicados. Los duplicados se buscan también por el nombre de archivo.
- Biblioteca: si el título guardado (sidecar) contradice el nombre del archivo y los datos del propio EPUB coinciden con el nombre, mandan los del archivo; las entradas afectadas se releen una vez (aleph_local.lua, PROPS_VERSION 3). El sidecar no se modifica.
- aleph_bookcheck.lua exporta Check.volume. Prueba nueva: test217.

## 1.3.932
- Conexiones seguras: se comprueba el certificado y el nombre del servidor en Calibre-Web, Dropbox, Goodreads, el tiempo, retratos y la IA (aleph_https.lua), con la lista que pasó en los dos Kindle. Para un Calibre-Web con certificado propio se puede desactivar en Ajustes > Biblioteca > Calibre-Web.

## 1.3.931
Revisión de Codex.
- Descargas: un archivo solo se reemplaza con «Actualizar» (si es el mismo libro) o con la reparación; si otro libro ocupa el nombre, el nuevo se guarda como «(2)». Autores y números de volumen se comparan con más rigor.
- Si no se puede guardar la copia anterior, no se reemplaza nada. Una escritura fallida (almacenamiento lleno) deja el archivo viejo.
- Duplicados: los subrayados se conservan hasta vaciar la papelera. Sin copia de seguridad no se quita ni se borra «con datos».
- Estadísticas: una comprobación sin respuesta cuenta como base dañada.
- Calibre-Web: una página que no es un catálogo no borra la lista guardada; una lista cortada queda marcada como incompleta; cambiar de cuenta descarta la lectura en curso; enlaces «?offset» y año de publicación.

## 1.3.930
- «Fix wrongly updated books»: encuentra los títulos con «½» («7½ Deaths», «10½ Chapters») y deja de marcar como erróneos cuatro libros correctos (autor con letras como «ọ̀», archivos terminados en «_Apple»), que además vuelven a sincronizarse.

## 1.3.929
- «Fix wrongly updated books»: ahora encuentra en Calibre-Web los nombres sin tildes («Bolano» / «Bolaño»), con varios autores o acortados por Calibre. Con la lista del 26 de noviembre: 246 de 250 que daba por inexistentes. crash.log dice también qué archivos va a arreglar.

## 1.3.928
- Ajustes > Acerca de > Solución de problemas > «Comprobar conexiones seguras»: prueba si cada servidor pasa la comprobación de certificado y nombre. No envía contraseñas ni cambia nada; el resultado queda en crash.log (aleph_tls_check.lua).

## 1.3.927
Correcciones de la revisión completa del plugin.
- Notas editadas en un solo lector: ya no se duplican (fallo de 1.3.926). Las que ya se duplicaron se quedan así; se arreglan editándolas.
- Calibre-Web: la contraseña solo se envía al servidor configurado, y nunca sin cifrar si se configuró con https.
- Dos descargas a la vez ya no mezclan resultados; el mismo libro no se descarga dos veces a la vez.
- Una actualización cortada a medias ya no deja el libro escondido como *.aleph-old: se recupera.
- Los registros de sincronización salen de los ajustes de KOReader a settings/aleph_cloud_state.lua.
- Estadísticas: el deshacer de una mezcla con pérdida llamaba por error a «recuperar la copia antigua» (fallo de 1.3.926).
- Quitado código muerto (unión de libros en las estadísticas, una comparación de libros sin uso, cuatro colores repetidos de Olympus; los colores no cambian).

## 1.3.926
Revisión de seguridad (nueve puntos).
- Calibre-Web: una descarga solo reemplaza un libro si es el mismo (identificador de Calibre, o título y autor; el autor solo ya no basta) y está entera.
- Si el original no se puede apartar, no se toca. El libro reemplazado se guarda en koreader/aleph-backup/books (hasta 200 MB).
- Sincronización: los subrayados y posiciones entre copias distintas exigen el mismo texto en el capítulo (no solo el mismo tamaño), en el inicio y el final del subrayado.
- Un envío antiguo reintentado ya no pisa uno más nuevo; de dos copias locales de un libro solo envía la leída más recientemente.
- Notas editadas en los dos lectores: se conservan las dos. Las horas se ajustan a la zona horaria.
- Sin copia de seguridad no se mezcla nada; se guardan tres copias.
- Estadísticas: deshacer la mezcla ya no reemplaza la base de datos en uso.
- Reparación y sincronización: otro libro del mismo autor también se detecta.

## 1.3.925
- Diccionario: al añadir una palabra al vocabulario sale el mensaje de palabra añadida y el botón se actualiza al momento.

## 1.3.924
- Sincronización: un archivo que por dentro es otro libro que el de su nombre ya no se sincroniza (pisaba el progreso del libro verdadero); queda anotado en crash.log.
- Reparación de libros mal actualizados: solo puede haber una en marcha, y la siguiente continúa con la lista ya encontrada.
- Sync desde Inicio vuelve a enviar siempre el último libro leído en este lector.

## 1.3.923
- Página de información vacía: al leer un EPUB, Aleph ya toma también su descripción y sus etiquetas del propio archivo; los libros que quedaron sin ellas se vuelven a leer una vez en el siguiente escaneo de la biblioteca.

## 1.3.922
- Oceanus: las zonas marcadas (brazo, escote y mano) pasan al color de la piel; negros sin cambios.

## 1.3.921
- Oceanus: los tres huecos marcados junto a la cabeza de la serpiente marina quedan transparentes; negros sin cambios.

## 1.3.920
- Oceanus: las zonas marcadas (frente, sienes y punta de la barba) pasan al color del pelo y la barba; los píxeles negros del original quedan todos en negro.

## 1.3.919
- Hestia: los restos de color túnica dentro de las zonas marcadas pasan al color de la capa; negros sin cambios.

## 1.3.918
- Hestia: la parte marcada de la túnica (escote, hombros y mangas) en un azafrán un poco más oscuro; negros sin cambios.

## 1.3.917
- Hestia: las zonas marcadas (escote, bordes de las mangas, franjas bajo las manos y pliegue de la falda) pasan al color de la túnica; negros sin cambios.

## 1.3.916
- Hestia: repintada (velo marfil, pelo castaño, piel, boca, túnica azafrán, capa terracota, cuenco de bronce, zapatos de cuero); negros sin cambios.

## 1.3.915
- Hermes: las zonas marcadas en la sandalia levantada pasan al color de las alas; negros sin cambios.

## 1.3.914
- Hermes: zonas marcadas en hombro/brazo, cuello y huecos de las sandalias (pie a la vista) pasan a piel; negros sin cambios.

## 1.3.913
- Hermes: las franjas marcadas bajo el ala del sombrero pasan a color de pelo; negros sin cambios.

## 1.3.912
- Hermes repintado: petaso de cuero claro con cinta roja, alas crema, pelo castaño, piel, boca, clámide roja, túnica azul, cinturón, sandalias y caduceo dorados, huecos transparentes (entre cara y cetro, lazos del cetro y entre las piernas); negros sin cambios.

## 1.3.911
- Hera: el puntito dorado marcado encima de la hebilla pasa a color de túnica; negros sin cambios.

## 1.3.910
- Hera: los píxeles marcados entre las plumas (tres zonas) pasan a ser huecos transparentes; negros sin cambios.

## 1.3.909
- Hera: el borde superior derecho marcado de la granada pasa de pluma a rojo de granada; negros sin cambios.

## 1.3.908
- Hera: los cuatro huecos marcados entre las puntas de la corona pasan de oro a pelo, con su sombreado; negros sin cambios.

## 1.3.907
- Hera: la punta inferior de la corona, marcada, pasa de pelo a oro; negros sin cambios.

## 1.3.906
- Hera: los píxeles marrones de la mejilla marcada pasan a piel; negros sin cambios.

## 1.3.905
- Hera: la zona marcada bajo la mano izquierda pasa de marfil a pluma de pavo real; negros sin cambios.

## 1.3.904
- Hera: brazo, mano izquierda y mano de la granada (incluido el trozo marfil junto a ella) según los contornos pasan a piel; negros sin cambios.

## 1.3.903
- Hera: los hombros y los bordes laterales marcados pasan al marfil de la capa; negros sin cambios.

## 1.3.902
- Hera: la falda marcada usa entera el color de la túnica (bordes que eran capa, cinturón o hebilla); negros sin cambios.

## 1.3.901
- Hera: pelo según los contornos marcados (incluida la forma que antes era hoja, junto a la granada); los restos marrones fuera de los contornos pasan a pluma; negros sin cambios.

## 1.3.900
- Hera: la corona de la granada usa un degradado de rojo a amarillo (puntas); negros sin cambios.

## 1.3.899
- Hera: la corona de la granada pasa de verde a roja con las puntas un poco amarillas; la hoja lateral sigue verde; negros sin cambios.

## 1.3.898
- Hera repintada: piel clara, labios, corona de oro con gema azul, pendiente de oro, túnica púrpura, capa marfil, cinturón y hebilla dorados, ojos de las plumas, granada con semillas y hojas verdes; negros sin cambios.

## 1.3.897
- Hefesto: las dos cejas respetan el sombreado del original (gris claro = marrón medio, gris oscuro = casi negro); negros sin cambios.

## 1.3.896
- Hefesto: toda la ceja marcada (izquierda de la imagen) usa el marrón casi negro de la otra ceja; negros sin cambios.

## 1.3.895
- Hefesto: la franja marcada junto al peto, bajo el brazo, pasa a color piel; negros sin cambios.

## 1.3.894
- Hefesto: la zona marcada pasa al color de la vuelta de la bota; negros sin cambios.

## 1.3.893
- Hefesto: la mancha color piel marcada bajo la mano derecha pasa al color del yunque; negros sin cambios.

## 1.3.892
- Hefesto: la zona marcada junto al yunque pasa al color del delantal; negros sin cambios.

## 1.3.891
- Hefesto: las dos manos marcadas y los tres puntos claros de la boca pasan a color piel; negros sin cambios.

## 1.3.890
- Hefesto: la zona marcada como pelo y barba entera en el color del pelo (la oreja sigue en piel); negros sin cambios.

## 1.3.889
- Hefesto: vuelta a la coloración de 1.3.887 (piel moreno cálido, pelo castaño muy oscuro, contorno habitual); se retira `ink_rgb`.

## 1.3.888
- Hefesto: vuelve el tono de piel anterior; pelo y barba casi negros; contorno en negro puro para que se distinga (nueva opción `ink_rgb` en aleph_olympus_colour.lua).

## 1.3.887
- Hefesto: coloreado de nuevo (pelo y barba, piel, delantal, cinturón, ropa, botas, martillo, yunque y huecos); negros sin cambios.

## 1.3.886
- Hemera: las zonas marcadas bajo el sol de la mano en los naranjas de sus rayos; negros sin cambios.

## 1.3.885
- Hemera: los dos puntos marcados (junto al cuello y junto al cinturón) en el azul de la capa; negros sin cambios.

## 1.3.884
- Hemera: la zona a la derecha del cuello (marcada antes como piel) pasa a ser pelo; negros sin cambios.

## 1.3.883
- Hemera: los puntos naranjas marcados dentro de la corona de laurel en verde oliva; negros sin cambios.

## 1.3.882
- Hemera: la zona marcada a la derecha del cuello en color piel liso; negros sin cambios.

## 1.3.881
- Hemera: el trozo marcado a la derecha de la cara en el dorado del adorno; negros sin cambios.

## 1.3.880
- Hemera: las tres zonas marcadas como pelo (junto al laurel y junto a la manga) en el castaño del pelo; negros sin cambios.

## 1.3.879
- Hemera: los tres trozos marcados del sol de la mano en los naranjas de sus rayos; negros sin cambios.

## 1.3.878
- Hemera: el trozo marcado sobre la mano del lado derecho en el color de la túnica; negros sin cambios.

## 1.3.877
- Hemera: las zonas marcadas (frente, cara, cuello y las dos manos) en color piel; negros sin cambios.

## 1.3.876
- Hemera: las partes marcadas como túnica (cuerpo, manga y falda) en el blanco de la túnica; negros sin cambios.

## 1.3.875
- Hemera: toda la zona marcada como corona de oro (incluidos los trozos a los lados del pelo) en el dorado del adorno; negros sin cambios.

## 1.3.874
- Hemera: la parte marcada del cinturón en el dorado del cinturón; negros sin cambios.

## 1.3.873
- Hemera: las dos partes marcadas como corona de laurel en verde oliva; negros sin cambios.

## 1.3.872
- Hemera: coloreada de nuevo (corona de rayos, pelo, piel, túnica, cinturón, capa y sol de la mano); negros sin cambios.

## 1.3.871
- Helios: el trozo marcado junto al hombro en el color de la túnica; negros sin cambios.

## 1.3.870
- Helios: la línea dorada marcada en el cuello ahora en color piel; negros sin cambios.

## 1.3.869
- Helios: las dos partes marcadas de la túnica en el color de la túnica; negros sin cambios.

## 1.3.868
- Helios: el trozo marcado junto al broche ahora es un hueco transparente; píxeles negros sin cambios.

## 1.3.867
- Helios: las zonas marcadas (ceja, oreja, mejilla, cuello y los dos brazos con sus manos) en color piel; negros sin cambios.

## 1.3.866
- Helios: la zona marcada como pelo entera en el rubio del pelo; negros sin cambios.

## 1.3.865
- Helios: las dos partes marcadas en el color de la capa; negros sin cambios.

## 1.3.864
- Helios: los rayos de las dos zonas marcadas (a los lados de la cara) en los colores de la corona; blancos de fuera y negros sin cambios.

## 1.3.863
- Helios: coloreado de nuevo (corona de rayos, pelo, piel, túnica, banda, broche, capa, sol y sandalias); negros sin cambios.

## 1.3.862
- Hécate: los dos mechones marcados a los lados del cuello en el color de su pelo; negros sin cambios.

## 1.3.861
- Hécate: los dos puntos blancos marcados en el color de la capa; negros sin cambios.

## 1.3.860
- Hécate: el hueco marcado bajo la mano derecha ahora transparente; píxeles negros sin cambios.

## 1.3.859
- Hécate: el trozo marcado bajo la mano derecha en el marrón del mango de la antorcha; negros sin cambios.

## 1.3.858
- Hécate: la luna marcada entera en sus platas (claro y sombra), sin bordes azafrán; negros sin cambios.

## 1.3.857
- Hécate: las dos partes marcadas del cinturón en el dorado del cinturón; negros sin cambios.

## 1.3.856
- Hécate: la túnica marcada (cuerpo y falda) entera en el índigo de la túnica; negros sin cambios.

## 1.3.855
- Hécate: las dos zonas marcadas de la tira de la diadema, enteras en el plateado de la tira; negros sin cambios.

## 1.3.854
- Hécate: zonas marcadas (frente, borde de la cara, orejas, cuello y escote) en el color de la piel; negros sin cambios.

## 1.3.853
- Hécate repintada: velo azafrán (Himno órfico), túnica índigo, pelo oscuro, piel de un solo tono en cara, cuello, antebrazos y manos, luna plateada sin el bloque gris, antorchas con mango de madera y aro de bronce, cinturón y llave dorados, perro negro con ojos ámbar y sandalias; huecos blancos junto al perro y el velo; píxeles negros del original en negro.

## 1.3.852
- Hebe: zona marcada junto al ánfora en el color del ánfora (terracota); negros sin cambios.

## 1.3.851
- Hebe: adorno gris de lo alto del peinado, resto bajo las flores y punto junto a la oreja izquierda en color de pelo; negros sin cambios.

## 1.3.850
- Hebe: diadema marcada en el dorado de la copa (píxeles claros de la diadema); pelo y negros sin cambios.

## 1.3.849
- Hebe: flor marcada del pelo en el rosa anaranjado (coral) de la diadema; negros sin cambios.

## 1.3.848
- Hebe: las cuatro flores marcadas del pelo en azul claro (arriba), amarillo (derecha), rosa (centro) y blanco (abajo), los mismos tonos de la diadema; negros sin cambios.

## 1.3.847
- Hebe: zonas marcadas (ambos brazos, cuello, oreja, flequillo y dedos de la mano de la copa) en color de piel; negros sin cambios.

## 1.3.846
- Hebe: en las dos zonas marcadas del bajo de la túnica, los píxeles rosa/marrones sueltos pasan al color de la túnica; negros sin cambios.

## 1.3.845
- Hebe: zona marcada del centro de la falda en blanquecino cálido (como el corpiño); los laterales siguen rosa.

## 1.3.844
- Hebe: dos zonas marcadas (hueco junto a la manga y asa del ánfora) ahora transparentes/huecas; píxeles negros sin cambios.

## 1.3.843
- Hebe: colores de la pintura de referencia: pelo dorado-castaño, diadema y flores como corona de flores de varios colores, lazo rosa, corpiño marfil, falda rosa salmón y cinturón azul. Ánfora sin cambios.

## 1.3.842
- Hebe: ánfora de terracota, manos en piel, pies con piel y sandalias de cuero, banda de la cintura azafrán, flores del pelo rosa pálido.

## 1.3.841
- Arpía: parche marcado del sujetador en el rojo del resto del sujetador.

## 1.3.840
- Arpía: revertido el cambio del sujetador de la 1.3.839; vuelve a como estaba en la 1.3.838.

## 1.3.839
- Arpía: zona marcada del sujetador en el rojo del resto del sujetador; los píxeles negros siguen negros.

## 1.3.838
- Arpía: quitado el rojo en las tres zonas marcadas de las alas (borde superior de ambas y un parche abajo a la izquierda); ahora marrón como el resto.

## 1.3.837
- Arpía: píxeles algo oscuros (no negros) de las puntas de las alas en rojo oscuro sólido; los píxeles negros originales de las alas en negro.

## 1.3.836
- Arpía: el rojo de las puntas de las alas solo en los píxeles más oscuros; el resto sigue marrón.

## 1.3.835
- Arpía: alas de nuevo marrones, con las puntas de las plumas en rojo que se desvanece hacia el marrón.

## 1.3.834
- Arpía: alas con degradado suave verde oscuro, azul y azul claro (12 tonos) en vez de tres colores planos; contornos negros sin cambios.

## 1.3.833
- Arpía: alas en verde oscuro (grises oscuros), azul (medios) y azul claro (claros), en lugar de rojo/naranja/amarillo.

## 1.3.832
- Arpía: alas en rojo (grises oscuros), naranja (grises medios) y amarillo (claros); contornos negros sin cambios.

## 1.3.831
- Arpía: patas/garras en amarillo escamoso (muslos con plumas siguen marrones) y pluma suelta superior en marrón en vez del color del aire.

## 1.3.830
- Harmonía: cuerdas de la lira marcadas en un dorado más claro.

## 1.3.829
- Harmonía: píxeles grises de la zona marcada de los pies en color cuero (blancos y negros sin cambios).

## 1.3.828
- Harmonía: zona marcada junto a la lira en color de pelo.

## 1.3.827
- Harmonía: zona marcada del cuello y escote en color de piel.

## 1.3.826
- Harmonía: zona marcada del brazo izquierdo como parte de la túnica y píxeles negros originales en negro.

## 1.3.825
- Harmonía: túnica (corpiño y falda) en blanco con un toque cálido.

## 1.3.824
- Harmonía: zonas marcadas (frente, mejilla, cuello, brazos, manos y pies) en color de piel.

## 1.3.823
- Harmonía: diadema en un dorado más claro que el pelo.

## 1.3.822
- Harmonía: diadema en un dorado anaranjado distinto al pelo y corona de olivo en verde oliva.

## 1.3.821
- Harmonía: corona de olivo (zonas marcadas) en un dorado verdoso distinto al del pelo.

## 1.3.820
- Harmonía: flores blancas de mirto en el pelo, piel en los pies, la frente y la mano de la lira.

## 1.3.819
- Hades: broche completo en dorado (zona marcada).

## 1.3.818
- Hades: túnica en gris cobalto oscuro, más oscura que la corona y el bidente, con los negros originales visibles.

## 1.3.817
- Hades: corona y bidente del mismo plateado grisáceo oscuro, con los píxeles negros del original visibles.

## 1.3.816
- Hades: corona de hueso y píxeles negros del original mantenidos negros.

## 1.3.815
- Hades: manos y pies con color de piel y cuello de la túnica en morado junto al broche.

## 1.3.814
- Gryps: zonas marcadas (cresta y bajo el pico) en el color de las plumas blancas.

## 1.3.813
- Gryps (grifo): alas y borla de la cola en marrón dorado de águila, cabeza blanco cálido y contornos negros del original.

## 1.3.812
- Glaux: hoja y tallo marcados de la rama de olivo en el color del olivo.

## 1.3.811
- Glaux (lechuza de Atenea): ojos amarillo dorado, hojas de olivo verde grisáceo, rayas del pecho marrón cálido y contornos negros del original.

## 1.3.810
- Gaia: uvas de tono azulado.

## 1.3.809
- Gaia: zonas marcadas del cuenco en color arcilla.

## 1.3.808
- Gaia: uvas con un color más rojizo.

## 1.3.807
- Gaia: la zona marcada junto a la manzana, ahora unas uvas moradas.

## 1.3.806
- Gaia: lo que sostiene en los brazos, ahora una manzana de oro (mito de las Hespérides).

## 1.3.805
- Gaia: zona marcada junto a la falda en el color de su pelo.

## 1.3.804
- Gaia: píxeles marcados del escote y hombros en color de piel.

## 1.3.803
- Gaia: túnica (cuello y falda marcados) en azul playa tropical con un toque de verde.

## 1.3.802
- Gaia: piel unificada (frente, cara, cuello, brazos y manos) y pies con piel y tiras de cuero de las sandalias.

## 1.3.801
- Gaia: zonas marcadas del pelo con el verde del resto de su pelo.

## 1.3.800
- Gaia: píxeles marcados en las flores con el color de los pétalos.

## 1.3.799
- Gaia: píxeles verdes dentro de lo marcado en los centros de las flores pasan a amarillo anaranjado.

## 1.3.798
- Gaia: centros de las flores marcados en amarillo anaranjado.

## 1.3.797
- Gaia: revisión (flores rosas, piel de tierra cálida, vasija de arcilla, sandalias marrones, contornos negros conservados).

## 1.3.796
- Eros: punta de la flecha en rojo corazón.

## 1.3.795
- Eros: banda diagonal marcada en rojo, igual que la tela.

## 1.3.794
- Eros: zonas marcadas (antebrazo, pierna y pie) con color de piel.

## 1.3.793
- Eros: huecos del arco marcados transparentes.

## 1.3.792
- Eros: parte marcada del ala junto al arco con el color de las alas.

## 1.3.791
- Eros: alas con un tono rosáceo muy sutil.

## 1.3.790
- Eros: revisión (alas blancas, oreja y manos con piel, banda diagonal de cuero, contornos negros conservados).

## 1.3.789
- Erebo: ojos en lila pálido brillante.

## 1.3.788
- Erebo: ojos algo más claros.

## 1.3.787
- Erebo: solo cuernos y humo recoloreados; capa, cara y ojos como antes.

## 1.3.786
- Erebo: revisión de colores (humo violeta claro, cuernos, capa índigo, ojos luminosos) y contornos negros conservados.

## 1.3.785
- Epimetheus: tira marcada de la sandalia con el marrón de la sandalia.

## 1.3.784
- Epimetheus: zona marcada del fondo del ánfora con el color de arcilla.

## 1.3.783
- Epimetheus: cinturón marcado con el color del colgante.

## 1.3.782
- Epimetheus: zonas marcadas de la capa con el azul de la capa.

## 1.3.781
- Epimetheus: túnica en lino en lugar de amarillo azafrán.

## 1.3.780
- Epimetheus: zonas marcadas de la túnica en azafrán.

## 1.3.779
- Epimetheus: banda y colgante de la falda en amarillo con un poco de naranja.

## 1.3.778
- Epimetheus: banda delantera de la falda en granate.

## 1.3.777
- Epimetheus: dedos junto al ánfora con tonos de piel más claros y visibles.

## 1.3.776
- Epimetheus: zonas marcadas (frente, oreja, boca, torso y brazo, piernas y pies) con color de piel.

## 1.3.775
- Epimetheus: pelo y barba marcados en marrón (sin amarillo), dejando fuera oreja, cara y boca.

## 1.3.774
- Epimetheus: capa azul, colgante de la falda granate, brazo descubierto y pies entre las sandalias con color de piel.

## 1.3.773
- Epimeteo: cara completa en piel, piernas, borde del pelo y de la capa, tapón de la ánfora en barro.

## 1.3.772
- Eos: punta marcada del ala derecha en el blanco de las alas.

## 1.3.771
- Eos: mechón marcado sobre la túnica en el dorado del pelo.

## 1.3.770
- Eos: zona marcada de la túnica (corpiño, falda y cola) en el rosa de la túnica.

## 1.3.769
- Eos: zona marcada del pelo (junto a la mejilla izquierda) en el dorado del pelo.

## 1.3.768
- Eos: borde exterior de las flores más oscuro; cuello, brazos, manos y pie en color piel.

## 1.3.767
- Eos: flores con centros amarillos como las de la dríada; zonas marcadas del pelo con el color del pelo, sin píxeles blancos.

## 1.3.766
- Eos: flores del pelo en rosa claro y rosa más oscuro con centros amarillos.

## 1.3.765
- Eos: los píxeles negros del original vuelven a ser negros (también en las alas).

## 1.3.764
- Eos: alas revertidas a como estaban (con manchas doradas). Se mantienen manos, pie y brillos del pelo.

## 1.3.763
- Eos: alas blancas sin manchas doradas, manos y pie en piel rosada, brillos del pelo dorados.

## 1.3.762
- Eileithyia: copa de la antorcha en marrón madera.

## 1.3.761
- Eileithyia: flequillo y pelo de los lados marcados con el marrón del resto del pelo.

## 1.3.760
- Eileithyia: capa en amarillo con un toque de naranja claro.

## 1.3.759
- Eileithyia: diadema completa en dorado.

## 1.3.758
- Eileithyia: cinturón marcado en azafrán.

## 1.3.757
- Eileithyia: túnica marcada en azul muy claro.

## 1.3.756
- Eileithyia: píxeles marcados convertidos en huecos transparentes (negros conservados).

## 1.3.755
- Eileithyia: cara, cuello, brazos, manos y pies marcados en color piel.

## 1.3.754
- Eileithyia: diadema dorada, banda azafrán, manos y brazo en piel, sombras de la túnica.

## 1.3.753
- Echo: arbusto sobre la roca en verdes (claro, medio y oscuro según el original).

## 1.3.752
- Echo: roca marcada toda en gris piedra.

## 1.3.751
- Echo: túnica marcada en color lino.

## 1.3.750
- Echo: zonas marcadas (barbilla, mano, mejilla, oreja, pie) en color piel.

## 1.3.749
- Echo: corona de laurel marcada, toda en tonos de verde laurel.

## 1.3.748
- Echo: zona marcada del pelo con el color del resto del pelo.

## 1.3.747
- Echo: mano y brazo en color piel, sombras de dedos, sombra de la túnica, motas de la roca y ondas de sonido azules.

## 1.3.746
- Dríada: las ocho hojas marcadas del pelo toman el verde de las hojas; los píxeles negros se mantienen.

## 1.3.745
- Dríada: los tres pequeños puntos marcados en el pelo pasan a ser huecos transparentes; los negros se mantienen.

## 1.3.744
- Dríada: las zonas marcadas (cuello, manos y pies) toman el color de su piel; los píxeles negros se mantienen.

## 1.3.743
- Dríada revisada: las flores del pelo que estaban sin colorear ahora son rosas con centro dorado, las hojas del pelo son verdes, las manos tienen color de piel y los píxeles negros se mantienen.

## 1.3.742
- Dionisos: la vara pasa al marrón de la piña en toda su longitud (corrige la 1.3.741, que la dejó verde).

## 1.3.741
- Dionisos: la vara (tirso) queda toda en verde, como el tallo; antes la parte baja era marrón.

## 1.3.740
- Dionisos: los píxeles marcados en las hojas del tirso pasan a ser un hueco transparente; los negros se mantienen.

## 1.3.739
- Dionisos: todas las hojas marcadas (corona de hiedra, tirso y hojas de vid) en verdes: claro donde el original era blanco o claro y oscuro donde era oscuro; los negros se mantienen.

## 1.3.738
- Dionisos: los racimos marcados (corona, junto a la oreja y abajo a la izquierda) toman el violeta de las uvas; los negros se mantienen.

## 1.3.737
- Dionisos: la zona marcada de la pierna derecha toma el color de su piel; los negros se mantienen.

## 1.3.736
- Dionisos: la túnica marcada pasa a un color lino claro, con sombras más oscuras; los píxeles negros se mantienen.

## 1.3.735
- Dionisos: las zonas marcadas de la banda toman el rojo vino del resto de la banda; los negros se mantienen.

## 1.3.734
- Dionisos: la tira marcada de la sandalia toma el marrón del resto de las sandalias; los negros se mantienen.

## 1.3.733
- Dionisos: los píxeles blancos del original marcados entre la túnica y el leopardo pasan a ser un hueco transparente; los negros se mantienen.

## 1.3.732
- Dionisos: las zonas marcadas (pecho, brazos, manos, piernas y pies) toman el color de su piel; los píxeles negros se mantienen.

## 1.3.731
- Dionisos: el pelo marcado (flequillo y rizos verdes) pasa al color del pelo, y todo el pelo es un tono más claro.

## 1.3.730
- Dionisos: colores intercambiados; las uvas pasan a violeta y la banda, el cinturón y el dobladillo a rojo vino.

## 1.3.729
- Dionisos: las uvas pasan a un rojo vino y la banda, el cinturón y el dobladillo a un violeta, para que se distingan.

## 1.3.728
- Dionisos revisado: pelo castaño oscuro, piel en cuello, manos y piernas, banda, cinturón y dobladillo en púrpura vino, vientre del leopardo crema, piña del tirso marrón y sandalias marrones; los píxeles negros se mantienen.

## 1.3.727
- Pegasus: los píxeles marcados que eran huecos en el original vuelven a ser transparentes; los negros se mantienen.

## 1.3.726
- Pegasus: la zona marcada de la pata trasera toma el color del pelaje, manteniendo los píxeles negros.

## 1.3.725
- Pegasus: las zonas marcadas (hocico, pecho y grupa) toman el color blanquecino del resto del pelaje, manteniendo sombras y píxeles negros.

## 1.3.724
- Pegaso: las partes marcadas de la cresta con el azul del resto de la cresta; negros intactos.

## 1.3.723
- Pegaso: todos los píxeles negros del original ahora son negros en la versión colorizada.

## 1.3.722
- Nike: todos los píxeles negros del original ahora son negros en la versión colorizada.

## 1.3.721
- Náyade: los píxeles claros marcados en el borde del pelo ahora son huecos transparentes; negros intactos.

## 1.3.720
- Náyade: las dos partes marcadas de las manos con el color de la piel; negros intactos.

## 1.3.719
- Náyade: ánfora revertida a sus colores anteriores; la parte marcada con los colores del agua; negros intactos.

## 1.3.718
- Náyade: ánfora rehecha al estilo griego de figuras negras (arcilla anaranjada, reflejos crema, bandas y greca en negro); parte marcada de la túnica con el color de la túnica; negros intactos.

## 1.3.717
- Náyade: ánfora en terracota griega clásica; los píxeles negros del original ahora son negros.

## 1.3.716
- Morfeo: hombro y brazo marcados con el color de la piel (con sus sombras); negros intactos.

## 1.3.715
- Morfeo revisado: pelo marrón oscuro (antes casi igual al contorno); los píxeles negros del original ahora son negros también en las alas y en las burbujas de sueño.

## 1.3.714
- Minotauro: la franja marcada sobre el hocico, en el rosa del hocico; negros intactos.

## 1.3.713
- Minotauro: revertido el cambio del hocico (vuelve al estado anterior); la punta del cuerno se mantiene en marfil.

## 1.3.712
- Minotauro: hocico completo en rosa y punta del cuerno en marfil, dentro de los límites marcados; negros intactos.

## 1.3.711
- Minotauro: tachones de la falda en dorado dentro de los límites marcados; completada la parte de las manos que faltaba con el color de la piel; negros intactos.

## 1.3.710
- Minotauro: parte baja del torso y ambas manos con el mismo color de piel del resto del cuerpo; negros intactos.

## 1.3.709
- Minotauro revisado: cuerpo y piernas con piel humana bronceada, cabeza y cola de toro marrón oscuro, falda carmesí con ribete dorado, cinturón y botas de cuero, brazaletes de bronce, hebilla dorada y bola de hilo rojo (hilo de Ariadna); negros intactos.

## 1.3.708
- Metis: búho con colores por zonas (disco facial crema, cabeza y pecho marrón arena, ala marrón más oscura); negros intactos.

## 1.3.707
- Metis: corona de laurel con el verde laurel en todo el límite marcado (las zonas oscuras que estaban como pelo ahora son verde oscuro); negros intactos.

## 1.3.706
- Metis: la copa entera con el color dorado del resto de la copa (su lado derecho estaba pintado como pelo); negros intactos.

## 1.3.705
- Metis: manos, brazos y cuello con el color de su piel (con sombras más oscuras); los píxeles negros originales de toda la imagen vuelven a ser negros.

## 1.3.704
- Iris: pies y sandalias pintados en todo el límite marcado, sin píxeles grises (piel y cuero); los negros siguen negros.

## 1.3.703
- Iris: pies y sandalias marcados: píxeles claros en color piel y píxeles más grises en el cuero de las sandalias (negros intactos).

## 1.3.702
- Iris: zona marcada de la jarra en la terracota del ánfora (negros intactos).

## 1.3.701
- Iris: jarrón marcado en terracota de ánfora griega clásica, con tonos claros/oscuros (negros intactos).

## 1.3.700
- Iris: segunda zona marcada del pelo en el marrón del pelo (negros intactos).

## 1.3.699
- Iris: mechón de pelo marcado en el marrón del pelo (negros intactos).

## 1.3.698
- Jápeto: camisa marcada en el gris azulado de la camisa (broche y negros intactos).

## 1.3.697
- Jápeto: zona marcada de la capa en dorado, como un broche (negros intactos).

## 1.3.696
- Jápeto: capa marcada completa en carmesí, con tonos más claros/oscuros (negros intactos).

## 1.3.695
- Jápeto: cara, oreja y piernas marcadas en color piel con sombra más oscura (ojos y cejas sin cambios); todos los píxeles negros originales se mantienen negros.

## 1.3.694
- Hipnos: dos zonas marcadas del pelo en el color del pelo (negros intactos).

## 1.3.693
- Hipnos: pieza marcada del pecho en color piel (negros intactos).

## 1.3.692
- Hipnos: corona de laurel marcada en verde laurel vivo para contrastar con el pelo oscuro (negros intactos).

## 1.3.691
- Hipnos: zona marcada del pecho en el lila de la túnica (negros intactos).

## 1.3.690
- Hipnos: brazo, mano y pierna marcados en color piel (negros intactos).

## 1.3.689
- Hipnos: todos los píxeles negros del sprite original se mantienen negros.

## 1.3.688
- Medusa: pies revisados; tiras de las sandalias en cuero y dedos en color piel (negros intactos).

## 1.3.687
- Medusa: píxeles marcados junto al escudo convertidos en huecos transparentes (negros intactos).

## 1.3.686
- Medusa: todos los píxeles negros del sprite original se mantienen negros.

## 1.3.685
- Hipocampo: todos los píxeles negros del sprite original se mantienen negros.

## 1.3.684
- Rea: partes marcadas de las manos en color piel con sombra (negros intactos).

## 1.3.683
- Rea: pieza marcada de la melena del león en el marrón de la melena (negros intactos).

## 1.3.682
- Rea: borde marcado del parche del tamborín en el crema del parche (negros intactos).

## 1.3.681
- Rea: parte baja del tamborín en el marrón cálido original (bronce), más claro/oscuro según el tono.

## 1.3.680
- Rea: parte baja del tamborín en marrón cálido (en lugar de crema).

## 1.3.679
- Rea: parte baja del tamborín marcada en el color del tamborín; todos los píxeles negros originales se mantienen negros.

## 1.3.678
- Deméter: parte baja de las espigas marcada en dorado trigo (negros intactos).

## 1.3.677
- Deméter: hojas de la corona marcadas en verde hoja, más claro/oscuro según el tono (negros intactos).

## 1.3.676
- Deméter: flores del pelo marcadas completas en rojo amapola (negros intactos).

## 1.3.675
- Deméter: llama de la antorcha marcada en colores de fuego; túnica exactamente en los límites marcados (negros intactos).

## 1.3.674
- Deméter: túnica marcada completa en verde de túnica (la capa azafrán se mantiene).

## 1.3.673
- Deméter: capa y banda/cinturón marcados en los tonos azafrán de la capa (negros intactos).

## 1.3.672
- Deméter: parte marcada del hombro en color piel (negros intactos).

## 1.3.671
- Deméter: oreja marcada en color piel (negros intactos).

## 1.3.670
- Deméter: cara, cuello, brazos y manos marcados en color piel con sombras (negros intactos).

## 1.3.669
- Deméter: pelo rubio en la zona marcada (negros intactos).

## 1.3.668
- Deméter: corona con amapolas rojas y hojas verdes, labios rosados, manos en piel, capa azafrán, sandalias de cuero y contornos negros.

## 1.3.667
- Cyclops: zona marcada de la mano sobre el mango en color piel, con sombras más oscuras.

## 1.3.666
- Cyclops: los píxeles marcados del cabo usan ahora exactamente el mismo color del resto del mango.

## 1.3.665
- Cyclops: píxeles marcados del cabo del martillo en color madera.

## 1.3.664
- Cyclops: cabeza del martillo en gris de hierro forjado, más claro, en vez de casi negro.

## 1.3.663
- Cyclops: revisados los colores; los píxeles negros del original ahora se mantienen negros (contorno).

## 1.3.662
- Crius: manos y piernas marcadas en color piel, con tono más oscuro en las sombras.

## 1.3.661
- Crius: toda la capa marcada en carmesí, con luces y sombras.

## 1.3.660
- Crius: píxeles marcados (aro del cuerno y puntos junto al casco) pasan a huecos transparentes; los negros se mantienen.

## 1.3.659
- Crius: todo el casco marcado en bronce, sin tocar la cara.

## 1.3.658
- Crius: casco y armadura en bronce, cuernos de carnero en color asta, manos y cuello en piel, broche y hebilla dorados, cinturón de cuero, camisa y falda de lino, contornos negros.

## 1.3.657
- Coeus: túnica en crema de lino sin teñir, típico de la Grecia clásica, en los límites marcados y en el resto de la túnica.

## 1.3.656
- Coeus: toda la capa marcada en azul índigo, más claro en las zonas claras y más oscuro en las sombras.

## 1.3.655
- Coeus: toda la barba marcada (incluida la parte baja) en marrón, con luces y sombras.

## 1.3.654
- Coeus: franja marcada sobre la barba (bajo los ojos) en color piel.

## 1.3.653
- Coeus: zonas de piel marcadas (flequillo, oreja, manos, antebrazo y pies) en color piel.

## 1.3.652
- Coeus: túnica blanca, capa azul índigo, broche dorado, barba marrón como el pelo, oreja, manos y pies en piel, sandalias de cuero, contornos negros.

## 1.3.651
- Clio: la zona marcada junto a la mano pasa a color de pelo.

## 1.3.650
- Clio: papiro exactamente en los límites marcados, con tonos más claros y más oscuros según la luz y la sombra; mano que sujeta el rollo en color piel.

## 1.3.649
- Clio: todo el papiro (zona marcada) en el color crema de papiro.

## 1.3.648
- Clio: la mancha marcada junto a la mano pasa a hueco transparente; los negros se mantienen.

## 1.3.647
- Clio: toda la trompeta (clarín) en dorado, tubo y pabellón, con luz y sombra.

## 1.3.646
- Clio: cuello y escote (zona marcada) en color piel.

## 1.3.645
- Clio: hombro izquierdo y brazo/mano derechos (zonas marcadas) en color piel.

## 1.3.644
- Clio: las zonas marcadas de la corona de laurel ahora tienen el verde del resto de la corona.

## 1.3.643
- Clio: banda diagonal y capa en azul (antes marrón), túnica blanca limpia, puño de la corneta y oreja en piel, pelo limitado a la cabeza y rollo de papiro completo.

## 1.3.642
- Cronos: las zonas marcadas (junto al cuello y bajo el reloj) pasan a transparentes; los negros se mantienen.

## 1.3.641
- Cronos: las zonas marcadas junto al reloj ahora tienen los colores bronce del cuerpo.

## 1.3.640
- Cronos: negros a negro, reloj con círculo exacto (sin media luna amarilla sobre la cola) y alas con límites corregidos.

## 1.3.639
- Quirón: las zonas marcadas del pelaje (con el rojo de la banda colado) con el marrón de su pelaje; los negros siguen negros.

## 1.3.638
- Quirón: todos los tallos (arriba y abajo) en un marrón madera más oscuro para que no se confundan con el pelaje.

## 1.3.637
- Quirón: la parte baja de los tallos, bajo el brazo, con el mismo marrón madera; los negros siguen negros.

## 1.3.636
- Quirón: los tallos marcados del manojo de ramas, en marrón de madera; los negros siguen negros.

## 1.3.635
- Quirón: todo el manojo de ramas marcado, con el verde de las ramas; los negros siguen negros.

## 1.3.634
- Quirón: los píxeles blancos y grises sueltos marcados sobre la banda, ahora del mismo rojo que la banda; los negros siguen negros.

## 1.3.633
- Quirón: la zona marcada del hombro con el marrón de su pelaje (se colaba el rojo de la banda); los negros siguen negros.

## 1.3.632
- Quirón: la zona marcada a la izquierda de la cara, con los colores de su barba blanca; los negros siguen negros.

## 1.3.631
- Quirón: la cara marcada con los colores de su piel, salvo cejas y ojos; los negros siguen negros.

## 1.3.630
- Quirón: revertido el cambio de piel de la cara hecho en la 1.3.629.

## 1.3.629
- Quirón: la cara marcada con los colores de su piel; los negros siguen negros.

## 1.3.628
- Quirón: la banda cruzada al pecho, ahora de tela roja (rojo granza) en lugar de cuero.

## 1.3.627
- Quirón: laurel y ramas en un verde más vivo, cascos marrones en lugar de azul hierro y contornos negros respetados.

## 1.3.626
- Quimera: la zona marcada de la grupa del león, con los colores del pelaje del león; los negros siguen negros.

## 1.3.625
- Quimera: las zonas marcadas del pelaje de la cabra (parte alta de la cabeza, barbilla y cuello) con los colores del pelaje de la cabra; los negros siguen negros.

## 1.3.624
- Quimera: el hueco marcado entre las patas ahora es transparente; los píxeles negros siguen negros.

## 1.3.623
- Quimera: pelaje de la cabra en blanco cálido, cuernos en marrón de cuerno y contornos negros respetados.

## 1.3.622
- Chaos: los píxeles pintados alrededor de los puntos sueltos marcados, con el color dorado de las estrellas; los negros siguen negros.

## 1.3.621
- Chaos: capa en índigo violeta más clara para que se vea, ojos y mano con brillo pálido, estrellas doradas y contornos negros respetados.

## 1.3.620
- Cetus: revertido el cambio anterior; las zonas marcadas conservan sus colores propios (barriga clara, cuerpo verde, sombras oscuras) y se corrigen los píxeles azules del mar que se colaban en el cuerpo.

## 1.3.619
- Cetus: las zonas marcadas (cabeza, trozo de la cola y parte baja del cuerpo) con el color del cuerpo.

## 1.3.618
- Cetus: cuerpo verde marino de monstruo del mar, surtidor y burbujas de espuma blanca, mar azul y contornos negros respetados.

## 1.3.617
- Cerberus: las piezas marcadas del collar, del mismo bronce que el resto, con un tono más oscuro en los píxeles oscuros.

## 1.3.616
- Cerberus: quitada la cola verde y pelaje más claro para que los detalles contrasten con los contornos negros.

## 1.3.615
- Cerberus: ojos de brasa anaranjada, tachuelas del collar en bronce, cola de serpiente verde, patas sin el tinte azulado y contornos negros respetados.

## 1.3.614
- Calliope: la parte marcada de la corona de laurel, con el verde del resto de la corona.

## 1.3.613
- Calliope: la franja marcada junto a la pluma, ahora del color de la capa.

## 1.3.612
- Calliope: toda la túnica marcada con un mismo color blanco crema, con sus sombras.

## 1.3.611
- Calliope: la pluma, con la parte superior blanca (pluma) y la inferior, la de escribir, en un tono oscuro.

## 1.3.610
- Calliope: las zonas marcadas de piel (cara, cuello, orejas y manos) con el color de su piel, respetando píxeles negros, ojos y boca.

## 1.3.609
- Calliope: la pieza redonda de la cabeza vuelve a ser pelo (moño), en lugar de dorada.

## 1.3.608
- Calliope: diadema dorada en la cabeza, tablilla de escritura en madera, manto azul más profundo, cuello con el color de la piel y contornos negros respetados.

## 1.3.607
- Olympus a color: las zonas de piel de Atlas que marcaste (brazo izquierdo, mano derecha, oreja y rodillas) ahora tienen el color de su piel; los píxeles más oscuros pasan a un tono de piel más oscuro. Los píxeles negros siguen negros.

## 1.3.606
- Olympus a color: la túnica de Atlas pasa de marrón (como piel de animal) a crema de lino/lana sin teñir, el color más habitual de los quitones de la Grecia clásica, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.605
- Olympus a color: el globo terráqueo de Atlas respeta ahora exactamente el contorno marcado; el pelo que se había pintado como globo vuelve a ser pelo. Los píxeles negros siguen negros.

## 1.3.604
- Olympus a color: la parte inferior del globo terráqueo de Atlas, que salía pintada de marrón como si fuera pelo, ahora tiene los colores del mundo (océanos azules, continentes verdes, nubes blancas). Los píxeles negros siguen negros.

## 1.3.603
- Olympus a color: el mundo que lleva Atlas en los hombros pasa de cielo nocturno azul a Tierra: los océanos son azules, los continentes verdes y las nubes y destellos blancos. Los píxeles negros siguen negros.

## 1.3.602
- Olympus a color: revisión de Atlas. El mundo que lleva en los hombros (una esfera celeste de noche azul) tiene ahora estrellas y la banda mucho más blancas; el pelo y la barba usan un mismo castaño oscuro (antes salían con manchas anaranjadas o tonos de piel); y el pecho descubierto ahora es de piel en vez de color túnica. Los píxeles negros siguen negros.

## 1.3.601
- Olympus a color: la punta de la lanza de Atenea ahora es metálica (plateada) en toda la zona marcada. La falda vuelve al azul muy claro que tenía antes del cambio a lino. Los píxeles negros siguen negros.

## 1.3.600
- Olympus a color: se revierten los cambios de color de la falda de Atenea; vuelve al blanco azulado original (los píxeles negros siguen negros).

## 1.3.599
- Olympus a color: la falda de Atenea ahora es de color lino (beige claro cálido), con luces y sombras. Los píxeles negros siguen negros.

## 1.3.598
- Olympus a color: la base de la rama de olivo derecha del escudo de Atenea, que salía marrón, ahora es verde como el resto de las ramas. Los píxeles negros siguen negros.

## 1.3.597
- Olympus a color: las partes laterales del casco de Atenea (a ambos lados de la cara) ahora tienen el mismo bronce del resto del casco, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.596
- Olympus a color: la falda de Atenea respeta ahora exactamente la zona que marcaste: las puntas del dobladillo, que salían con otro color, tienen el mismo color casi blanco del resto de la falda. Los píxeles negros siguen negros.

## 1.3.595
- Olympus a color: la falda de Atenea ahora es casi blanca (con un leve tono azulado), con luces y sombras suaves. Los píxeles negros siguen negros.

## 1.3.594
- Olympus a color: la falda de Atenea ahora es de un azul más claro que antes, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.593
- Olympus a color: la zona de la armadura de Atenea que marcaste ahora tiene el mismo gris plateado de la armadura, con luces y sombras. Los broches dorados y los píxeles negros se mantienen.

## 1.3.592
- Olympus a color: las partes de la capa de Atenea que quedaban grises (lado izquierdo y hombro derecho) ahora tienen el azul de la capa, con luces y sombras. Los broches dorados y los píxeles negros se mantienen.

## 1.3.591
- Olympus a color: los dos broches de los hombros de Atenea ahora son dorados, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.590
- Olympus a color: ojo izquierdo de Atenea. Se recuperan los píxeles gris oscuro que forman parte del ojo (junto a los negros); solo los píxeles claros de alrededor pasan al color de la piel. Los píxeles negros siguen negros.

## 1.3.589
- Olympus a color: la zona oscura alrededor del ojo izquierdo de Atenea (parecía un ojo morado) ahora tiene el color de la piel. Los píxeles negros del ojo siguen negros.

## 1.3.588
- Olympus a color: la cara, el cuello y la mano de Atenea ahora tienen el mismo color de piel, también los bordes que salían con color de pelo o casco. Los ojos y las cejas mantienen su color y los píxeles negros siguen negros.

## 1.3.587
- Olympus a color: los mechones de pelo de Atenea bajo el casco y a los lados (que salían con el color bronce del casco) ahora tienen el color castaño de su pelo. Los píxeles negros siguen negros.

## 1.3.586
- Olympus a color: la crin del casco de Atenea usa un azul más suave y apagado que se mezcla con el gris original: los píxeles más claros salen más claros y los más oscuros más oscuros. Los píxeles negros siguen negros.

## 1.3.585
- Olympus a color: la crin del casco de Atenea cambia de rojizo a azul algo oscuro, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.584
- Olympus a color: la crin del casco de Atenea ahora es de color rojizo, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.583
- Olympus a color: la falda de Atenea cambia de rojo carmesí a azul claro, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.582
- Olympus a color: la falda de Atenea (peplo) ya no es blanca azulada sino de un rojo carmesí apagado, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.581
- Olympus a color: revisión de Atenea. Se quita el azul que se colaba en el búho y en el borde izquierdo del casco (ahora marrón y bronce), el cuello pasa a ser de piel, el mechón junto a la mejilla es pelo castaño, los ojos de los búhos (cabeza y escudo) son ámbar, las ramitas del escudo son de olivo verde y se quitan los bordes azules junto a la lanza. Los píxeles negros siguen negros.

## 1.3.580
- Olympus a color: tres zonas de la túnica de Asclepio (hombro y dos tramos del dobladillo) ahora tienen el color de la túnica. Los píxeles negros siguen negros.

## 1.3.579
- Olympus a color: las partes de la serpiente de Asclepio que faltaban (tres tramos en la zona baja del cetro) ahora tienen el mismo verde del resto de la serpiente. Los píxeles negros siguen negros.

## 1.3.578
- Olympus a color: la corona de laurel de Asclepio ahora es verde laurel en toda la zona marcada, con luces y sombras. Los píxeles negros siguen negros.

## 1.3.577
- Olympus a color: las zonas de piel de Asclepio (cara, orejas, brazos, manos y pies) ahora usan el mismo color de piel, sin píxeles blancos. Los píxeles negros siguen negros.

## 1.3.576
- Olympus a color: la boca de Artemisa ahora es de un tono algo más oscuro. Los píxeles negros siguen negros.

## 1.3.575
- Olympus a color: el pelo y la barba de Asclepio ahora tienen un tono gris algo más oscuro que antes. Los píxeles negros siguen negros.

# Aleph (formerly Reading Board) — modifications, 2026-11-07 to 2026-11-15

## 1.3.574
- Asclepio (Olympus): repintado. Pelo y barba en gris plateado claro, corona de laurel en verde (antes blanca), piel en cara y orejas, antebrazo y mano que sujeta el cetro en tono piel, túnica blanca marfil cálido con sombras suaves, cinturón de cuero, piernas con color de piel y sandalias de cuero. En el cetro, la serpiente es verde también en la cabeza y la vara de madera se ve entre sus anillos. Los píxeles negros siguen negros. Solo cambian los dos sprites de Asclepio y sus regiones. El código de pintura pasa a repartirse en 8 archivos aleph_olympus_paint_N.lua (el cargador acepta cualquier número).

## 1.3.573
- Artemisa (Olympus): las zonas marcadas por el usuario en las botas/pies (los dedos y las partes visibles entre las correas) pasan al color de la piel de sus piernas. Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.572
- Artemisa (Olympus): la diadema marcada por el usuario queda entera en dorado; los píxeles oscuros que seguían del color del pelo pasan al dorado más oscuro de la diadema. Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.571
- Artemisa (Olympus): el trozo de la tira de cuero junto al cuello y el tramo del cinturón marcados por el usuario pasan al mismo marrón del resto del cinturón (antes uno era rojizo de pelo y el otro llevaba verde). Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.570
- Artemisa (Olympus): los dos trozos marcados por el usuario junto al carcaj pasan al color de su pelo (castaño oscuro). Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.569
- Artemisa (Olympus): corregidas las plumas de las flechas. Se mantienen las sombras del original: los píxeles blancos son blancos y los más oscuros son tonos crema y beige cálido progresivamente más oscuros (en 1.3.568 casi todo había quedado blanco). Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.568
- Artemisa (Olympus): las plumas de las flechas marcadas por el usuario dejan de ser marrones y pasan a un blanco grisáceo claro, con sombreado gris azulado suave. Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.567
- Artemisa (Olympus): corregido el hocico del cervatillo. La parte que era blanca en el original se mantiene clara, en el crema cálido de antes (en 1.3.566 se había pintado del color de piel por error); el verde que se colaba sigue eliminado. La oreja rosa se mantiene. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.566
- Artemisa (Olympus): en el hocico del cervatillo, los píxeles que eran blancos en el original (y el verde que quedaba) pasan al color del resto del hocico; en la oreja marcada, la parte blanca pasa a un rosa un poco más intenso. Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.565
- Artemisa (Olympus): la zona marcada por el usuario en el hocico del cervatillo pasa al color de su piel (antes era verde). Los píxeles negros del cervatillo siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.564
- Artemisa (Olympus): las tres rendijas marcadas por el usuario (dos en el arco y una junto a la túnica) pasan a ser huecos transparentes; los píxeles negros del original se mantienen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.563
- Artemisa (Olympus): cuello/escote, brazo izquierdo, brazo derecho y mano que sujeta el arco, marcados por el usuario, pasan al color de la piel del resto de su cuerpo (antes eran verdes o marrones). Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.562
- Artemisa (Olympus): el contorno marcado por el usuario en la túnica (hombros, pecho y falda) queda entero en el verde del resto de la túnica; antes se colaban píxeles de cuero y de piel. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.561
- Artemisa (Olympus): repintada según el mito. Pelo castaño con flequillo, diadema dorada con la luna creciente en plata, piel clara también en orejas, cuello, manos y piernas (antes las piernas eran verdes y la mano de color madera), túnica corta verde de caza con cinturón y correa de cuero, carcaj de cuero con plumas de flecha claras, botas de cuero, arco dorado y cervatillo en tono dorado con manchas y pecho crema, y oreja interior rosada. Se quitó el verde que se colaba en el hocico del cervatillo y el dorado que se colaba en el pelo. Los píxeles negros siguen negros. Solo cambian los dos sprites de Artemisa y sus regiones.

## 1.3.560
- Arión (Olympus): la oreja marcada por el usuario (la de la derecha), con su borde claro, pasa al color del pelaje del cuerpo. Solo cambian los dos sprites de Arión y sus regiones.

## 1.3.559
- Arión (Olympus): tres trozos marcados por el usuario (uno sobre la frente, uno junto a la oreja derecha y uno en la crin trasera) pasan al azul noche del resto de la crin. Solo cambian los dos sprites de Arión y sus regiones.

## 1.3.558
- Arión (Olympus): todos los píxeles que eran negros en el sprite original vuelven a ser negros, también los que caen dentro del hueco transparente marcado (el hueco solo vacía los píxeles que no eran negros). Solo cambian los dos sprites de Arión y sus regiones.

## 1.3.557
- Arión (Olympus): la zona marcada por el usuario entre la crin y la cola pasa a ser un hueco transparente. Solo cambian los dos sprites de Arión y sus regiones.

## 1.3.556
- Arión (Olympus): repasado según el mito (caballo inmortal de Poseidón, «de crines azul oscuro»). Cuerpo en castaño oscuro, crin y cola en azul noche con reflejos azul acero, y cascos negros. Solo cambian los dos sprites de Arión y sus regiones.

## 1.3.555
- Argus (Olympus): el trozo marcado por el usuario en la falda, junto a la pierna izquierda, pasa al color de la piel. Solo cambian los dos sprites de Argus y sus regiones.

## 1.3.554
- Argus (Olympus): revertidas las dos capas de los muslos de la falda añadidas en 1.3.553; la falda vuelve a ser como en 1.3.552. Los pies siguen descalzos, con color de piel. Solo cambian los dos sprites de Argus y sus regiones.

## 1.3.553
- Argus (Olympus): ahora va descalzo, así que los pies tienen el mismo color de piel que el cuerpo (sin botas). La falda gana dos capas más que cubren los muslos, en un verde oliva más oscuro que la capa central. Solo cambian los dos sprites de Argus y sus regiones.

## 1.3.552
- Argus (Olympus): repintado. Piel rojiza para el cuerpo, brazos y manos (la mano izquierda que sujeta el cetro ya no es de bronce), cetro con cabeza dorada, aro de marfil y gema turquesa en el centro, vara de madera, cinturón de cuero, falda de piel verde oliva y botas de cuero. Los ojos conservan el blanco y los píxeles negros siguen negros. Solo cambian los dos sprites de Argus y sus regiones.

## 1.3.551
- Ares (Olympus): revertido el cambio de 1.3.550; las tiras del borde de la falda vuelven a ser blancas, como en 1.3.549. Solo cambian los dos sprites de Ares y sus regiones.

## 1.3.550
- Ares (Olympus): los píxeles blancos del borde de la falda marcados por el usuario pasan al rojo oscuro de la crin del casco (#7a241a). Solo cambian los dos sprites de Ares y sus regiones.

## 1.3.549
- Ares (Olympus): la falda marcada por el usuario queda toda del color crema de la falda; los píxeles negros del original siguen negros y los que eran blancos salen blancos (antes eran las tiras rojas del borde). Las regiones de pintado pasan a repartirse en 7 ficheros (aleph_olympus_paint_1 … 7) para no pasar el tamaño máximo por fichero. Solo cambian los dos sprites de Ares y los ficheros de regiones.

## 1.3.548
- Ares (Olympus): los píxeles que faltaban del trozo de capa entre las piernas (zona marcada por el usuario) pasan al granate de la capa. Los píxeles negros de ese trozo siguen negros, como en el original. Solo cambia su sprite de 240 y sus regiones.

## 1.3.547
- Ares (Olympus): las zonas marcadas por el usuario (hombro derecho, esquina inferior izquierda junto a la falda y el trozo bajo la falda entre las piernas) son ahora del mismo granate que el resto de la capa. Solo cambian sus dos sprites y sus regiones.

## 1.3.546
- Ares (Olympus): las zonas marcadas por el usuario (mejilla izquierda, barbilla/cuello y las dos rodillas) pasan al color de su piel, con sus sombras. Solo cambian sus dos sprites y sus regiones.

## 1.3.545
- Ares (Olympus): las zonas marcadas por el usuario (pieza del frente de la crin, carrillera derecha del casco, brazalete izquierdo, bordes del escudo y grebas) pasan al bronce del resto de la figura; las dos grebas son ahora de bronce entero. Solo cambian sus dos sprites y sus regiones.

## 1.3.544
- Ares (Olympus): el hueco entre el brazo y la capa, junto a la lanza (zona marcada por el usuario), es ahora un hueco transparente en vez de una mancha de capa. Para ello los huecos interiores de un sprite se pintan con #feffff en el arte en color y el widget (aleph_olympus.lua, findSpans) los trata como fondo transparente, igual que el exterior. Solo cambian los dos sprites de Ares, sus regiones y ese widget.

## 1.3.543
- Ares (Olympus): colores inspirados en un concepto de hoplita griego aportado por el usuario: falda de lino crema con tiras rojas en el borde, refajo rojo sobre las grebas (antes de cuero marrón) y coraza de lino crema (antes de acero). Las grebas siguen de acero. Solo cambian sus dos sprites y sus regiones.

## 1.3.542
- Ares (Olympus): las grebas vuelven a ser de acero (el pantalón corto sigue de cuero marrón) y la falda pasa a ser del mismo rojo que la crin del casco. Solo cambian sus dos sprites y sus regiones.

## 1.3.541
- Ares (Olympus): la piel (cara, cuello, manos y brazos) es más morena; en las piernas, el pantalón corto va ahora de cuero marrón y el pantalón largo de debajo de un azul pizarra, para que se distingan. Solo cambian sus dos sprites y sus regiones.

## 1.3.540
- Ares (Olympus): repintado con un color distinto en cada zona: crin del casco roja, casco de bronce, cara, cuello, manos y brazos en color piel, coraza de acero, cinturón de cuero, falda roja, capa granate (distinta de la falda y del escudo), broche dorado, grebas de acero, sandalias de cuero, lanza con punta plateada y asta de madera, escudo carmesí con borde y lambda de bronce. Los píxeles negros del original se mantienen negros (`ink = true`). Solo cambian sus dos sprites y sus regiones.

## 1.3.539
- Apolo (Olympus): la franja verde bajo la hoja de laurel de la derecha (marcada por el usuario) es parte del pelo; pasa al color del pelo. Solo cambian sus dos sprites y sus regiones.

## 1.3.538
- Apolo (Olympus): las partes grises junto al borde izquierdo de la lira, marcadas por el usuario, pasan a ser del dorado de la lira (con su sombra). Solo cambian sus dos sprites y sus regiones.

## 1.3.537
- Apolo (Olympus): la zona marcada por el usuario en la capa (franja gris junto a la túnica, trozo gris junto a la lira, motas amarillas y el borde dorado exterior) pasa a ser del mismo rojo de la capa. Comprobado que todos los píxeles negros del sprite original (6533 en el de 240, 844 en el de 96) siguen siendo negros en la versión en color. Solo cambian sus dos sprites y sus regiones.

## 1.3.536
- Apolo (Olympus): dos zonas marcadas por el usuario (un mechón junto a la oreja izquierda y un trozo bajo la hoja de laurel de la derecha) pasan a ser del color del pelo, con sus sombras y luces. Solo cambian sus dos sprites y sus regiones.

## 1.3.535
- Apolo (Olympus): dos hojas de la corona de laurel (la alargada a la izquierda con su pieza inferior, y la de la derecha junto a las hojas verdes), marcadas por el usuario, estaban en color pelo; ahora son del verde del laurel, con sus sombras y luces. Solo cambian sus dos sprites y sus regiones.

## 1.3.534
- Apolo (Olympus): en la zona marcada por el usuario alrededor de la cara (flequillo, mejilla junto a la oreja, lado derecho), los píxeles que seguían amarillos (sombras del pelo sobre la cara) pasan a ser color piel; donde el sprite original es sombra, la piel sale en un tono más oscuro, no amarillo. Ojos, labios y negros no cambian. Solo cambian sus dos sprites y sus regiones.

## 1.3.533
- Apolo (Olympus): revertido el cambio de 1.3.532 (el pelo vuelve a conservar sus píxeles y las sombras bajo el flequillo). Solo se pinta ahora con el color de la piel la parte del cuello y la barbilla que había marcado el usuario, que seguía con el color de la túnica; conserva sus sombras (tono más oscuro de la piel). Solo cambian sus dos sprites y sus regiones.

## 1.3.531
- Apolo (Olympus): repintado con los colores de cada zona: pelo dorado, corona de laurel verde, piel (cara, oreja, manos y piernas), labios rosados, túnica blanca, capa carmesí (distinta de la túnica), broche y lira dorados y sandalias de cuero; los píxeles negros del original se mantienen negros (`ink = true`). El sprite original no tiene cejas dibujadas (solo el flequillo), así que no hay cejas que colorear. Solo cambian sus dos sprites y sus regiones.

## 1.3.530
- Afrodita (Olympus): todos los píxeles negros del sprite original (gris 0) son ahora negros también en la versión en color (el negro de siempre de Aleph, #2a2a34); antes, donde una región los tocaba, salían del tono oscuro de esa región (marrón en la piel, azul grisáceo en la paloma, verde oscuro en la rosa, rosado en la concha…). Nueva opción `ink = true` en las regiones de un sprite (aleph_olympus_colour.lua) que lo hace; solo la usa Afrodita. Comprobado: 6258 píxeles negros del sprite de 240 y 780 del de 96, todos negros y ninguno más.

## 1.3.529
- Afrodita (Olympus): un trozo de pelo a la izquierda de la rosa (zona marcada en verde por el usuario, entre los píxeles 126-138 x 96-112 de los sprites de 240) estaba pintado como hoja; vuelve a ser del color del pelo. Solo cambian sus dos sprites y sus regiones.

## 1.3.528
- Afrodita (Olympus): el final del tallo de la rosa, debajo de la mano (zona marcada en verde por el usuario, unos 4 x 18 píxeles de los sprites de 240), estaba pintado con el color del pelo; ahora es del verde del tallo, con su borde. Solo cambian sus dos sprites y sus regiones.

## 1.3.527
- Afrodita (Olympus): la banda diagonal de la túnica (hombro a cintura) tiene ahora el mismo color que el resto de la túnica; se quita el teñido amarillo (color del pelo) que quedaba en la parte alta de esa banda, en su parte baja izquierda, en la mano izquierda (abajo), en dos puntos de los dedos y en el borde de las hojas de la rosa (ahora verde). Solo cambian sus dos sprites y sus regiones.

## 1.3.526
- Afrodita (Olympus) repintada: piel de un solo tono en cara, orejas, cuello, pecho, brazos y manos (antes la cara salía partida en dos tonos y los brazos en amarillo del pelo); labios coral y cejas castañas; túnica blanca marfil (antes gris azulada); flor del pelo blanca con sombras rosadas; rosa roja con tallo y hojas verdes (antes dorados); paloma blanca con sombras gris azuladas y pico rosado. Las regiones (aleph_olympus_paint*.lua y tools/olympus-paint/paint_source.lua) son ahora exactas por píxel para ella. Paletas nuevas: chiton_white, peach, lips, brow, petal, rose_red, stem_green, leaf_green, dove, beak. La copia olympus-colour-1.3.526 lleva sus dos sprites (aphrodite.rgb y 240/aphrodite.rgb) nuevos; los demás son idénticos a los de la 1.3.523.

## 1.3.525
- Corrige el cierre de Aleph al abrir la página de inicio con el widget de Olympus (1.3.524): el fondo blanco se buscaba en cada dibujado del widget y con el canal alfa. Ahora los píxeles casi blancos unidos al borde del sprite (relleno por inundación; el blanco interior de un huevo se conserva) se calculan una sola vez por sprite y tamaño (`findSpans`), y el sprite se pinta solo donde es opaco, en tramos horizontales con `blitFrom`, sin alfa. Si algo falla se registra en el log y el sprite se pinta entero, como antes. Solo en color; en gris no cambia nada.

## 1.3.523
- Olympus en color: causa encontrada con el log de depuración. Los sprites se dibujaban con `Blitbuffer:paintRect`, que solo toma el gris del color (KOReader pinta rectángulos de color con `paintRectRGB32`, como hace Aleph en aleph_board_ui.lua, aleph_viewport.lua y aleph_handles.lua, o con `setPixel`); por eso Olympus salía gris aunque los datos, los tipos RGB32 y el color fueran correctos, y por eso el dither o el tipo de refresco no cambiaban nada (el log además mostraba `refresh: full … nil`: KOReader quita el dither al no haber dither por hardware). `olympus_art.lua` (copia de Olympus) construye ahora las imágenes con `setPixel`. Se deshacen los cambios de refresco de las versiones 1.3.521 y 1.3.522 (olympus_ui.lua vuelve al original).
- Widget de Olympus de Aleph (aleph_olympus.lua): la copia de Olympus en color ya no lleva PNG, solo `sprites/nombre.rgb` y `sprites/240/nombre.rgb`; Aleph los lee tal cual (`rgbPath`, `rgbImage`) y, si no los hay (Olympus original), sigue con los PNG y el pintado por regiones. El log decía «Olympus sprite not read … egg_gold_2.png».

## 1.3.522
- Olympus en color: el log de la 1.3.521 confirma que los sprites son RGB32, la pantalla RGB32 y el dither está pedido, y aun así seguía gris. Según el código de KOReader (koreader-base, framebuffer_mxcfb.lua), el dither solo promueve a las formas de onda de color un refresco «partial» (GLRC16) o «full» (GCC16); «ui» y «flashui» se quedan en la de grises (GL16 en el Colorsoft). Ahora las ventanas de Olympus se redibujan y cierran con «partial» más dither en pantalla a color (olympus_ui.lua: `UI.refreshMode`); abrir sigue siendo «full» más dither. El log dice «Olympus colour 1.3.522: window opened, refresh partial …».

## 1.3.521
- Olympus en color (copia de Olympus para e-readers a color): el plugin lleva los sprites ya pintados en color como archivos RGB en bruto (`sprites/nombre.rgb` y `sprites/240/nombre.rgb`, ancho x alto x 3 bytes), no PNG ni grises (quien quiera los grises usa el Olympus original). Se leen con io.open, sin decodificador de imágenes (cuyo tipo de píxel en el Colorsoft no era seguro), y se construyen imágenes RGB32 con Blitbuffer.ColorRGB32 como en el widget de Aleph, dibujadas con blitFrom. Las ventanas de Olympus piden refresco con dither en pantalla a color, como los paneles de Aleph. Se registra en crash.log el tipo de imagen del primer sprite dibujado y el de la pantalla. El motor de pintado y las regiones salen de la copia. `tools/olympus-paint/make_colour_sprites.py` genera los .rgb desde las regiones (aleph_olympus_paint*.lua); la copia de olympus_art.lua está en tools/olympus-paint/olympus_art_standalone.lua. El plugin Aleph no cambia salvo la versión.
- Causa más probable de que Olympus siguiera gris en el Colorsoft aunque los sprites ya fueran de color (el log de la 1.3.519 mostraba colores detectados, datos cargados y sin errores): los refrescos de las ventanas de Olympus no pedían dither. Aleph lo pide siempre que dibuja color (`UIManager:setDirty(self, "ui", nil, true)`, y sus paneles con `isColorEnabled`); sin ese indicador KOReader refresca con la forma de onda en blanco y negro. Ahora abrir, redibujar y cerrar una ventana de Olympus piden dither en pantalla a color (olympus_ui.lua: `UI.dither`), y se registra en crash.log «Olympus colour 1.3.521: window opened». La copia de olympus_ui.lua está en tools/olympus-paint/olympus_ui_standalone.lua.

## 1.3.518
- Olympus en color: la tabla de regiones (aleph_olympus_paint.lua, 2,3 MB) superaba el límite de LuaJIT de 65.535 tablas constantes por función, así que KOReader no podía cargarla (el log decía «paint data false» y todo salía en gris, también en el widget de Aleph). Ahora son un cargador con las paletas (aleph_olympus_paint.lua) y seis partes con las regiones (aleph_olympus_paint_1..6.lua), generadas con tools/olympus-paint/split.py desde tools/olympus-paint/paint_source.lua (que es el archivo que editan ed.py, rg.py y view.py). Mismo contenido, comprobado: 123 sprites y 280 paletas.

## 1.3.517
- Ananke: la túnica pasa de lino a lavanda claro, con sombras y luces en tonos lavanda.

## 1.3.516
- Ananke: cara, cuello, brazos y manos marcados pasan al color de piel del resto (negros intactos).

## 1.3.515
- Ananke: la punta superior y la pieza inferior marcadas del huso pasan al color de la madera del huso.

## 1.3.514
- Ananke: todo el hilo (copo del huso, hebra y trozo colgante) pasa a un blanco lino más claro, uniforme.

## 1.3.513
- Ananke: el trozo de hilo marcado junto a la mano izquierda recibe el color del hilo del huso; píxeles negros intactos.

## 1.3.512
- Ananke: la túnica pasa a un color lino (beige cálido claro) en vez de lila.

## 1.3.511
- Ananke: la zona marcada junto a la mano derecha queda vacía (transparente); píxeles negros intactos.

## 1.3.510
- Ananke: el hilo marcado (copo del huso y hebra que cae sobre la túnica) recibe el color del hilo; píxeles negros intactos.

## 1.3.509
- Ananke: la capa marcada (tres zonas) recibe el granate de la capa con sus luces y sombras; píxeles negros intactos.

## 1.3.508
- Ananke: la túnica marcada pasa a un lila más claro, con luces y sombras según el original gris; píxeles negros intactos.

## 1.3.507
- Ananke: el pelo marcado pasa a un violeta grisáceo más claro para que se distingan los píxeles negros; píxeles negros intactos.

## 1.3.506
- Ananke: pelo en negro violáceo distinto del contorno, diadema dorada, piel en cara, orejas, brazo y manos, huso de madera, capa y banda granates, túnica violeta, píxeles negros del original restaurados.

## 1.3.505
- Pan: la parte marcada del casco derecho recibe el color del resto de los cascos; píxeles negros intactos.

## 1.3.504
- Tritón y Pan: los píxeles que eran negros en el original vuelven a ser negros (antes salían en un azul/marrón muy oscuro). Éter, Temis, Tique y Zeus verificados: 0 píxeles negros perdidos.

## 1.3.503
- Éter: la zona marcada junto a la capa queda vacía (transparente); píxeles negros intactos.

## 1.3.502
- Éter: la túnica marcada pasa a un azul intermedio (más oscuro que las nubes, más claro que la capa), con zonas oscuras y claras en tonos acordes; píxeles negros intactos.

## 1.3.501
- Éter: el broche marcado y la estrella de abajo a la derecha pasan a dorado completo.

## 1.3.500
- Éter: las dos nubes marcadas (la pequeña junto a la banda y la inferior derecha) reciben el color de las nubes, con los píxeles más oscuros en un tono más oscuro; píxeles negros intactos.

## 1.3.499
- Éter: la capa marcada pasa a un azul algo oscuro, con las zonas claras en tonos más claros; píxeles negros intactos.

## 1.3.498
- Éter: la zona marcada (cara, cuello y brazos) recibe el color de su piel, con sombras en tonos más oscuros; píxeles negros intactos.

## 1.3.497
- Éter: las dos zonas marcadas en el interior del aro quedan vacías (transparentes); los píxeles negros se mantienen.

## 1.3.496
- Éter: el pelo vuelve a un tono crema como el de la versión inicial, solo algo más oscuro; las estrellas marcadas dentro del pelo reciben el color de las estrellas.

## 1.3.495
- Éter: el pelo marcado recibe un rubio pajizo más claro (el adorno del centro queda fuera); píxeles negros intactos.

## 1.3.494
- Éter: el aro y la espiga sobre la cabeza pasan a dorado, como una corona de luz.

## 1.3.493
- Éter: pelo rubio distinto de la cara, manos y pies en color piel, broche dorado, banda azul índigo, todas las estrellas doradas y píxeles negros del original restaurados.

## 1.3.492
- Zeus: el broche marcado completo pasa a dorado.

## 1.3.491
- Zeus: la túnica marcada pasa a un blanco más puro, menos grisáceo (paleta propia zeus_tunic).

## 1.3.490
- Zeus: las zonas de piel marcadas (cara, brazos, mano, orejas y pies), incluidos los píxeles blancos, reciben el color de la piel.

## 1.3.489
- Zeus: pelo y barba un poco más oscuros (paleta propia zeus_hair).

## 1.3.488
- Zeus: piel más morena, de tono mediterráneo (paleta propia zeus_skin).

## 1.3.487
- Zeus: el verde de las hojas de laurel se oscurece un poco (sigue siendo vivo).

## 1.3.486
- Zeus: las hojas de laurel pasan a un verde más brillante y fácil de distinguir (paleta propia zeus_leaf).

## 1.3.485
- Zeus: pies en color piel con sandalias de cuero, broche dorado, barba sin mancha marrón, y los píxeles negros del original vuelven a ser negros.

## 1.3.484
- Tique: los píxeles blancos marcados del eje y el aro de la rueda de la fortuna reciben el color de la madera.

## 1.3.483
- Tique: el cuerno de la cornucopia marcado pasa a color marfil, como el cuerno de una cabra (Amaltea).

## 1.3.482
- Tique: la banda marcada sobre la túnica recibe el morado de la banda en toda su extensión.

## 1.3.481
- Tique: la zona marcada (cara, orejas, cuello, brazo, mano y pie) recibe el color de la piel; los píxeles negros se mantienen.

## 1.3.480
- Tique: todos los píxeles que eran negros en el original vuelven a ser negros.

## 1.3.479
- Tique: la zona marcada de la túnica (pecho y falda) recibe el turquesa de la túnica.

## 1.3.478
- Tique: la zona marcada del pelo recibe el color castaño de su pelo (las orejas quedan fuera).

## 1.3.477
- Tique: túnica turquesa, banda morada, orejas, cuello, mano y pie en color piel; frutas de la cornucopia en colores distintos (manzana, naranja, uva, pera/limón); la rueda de la fortuna con los huecos en blanco.

## 1.3.476
- Tritón: la oreja vuelve a su color anterior (se revierte el cambio de 1.3.475).

## 1.3.475
- Tritón: la oreja marcada pasa a un aguamarina más claro.

## 1.3.474
- Tritón: la zona marcada (cara, cuello y torso) recibe el color de la piel, sin tonos verdes.

## 1.3.473
- Tritón: la zona marcada de la caracola recibe el color rosado del resto de la caracola, sin tonos verdes.

## 1.3.472
- Tritón: manos, cuello y hombro izquierdo pasan a color piel (antes teñidos de rosa de la caracola o de verde azulado); frente con tono de piel.

## 1.3.471
- Pan: la zona marcada del pelo recibe el mismo color que el resto del pelo.

## 1.3.470
- Pan: los cuernos marcados reciben el color marfil del resto de los cuernos.

## 1.3.469
- Temis: el pantalón marcado pasa de azul grisáceo a dorado.

## 1.3.468
- Temis: las zonas marcadas (mandíbula/hombro y junto a la mano) pasan a ser huecos vacíos; los píxeles negros se mantienen.

## 1.3.467
- Temis: la hoja de laurel marcada junto a la oreja izquierda en el mismo verde; el negro se mantiene.

## 1.3.466
- Temis: el cabello marcado (moño, rizos y mechones) con el mismo castaño del resto; el negro se mantiene. Donde se solapaba con el laurel, manda tu marca.

## 1.3.465
- Temis: el pantalón bajo la túnica (zona marcada, abajo a la derecha) en azul grisáceo claro; el negro se mantiene.

## 1.3.464
- Temis: frente, oreja, parte baja de la cara y cuello, mano de la balanza, mano izquierda y los pies marcados con el mismo color de piel; el negro se mantiene.

## 1.3.463
- Temis: la capa sigue exactamente las cinco zonas marcadas (pieza grande izquierda, dos trozos junto al cinturón, tira derecha y dobladillo) en azul; se quitan mis zonas propias de capa y de poste dorado; el negro se mantiene.

## 1.3.462
- Temis: el cinturón (marcado y sus extremos) en dorado; el negro se mantiene.

## 1.3.461
- Temis: la túnica marcada (parte superior con manga, falda y el trozo junto a la mano derecha) en color lino cálido; el negro se mantiene.

## 1.3.460
- Temis: corona de laurel verde, venda de lino crema, cuello y manos con piel, capa azul, cinturón granate, túnica clara, sandalias de cuero, balanza y poste dorados, huecos de los platillos y entre rizos vacíos; el negro del original se mantiene.

## 1.3.459
- Teya: la gema que sostiene pasa de violeta a oro (como si fuese de oro), con brillo claro y sombras ámbar; los destellos siguen en negro.

## 1.3.458
- Teya: los destellos de la gema que sostiene quedan solo con sus píxeles negros (sin tintes); también se quita un borde dorado suelto en el lateral izquierdo de la gema.

## 1.3.457
- Teya: el cinturón pasa de verde esmeralda a azul.

## 1.3.456
- Teya: los tramos marcados de la diadema en plata para que se distingan del pelo; el negro se mantiene.

## 1.3.455
- Teya: el cinturón marcado en verde esmeralda, distinto del resto de colores; el negro se mantiene.

## 1.3.454
- Teya: la túnica marcada en marfil cálido (sombras beige) para que combine con el dorado, el granate y el azul; el negro se mantiene.

## 1.3.453
- Teya: la capa entera (hombro izquierdo, pliegue largo del lado izquierdo y lado derecho) en el mismo granate; el negro se mantiene.

## 1.3.452
- Teya: brazo levantado y mano, barbilla y cuello, cuello del vestido, brazo que cuelga y los pies marcados con el mismo color de piel; el negro se mantiene.

## 1.3.451
- Teya: todos los píxeles negros del original se mantienen negros.

## 1.3.450
- Teya: brazos con piel (el levantado y el que cuelga), pelo rubio uniforme, diadema dorada con gema azul, banda dorada, capa granate, broches dorados, vestido blanco azulado, sandalias de cuero y la gema que sostiene en violeta; negro y contornos intactos.

## 1.3.449
- Tánatos: la oreja/patilla y los detalles de las sandalias marcados toman el color de la piel; el negro se mantiene.

## 1.3.448
- Tánatos: las tres zonas marcadas (hombro izquierdo, hombro derecho y tira junto a la antorcha) quedan como hueco vacío; se mantienen los píxeles negros.

## 1.3.447
- Tánatos: pelo azul noche con degradado, túnica oscura con cinturón más claro, brazos y piernas con la piel pálida, sandalias de cuero, antorcha invertida con mango de madera y llama azul fantasma; alas y todos los píxeles negros del original en negro.

## 1.3.446
- Tetis: la falda marcada en un aguamarina cristalino claro (azul de la capa con un poco más de verde); el negro se mantiene.

## 1.3.445
- Tetis: la parte del vestido y la capa marcadas (corpiño, capa izquierda y trozo derecho) en azul verdoso más azul que verde y algo más oscuro; el negro se mantiene.

## 1.3.444
- Tetis: oreja, mandíbula/cuello, brazo con guante y dedos del asa marcados con el mismo color de piel que el resto; el negro se mantiene.

## 1.3.443
- Tetis: todos los píxeles negros del original se mantienen negros (incluido el contorno).

## 1.3.442
- Tetis: el pelo sigue exactamente los límites marcados (incluidos el mechón del óvalo, el mechón junto al ánfora y los píxeles del borde); el negro se mantiene y el pelo gana al ánfora donde se solapan.

## 1.3.441
- Tetis: todo el pelo marcado con el mismo verde mar (claros, medios y sombras); el negro se mantiene.

## 1.3.440
- Tetis: el ánfora en terracota griega con las bandas onduladas en negro (figuras negras) y el borde oscuro; la boca en rosa.

## 1.3.439
- Tártaro: el pelo marcado (flequillo y los dos mechones laterales) en un marrón cálido oscuro, separado del resto; el negro se mantiene y la corona queda encima.

## 1.3.438
- Tártaro: la corona marcada en la cabeza en dorado suave (claros, medios y sombras); el negro se mantiene.

## 1.3.437
- Tártaro: las dos zonas marcadas a los lados de la puerta (torso y piernas) toman el color del cuerpo (basalto); los huecos y el negro se mantienen.

## 1.3.436
- Tártaro: en la zona marcada junto a los brazos se mantienen los píxeles negros y el resto queda como hueco vacío (se ve el fondo).

## 1.3.435
- Tártaro: la zona delimitada de los brazos (parte alta) toma el mismo color de hierro que las manos y antebrazos; el negro se mantiene.

## 1.3.434
- Tártaro: la puerta vuelve al tono más oscuro (rojizo negro); el montón naranja del fuego es ahora un degradado que se oscurece de abajo hacia arriba.

## 1.3.433
- Tártaro: toda la zona marcada de la puerta (sin el fuego) con el fondo rojizo oscuro.

## 1.3.432
- Tártaro: fondo de la puerta un poco más claro (rojizo oscuro).

## 1.3.431
- Tártaro: la puerta vuelve al fondo oscuro, ahora de un solo tono negro rojizo.

## 1.3.430
- Tártaro: la puerta ya no es negra; degradado de brillo amarillo anaranjado desde el fuego que se oscurece hacia el arco. El contorno sigue negro.

## 1.3.429
- Tártaro: remates de los pilares completos en rojo anaranjado de brasa (chimeneas).

## 1.3.428
- Tártaro: ojos marcados de nuevo en naranja brasa.

## 1.3.427
- Tártaro: todos los píxeles negros del original se mantienen negros (contornos, ojos y puerta).

## 1.3.426
- Tártaro: cuello marcado con el mismo color que la cara.

## 1.3.425
- Tártaro: colores nuevos (basalto violáceo, acero en los puños, cara de piedra calcinada, ojos y fuego del abismo en brasa, remates de las chimeneas al rojo).

## 1.3.424
- Talos: los píxeles negros del original se mantienen negros (contornos).

## 1.3.423
- Talos: los toques verdes de óxido se degradan de verde a bronce hacia los bordes (menos fuertes).

## 1.3.422
- Esfinge: collar marcado en dorado; negros se mantienen.

## 1.3.421
- Esfinge: alas con un ligero tono amarillo de lino.

## 1.3.420
- Esfinge: alas marcadas en un tono más claro; blancos y negros se mantienen.

## 1.3.419
- Esfinge: zona marcada junto a la diadema en el color del pelo.

## 1.3.418
- Esfinge: diadema dorada y bandas del tocado en dorado y azul lapislázuli, como el nemes egipcio.

## 1.3.417
- Esfinge: cara marcada en color piel (oscuros más oscuros); negros se mantienen.

## 1.3.416
- Esfinge: pelo marcado en el marrón del pelo de Rea, un poco más oscuro; negros se mantienen.

## 1.3.415
- Esfinge: pelo (nemes) en marrón caoba, conservando las bandas doradas; ojos y boca en marrón oscuro.

## 1.3.414
- Selene: túnica marcada en blanco azulado claro, sombras más oscuras; negros se mantienen.

## 1.3.413
- Selene: broche en dorado; negros se mantienen.

## 1.3.412
- Selene: cara, cuello y brazos marcados en color piel (más oscuro en los grises oscuros); negros se mantienen.

## 1.3.411
- Selene: capa marcada en azul medianoche; blancos y negros se mantienen.

## 1.3.410
- Selene: pelo rubio plateado (antes azul noche); el vestido recupera sus sombras en gris azulado claro en vez de teñirse de rubio.

## 1.3.409
- Seiren: adorno rojo de la cabeza vuelve al rojo.

## 1.3.408
- Seiren: adorno rojo de la cabeza en el azul verdoso del sujetador.

## 1.3.407
- Seiren: solo los píxeles blancos originales de las uñas quedan blancos; el resto de la zona marcada recupera su color.

## 1.3.406
- Seiren: uñas de las patas marcadas en blanco.

## 1.3.405
- Seiren: la pluma amarilla de la cabeza pasa al azul verdoso del ala.

## 1.3.404
- Seiren: piernas de plumas en el degradado azul verdoso a verde del ala; hierbas del agua en verde.

## 1.3.403
- Seiren: roca marcada en gris piedra cálido, con todas las zonas marcadas del mismo color.

## 1.3.402
- Seiren: castaño del pelo un poco más oscuro.

## 1.3.401
- Seiren: pelo marcado en castaño medio claro (se mantienen los píxeles rojos marcados antes).

## 1.3.400
- Seiren: lira marcada completa en dorado (se quita el rojo que se mezclaba por la izquierda).

## 1.3.399
- Seiren: zonas marcadas (cara, cuello, brazos) en color piel, con los píxeles oscuros un poco más oscuros.

## 1.3.398
- Seiren: zona marcada del sujetador en el azul verdoso claro del inicio del ala.

## 1.3.397
- Seiren: ala marcada en degradado de azul verdoso (hombro) a verde (puntas); píxeles blancos se mantienen y los oscuros van más oscuros.

## 1.3.396
- Seiren: las tres plumas marcadas de la cabeza en amarillo (arriba), naranja (centro) y azul (abajo).

## 1.3.395
- Seiren: píxeles marcados de la cabeza en el rojo del pelo de Harpyia (más oscuro / más claro según el gris).

## 1.3.394
- Seiren: pelo marrón oscuro; alas claras, blancas en las puntas y verde azulado suave arriba.

## 1.3.393
- Seiren: roca gris, plumas de la cabeza en azul, naranja y amarillo con puntas rojas, sujetador rojo anaranjado.

## 1.3.392
- Seiren: colores de sirena (pelo verde azulado, alas azul mar, vestido coral, roca azul, garras doradas, agua).

## 1.3.391
- Escila: aletas-oreja en el lila-violeta de los hocicos de los lobos.

## 1.3.390
- Escila: aletas-oreja en lavanda.

## 1.3.389
- Escila: aletas-oreja en azul claro.

## 1.3.388
- Escila: pelo en azul en lugar de violeta; el sujetador vuelve a su color original (marrón claro).

## 1.3.387
- Escila: sujetador en azul turquesa claro, luminoso y brillante (playa tropical).

## 1.3.386
- Escila: pelo violeta más claro para que se distingan los píxeles de detalle.

## 1.3.385
- Escila: aletas-oreja en rosa rojizo anaranjado y sujetador en azul marino, dentro de los límites marcados.

## 1.3.384
- Sátiro: el casco izquierdo ahora tiene el mismo color gris hierro que el derecho.

## 1.3.383
- Huevos de oro: color dorado, estrella blanca y cinta con estilo de ánfora griega (terracota y figuras negras).
- Siluetas "?" de dioses sin descubrir: ahora de arcilla, plata u oro según su nivel (`locked_clay/silver/gold`).

## 1.3.382
- Rea: la parte marcada al final de la banda diagonal (junto al león) en el verde de la banda.

## 1.3.381
- Rea: el broche del hombro en dorado.

## 1.3.380
- Rea: las manos marcadas (izquierda junto al tamboril y derecha junto a la banda) en color de piel, ajustado a los límites marcados.

## 1.3.379
- Rea: la banda diagonal verde recupera los pliegues del original: los grises 96 y 176 del dibujo ahora dan dos verdes (oscuro y medio) en lugar de uno plano (paleta sash_green, 2,116 casillas).

## 1.3.378
- Rea: la zona marcada del vestido es la túnica dorada (no la banda verde): ahora del mismo dorado que la franja de la túnica (paleta tawny).

## 1.3.377
- Rea: la franja del vestido marcada, exactamente del verde oscuro del resto de la túnica (green_dim con base = sombra), sin tono intermedio.

## 1.3.376
- Rea: la banda verde que cruza el pecho recupera sus sombras y gradientes originales (en 1.3.374 se había pintado de piel por error: 28 filas quitadas); la franja clara del vestido marcada ahora en el verde de la túnica (paleta green_dim, mantiene los grises como tonos).

## 1.3.375
- Rea: dos mechones de pelo marcados (junto al hombro derecho y bajo el tamboril) en el color del pelo.

## 1.3.374
- Rea: oreja, cuello y mano marcados, ahora en color de piel.

## 1.3.373
- Rea: la parte marcada del parche del tamboril en lino claro, igual que el resto del parche.

## 1.3.372
- Rea (revisión propia): el pelo de los lados ya no sale teñido de verde; lo que sostiene es un tamboril (tympanon, su atributo): parche de lino claro, cuerpo de madera, y la mano en piel; el león con pelaje leonado, melena marrón más oscura (paleta mane) y borla de la cola igual (antes la melena salía verde).

## 1.3.371
- Prometeo: la parte marcada del mango de la antorcha en el color de madera del resto.

## 1.3.370
- Prometeo: la túnica completa (tira del hombro y falda, zona marcada) en el marrón de la túnica (paleta tunic_brown), ya no de lino.

## 1.3.369
- Prometeo: la bola de arcilla de su mano en rojo arcilla (paleta clay_red), más rojizo que la piel y que la túnica marrón.

## 1.3.368
- Prometeo: los pantalones (zona marcada, piernas) con el mismo color de lino que el resto.

## 1.3.367
- Prometeo: el hueco entre la antorcha/brazo y la cabeza queda vacío (blanco) en vez de teñido de piel; la falda de lino empieza bajo el cinturón (antes se cortaba recto a media falda en marrón); el cinturón en marrón.

## 1.3.366
- Poseidón: la falda (zona marcada) pasa en degradado vertical del azul oscuro de la falda, arriba, al azul claro de las olas, abajo (16 paletas skirt_grad_0..15).

## 1.3.365
- Poseidón: zona marcada entre el broche y el brazalete, ahora hueco vacío (blanco).

## 1.3.364
- Poseidón: partes marcadas del broche y el brazalete del brazo, en dorado.

## 1.3.363
- Poseidón: las orejas en color de piel.

## 1.3.362
- Poseidón: lo marcado (mechones de pelo y bigote) con la paleta del pelo/barba; los grises claros dan el tono claro del bigote.

## 1.3.361
- Poseidón: lo marcado (mejillas, torso, zona junto a la mano) en color de piel, respetando la marca tal cual.

## 1.3.360
- Poseidón: el hueco entre el cetro y el cuerpo (y bajo el brazo) queda vacío/transparente en vez de teñido de marrón. Entre la falda y las olas hay ahora una transición en dos franjas (paletas hem_blue_a/b) en lugar de un corte duro.

## 1.3.359
- Ponto: la franja diagonal de la cintura completa (no solo parte) en azul agua.

## 1.3.358
- Ponto: píxeles de la cintura teñidos de verde azulado, ahora del color del agua.

## 1.3.357
- Ponto: la cola del pez (abajo a la izquierda, bajo el brazo) también en naranja.

## 1.3.356
- Ponto: el pez que sostiene, en tonos naranja (vientre claro, lomo naranja, aletas oscuras) para distinguirlo del pelo (verde azulado) y de las olas (azul).

## 1.3.355
- Ponto: dos zonas marcadas de piel (junto a la oreja y en el cuello/hombro) en el color del resto de la piel.

## 1.3.354
- Ponto: los píxeles claros de la barba, aún más oscuros (piel oscura #c48c63).

## 1.3.353
- Ponto: de los píxeles marcados de la barba, los claros ("vacíos", gris 255) en color de piel un poco más oscuro; el marrón de la barba se queda. (1.3.352 no cambiaba nada visible.)

## 1.3.352
- Ponto: la barba marcada (verde) en el color del resto de la barba.

## 1.3.351
- Ponto: las zonas marcadas del pelo (sobre la corona, borde superior y a los lados de la cara) en el color del resto del pelo.

## 1.3.350
- Ponto: los dedos marcados (antes verdes) en el color de la piel.

## 1.3.349
- Ponto: la franja marcada de la frente (verde) en el marrón de la franja de piel oscura que tiene debajo.

## 1.3.348
- Ponto: el brazo y la mano que sostienen el pez, en el color de la piel de la cara.

## 1.3.347
- Olympus: la biblioteca de Aleph para elegir libro ahora se ve al momento (las pantallas de Olympus se cierran mientras tanto y vuelven, con la incubadora, al elegir libro o al pulsar Atrás). Antes quedaba detrás de Olympus. `Board:pickBook` acepta `on_cancel`.

## 1.3.346
- Olympus: al tocar un hueco vacío de la incubadora se abre la biblioteca de Aleph con los libros que estás leyendo (en lugar del explorador de archivos de KOReader); tocar un libro lo pone en la incubadora, Atrás lo deja. Hace falta la copia de Olympus (color) 1.3.346. Nuevo `Board:pickBook` y `Browser:startPick`, que cualquier plugin puede usar.
- Olympus: el icono del templo (logo_96) ahora tiene color.

## 1.3.345
- Febe: los píxeles manchados de amarillo en el borde de la figura (cara, mano, luna, túnica, capa) vuelven al color de su zona.

## 1.3.344
- Febe: las tres zonas marcadas de la capa (hombro izquierdo, borde derecho y franja izquierda) en el azul noche del resto de la capa.

## 1.3.343
- Febe: los trazos marcados de la banda diagonal y su arranque en el color lila del resto de la banda.

## 1.3.342
- Febe: las zonas marcadas de la túnica (falda izquierda, parte baja y trozos del lado derecho) en el color de la túnica, con sus sombras.

## 1.3.341
- Febe: los píxeles marcados en verde sobre el pelo vuelven al color del pelo (rubio, con sus luces y sombras).

## 1.3.340
- Febe: zonas marcadas de la corona de laurel en verde oliva como el resto.

## 1.3.339
- Febe: corona de olivo solo en las hojas (ya no tiñe el pelo), piel marcada en color de la cara, capa azul noche y banda diagonal lila.

## 1.3.338
- Perséfone: manchas verdes del vestido corregidas; sandalias en cuero.

## 1.3.337
- Perséfone: frente y brazo marcados en color de piel.

## 1.3.336
- Perséfone: banda de la falda en un rojo más oscuro.

## 1.3.335
- Perséfone: banda de la falda un poco más roja.

## 1.3.334
- Perséfone: banda de la falda marcada en rojo anaranjado.

## 1.3.333
- Perséfone: vestido marcado en rosa anaranjado claro.

## 1.3.332
- Perséfone: cáliz de la granada en dorado.

## 1.3.331
- Perséfone: granada marcada en rojo granada con cáliz marrón.

## 1.3.330
- Perséfone: brazos y oreja marcados en color de piel.

## 1.3.329
- Perséfone: hojas de la corona marcadas en verdes según las sombras del original.

## 1.3.328
- Perséfone: flores marcadas en rojo anaranjado.

## 1.3.327
- Perséfone: pétalos de las flores marcadas en el rosa claro de las flores del pelo.

## 1.3.326
- Orthrus: lenguas marcadas en rojo (tonos claros rosados, oscuros rojos).

## 1.3.325
- Urano: túnica vuelve a su azul anterior; la pieza del cuello pasa al mismo color que la falda.

## 1.3.324
- Urano: túnica marcada (cuello y falda) en azul más claro.

## 1.3.323
- Urano: broche en dorado.

## 1.3.322
- Urano: orejas y manos en color de piel; estrellas en blanco.

## 1.3.321
- Océano: las canas pasan a un castaño algo más claro.

## 1.3.320
- Océano: pelo y barba en castaño cenizo con los mismos degradados; las zonas más claras quedan como canas.

## 1.3.319
- Océano: objeto marcado junto a la mano en cuero.

## 1.3.318
- Océano: zona marcada de la mano en el color de piel.

## 1.3.317
- Océano: hueco marcado junto a la mano convertido en transparente.

## 1.3.316
- Océano: puntas azules bajo la barba marcadas en el color de la barba.

## 1.3.315
- Océano: broche en dorado.

## 1.3.314
- Océano: banda diagonal marcada en azul claro.

## 1.3.313
- Océano: espirales de la serpiente marcadas en el verde de su cabeza.

## 1.3.312
- Océano: túnica en tonos lino/crema que conservan los distintos grises (ya no es blanco puro).

## 1.3.311
- Océano: túnica marcada en blanco.

## 1.3.310
- Océano: oreja en el color de piel.

## 1.3.309
- Océano: brazos y pies marcados en el color de piel de la cara.

## 1.3.308
- Océano: pelo y barba en blanco.

## 1.3.307
- Océano: cuernos en color pinza de cangrejo (coral) y serpiente marina toda en verde.

## 1.3.306
- Nix: zona marcada (manos y falda) en un tono más claro.

## 1.3.305
- Nix: bloque oscuro marcado tras la luna en el color de la capa.

## 1.3.304
- Nix: pelo marcado en negro cenizo, distinguible de la capa.

## 1.3.303
- Nix: mechones de pelo marcados en marrón muy oscuro casi negro.

## 1.3.302
- Nix: estrellas en blanco (sin tocar el resto).

## 1.3.301
- Nix: revertidos los cambios de 1.3.300 (pelo marrón y estrellas blancas); vuelve al coloreado anterior. Lo que parecía pelo es la capa.

## 1.3.300
- Nix: pelo marrón oscuro (antes se confundía con el fondo azul noche) y estrellas blancas.

## 1.3.299
- Nike: contornos de alas/brazo restaurados (negro azulado / gris oscuro), sin verde ni gris claro.

## 1.3.298
- Nike: zona marcada junto a la rama convertida en hueco transparente.

## 1.3.297
- Nike: píxeles marcados sobre el cinturón en el color de la túnica.

## 1.3.296
- Nike: banda dorada (zonas marcadas: cinta y lazo) en el dorado del cinturón.

## 1.3.295
- Nike: zonas marcadas (escote y falda izquierda) en el color de la túnica.

## 1.3.294
- Nike: ojos completos en marrón oscuro (antes quedaban partes grises/azuladas).

## 1.3.293
- Nike: píxeles grises marcados corregidos: ojos marrón oscuro, pelo castaño y brazos en piel.

## 1.3.292
- Nike: píxeles marcados del pelo (diadema/corona) en dorado.

## 1.3.291
- Nike: tallo de la rama (zona marcada) en marrón ligeramente cenizo.

## 1.3.290
- Nike: hojas y laurel (zonas marcadas) en verde laurel.

## 1.3.289
- Nike: alas (zonas marcadas) en blanco azulado de ala.

## 1.3.288
- Nike: brazos, piernas y pies (zonas marcadas) en color piel.

## 1.3.287
- Nike: alas blanco azulado, vestido crema, cinturón dorado, vara marrón, laurel y palma verdes; cabeza (pelo/piel) delimitada.

## 1.3.286
- Nereida: falda/cola (zona marcada) unificada en verde mar y azul mar de su falda.

## 1.3.285
- Nereida: píxeles marcados junto a la concha en el color de su pelo.

## 1.3.284
- Nereida: brazo (zona marcada) en color piel.

## 1.3.283
- Némesis: platillo de la balanza y mango de la espada (zonas marcadas) en dorado.

## 1.3.282
- Némesis: hojas de laurel (zonas marcadas) en el verde de la corona.

## 1.3.281
- Némesis: manga (zona marcada) en el color de la túnica.

## 1.3.280
- Némesis: partes marcadas (escote, pliegues, dobladillo) en blanco de túnica, sin violeta.

## 1.3.279
- Némesis: cinturón (zona marcada) en cuero.

## 1.3.278
- Némesis: partes marcadas de la banda diagonal en el violeta de la banda.

## 1.3.277
- Némesis: interior de los platillos de la balanza (zonas marcadas) como huecos transparentes.

## 1.3.276
- Némesis: manos y pie marcados en color piel; sandalia en cuero.

## 1.3.275
- Némesis: zonas marcadas de piel completas (incluye píxeles blancos internos).

## 1.3.274
- Némesis: zonas marcadas (manos, brazos, cuello, oreja) en color piel.

## 1.3.273
- Némesis: pelo, corona de laurel, diadema dorada, túnica blanca y brazos corregidos.

## 1.3.272
- Náyade: zonas marcadas (agua y hojas) convertidas en huecos transparentes.

## 1.3.271
- Náyade: ánfora (toda la zona marcada) en marrón cenizo.

## 1.3.270
- Náyade: ánfora (zona marcada) en terracota de ánfora griega.

## 1.3.269
- Náyade: mechones marcados del pelo en el azul claro de las zonas claras.

## 1.3.268
- Náyade: zonas marcadas (cuello, mano, piernas) con el color de su piel.

## 1.3.267
- Morfeo: tallos de las amapolas (zonas marcadas) en verde.

## 1.3.266
- Morfeo: amapolas (zonas marcadas) en rojo de amapola.

## 1.3.265
- Morfeo: manos (zonas marcadas) con el color de la piel.

## 1.3.264
- Morfeo: sobretúnica (zona marcada) en azul cenizo más claro.

## 1.3.263
- Morfeo: zona marcada del pelo (bajo la cara) en color de pelo.

## 1.3.262
- Morfeo: zona marcada del ala en los colores del ala.

## 1.3.261
- Morfeo: pierna y pies en piel, sandalias de cuero.

## 1.3.260
- Morfeo: zona marcada junto al ala transparente (hueco).

## 1.3.259
- Morfeo: túnica azul cenizo, laurel verde, manos en piel, burbujas de sueño en azul pálido.

## 1.3.258
- Mnemósine: zona marcada del agua (abajo) en azul.

## 1.3.257
- Mnemósine: píxeles verdes marcados corregidos (frente y oreja a piel, borde izquierdo a pelo).

## 1.3.256
- Mnemósine: zonas marcadas del manuscrito en color marfil del libro.

## 1.3.255
- Mnemósine: túnica en verde más claro; zonas marcadas (manga/brazo y pliegues) en color túnica.

## 1.3.254
- Mnemósine: zonas marcadas de la corona de laurel en verde laurel.

## 1.3.253
- Mnemósine: zonas marcadas (parte alta y lado izquierdo) en color de pelo.

## 1.3.252
- Mnemósine: manos y oreja en color piel.

## 1.3.251
- Mnemósine: pelo rubio rojizo, laurel verde, rocas grises, plantas verdes, arroyo azul, túnica verde oscuro.

## 1.3.250
- Metis: contorno marcado junto al bajo de la capa devuelto a su color original (oscuro).

## 1.3.249
- Metis: zonas marcadas del hombro/capa en azul de capa.

## 1.3.248
- Metis: zona marcada de la mano en color piel.

## 1.3.247
- Metis: partes marcadas de la túnica en color túnica.

## 1.3.246
- Metis: zona marcada de la capa/pelo derecho en color de pelo.

## 1.3.245
- Metis: laurel verde, copa dorada, capa azul, túnica blanca, mano/brazo en piel, broche dorado, pelo sin derrames, pies y sandalias.

## 1.3.244
- Medusa: píxeles marcados entre el pelo y el escudo transparentes.

## 1.3.243
- Medusa: cuello, brazo y tobillos marcados en el color de la piel de la cara.

## 1.3.242
- Medusa: los dos broches marcados (hombros) en dorado, con la forma marcada.

## 1.3.241
- Medusa: túnica blanca, cinturón marrón, broches dorados.

## 1.3.240
- Medusa: sandalias de cuero (antes doradas) y pies en color piel.

## 1.3.239
- Medusa: zonas marcadas (cuello, hombro, piernas) en color piel.

## 1.3.238
- Ladón: píxeles marcados junto a la manzana transparentes (huecos).

## 1.3.237
- Ladón: hoja bajo la manzana sin derrame dorado.

## 1.3.236
- Ladón: hojas marcadas en verde propio (distinto del dragón).

## 1.3.235
- Ladón: tramos marcados del tronco en color de tronco.

## 1.3.234
- Cronos: píxeles marcados en el reloj de arena transparentes (huecos).

## 1.3.233
- Cronos: píxeles marcados junto al reloj de arena en color de pelo.

## 1.3.232
- Cronos: píxeles grises/blancos marcados en la cara pasan a color piel.

## 1.3.231
- Cronos: zona marcada junto al hombro derecho en color de pelo (no dorado).

## 1.3.230
- Cronos: tramo marcado de la hoja de la hoz en gris metálico (no madera).

## 1.3.229
- Cronos: túnica roja; dorado del hombro acotado (ya no mancha barba, pelo ni túnica); mango de la hoz en madera; línea gris bajo la corona en dorado.

## 2026-11-29 — 1.3.228 Olympus: Cronos, derrames de barba, reloj, manos y pies

  - Beard: the tip (x108-160,y126-158) and the white hair on the left (x78-100,y86-125) are `whitehair` (greys 255/176); they were spilling purple.
  - Hourglass (x187-236,y88-143): frame (grey 96) `wood`, sand (176) `gold`, glass (255) new palette `glass`. The shoulder gold now stops at x187 (it ran into the hourglass).
  - Hands: left (x58-82,y121-149) and right (x194-227,y143-162) are skin.
  - Feet and sandals: 176 skin (x86-112 and 155-186, y227-236), 96 leather around them.
  - All pinned, so the snap never recolours them.

## 2026-11-29 — 1.3.227 Olympus: Iris, ala derecha (banda marcada)

  - Marked strip in the right wing (x145-199,y82-101, left grey-beige by the 1.3.222 amphora arc) takes the rainbow band of its row (green 82-100, blue from 100), pinned, greys 255/176/96.

## 2026-11-29 — 1.3.226 Olympus: Iris, tres flores y sin verde

  - The three marked flowers on the left of the crown (x70-95,y8-55, split by rows at y24 and y40) are light blue, violet and orange (new palettes `iris_flower_blue/violet/orange`; 255/176 as white_body, 96 normal), pinned.
  - All the green leaf runs added to the crown in 1.3.210 are removed (those pixels fall back to the hair brown).

## 2026-11-29 — 1.3.225 Olympus: Iris, diadema blanca

  - The two marked arcs of the diadem (x88-157,y14-44) are white (`iris_white`, pinned, greys 255/176/96).

## 2026-11-29 — 1.3.224 Olympus: Iris, centro de la diadema dorado

  - The marked centre of the crown (x124-142,y14-24) is `gold` (255/176 as white_body, 96 normal), pinned per-row rects.

## 2026-11-29 — 1.3.223 Olympus: Iris, arcoíris completo saliendo de la ánfora

  - Engine (`aleph_olympus_colour.lua`): a region can carry `fill = true`; it then also claims the background white inside it (until now white touching the border was always transparent).
  - Iris: the rainbow stream (x155-217,y113-219) is six equal bands per row (red, orange, yellow, green, blue, violet, `fill = true`), so the white gap between its stripes is coloured too; 255 pixels come out as the light tone of their band. Replaces the earlier column rects that only matched the old bands.

## 2026-11-29 — 1.3.222 Olympus: Iris, arco del borde de la ánfora

  - Second marked arc of the amphora edge (x146-179,y93-124) is `vase_grey` too; pinned per-row rects, greys 255/176/96. Its top rows replace some wing light-green pixels, as marked.

## 2026-11-29 — 1.3.221 Olympus: Iris, borde de la ánfora

  - Marked strip (x148-155,y114-137) is part of the amphora edge: `vase_grey` like the rest of the jar, pinned, greys 255/176/96.

## 2026-11-29 — 1.3.220 Olympus: Iris, ala derecha

  - Marked wing piece (x145-179,y84-108, which the hair rect or fallback had painted brown/skin) now takes the rainbow band of its row (green 82-100, blue 100-118), pinned per-row rects, greys 255/176/96.

## 2026-11-29 — 1.3.219 Olympus: Iris, centro de la jarra es vestido

  - The centre blob of the ring (x88-103,y141-155) is dress again (`iris_white`, pinned, greys 255/176/96); the ring around it stays `vase_grey`.

## 2026-11-29 — 1.3.218 Olympus: Iris, jarra marrón grisáceo

  - Reverted 1.3.217 (flat clay over the whole vase). The marked curl, the centre blob and the leftover ellipse bits now share one brownish-grey palette `vase_grey` (white_body, so 255 = base, 176 = shade, 96 = darker). No clay left on the vase.

## 2026-11-29 — 1.3.217 Olympus: Iris, ánfora toda de arcilla

  - The whole amphora (ring ellipse + marked curl + the centre blob I had made white in 1.3.214) is one flat terracotta (`amphora_flat`), pinned per-row rects over everything, greys 255/176/96. The centre no longer reads grey-brown.

## 2026-11-29 — 1.3.216 Olympus: Iris, ánfora de un solo color

  - The marked curl of the amphora (1.3.215) used the full amphora palette, so its dark-grey pixels came out dark brown and its light ones pale. It now uses `amphora_flat` (all three greys the same terracotta), so it matches the ring.

## 2026-11-29 — 1.3.215 Olympus: Iris, ánfora completa

  - The marked curl (x79-129,y127-165: the outer ring/handle of the vase and its tail towards the hand) is amphora terracotta; pinned per-row rects, greys 255/176/96.

## 2026-11-29 — 1.3.214 Olympus: Iris, centro de la vasija es túnica

  - The inner blob of the ring at the hip (x88-103,y142-156) is robe (white, pinned `iris_white`), not part of the amphora.

## 2026-11-29 — 1.3.213 Olympus: Iris, pies y sandalias

  - Marked feet (x98-128,y218-237): greys 255/176 skin, grey 96 leather (straps and soles), same split as Hypnos. Pinned per-row rects.

## 2026-11-29 — 1.3.212 Olympus: Iris, túnica blanca solo en lo marcado

  - Robe = exactly the zones the user marked (skirt x52-143,y148-224 and the neckline straps x102-135,y95-120), white (new palette `iris_white`; `iris_robe` removed), pinned per-row rects, greys 255/176/96.
  - Everything unmarked that I had called robe (right torso x120-150,y112-150, wrist patch) is skin again.

## 2026-11-29 — 1.3.211 Olympus: Iris, mecha de pelo marcada

  - The lock hanging down the left (x65-83,y108-136, previously wing violet/blue) is hair: pinned brown per-row rects, greys 255/176/96.

## 2026-11-29 — 1.3.210 Olympus: Iris, corona con hojas verdes y flores de colores

  - Crown: each enclosed blossom pocket gets its own colour (pink, yellow, lilac, cream, coral, blue; new palettes `blossom_*`), and many more leaf bits (components up to 150 px inside the crown area) are `laurel` green. Pinned per-row rects.

## 2026-11-29 — 1.3.209 Olympus: Iris, brazo, túnica y vasija redelimitados

  - Anatomy re-read from the outlines: the bare chest (V neckline) and the bent left arm (shoulder x84-100, forearm across to the hand at x127,y145) are skin as one polygon; the tunic is everything else (right side x120-150,y112-150 and the skirt), plus a grey wrist patch and the red edge line at x145 now robe.
  - Vase: ellipse centre (93,153), rx14.5 ry15.5 (was rx17, spilling into the tunic), terracotta `amphora`, greys 255/176/96.

## 2026-11-29 — 1.3.208 Olympus: Iris, pelo, túnica, corona y ánfora

  - Hair no longer takes the wing rainbow: hair rect is now x63-166 (was 75-191, which also painted the right wing brown).
  - Robe: new palette `iris_robe` (pale periwinkle) from y114 down (bodice, skirt and the left hem x46-70); the skin rect stops at y114 (was 132, which turned the bodice skin-coloured) and only the hands (x98-126,y128-145) stay skin.
  - Flower crown: enclosed white pockets are `blossom` pink, small leaf bits are `laurel` green (pinned per-row rects).
  - Vase at the hip (ellipse centre 94,153) is terracotta `amphora`.

## 2026-11-29 — 1.3.207 Olympus: Iapetus, piel en el brazo derecho

  - The spot at x113-123,y140-148 (top of the right arm, which I had painted crimson) is skin; pinned per-row rects, greys 255/176/96.

## 2026-11-29 — 1.3.206 Olympus: Iapetus, píxeles sueltos marcados

  - Eight marked spots, pinned per-row rects: hair (3 spots on the fringe/left side) brown; hand edge (x35-40,y125-129) skin; spot beside the right arm (x113-117,y140-146) crimson; tunic grey patches (x92-114,y168-195, grey 255 only) earth; boot corner (x123-128,y229-234) leather.

## 2026-11-29 — 1.3.205 Olympus: Iapetus, capa de nuevo carmesí y capa en hombros y costado

  - Cape back to `crimson` (palette `cape_red` removed). Three zones marked by the user are cape too: collar/left shoulder (x54-78,y113-128), right shoulder (x96-131,y119-146) and the strip down the left side (x42-63,y149-206). Pinned per-row rects, greys 255/176/96.

## 2026-11-29 — 1.3.204 Olympus: Iapetus, capa roja

  - The whole cape (x118-163, y125-222) now uses the new palette `cape_red` (a true red; the old crimson read as dark burgundy). Greys 96/176 only; outlines stay dark.

## 2026-11-29 — 1.3.203 Olympus: Iapetus, horizonte y agua naranja oscuro

  - Horizon band (`horizon_red`, name kept) and reflection (`sun_reflect`) are now darker orange than the sun.

## 2026-11-29 — 1.3.202 Olympus: Iapetus, horizonte rojo y reflejo amarillo

  - Horizon band (palette `horizon_red`) is now red; the reflection stripes (`sun_reflect`) are yellow instead of amber.

## 2026-11-29 — 1.3.201 Olympus: Iapetus, sol poniente y reflejo en el agua

  - The shape beside Iapetus is a setting sun over water: disc and stripes (y44-145) are now golden (`sun`), the dark horizon band (y145-151) is sea blue (`sea`), and the reflection stripes below (y151-186) are soft amber (`sun_reflect`). All pinned. A stray grey pocket in the reflection is filled.

## 2026-11-29 — 1.3.200 Olympus: Iapetus, brazos, piernas y sandalias

  - Right arm (x106-128,y146-176) and left forearm (x40-60,y126-150) are skin; the lower legs (x60-80 and x98-120, y199-216) are skin; the boots (y216-241) are now leather sandals (straps/soles leather brown, bare foot parts skin) instead of dark blue-grey.

## 2026-11-29 — 1.3.199 Olympus: Iapetus, huecos vacíos, sol y manos

  - Empty space: six enclosed white pockets that had been painted spear-wood brown (between the spear and the body, beside the legs, etc.) are now transparent (`clear`, exact by component).
  - Sun: the stripes that had turned crimson where they met the cape are orange again, and the stripe starts beside the head are orange too.
  - Hands on the spear and the ear are skin; the crimson of the cape no longer reaches the right boot.

## 2026-11-29 — 1.3.198 Olympus: Hypnos, amapolas sin violeta y tallo colgante verde

  - The hanging stalk below the right hand (x148-154,y167-176, marked by the user) is green.
  - Violet specks inside the poppies (highlights that had fallen back to the robe colour) removed: petal highlights red, stalk highlights green (new palette `stem_dim`); the purple fringe under the flower base is now dark green.

## 2026-11-29 — 1.3.197 Olympus: Hypnos, mano izquierda en el color de la cara

  - The left hand/fist at the end of the left sleeve (x69-90,y121-141) now uses the face colour too (traced from the user's mark).

## 2026-11-29 — 1.3.196 Olympus: Hypnos, piel del color de la cara

  - Ear, both forearms/hands and the feet now use the face's own colour (`pale`) instead of the tan skin I had used; the arms (left x71-92,y115-145; right x135-166,y123-162) and the feet follow the user's marks.

## 2026-11-29 — 1.3.195 Olympus: Hypnos, tallos, laurel, oreja, pies, túnica

  - Poppy stems green (new palette `stem`, six pinned patches along the stalks).
  - Laurel crown green (`laurel`; the hair flowers I had made lilac are the laurel leaves): left cluster, two on the right and the one at the top.
  - Left ear (x64-84,y79-93) now skin.
  - Feet: skin with leather sandal straps (the dark grey bands), both feet.
  - Right hand (x153-169,y137-157) skin.
  - Robe lighter: new palette `robe_lilac` (soft lavender-indigo) instead of the dark indigo.

## 2026-11-29 — 1.3.194 Olympus: Hypnos, adornos del pelo lila

  - The hair flowers (left cluster x58-86,y28-52 and two on the right x129-150,y29-41) were a mix of blue-grey and lavender; all are now the same lilac (new palette `lilac`, pinned). Rest of Hypnos reviewed (charcoal hair, pale face, white wing, indigo robe, red poppies, dark boots): unchanged.

## 2026-11-29 — 1.3.193 Olympus: Hyperion, cuello de la túnica y piel

  - Two golden patches at the neckline: the left one (x100-109,y131-141) belongs to the robe and is now bone white; the right one (x125-131,y132-138) is skin. Pinned regions traced from the marks.

## 2026-11-29 — 1.3.192 Olympus: Hyperion, sandalias de cuero

  - Sandal straps and soles (columns 86–152, rows 221–239, grey and dark-grey parts) are now leather brown (new palette `leather`); the toes stay skin and the robe's bone white is untouched.

## 2026-11-29 — 1.3.191 Olympus: Hyperion, túnica blanco hueso

  - The robe was cool blue-grey white with olive/gold stripes on its dark folds; it is now bone white (new palette `bone`) with warm grey-beige folds, all of it (the dark folds that showed gold are now fold shadow). The robe's region no longer reaches into the capes, so they stay orange.

## 2026-11-29 — 1.3.190 Olympus: Hyperion, más piel (brazo derecho y pies)

  - The strip of the right arm between the tunic and the hand (x143-149,y161-176) and the toes of the left sandal (x87-97,y230-234) were still tunic grey/green-less patches; now skin (pinned `!skin`, traced from the marks).

## 2026-11-29 — 1.3.189 Olympus: Hyperion, banda roja y broche dorado

  - The sash across the chest (and the strip over the shoulder) is now red (new palette `sash_red`) and the round brooch at the shoulder is gold (`gold`), as the user marked. Pinned regions, traced from the marks.

## 2026-11-29 — 1.3.188 Olympus: Hyperion, restos dorados del pelo

  - Four small patches of the fringe and sideburns were still ray-yellow (under the fringe at x106-123,y85-91; left of the face x89-99,y90-97; left sideburn x74-85,y100-115; right x151-159,y89-96); now brown like the rest of the hair (pinned `!hair_gold`).

## 2026-11-29 — 1.3.187 Olympus: Hyperion, trozos del manto

  - Three patches that were grey tunic colour but belong to the cape (the grey piece of the left cape, the right cape's side, and the bit of cape at the bottom of the tunic) now take the cape orange (pinned `!cloak`, traced from the user's marks).

## 2026-11-29 — 1.3.186 Olympus: Hyperion, pelo castaño

  - Hair back to chestnut brown (palette `hair_gold` now brown) so it differs from the golden rays.

## 2026-11-29 — 1.3.185 Olympus: Hyperion, piel de brazos, pecho y pies

  - Both arms and hands, the chest/neck opening under the collar and the toes were tunic white or yellow; they are now skin (pinned `!skin` regions following the areas the user marked on the picture).

## 2026-11-29 — 1.3.184 Olympus: Hyperion, colores en su sitio

  - Hair: all of it is now one golden blond (new palette `hair_gold`, with warm brown strands); before, the top was gold and the fringe brown, with skin-coloured patches inside the hair.
  - Face: skin only on the face (forehead gaps between strands, cheeks, eye surround, ear), not on the hair.
  - Cloaks (both sides): one orange (new palette `cloak`); the right one was dull brown, the left bright orange.
  - Rays, tunic, sash, collar and sandals unchanged.

## 2026-11-29 — 1.3.183 Olympus: Hippocampus, mechón sobre la frente en aqua

  - The patch under the left hair tuft (columns 41–50, rows 31–37), which was coat grey, is now the same aqua as the fins/mane (pinned `!fin_aqua` region).

## 2026-11-29 — 1.3.182 Olympus: Hippocampus, interior de la oreja rosa

  - The inside of the ear (columns 75–81, rows 33–47), which was dark mauve, is now pink (new palette `ear_inner`, pinned region).

## 2026-11-29 — 1.3.181 Olympus: Hippocampus, pelaje junto a la aleta dorsal

  - The patch between the neck and the dorsal fin (columns 89–111, rows 116–139) was teal like the mane; it is now coat colour (white with grey shading). Pinned region (`!snow`) so the colouring cannot turn it back into mane.

## 2026-11-29 — 1.3.180 Olympus: Hippocampus, patas con el color del pelaje

  - Two patches above the hooves (left foreleg, columns 12–31 × rows 144–156, and the second leg, columns 36–48 × rows 164–176) were painted green/black; they now take the coat colour (white with grey shading). Hooves themselves stay black.

## 2026-11-29 — 1.3.179 Olympus: Hippocampus recoloured by part

  - Horse body (head, neck, chest, forelegs) white with grey shading and dark outline; black hooves with their outline; teal mane and crest (including the light specks inside it); aqua fins and tail fin; green scaly belly and tail stem; pink ear. Stray teal/white spots removed.

## 2026-11-29 — 1.3.178 Olympus: Phoenix coloured by grey level

  - Phoenix now follows the greyscale drawing: darkest greys deep red, medium grey orange-red, lightest grey yellow (new palette `phoenix_fire`, same colours family as before). One region for the whole sprite.

## 2026-11-29 — 1.3.177 Olympus: colours rechecked for all 90 characters; blocky patches fixed; regions closed by outlines

  - Every character was reviewed on a contact sheet. The ones with rectangular patches (faces, hair, laurels, dresses) were redone: faces are now tight polygons on the white of the face only, so hair no longer gets skin colour and the other way round.
  - New kind of region in aleph_olympus_paint.lua: `seeds = {x,y,…}` paints the patch that the drawing's outlines close off (laurel leaves, skirts, sandals, capes…). Its polygon, if any, clips it, and the 96 px sprites keep the colour inside that box. Tests: test203.
  - Redone: Aphrodite, Apollo, Atlas, Calliope, Clio, Coeus, Crius, Demeter, Dionysus, Hebe, Helios, Hermes, Hestia, Metis, Nike, Oceanus, Ouranos, Phoebe, Pontus, Prometheus, Rhea, Seiren, Selene, Sphinx, Tethys, Triton, Tyche.
  - The state before this version (1.3.176) is kept so any character can go back to how it was.

## 2026-11-29 — 1.3.176 Olympus: Poseidon, pasada completa
  - Tight face polygon (forehead skin), beard and moustache same teal as hair, trident shaft bronze, left hand and right arm/fist skin, loincloth edges trimmed, gold medallion.

## 2026-11-28 — 1.3.175 Olympus: Poseidon, primera pasada
  - Hair under the shell crown teal instead of mauve band; torso fully skin tone; loincloth fully blue; belt bronze.

## 2026-11-28 — 1.3.174 Olympus: Hera, plumas
  - Four brown patches wrongly on the peacock feathers (columns 49–85 × 134–197 left, 162–176 × 177–196 right) back to feather teal.

## 2026-11-28 — 1.3.173 Olympus: Hera, mechones de pelo
  - Left hair strands (columns 63–98, rows 57–172) and two right strands (145–156 × 92–116, 156–176 × 156–182) now brown like the rest of the hair.

## 2026-11-28 — 1.3.172 Olympus: Hera, cuello y hombro
  - Neck (columns 110–134, rows 117–126), left shoulder (96–106, 131–144) and hand edge (141–150, 145–157) now skin colour.

## 2026-11-28 — 1.3.171 Olympus: Hera, escote y dobladillo
  - Bodice/neckline (columns 96–143, rows 120–143) and left hem (columns 68–92, rows 185–236) now purple like the dress.

## 2026-11-28 — 1.3.170 Olympus: Hera, brazos, vestido, pavo real y granada
  - Arms/hand same colour as face; whole dress purple; peacock eyes (blue centre, gold ring, teal feathers on both sides); held object is a red pomegranate (new palettes peacock_gold, peacock_eye, pomegranate).

## 2026-11-28 — 1.3.169 Olympus: Zeus, túnica
  - Five skin-coloured patches on the tunic (columns 146–181, rows 137–207) now tunic colour.

## 2026-11-28 — 1.3.168 Olympus: Zeus, oreja
  - Ear (columns 177–197, rows 93–114) painted skin.

## 2026-11-28 — 1.3.167 Olympus: Zeus, mano
  - Hand gripping the bolt (columns 36–53, rows 84–107) painted skin.

## 2026-11-28 — 1.3.166 Olympus: Zeus, laurel izquierdo completo
  - Laurel leaf cluster left of the head (columns 77–98, rows 46–76) painted green instead of gold/white.

## 2026-11-28 — 1.3.165 Olympus: Zeus, huecos junto al rayo
  - Two marked areas right of the bolt (columns 68–86, rows 44–103) now transparent.

## 2026-11-28 — 1.3.164 Olympus: Zeus, laurel, piel y huecos
  - Laurel leaves green; face and raised arm skin colour; transparent gaps between bolt, arm and head.

## 2026-11-28 — 1.3.163 Olympus: Arion, restos de crin
  - Five marked leftovers (mane top, mane tip, forelock strip, left tip) now black/dark (pinned mane_black + mane_edge).

## 2026-11-28 — 1.3.162 Olympus: Arion, oreja marrón
  - Reverted the black forelock rectangle of 1.3.161; the second ear (columns 190–210, rows 2–28) is brown. Gap between front legs kept.

## 2026-11-28 — 1.3.161 Olympus: Arion, flequillo negro y hueco entre patas
  - Forelock (columns 176–212, rows 10–44) black; transparent gap between the front legs.

## 2026-11-28 — 1.3.160 Olympus: Arion, crin negra, pelaje marrón claro, cascos oscuros
  - Coat light brown (coat_lbrown) instead of dark brown/navy head; mane and tail black (mane_black); four hooves dark (pinned hoof_black).

## 2026-11-28 — 1.3.159 Olympus: Hippocampus, aletas laterales, oreja y cascos
  - Two fins above the tail painted fin_aqua; inner ear light pink (ear_pink); hooves black (hoof_black).

## 2026-11-28 — 1.3.158 Olympus: Hippocampus, aleta de la cabeza
  - Head fin/mane now uses the same blue/green fin_aqua as the tail fin.

## 2026-11-28 — 1.3.157 Olympus: Hippocampus, cola verde y aleta azul-verdosa
  - Whole tail body green; tail fin blue/green (new palette fin_aqua).

## 2026-11-28 — 1.3.156 Olympus: Talos, sin óxido en la oreja
  - Verdigris patch on the ear removed.

## 2026-11-28 — 1.3.155 Olympus: Talos, óxido verde
  - Verdigris (green rust) patches on the bronze: shoulder/arm shade, knee, hand, feet, ear (new palette verdigris).

## 2026-11-28 — 1.3.154 Olympus: Argus, hueco brazo-cuerpo
  - Transparent gap between the hanging arm and the body (columns 157–170, rows 115–152).

## 2026-11-28 — 1.3.153 Olympus: Argus, esclerótica blanca
  - All eyeballs (enclosed white pockets of the body) now have a white sclera (new palette eyewhite); gap between leg and sceptre was already transparent.

## 2026-11-28 — 1.3.152 Olympus: Scylla, pelo azul marino violáceo
  - Hair tone set between the original indigo and dark violet (violet_hair adjusted).

## 2026-11-28 — 1.3.151 Olympus: Scylla, pelo violeta oscuro
  - Hair changed from indigo-blue to dark violet (new palette violet_hair).

## 2026-11-28 — 1.3.150 Olympus: Ladon, hueco entre barbilla y rama
  - Transparent gap (columns 118–147, rows 77–91) between the chin and the branch.

## 2026-11-28 — 1.3.149 Olympus: Ladon, ramas que cruzan el cuerpo
  - Four more branch segments (marked by user) across the body painted brown.

## 2026-11-28 — 1.3.148 Olympus: Ladon, ramas marrones
  - Tree branches (upper branch with trunk, lower diagonal branch) painted brown, leaves stay green; new palette branch.

## 2026-11-28 — 1.3.147 Olympus: Phoenix, cabeza redondeada
  - Gold/red limit on the head is now a dome following the round head instead of a straight line at row 51.

## 2026-11-28 — 1.3.146 Olympus: Echo, hoja izquierda del laurel
  - Left laurel leaf (columns 44–66, rows 40–61) painted green.

## 2026-11-28 — 1.3.145 Olympus: Echo, corona de laurel
  - Laurel leaves (left x58–96 y10–46, right x138–160 y10–42) painted green.

## 2026-11-28 — 1.3.144 Olympus: Pan, base del cuerno izquierdo
  - Left horn base (columns 96–108, rows 12–38) ivory instead of brown.

## 2026-11-28 — 1.3.143 Olympus: Pan, arranque del cuerno izquierdo
  - Left horn base (column 100, rows 0–14) now ivory instead of brown.

## 2026-11-28 — 1.3.142 Olympus: Pan (cuernos, pelo, flauta)
  - Both horns ivory, hair crown brown, pan flute light yellow.

## 2026-11-28 — 1.3.141 Olympus: Naias vase and water

Naias: the water that comes out of the vase is blue from y121 (it was clay-coloured); the stream has no teal pixels left; the clay vase now spans x40-80, y88-142 so no dark green hair colour remains inside it.

## 2026-11-28 — 1.3.140 Olympus: Naias gap

Naias: the empty gap between the water stream and her skirt (x55-85, y134-193) is transparent again instead of tinted; the pool starts at y193. The earlier blue rect over the stream was removed.

## 2026-11-28 — 1.3.139 Olympus: Naias stream and ground lotus

Naias: the water pouring from the vase (x38-78, y140-200) is one blue instead of a mix of blue and teal; the lotus on the ground is pinkish white also on its left side (from x146).

## 2026-11-28 — 1.3.138 Olympus: Naias arm, skirt, pool, vase

Naias: the whole arm (hand on the vase, upper arm, forearm) is skin colour instead of blue; the skirt is very light green (palette mint_white); the pool under her legs is blue; the vase (x40-77, y93-142) is pinned brown clay so the hair-teal no longer takes it over.

## 2026-11-28 — 1.3.137 Olympus: Naias

Naias: her arm and her legs have the same skin colour as her face; the lotus in her hair is pink with a yellow-orange centre petal; the lotus on the ground is pinkish white; the vase is brown clay (new palettes terracotta, marigold, lotus_white).

## 2026-11-28 — 1.3.136 Olympus: Nereis dolphin tail and wave tip

Nereis: the dolphin's tail (the dark wedge x117-150, y186-223) is the same teal as the rest of the dolphin instead of water blue; the curling tip of the wave on the left (x26-47, y168-194) is blue instead of teal-green.

## 2026-11-28 — 1.3.135 Olympus: Nereis conch and bubbles

Nereis: the conch in her hair is pink (new palette conch) instead of green, and the five water bubbles are blue like the water.

## 2026-11-28 — 1.3.134 Olympus: Nereis

Nereis: all her hair is sea green (the blue left side and the brown fringe/side strands are gone), and her arm, shoulder and belly use the same skin colour as her face.

## 2026-11-28 — 1.3.133 Olympus: Harpyia red dots

Harpyia: the small red dots under the neck, separated from the top (y112-115), are skin colour; the red top starts at y116.

## 2026-11-28 — 1.3.132 Olympus: Harpyia headband

Harpyia: the light-brown patches in her hair (the headband-like parts, x118-170, y60-80) are red (palette hair_red).

## 2026-11-28 — 1.3.131 Olympus: Harpyia neck, bra bottom, belly

Harpyia: the neck is no longer red (red starts at y112); the lower part of the top is red too (to y133); the belly (x100-127, y126-141) uses the same skin colour as her face.

## 2026-11-28 — 1.3.130 Olympus: Harpyia red top on the garment

Harpyia: the red is now on the garment pixels (the shaded ones, x112-134, y104-124) and the light pixels inside it stay skin; before it was the other way round.

## 2026-11-28 — 1.3.129 Olympus: Harpyia red top, tighter

Harpyia: the red top only touches the light (white) pixels of the garment (x102-134, y105-122); the red that tinted the neck skin and the wing is gone.

## 2026-11-28 — 1.3.128 Olympus: Harpyia red top

Harpyia: the green is gone from the right of her chest; her top is red and sits on the left, around x100-134, y104-128 (palette bra_red replaces bra_green).

## 2026-11-28 — 1.3.127 Olympus: Harpyia colours

Harpyia: the wind whirls are a pale grey-blue "air" (new palette), the two feathers in her hair are blue with pink-red tips (palettes feather_blue, feather_pink) and her top is green (bra_green). Wings, body and legs stay brown.

## 2026-11-28 — 1.3.126 Olympus: Minotaurus gap

Minotaurus: the gap between his left arm and his body (x87-91, y153-170) is transparent instead of tinted.

## 2026-11-28 — 1.3.125 Olympus: Minotaurus

Minotaurus: the face is one brown (the pink-mauve band across the cheeks is gone; pink only on the snout, x119-152 y94-114); the hand holding the ball is brown, the dark iron colour is limited to the ball itself (octagon x159-201, y111-149).

## 2026-11-28 — 1.3.124 Olympus: Medusa whole arm

Medusa: the whole left arm (upper arm x84-90 y164-178 plus forearm/hand) is green skin.

## 2026-11-28 — 1.3.123 Olympus: Medusa arm

Medusa: the forearm and hand (x77-87, y179-197) are painted in the same green skin as her face.

## 2026-11-28 — 1.3.122 Olympus: Sphinx wing base

Sphinx: the base of the right wing (x140-153, y126-152) is linen like the rest of the wing, and the dark shadow under the hair left of it is one olive instead of olive/brown.

## 2026-11-28 — 1.3.121 Olympus: Sphinx right wing

Sphinx: the inner part of the right wing (x140-190, y120-172) was painted lion gold; it now uses the same linen as the rest of both wings (polygon along the wing/body outline).

## 2026-11-28 — 1.3.120 Olympus: Sphinx

Sphinx: the headdress/hair is one gold on both sides; the face is one skin tone (the right half used to be tan); both wings use the same linen (the right wing no longer gets gold and pink patches from the hair/face regions).

## 2026-11-28 — 1.3.119 Olympus: Chimaera neck follows its outline

Chimaera: the goat neck is now a polygon that follows its own outline from the head down to y131, so the straight edge at x140 into the lion's mane is gone and the neck stays cream where it rises from the lion's back (x160, y100-130).

## 2026-11-28 — 1.3.118 Olympus: Chimaera mane and neck base

Chimaera: the goat colour no longer spills into the lion's mane (goat region ends at y84 left of x140); the goat's neck continues down to y104 where it leaves the lion's back, in one cream.

## 2026-11-28 — 1.3.117 Olympus: Chimaera goat neck

Chimaera: the goat's neck is one single cream colour (new palette goat_neck, pinned so the snapping keeps it).

## 2026-11-28 — 1.3.116 Olympus: Chimaera

Chimaera: the fire no longer tints the lion's face; the gap between the goat's horns is transparent; the left horn is brown all over; the snake is green down to its tail next to the lion; the snake's tongue is red.

## 2026-11-28 — 1.3.115 Olympus: Hydra lower coil really green

Hydra: the lower coil, down to the water line, is now green and cream; the water only starts at the rim. To do this the colour engine got a "pin": a palette name starting with `!` in aleph_olympus_paint.lua marks a region whose pixels the line-snapping never recolours (test202 covers it). Also in the Olympus (colour) copy.

## 2026-11-28 — 1.3.114 Olympus: Hydra lower coil

Hydra: the whole lower coil, down to the water line, is green; the dark parts of its base were still painted navy blue like the water.

## 2026-11-28 — 1.3.113 Olympus: Hydra tongues and lower coil

Hydra: the lower central coil is cream/green (it was light blue like the water) and the seven tongues are pink-red.

## 2026-11-28 — 1.3.112 Olympus: Hydra

Hydra: the right coil is green again (part of it was tinted blue like the water) and the upper splash droplets are blue instead of green.

## 2026-11-28 — 1.3.111 Olympus: Gryps

Gryps: the whole beak is golden (half was brown) and the grey patches on the right wing are a dark brown.

## 2026-11-28 — 1.3.110 Olympus: Chiron's laurel wraps the head

Chiron: green leaves also on the left side of the head, so the laurel looks like it goes around.

## 2026-11-28 — 1.3.109 Olympus: Chiron

Chiron: the laurel on his head is green, the leaves in his hand are green all over (the left part was brown), and the empty space inside the lower part of the bow is transparent.

## 2026-11-28 — 1.3.108 Olympus: background gaps in Chiron, Argus and Hephaestus

Reviewed all 111 Olympus sprites for enclosed background gaps painted by mistake. Fixed the ones found: Chiron (inside the bow and between the legs), Argus (beside the staff) and Hephaestus (beside the anvil); they stay transparent now.

## 2026-11-28 — 1.3.107 Olympus: Cyclops

Cyclops: the empty gaps between the face, the shoulder and the club (and one by the right hand) are no longer tinted brown; they stay transparent.

## 2026-11-28 — 1.3.106 Olympus: Glaux

Glaux: the empty background pockets behind the branch are no longer green (new palette `clear` paints enclosed white as white), the green no longer stains the right side of the face, and the right foot has the same colour as the left.

## 2026-11-28 — 1.3.105 Olympus: Pegasus mane and noseband

Pegasus: the mane down the neck is now blue all the way (half of it was grey), and the bridle strap over the muzzle is gold.

## 2026-11-28 — 1.3.104 Olympus: new colour palettes

The user brought a colour set made by hand (more natural colours per character: named palettes such as pearl, owl_brown, lion_gold, serpent, gorgon_skin…). Same regions as before; only the palettes changed (70 palettes instead of 49). Pegasus keeps the 1.3.103 region fixes (gold bridle, ear, hooves) on the new pearl body.

## 2026-11-28 — 1.3.103 Olympus: Pegasus colours fixed

Pegasus: the bridle is now fully gold and no longer colours the neck; the hooves are one dark colour; the inside of the ear is pale pink instead of blue; the mane no longer touches the face or eye.

## 2026-11-28 — 1.3.102 Olympus colours follow the drawn lines
- The colours of the Olympus widget now stop at the lines of the drawing: faces, hair and clothes are no longer half one colour and half another. Faces are a little larger and each patch of the picture goes to the colour that covers most of it.
- A separate download: a modified copy of Olympus whose own screens (temple, hatching, companion, sleep screen) are in colour too.

## 2026-11-28 — 1.3.101 Olympus in full colour
- Every Olympus creature, god and Titan, the food, the bowl, the torch and the eggs are now painted part by part on a colour screen: skin, hair, clothes, crowns (gold), laurels (olive green), apple (red with a green leaf), honey (golden), bowls (bronze), eggs (clay, silver, gold)… Athena has a blue shield and a bronze helmet, Zeus gold lightning and white hair, Medusa green snakes, Hades a gold crown and dark purple robe, Pegasus is white with a golden bridle, and so on.
- It replaces the one-colour tint of 1.3.100. On grey screens the sprites look as Olympus draws them.
- New file aleph_olympus_paint.lua holds only where each part is (no picture of Olympus).

## 2026-11-28 — 1.3.100 Olympus widget, in colour
Requested on Reddit/by the author: a widget for the Olympus reading game (gapmagic/olympus-reading-game) and colour for its characters, food and eggs.
- New widget "Olympus" (Settings > Home > add widget > Device; sizes M, L): your companion, pages read today against its goal, streak or torch, and how many of the 90 have hatched; with no companion it shows the eggs and how cracked they are. A tap opens Olympus.
- On a colour screen every creature, god, Titan, food, bowl, torch and egg is painted in one colour (Athena blue, Zeus gold, Medusa green…). Grey screens show the original sprites.
- Reads the state and pictures from the Olympus folder you installed; nothing of Olympus is copied into Aleph. Without Olympus the widget says to install it.
- New file aleph_olympus.lua; test202.

## 2026-11-28 — 1.3.99 Daily pages goal

- New goal: pages read per day (Settings > Profile > Goals widget > Daily pages goal; 0 = off, the default; steps of 10, up to 5,000). A page counts once per book, however often it is turned to (as KOReader's own pages-today count), from this device's statistics.
- New widget "Daily pages goal" (Customize Home > Stats; sizes S and M): pages read today of the goal, a bar, "N pages to go" or "Goal met". Its tap opens the goals in Settings. With a goal set, the Goals widget (the rings on a large tile) shows it too.
- The goal follows the other goals through Aleph's Dropbox sync (profile-goals.json), newest change wins.
- New widget "Month ring" (Customize Home > Stats; sizes M and L), after BookOrbit's: each day of this month is a bar round a ring (its length the minutes read that day, its colour the week of the month; black on a screen without colour), a dot for each day to come, a mark on today, and in the middle the share of the days so far that you read. At the side: the month's time read, days read and the best day; in the title the month and the pages read in it (each page of a book counted once). Too short for a ring: the month and what was read. Tap: Reading insights.
- The goal rings (month and year, with day and week) were already in the Goals widget since 1.3.x; a goal set to 0 is left out, so month and year alone gives two rings.

## 2026-11-28 — 1.3.98 Page turn timing, and fewer small jobs per turn

- crash.log has whole seconds only, so a page turn that felt slow (up to 3 s, 27 Nov evening) could not be measured. Aleph now times each turn in milliseconds: the page handler, KOReader's own paint and each of Aleph's painters (lines, margins, pins, X-Ray). A quick turn writes nothing; a turn with a paint of 150 ms or more, or 400 ms or more from the page change to the end of the paint, writes one "Aleph: page turn: N ms ..." line saying where the time went; every 25 turns a line "Aleph: page turns: 25, on average N ms, the slowest M ms" is written.
- The battery in the lines at the top or bottom is read from the power device at most every 30 seconds (it was read twice per paint).
- Goodreads' check on a page turn: a book with nothing to send (not linked, finished, a shelf of its own) is looked at once in 10 seconds, not at every turn.
- Not changed (settings of KOReader, not Aleph): debug logging (88% of the log was DEBUG lines, 60-100 per tap), the double-tap wait of about 0.3 s, and the full flash every 13 pages.

## 2026-11-26 — 1.3.97 Lighter on battery and memory

- Heartbeat: while Aleph is open, the memory check ran every 10 s and wrote a line each time. It now runs once a minute and writes only when the screen was blocked, memory is short, or as a pulse every 10 minutes.
- Low battery: no automatic sync (books, goals, statistics) and no Calibre-Web background read under 20% battery unless the e-reader is charging. Sync now and anything you tap still works. The limit is the setting `low_battery` (0 = always).
- Memory: when memory gets short, Calibre-Web's catalogue is let go on every device (it was only on small ones, after 15 idle minutes); it is read back from its binary copy when needed. After each Home build, Lua's garbage is collected once, a moment later.
- Diagnostics for KOReader's jumps in memory: crash.log now has "memory step statistics sync / library scan: KOReader A -> B MB" when a step changed KOReader's size by 15 MB or more.
- Library: the automatic rescan when Home opens is hourly (was every 10 minutes). Books that close, downloads, sync and changes in a library folder still update it at once.
- New: Settings > Home > Clock updates: every minute (as before), every 5 minutes, or only on waking. Fewer clock redraws save battery.

## 2026-11-26 — 1.3.96 Fix wrongly updated books no longer gets KOReader killed in its search

- crash.log 97f23ec1 (Paperwhite): KOReader was killed with 334 MB free right after the Calibre-Web list loaded, before the tool printed anything. The search opened the file of every book whose title differed from its file name, all in one go, so memory piled up with no chance to clean.
- The search now works 15 books at a time: it cleans up memory, writes "Aleph: repair: looked at N of M books, K wrong so far" to crash.log, shows progress on screen every 600 books, and stops with a plain message if memory runs short. It still changes nothing until you confirm.
- Running it again after any stop is safe: books already fixed no longer count as wrong.

## 2026-11-25 — 1.3.95 A downloaded book must be the book asked for

- The real cause: Calibre's device list stores each book's file name after its ID, and Aleph read the one before. Every book was matched to its neighbour's file. Fixed (checked against the real list: 4643 of 4643 right), and the old wrong match list is dropped.
- New: Tools > Fix wrongly updated books downloads the right file over each wrong one.
- Update all (1.3.92) put the next book's file over about 1,000 books. A download is now thrown away when the file's own title and author both differ from the catalogue entry; the book on the device is left untouched.

## 2026-11-25 — 1.3.94 Update all checks it is the same book, and logs everything

- Update all no longer replaces a file whose title and author both differ from the catalogue's entry, and logs each replacement.
- The duplicates tool writes what it found (files, titles, dates, sizes) to crash.log.

## 2026-11-25 — 1.3.93 Calibre collections reader no longer eats the memory

- The background reader of Calibre's collections let garbage pile up to four times the live data: the device fell from 364 MB free to 30 MB in 20 seconds and the screen stood still for 27 minutes. It now cleans up often and stops by itself when under 120 MB is free.

## 2026-11-25 — 1.3.92 Calibre-Web catalogue goes on where it stopped; count shown

- crash.log bbdc987d (Paperwhite): the catalogue job ran 5+ minutes with no page failing, then KOReader was closed: nothing is kept until the end, so every session started again from page 1 and the Paperwhite never had the whole library (only 60 books saved).
- Each page's books are now saved as the read goes (chunk files + catalogue_resume.lua); a read cut short (KOReader closed, Wi-Fi) goes on from the next page next time (up to a day old, same list), crash.log says "goes on from page N". A whole read removes them.
- The library header says "Reading Calibre-Web… N books" while it reads.

## 2026-11-25 — 1.3.91 Calibre-Web catalogue: a page that does not answer is asked for again

- crash.log 630ae5b3 (Paperwhite): the catalogue read ended after 54-94 s with "wantread" (the read waited too long) and nothing kept, and the saved catalogue held only 60 books; the Colorsoft read all 8281.
- Each page is now asked for up to three times (waits of 15, 30 and 45 s, 2-4 s between), each try logged ("a page did not answer"); a 4xx answer is not repeated.
- Not done: a read cut halfway still starts again from the first page; resuming where it stopped would need the partial catalogue to remember its place.

## 2026-11-25 — 1.3.90 Update all works again (1.3.81 refused good downloads)

- crash.log 6b5ead5f: 209 of 231 downloads of Update all were refused as "damaged": the 1.3.81 check opened each EPUB as an archive, and that failed on files that were fine, so (since 1.3.81) Update all replaced nothing (the old books were safe, but not updated; the counter still went up).
- Now the check reads the file itself: it must start with the zip's first record and hold its closing record (cut-short files and error pages still refused); the downloaded file is closed before the check.
- The library's letter bar showing a dark block (# to M) is the page's range, as designed.

## 2026-11-25 — 1.3.89 Clear search; Back from a search goes where it began

- A search's results have a "Clear search" button in the toolbar (in place of the collection button): the whole library of the same source (device or Calibre-Web).
- Back from a search goes to where the search was started: the library as it was left (its filters and source), or the Home page when it began there.

## 2026-11-25 — 1.3.88 Stop Update all

- While Update all runs, its row in the library's Sort and filter says "Updating 3 of 977… tap to stop"; tapping it finishes the book being downloaded and stops ("Stopped." with how many were updated). Books already done stay updated; Update all offers the rest next time.

## 2026-11-25 — 1.3.87 Note pop-up: the four buttons in one row

- Delete note, Edit note, Delete highlight and Highlight menu in a single row (two rows left empty space). Other dialogs keep their rows.

## 2026-11-25 — 1.3.86 Heartbeat no longer calls a sleep a freeze; shorter log

- crash.log f68db871: "the screen was blocked for 103 s" came on the first beat after the e-reader woke (411 MB free, no job): a sleep, not a freeze. Now logged as "the e-reader slept N s" (Browser:onSuspend/onResume note the times).
- "read on the other device this week" had 41,000 characters per line; now the count and five examples.

## 2026-11-25 — 1.3.85 Show series in the library (option) and Back from a search

- Settings → Library → Series → "Show series in the library" (off by default): a book of a series shows "3. Series name" instead of its title, in rows and in the grid; the number comes first, so a long series name is cut at the end with "…" and the number always shows. In rows the book's title moves to the second line. Books without a series keep their title.
- Back from a search shows the whole list again (same source) instead of Home.

## 2026-11-25 — 1.3.84 Update all no longer makes a second copy of a book

- Cause (crash.log 5e47af59; the 977 lowercase copies were all made by Update all the day before): Calibre's device file writes a book's place in lowercase ("2 a.m. in little america - ken kalfus.epub"); the real file is "2 A.M. In Little America - Ken Kalfus.epub". Update all wrote the new file at the lowercase place, so the device then had both.
- `CW.realPath` finds the file really there whatever its letters (nil when none): used when matching a catalogue book to the device and by the update, which now only replaces an existing file and never creates one.

## 2026-11-25 — 1.3.83 Heartbeat in crash.log while Aleph is open

- Log b03a1411 (1.3.82): the library scan was fine (index reused, memory 198 MB free after it), but right after the Library opened the screen was blocked 107 s with nothing logged; cloud pull and Calibre collections were still running. Cause not proven.
- Every 10 s while Aleph is open: "Aleph: open: <memory>, jobs running"; when blocked >10 s: "the screen was blocked for N s" with the memory; memory released when low.

## 2026-11-25 — 1.3.82 Library scan no longer eats the memory (freeze after opening Library)

- Log 6ca48d76: the scan reading 950 EPUBs took KOReader from 91 MB to 285 MB (archive memory outside Lua's counting); the covers process then started at 139 MB free and left 25-45 MB, so the screen froze while filtering.
- `Pages.epubOpf` always closes the archive and remembers the last book; the scan collects garbage every 25 books and once at its end, and logs "library scan done: ... memory".
- Covers process needs 140 MB free (190 MB on small devices), was 80/120.

## 2026-11-25 — 1.3.81 Safety review: backups and checks (SAFETY-AUDIT.md)

- Sync merge: a copy of the book's sidecar goes to `aleph-backup/sidecars/` before
  `Cloud.apply` rewrites it (`aleph_safety.lua`, two generations, at most every 6 h).
  "Delete book and its data" does the same first.
- Duplicate finder: files go to `.aleph-trash` (not deleted); Duplicate trash menu
  to put back or empty. Sidecar copied aside first.
- Calibre-Web Update: an EPUB that does not open as an archive is refused; the old
  file is kept as `.aleph-old` until the new one is in place.
- Statistics: no merge without the pre-merge copy; the Dropbox copy checked with
  `PRAGMA quick_check` before merging; the daily backup replaced only by a healthy
  copy with at least as many rows. Test179 (test174 updated).

## 2026-11-25 — 1.3.80 Library scan no longer opens every book; note pop-up really restyled

- crash.log 577660ce (13:13-13:21): the library scan read each EPUB's details by
  opening the book (KOReader's `getDocProps`, about 1 s each, the screen waiting),
  400+ books, 7+ minutes; the index is saved only when a scan ends, so a scan cut
  short by a restart began again every session ("earlier entry: no" for every book).
  That was the once-a-second CreDocument loading and the lag. Now an EPUB's
  title, authors, series and language are read from its OPF
  (`Pages.propsFromOpf`, milliseconds); other formats still open the book.
  Test178.
- The note pop-up (tap a highlight with a note: "Note", Delete note, Edit note,
  Delete highlight, Highlight menu) is KOReader's `showHighlightNoteOrDialog`
  TextViewer, not made through `showBookmarkDetails`, so 1.3.79's restyle never
  reached it. It is now told by its buttons (`Details.isNoteViewer`) and restyled.

## 2026-11-25 — 1.3.79 Note pop-up in the highlight menu's style

- The pop-up shown when a highlight with a note is tapped (Delete note, Edit note,
  Delete highlight, Highlight menu) now has the highlight menu's buttons: a bordered
  cell with the icon over a small bold label (trash, pen, highlighter), 58 high.
  `Cell` got `stacked`; `aleph_bookmark.lua` maps the labels to icons. The arrows
  stay icon-only. Test177. Not seen on device.

## 2026-11-25 — 1.3.78 Fix: 1.3.77 stopped KOReader at once

- 1.3.77 used the integer-division operator `//` in `aleph_sync_options.lua`
  (the gap label), which LuaJIT (KOReader) does not have; the tests run on Lua 5.3,
  which does, so nothing caught it (crash.log 13:06: "unexpected symbol near '/'").
  Replaced by `math.floor`. New test176 checks every file for Lua 5.3-only syntax
  (`//`, bitwise operators, `<const>`, `<close>`, `utf8`, bare `table.unpack`); test173
  now builds the menu and its labels.
- The log (13:05) confirmed the diagnostic: the library scan opens a book for its
  details (`aleph_local.lua:501`, `Info.getDocProps`). New log line "Aleph: scan opens
  a book for its details (n): ... earlier entry / sidecar / file changed" (5 a session)
  says why a book is read again.

## 2026-11-25 — 1.3.77 Sync schedule per part; who opens books (diagnostic)

- Each part of the automatic sync has its own gap (Tools > Aleph sync > Automatic
  sync): books (position, highlights, status) 5/15/30/60 min or never, default 15;
  goals 15 min to a day or never, default 1 h; statistics 1 h to a day or never,
  default 4 h. Only the parts that are due go (`Cloud.autoSync` makes `parts`,
  `syncAll` honours it). The moments (Home shown, book closed, Wi-Fi on) stay
  switches. Sync now still does everything.
- crash.log e4c53728 (12:37-12:45, build with no sign of covers jobs): books are
  still opened (CreDocument loading) about once a second for minutes, a load
  taking up to 1 s, with nothing from Aleph's covers. Cause not found from the log
  (suspect: the library scan reading book properties, `Info.getDocProps`, or a
  plugin). `aleph_docwatch.lua` logs, the first 8 times a session, the book and
  the chain of callers ("Aleph: book opened (n): ... from ..."), then a count every
  50. Test175.

## 2026-11-25 — 1.3.76 Find duplicate books

- New `aleph_duplicates.lua` and Tools > "Find duplicate books": lists books on the
  device more than once (same title and first author), marks the copy to keep
  (★: read furthest, then opened last, then largest), and deletes extra copies
  one by one, per book, or all at once (after a confirmation naming the files;
  bulk deletion only touches copies of the same format as the kept one). Test174.
- Cause of the Colorsoft duplicates not confirmed: Download was fixed in 1.3.65;
  Update all overwrites the same file (CL.download mode "update").

## 2026-11-25 — 1.3.75 Home and Library lag

- A book with no cover inside was opened again at every Home build (about once a
  second, each a full document load). `Local.extractCover` now leaves a small
  `.none` file beside the thumbnail's place and `Local:coverQuick` honours it.
- New `aleph_sync_options.lua` and Tools > Aleph sync > "Automatic sync: what,
  when, how often": parts (books, goals, statistics), moments (Home shown, book
  closed, Wi-Fi on) and the gap (5, 15, 30, 60 min or never), with a lag warning.
  `Cloud.autoSync(ui, moment)`, `syncAll` (automatic only), `Cloud.onClose` and
  `StatsSync.auto` follow them. Sync now always does everything.

## 2026-11-25 — 1.3.74 Writes only when something changed

Every write to Dropbox and to the disk was listed (WRITES-AUDIT.md in the dev kit).
Most already wrote only on a change. Fixed:
- A book's state is not sent to Dropbox again when it is the same as the last one
  sent (apart from its time stamps), for up to 30 minutes: sleeping with a book open,
  Sync while reading and closing a book that was not moved each sent the same file
  and started a background process. "Send every book's state now" still sends all.
- The statistics database is not copied and uploaded when, after the merge, it holds
  nothing the copy in Dropbox lacks.
- The chapter list of a book is not written again at each close when it is the same.
- Goodreads settings (and a book's Goodreads settings) are not written when the value is the
  same; the KOReader settings file is not flushed for "Open Home" or the Calibre-Web
  settings when nothing changed.
- The job marker files of 1.3.73 are written in the temporary folder, not on flash.

## 2026-11-25 — 1.3.73 Jobs: how they end, index and statistics wait

The three things the 1.3.72 audit flagged:
- Every background job now writes a small marker file first thing, and one more
  when it ends (or fails). When it is over, crash.log gets one line telling
  which it was: `ended`, `failed: ...`, `died: it started and was gone without
  finishing (killed?)`, `never started`, or `stopped after its time`. The
  cloud pull and push "no answer" lines carry it too. (Before, a job killed for
  memory and a failed request both showed as "no answer".)
- The library index is not written in a background process with under 100 MB
  free (the Paperwhite started one at 69 MB just before KOReader was killed). It
  stays marked unwritten and is tried again after a minute, up to 5 times, then
  written anyway. When KOReader quits it is still written at once.
- The statistics sync that starts by itself (Home, Wi-Fi on, a book closed)
  waits while another background job runs: asked again every 20 seconds, up to
  6 times. Sync (and the statistics that follow it) does not wait.

## 2026-11-25 — 1.3.72 Background jobs audited

Every background job was listed (BACKGROUND-JOBS-AUDIT.md in the dev kit): what starts
it, its limits, how many start at once (bursts of 3-6 within seconds after a book
closes or the Kindle wakes), and what happens when it cannot start or dies. Two
faults found and fixed:
- Portraits: one refused background process switched the background off for the whole
  session, and every other author was then looked up inside KOReader with the screen
  waiting for the network. The lookups are now optional (they wait for memory like the
  other optional jobs) and a refusal only puts them off until the Authors list is shown again.
- A statistics sync that could not start (memory short, other jobs running) waited 15
  minutes for the next try; now one minute.
Also: the memory-relief line in crash.log gives Lua's size before and after
(`Lua 115 -> 58 MB`), to tell the garbage Lua frees after a long read from what it keeps.

## 2026-11-25 — 1.3.71 Paperwhite frozen for a minute: Calibre's device file

Paperwhite crash.log (1.3.70, 10:56-11:00): KOReader opened, Home came up in
7-8 s, then the screen was dead for 60 s (10:57:48-10:58:48, no line in the log
at all) and the top menu did not answer; after a restart another 30 s
(10:59:31-11:00:01). Both started 20-30 s after "Collections from Calibre"
began in the background. Its process decodes Calibre's device file
(metadata.calibre, 24 MB here) in full for any book whose own OPF has no
Collections column; that takes many times the file's size in memory. The
process then never finished, so every start began again (10:52, 10:57, 10:59),
and the covers waited behind it (88 s) so some did not finish showing. Now:
- Calibre's device file is not decoded on a small device above 4 MB, nor when
  less than 14 times its size is free; crash.log says so ("Calibre's device
  file (24 MB) not read: ..."). Those books keep what their own OPF says;
- the process collects garbage rarely (as the pulls since 1.3.69);
- crash.log says how many books it read and how long it took ("Calibre
  collections: read N of M book(s) in S s");
- "Home data made again" now also names the library scan, status changes.
- README and wiki (Library and sorting, Troubleshooting): collections come from the book's own file, so polish books in Calibre before sending them; the device file is a last resort.

## 2026-11-25 — 1.3.70 Discover stays put, fewer Home rebuilds

Home was rebuilt two to five times after a sync (crash.logs, 25 Nov), and each
rebuild drew Discover's covers again. Discover was shuffled anew on every
refresh, so every rebuild showed other books, whose covers had to be made and
drawn, which rebuilt Home again as each batch arrived. Now:
- Discover keeps its books in place when Home refreshes (after a sync, a download,
  a scan); it shuffles when Home opens and when Shuffle is tapped. A book no
  longer offered goes, a new one is added at the end;
- a statistics sync that changed nothing (same reading rows, nothing put
  together or added) no longer makes Home again;
- crash.log says what made Home's data again ("Aleph: Home data made again: ...")
  and when a statistics sync left Home alone, to find the other rebuilds.

## 2026-11-25 — 1.3.69 Sync now: silent pull deaths

Two crash.logs (1.3.66). The Paperwhite's cloud pulls twice ended "no answer"
(the background job left no result) when they started with about 150 MB free,
and Sync now then failed; the Colorsoft's pulls, started with 210-317 MB, all
worked. The Colorsoft's pushes failed "Network is unreachable" for a moment
after the Kindle woke (Wi-Fi shown up, not answering yet). Now:
- the pull and push jobs make less memory demand: the push does not collect
  garbage, the pull collects rarely while it reads the books' OPFs and not at all
  after (a background job is a copy of KOReader; its collector copies pages);
- a pull or push that ends with no answer says in crash.log how much memory was
  left and whether Wi-Fi was on;
- when nothing was done and the job died or the network was not there yet, it is
  tried once more after 20 s (Sync now waits for that try before reporting).

## 2026-11-24 — 1.3.68 Startup timing in crash.log

KOReader's launch to the first Home page took about 10 s on the Paperwhite, 4 s
of them with nothing logged. Aleph itself loads only 15 of its 138 files at
launch (the rest when used), so no lazy loading was changed. One line is now
written once a run (aleph_startup.lua): when Aleph's file loaded and how long
the first Home page took after that, so the next log shows whose the silence is.

## 2026-11-24 — 1.3.67 Dead code removed

Checked every module, function, setting key and constant for any use. Removed
aleph_dialog_ui.lua (no longer used since the editor changed) and the unused
BoardData.etaLabel with its four texts. Nothing else was provably unused: the
rest are functions KOReader calls itself, hooks for the tests, or loaded by name
from main.lua.

## 2026-11-24 — 1.3.66 Keyboard crash, Calibre's device file

- KOReader stopped (crash.log 20:31) when a second tap landed as the Search
  keyboard opened: an error in KOReader's own on-screen keyboard (a key with no
  place on screen yet). aleph_keyboard_guard.lua ignores that one error (the
  touch is lost) and lets all others go on. Test162.
- The "46 MB, too big" was Calibre's file twice (metadata.calibre and
  .metadata.calibre, 23 MB each, in one folder). Only the newer is used now, so
  Calibre-Web books are matched to the device's by Calibre's id again (this is
  what made Jenny Will Eat You Now come twice). Test163.
- That file is read in pieces and not decoded (0.5 s and 5 MB on the 23 MB
  file, 4,601 books), as decoding it would take some hundred MB. Test164.

## 2026-11-24 — 1.3.65 A book already on the device is not downloaded again

Jenny Will Eat You Now was on the Kindle twice. Calibre's device file there is
46 MB, too big to read, so a Calibre-Web book is matched to the device's by
title and author only, and a miss let Download make a second file.

- Download (not Update) first looks for the same file name and for any book on
  the device with the same title and author, whatever its file is called, and
  then does not download: "Already on this device: not downloaded again."
- A name written either way round ("Gillian Daniels", "Daniels, Gillian") now
  gives the same author key when two words are as long.
- Existing duplicates are not removed.

## 2026-11-24 — 1.3.63 Home redrawn less while covers arrive

crash.log after 1.3.62 showed no re-reading of every book after closing a
book. Eleven covers arriving in batches had made Home build 7 times in 13 s;
new covers now show at most every 5 s (was 2 s), the last of a batch at once
(aleph_browser.lua, showNewCovers).

## 2026-11-24 — 1.3.62 Fewer sidecar writes, no re-reading of every book

In crash.log, after closing a book, about 360 books' settings files were read
one after another for 18 s (Home's library scan) while the screen redrew.
Aleph had rewritten every book's sidecar at each sync even when nothing had
changed, which made the scan read them all again. aleph_cloud_sync.lua now
writes a sidecar only when the book's sync stamps or data changed.
Test160.

## 2026-11-24 — 1.3.61 Safer statistics and goals uploads

From a review of 1.3.59 checked against the code:

- Statistics and goals are never uploaded over a file that came without a
  Dropbox revision (it would overwrite what the other Kindle sent meanwhile);
  the sync stops and tries again next time.
- The statistics merge is checked by time read and distinct reading moments as
  well as the number of rows; a loss puts the previous copy back, not sent.
- The statistics job may last 400 s (was 180), above the 300 s one request may take.

## 2026-11-24 — 1.3.60 Lag after closing a book

After closing East of Eden and going back to Home, the Paperwhite lagged
(crash.log 19:51): a cloud push and pull, Goodreads, the statistics sync and
the covers started within seconds; free memory fell from 400 to 76 MB.

- Work that can wait (`optional` jobs) now starts only with 150 MB free
  (200 MB on a small device) and when fewer than two other background jobs
  run (aleph_job.lua, Job.liveCount). Otherwise it is put off and its caller
  tries again later. Test158.

## 2026-11-24 — 1.3.59 KOReader killed during Update all

crash.log (Paperwhite, 19:05) ended with "Killed": the system ran out of
memory in the middle of Update all in Calibre-Web, after about 776 downloads.

- Each download runs in a background process that is a copy of KOReader; its
  garbage collector touched KOReader's 72 MB Lua heap and each process took
  about 85-90 MB of free memory. `Job.start` has `opts.nogc` (the process
  stops its collector); used by the download and cover jobs.
- The library scan (and the library made again from 8,281 books) that follows
  downloads now waits, in 10 s steps, while downloads or Update all go on or
  memory is short (aleph_cweb_library.lua, CL.scanSoon).
- Update all waits for free memory before each book (memory freed first, up
  to 60 s); if it stays short it stops with "Stopped: the device is short of
  memory. Wait a moment and tap Update all again." (aleph_browser.lua).
- Cause is inferred from the log (there is no dmesg). Test157; strings t53/x38.

## 2026-11-24 — 1.3.58 The Shining, 50 and 60, 92 and 95

After the 1.3.56 syncs the user's screenshots (Paperwhite and Colorsoft, 18:26)
showed: The Shining, 0%, first in Continue reading on the Colorsoft although
it was started long ago and not opened lately; Also reading 95 on one and 92
on the other; books finished in 2026 50 on one and 60 on the other.

- **No "read now" for a book never read there** (aleph_cloud_sync.lua,
  Cloud.snapshot, Cloud.historyTime): the first look at a book that is not
  open (Send every book's state now, 1.3.52) took "the place moved" and
  stamped pos_ts = now, so every such book was "read now" on the other
  e-reader; Continue reading puts the book with the newest place first. Now a
  book not open gets the time KOReader's history has for it, or none; a book
  open (live) is stamped now as before. A place stamped that way before is put
  right once per book (meta.pos_fixed) when its state is next taken: run
  Send every book's state now on both e-readers.
- **Read there needs a place there** (aleph_local.lua, withOtherDevices,
  readingThere): a book at 0% there is not "read there", and a book started
  there months ago and still marked reading (status reading) counts, not only
  one read in the last 60 days. (The 60 days counted a book on one e-reader and
  not on the other: Also reading 95 and 92.) crash.log: "Aleph: Also reading: N
  = a reading here + b last read on the other e-reader + c only on the other".
- **The goal counts what the other e-reader finished** (Local:finishedElsewhere;
  completedBooks and monthDone): books finished this year there that are not
  counted here (not on this device, or here but not marked finished yet), each
  once (matched by UUID, Goodreads id, MD5, else title and authors). Each
  device counted its own books (50 and 60; the two Kindles do not hold the
  same books: 4,644 and 4,667). Other entries now keep the day a book was
  finished (done); the other device's files are read again once for it (the
  first Sync: a few rounds). crash.log: "Aleph: finished this year: N here + M
  finished only on the other e-reader, as the goal counts N+M: titles". The
  finished lists (Library, Finished shelf) stay each device's own.
- test156.

## 2026-11-24 — 1.3.57 Goals on both e-readers

Asked for after 1.3.56: the profile goals the same on both Kindles (24 books
a year on the Paperwhite, 50 on the Colorsoft). (Aleph slimming Calibre's
metadata.calibre by itself was built and taken back the same day: it
rewrites a file that Calibre and KOReader's Calibre plugin own, and was
checked only on files made up here.)

- **Goals follow Aleph sync** (aleph_goal_sync.lua, new): the annual goal
  and the Goals widget's daily, weekly and monthly goals are kept in one
  small file, `<folder>/Aleph/profile-goals.json`, each with the time it
  was changed ({ goals = { year_goal = { v, ts }, ... } }). The newest change
  wins goal by goal; a goal not set here is taken from the file; one never
  stamped here counts as older than the file's (the first e-reader to sync
  makes the file from its goals, the other takes them). Runs after Sync
  (aleph_cloud_sync.lua syncAll finish, before the statistics) and about 20
  s after a goal is changed (Browser:persistSetting stamps it in
  settings.goal_ts and calls Goals.changedSoon), in a background process;
  the file is written over the revision read (a goal changed on both at once
  is settled at the next sync); a goal changed here while the look ran is
  left for the next one. Values are held to the steppers' limits.
  crash.log: "Aleph: goals synced: done - taken from Dropbox: year_goal=50 -
  sent: no". Cloud.access exports the token helpers.
- test154 (goals: merge rules, the job, wiring).

## 2026-11-24 — 1.3.56 Sync in rounds (Sync now kept failing after Send every book)

After Send every book's state now on the Colorsoft (453 books), Sync now on
the other e-reader kept ending "did not finish (no connection, or the device
is short of memory)": one pull had all those files to fetch (and up to 300
OPFs to read) in one background process, ran past its time limit, was
stopped and handed back nothing, so every pull began again from the start.

- **Pulls in rounds** (aleph_cloud_sync.lua, Cloud.pull): the files of books
  here downloaded newest first, at most 80 a pull and 60 s of downloading
  (FILES_PER_PULL, PULL_BUDGET), then the other device's other files (40,
  OTHERS_PER_PULL, was 200); what came is handed back with out.more when
  some are left; time limit JOB_TIMEOUT + PULL_BUDGET + OPFs/5.
- **Sync goes on** (syncAll): another pull while files are left, up to 12
  rounds, "Aleph sync: N book(s) updated so far, still going…" between them.
- **Already running said**: Sync tapped during an automatic sync says so.
- **Send every book's state now** in crash.log: "Aleph: cloud: Send every
  book's state now: N of M sent" (or "stopped after N of M").
- test153.

## 2026-11-24 — 1.3.55 Two Calibre ids do not make two books

1.3.54 took two different Calibre ids for two different books. The user saw
one book with two Calibre ids: a book can carry two (a file never polished in
this library keeps the id of the library it came from, as one downloaded from
Calibre-Web can; a book added twice gets a second record). The user adds the
Goodreads id in Calibre and then polishes, so the Goodreads id is the one to
trust.

- Cloud.sameBook: the same file (MD5) is the same book; else, when both have
  a Goodreads id, they decide (equal: the same book; different: different
  books); else the same Calibre id; different Calibre ids alone say nothing.
- Cloud.findByTitle: only a different Goodreads id stops a match by title and
  authors.
- tests 146, 149, 151 follow.

## 2026-11-24 — 1.3.54 Sync hardened after a review of 1.3.52

The user had 1.3.52 reviewed by another assistant. Points taken:

- **A differing id keeps two books apart** (aleph_cloud_sync.lua,
  Cloud.sameBook): the same file (MD5) is the same book; otherwise two
  different Goodreads ids or two different Calibre ids say different books,
  whatever else is shared; then the same Goodreads id, then the same Calibre id.
- **Statistics sent only over the revision downloaded** (aleph_dropbox.lua,
  downloadFile returns Dropbox's rev; uploadFile(folder, token, file, rev):
  mode update rev, or add when there was no file; aleph_stats_sync.lua): when
  the other device sent one meanwhile (409 conflict), downloaded and merged
  again (the merge only adds), up to three times.
- **Only "not found" means no statistics file yet** (D.isNotFound: 409 with
  path/not_found; Dropbox's error answer kept as the error text): any other
  409 is an error and nothing is sent.
- **A merge never leaves fewer reading rows**: a copy is made just before
  KOReader's merge and put back, and nothing sent, if the rows went down.
- **Sync while reading**: not done if the open book's statistics could not be
  written first (insertDB checked).
- **Jump offered from 0.3%** (OFFER_MARGIN, was 1%: several pages in a long book).
- Not taken (kept as is, with the reason, in START-HERE): spine content
  hashes in place of sizes (reading every chapter of every book on the
  Kindle; a Calibre rewrite of a chapter that keeps its exact size is
  unlikely); applyHandler marking a file of "another book" as dealt with
  (it is, for good: read again when it changes); statistics joining stays off.
- test151 (statistics: conflict, new file, other 409, rows going down; ids),
  test152 (Dropbox client).

## 2026-11-24 — 1.3.53 Statistics: reading added back before the download; longer download

crash.logs 24 Nov 16:21-16:49 (1.3.50/1.3.51): the Paperwhite's statistics
sync failed at the download twice ("download: nil closed", 16:24 and 16:37),
so 1.3.51's adding back of its reading, made after the download, never ran.

- The reading from the copy kept before is added back before the download
  (and counted done even when the download then fails).
- The statistics file is downloaded with a total time of 5 minutes (was the
  60 s of every Dropbox request; aleph_dropbox.lua D.TOTAL_TIMEOUT) and tried
  three times.

## 2026-11-24 — 1.3.52 States of books never opened here sent too

Send every book's state now said "88 of 453 sent" every time, on a run that
finished: the other 365 books had a state (finished, stars, a status given by
the other device or set in the file browser or on Home) but had never been
opened on that e-reader, so KOReader had not worked out their checksum, and
Cloud.snapshot skipped them ("no checksum yet"). Their finished status and
stars never reached the other e-reader.

- Cloud.snapshot: for a book that is not open and has no checksum, it is
  worked out now (util.partialMD5, as KOReader does on opening) and kept in
  its sidecar.
- test150.

## 2026-11-24 — 1.3.51 Statistics merged without taking away; reading added back; last open sent along

crash.logs 24 Nov 16:14-16:25. Both put the statistics back (Paperwhite
16:15, 120 books from its 15:47 copy; Colorsoft 16:17, 116 books from its
14:04 copy), each sending its own to Dropbox in place of the other's. At the
Paperwhite's next sync (16:23) KOReader's merge, comparing with its copy of
the last sync (statistics.sqlite3.sync, which the putting back had set to the
Paperwhite's own), took everything the Colorsoft's file lacked for deleted
there: 120 books became 116 and the Paperwhite's own reading went.
"Books shared an id": 4 on both (King's Trust; The Lesson; A Promise So Bold
and Broken; A Tongue So Sweet and Deadly). Continue reading: the other
device's books carried the time of their place, not of their reading (East of
Eden opened on the Paperwhite at 14:03 showed the Colorsoft's 23 Nov 17:41).

- **Merging never takes away** (aleph_stats_sync.lua): KOReader's merge is
  given no copy of the last sync, and statistics.sqlite3.sync is removed and
  no longer written (also not by the putting back).
- **Reading added back** (StatsSync.addFrom): once, at the next sync, every
  reading row of the copy kept before Aleph's first sync that the statistics
  lack is added (books by MD5). That copy is now kept for good as
  statistics.sqlite3.aleph-before (the daily aleph-backup is made again each
  day); putting back uses it. crash.log "reading from the copy kept before
  added back: N rows, N books".
- **Last open sent along** (aleph_cloud_sync.lua): a book's state carries
  read_ts (when it was last open on that device; set while open), and the
  other device orders Continue reading by the later of it and the place's time.
- **Found by title** when no id says otherwise (one copy without Calibre's id,
  as books downloaded from Calibre-Web are).
- test149.

## 2026-11-24 — 1.3.50 Wrong book matches undone: ids, statistics put back; Dropbox's write limit; the other device's books on Home

crash.logs 24 Nov 15:45-16:02. The Paperwhite's first statistics sync
(15:47:44) put 57 rows together: 33 different books into "Carl's Doomsday
Scenario", others into "Starling House"; the Colorsoft's at 14:05 put 53
together the same way. Cause: Cloud.parseOpfIds fell back to the OPF's
package uuid when Calibre's id was missing (books downloaded from
Calibre-Web, never polished, carry a template's uuid shared by many), so
different books shared an id: their statistics joined, and Aleph sync took
them for one book (files named by that id overwrote each other; status and
stars, which cross regardless of the text, may have gone to the wrong book).

- **Ids** (aleph_cloud_sync.lua): Calibre's own id only (parseOpfIds returns
  cal, gr, package uuid); identities re-read (v = 2); a file or entry from
  before 1.3.50 (snapshot without idv = 2, Cloud.others without v = 2) gives
  no uuid. crash.log warns once which books shared an id before ("Aleph:
  cloud: N books shared an id with other books before 1.3.50").
- **Statistics** (aleph_stats_sync.lua): no books put together any more
  (StatsSync.JOIN_BOOKS = false; KOReader's own merge only). Put back
  (StatsSync.restore, offered on Home once per session and in Tools → Aleph
  sync → Put reading statistics back): the copy kept before Aleph's first
  sync (statistics.sqlite3.aleph-backup) plus this device's reading since
  (page_stat_data newer than the copy, by MD5), the joined one kept as
  statistics.sqlite3.aleph-joined, then sent to Dropbox in place of the copy
  there (no merge), statistics.sqlite3.sync replaced. Until put back (when
  there is a copy), the statistics are not synced on that device.
- **Dropbox's write limit**: uploads retried on 429/503 (2, 4, 6 s).
- **A file put in by title is not downloaded again** until it changes.
- **Home**: a book the other device is reading that is not on this one joins
  Continue reading (as Calibre-Web's book when it has Calibre's id: tapping
  opens its Calibre-Web page; else a word); a book on hold here that the
  other device reads again joins too; crash.log "Aleph: read on the other
  device this week:".
- test148; tests 126, 141, 144-146 follow the ids.

## 2026-11-24 — 1.3.49 No background process as KOReader quits (restart did not reopen)

crash.log, Colorsoft, 24 Nov 15:55: Restart (exit code 85), then "Segmentation
fault (core dumped)" after KOReader's own teardown, and KOReader did not open
again: the Kindle's launcher saw the crash, not the restart code. Every
segmentation fault in that day's logs (eight, both Kindles) came right after
"Aleph: background job started: aleph_local" at quit (the library index,
written in a background process since 1.1.47); the exits without one ended
cleanly, the 12:35 restart included.

- aleph_job.lua: Job.quitting, set by Board:onExit / onRestart; then
  Job.available() is false and Job.start returns nil, "quitting".
- The library index is then written at once (Local:saveIndex's own writer).
- A book closed as KOReader quits is marked to send (Aleph sync) instead of
  sent: it goes up at the next start.
- test147.

## 2026-11-24 — 1.3.48 Aleph sync: books found by title, finished and stars sent at once, syncs from Home; statistics from Home

crash.logs 24 Nov 14:02–15:11: the Paperwhite's statistics never synced after
14:03 (from Home KOReader's file browser has no statistics plugin, so the
automatic sync stopped there without a word); the Colorsoft's at 15:11 had
nothing new from it, so This week stayed different. Continue reading still
not in the order of the last read on either device, and books finished on one
Kindle not finished on the other.

- **Statistics from Home** (aleph_stats_sync.lua): KOReader's merge is kept
  from the last book (StatsSync.noteMerge, the function only) or read from
  plugins/statistics.koplugin/main.lua in the background process.
- **Syncs from Home** (main.lua onShowAleph → Cloud.autoSync / StatsSync.auto)
  and every 5 minutes at most (AUTO_GAP, was 15).
- **Books found by title** (aleph_cloud_sync.lua, Cloud.pull, findByTitle):
  a library pull reads the other devices' files that no book here took by
  its keys (any age, 200 per pull, each once until it changes), finds the
  books here with the same title and authors and checks them by their OPF
  (Calibre's UUID, the Goodreads id; with neither on both, title and authors
  suffice; 60 per pull): those files are put in (place, highlights, status,
  stars, date). Before, a book here was found only once its OPF had been
  read (300 a pull, in library order) or it had been opened. crash.log
  "Aleph: cloud pull: N file(s) of other devices read, N taken; N found here
  by title".
- **Status and stars sent at once** (Local:saveSummary → Cloud.statusChanged):
  finished, on hold, the stars set on Home, in the Library or on a book's page
  go up then (with Wi-Fi), with KOReader's date of the change; Send every
  book's state now includes books finished or rated without being read.
- Cloud.others keeps up to 2000 books. crash.log "Aleph: Continue reading:"
  the first four, with where and when each was read last.
- test146.

## 2026-11-24 — 1.3.47 Aleph sync: Home made again after a pull, deletions offered for the open book; statistics retries

Photos and crash.logs, 24 Nov 14:00–14:06: East of Eden, read last on the
Paperwhite (closed 14:04:58), was not first in the Colorsoft's Continue
reading at 14:06 though the Colorsoft had read the Paperwhite's file
(14:06:06, Home redrawn); a highlight deleted on the Paperwhite (Jenny, 14:03:27)
stayed in the Colorsoft's copy, open at the time (Sync tapped while reading
at 14:04:16 leaves an open book alone); the Paperwhite's statistics sync
failed ("download: nil", 9 s after Wi-Fi came on); This week differed.

- **Home's data made again** (aleph_local.lua, Local.othersChanged): calls
  the browser's refreshData (Local:dashboard again), not only updateItems,
  which drew the dashboard made before the pull.
- **Sync while reading** (aleph_cloud_sync.lua, syncAll → Cloud.lookOpen):
  after the pull, the open book's look runs, so its jump and changes are
  offered then, not only when it opens.
- **Deletions told as such** (Cloud.incoming returns added, stuck, removed):
  "1 highlight was deleted there." with the jump; alone: "Kindle Paperwhite
  deleted 1 highlight in this book. Do the same here?" (they were counted as
  highlights "not here yet"). crash.log "deleted there: N".
- **Statistics** (aleph_stats_sync.lua): download and upload tried once more
  after 3 s, the reason logged; the rows put together are logged ("Aleph:
  statistics: one book: <title> / <authors> -> <title> / <authors>", up to 40),
  to check the Colorsoft's first sync (63 books; 53 rows put together).
- test145 (also covers 1.3.42's offer, whose test was lost).

## 2026-11-24 — 1.3.46 Aleph sync: the other Kindle's book found when it was never opened here; statistics sign-in

crash.logs, 24 Nov 13:38–13:43: Milk Fed read on the Colorsoft (sent 13:39:50),
then opened for the first time on the Paperwhite (13:41:57): no jump offered,
and Home did not show it as read on the Colorsoft. The Colorsoft's statistics
sync: "no token: token request: 400".

- **No offer** (aleph_cloud_sync.lua, Cloud.pull): Sync on the Paperwhite at
  13:40:17 read the Colorsoft's Milk Fed file only for Cloud.others (the book
  was not matched: never opened, so no MD5, and its OPF not among the 300
  read per pull) and marked it seen in aleph_cloud_seen; the book's own look
  at 13:42:02 then skipped it. Files read only for Cloud.others are now
  remembered apart (aleph_cloud_others_seen).
- **Not on Home**: Cloud.otherFor also matches by title and authors
  (Cloud.titleKey) for a book whose identity is not read yet; a library
  pull reads first the OPFs of books the other devices read lately
  (Cloud.othersTitles).
- crash.log "Aleph: cloud look: <file> - N file(s) of other devices read,
  N taken" for the open book's look.
- **Statistics sign-in** (aleph_stats_sync.lua): when the Dropbox sign-in
  saved in Reading statistics is refused, Aleph sync's own sign-in is tried
  for the same folder; Dropbox's reason is logged (aleph_dropbox.lua,
  getAccessToken: error / error_description).
- test144; test129 follows the look's new opts.

## 2026-11-24 — 1.3.45 Customize Home: Pages in the board's style, with the pages' order

The Pages button opened a plain KOReader list (Rename this page, Reset this
page, Reset all pages, a pager "Page 1 of 1") unlike the rest of Aleph
(photo from the user, 24 Nov), and the pages could not be put in another
order.

- **aleph_board_pages.lua (new)**: a panel like Aleph's other pop-ups
  (aleph_panel.lua): title and close; a card with the four pages, each with
  its number in a circle (filled for the page on screen), its name, how many
  widgets ("Empty"; "On screen"), and up and down arrows; then "This page:
  <name>" with Rename and Reset, and Reset all pages (Aleph's own
  confirmation). Tapping a page goes to it.
- **The pages' order** (BoardEdit:boardMovePage): a page changes places
  with its neighbour in the pages being edited; the page on screen stays on
  screen; saved with Done as any change (pages keep their ids, so
  BoardStore.pages reads them in the new order).
- **Names follow their pages** (aleph_board_store.lua): a page's own name
  is kept by its id ("home", "insights"…), not its place; names kept by
  place before (page_names["1"]..["4"]) still count and are moved to ids
  the first time a page is renamed or moved (BoardStore.pinPageNames).
- **Reset this page** takes the starter of the page's own id (it took the
  starter at that place, wrong once pages move).
- aleph_dialog_ui.lua is no longer used by the editor.
- test143.

## 2026-11-24 — 1.3.44 Calibre-Web: On this device filter, Update all

The user asked to see only the books on the device or only those not on it
in Calibre-Web's list, and to update every book that has an update at once.

- **On this device** (aleph_browser.lua, librarySheetModel pick "where";
  aleph_cweb_library.lua, CL.WHERE, Lib:query, Lib:whereCounts): a row at the
  top of Sort and filter's rows with Calibre-Web chosen: Any / On this device
  / Not on this device / Update available, each with its count. A filter like
  the others (FILTER_KEYS "where", saved as library_where; the device's own
  library ignores it); the toolbar's filter button says it.
- **Update all** (Browser:cwebUpdateAll, cwebUpdateRun; Lib:updatable): a
  row at the end of the sheet, "Update all (N)", shown when N books on the
  device have a newer file in Calibre-Web in the same format. Asked once,
  then one download after another (CW.download keeps one answer file),
  stopping if Wi-Fi goes; the header says "Updating 3 of 12…"; at the end
  "N books updated." (and how many could not be). crash.log "Aleph:
  Calibre-Web: update all: N updated, N failed of N".
- Sort sheet rows a little lower with more than six (ListView.sortSheet).
- test142; test125 follows the new first row.

## 2026-11-24 — 1.3.43 Reading statistics synced on their own, both e-readers in Continue reading

The user set KOReader's Reading statistics → Cloud sync to Dropbox and asked
for three things: the sync on its own, each Kindle's Continue reading to
show the other's books too, and a book not counted twice. KOReader's merge
(ReaderStatistics.onSync) takes a book to be the same only with the same
title, authors and partial MD5, and the user's two copies of a book have
different MD5s (Calibre rewrites them on Send/Polish: see 1.3.26).

- **aleph_stats_sync.lua (new).** The statistics sync in a background
  process with Aleph's Dropbox client: the remote statistics.sqlite3 of the
  folder chosen in Reading statistics (Dropbox only) downloaded, one book's
  rows put together in this device's database and in the downloaded copy
  (StatsSync.dedupe: reading moved to one row, the open book's row or this
  device's file's kept; StatsSync.align: the other copy's rows take this
  device's title, authors and MD5), then KOReader's own onSync, then a
  VACUUM INTO copy uploaded and kept as statistics.sqlite3.sync (as KOReader's
  Sync now does, so both work). One book = linked by Calibre's UUID, the
  Goodreads id or the MD5 (Cloud.keptIds here, Cloud.others for the other
  device), or the same title and authors (StatsSync.makeCanon, union-find).
  A copy of the database once a day: statistics.sqlite3.aleph-backup.
  Runs 6 s after a book closes and 8 s after Wi-Fi comes on with no book
  open (main.lua), at most every 15 min (aleph_stats_sync_last), never on
  its own with a book open (the reader writes as pages turn); Sync runs it
  at once. crash.log "Aleph: statistics synced: N books; one book's rows put
  together here: N - in the other device's: N - matched to this device's: N
  - reading rows A -> B".
- **The other devices' books** (aleph_cloud_sync.lua, Cloud.others,
  rememberOthers, otherFor): every file read in a pull is remembered in
  <settings>/aleph_cloud_others.lua (400 at most); a library pull (Sync,
  automatic) also reads the 20 newest files of the last 60 days for books
  that are not here. Snapshots now carry the authors.
- **Continue reading** (aleph_local.lua, withOtherDevices): a book read
  later on the other e-reader takes that time and its place (a copy of the
  entry, elsewhere = its name); a book not started here but read there in
  the last 60 days joins the list. Home is redrawn when either changes
  (Local.othersChanged).
- **Aleph sync on its own** (Cloud.autoSync): the whole sync (pending
  uploads, every book's news, then the statistics) when Wi-Fi comes on and
  after a book is closed, at most every 15 minutes, without messages.
- Books only on the other e-reader are not shown yet (they need a cover and
  a way to get them: Calibre-Web, a later build).
- test141; test130 follows syncAll's new opts.

## 2026-11-24 — 1.3.42 Aleph sync: highlights and notes for the book you are reading

crash.logs, 24 Nov: a highlight with a note made in Morfran on the Colorsoft
(12:27:44, sent on sleep at 12:28) never reached the Paperwhite, though the
place did. By design an open book took only the position ("the rest when the
book is closed"), and closing it only sent it up: the highlight waited in
Dropbox for Sync on Home.

- **Offered with the jump** (aleph_cloud_sync.lua, lookFor, Cloud.incoming):
  the look at an open book counts the other device's highlights, notes and
  page bookmarks that are new or changed (or deleted there) and placeable
  here. With a jump to offer: "It also has 1 highlight or note that is not
  here yet", buttons **Highlights only** and **Go**; without one: "Colorsoft
  has 1 highlight or note for this book that is not here yet. Bring them
  in?", **Bring in**. Highlights in a part whose text differs between the two
  copies are named too ("... so it stays there").
- **Brought in by reopening** (Cloud.bringIn): KOReader's list of an open
  book's annotations is still never edited from outside; the reader closes
  the book (its own state saved), Cloud.apply puts the other device's state
  into the sidecar (opts.closed; opts.position keep / exact / approx), and
  the book opens again (ReaderUI:reloadDocument, seamless). Not offered again
  for the same state after the reopening.
- **Right after closing** (Cloud.onClose): once the book has gone up, one
  look at Dropbox for it, so what came while it was open is in its sidecar
  the next time.
- crash.log line "Aleph: cloud look: <device> <N>% (same text / copies
  differ: approximate / no jump offered) - highlights/notes to bring in: N -
  in parts that differ: N".
- test140.

## 2026-11-24 — 1.3.41 Calibre-Web: the real cause of the 15 s, and the library at once

crash.log, Colorsoft, 24 Nov 11:43: the binary copy (1.3.40) took as long as
the Lua file (14.7 s for 4.5 MB). Reading was not what was slow: making the
books' download links was. LuaJIT's string hash reads only a few bytes of a
long string (start, end, middle, a quarter in), and every
".../opds/download/1234/epub/" agrees on all of them: 8,281 links in one or
two buckets, each new one compared with all the others before it.

- **Links kept packed** (aleph_cweb_library.lua, CL._pack,
  CL._unpackOnRead): the part all books share is kept once
  (catalogue.urls), each book keeps what differs ("1234"); a whole link is
  made only when a book's cover or file is asked for. The background read
  packs a new catalogue; one from before is packed and written again the
  first time it is read.
- **The library opens at once** (aleph_browser.lua, Browser:library;
  CL.loadSoon, CL.loading): "Loading Calibre-Web's books…" where the books
  go, with "This device's books" to switch, and the books a moment later
  (1.3.39's toast removed). Asking about the catalogue (its date, whether
  it is there) no longer reads it (its file's date stands in); a check of
  Calibre-Web waits for it to be read. Translations. Tests 137-139.

## 2026-11-24 — 1.3.40 Calibre-Web catalogue read in a fraction of the time

crash.log, Colorsoft, 24 Nov 11:34 (1.3.39's timings): opening the
Calibre-Web library after a restart, the catalogue (8,281 books, 5,473 KB
Lua file) took 15,049 ms to read; matching the device's books took 153 ms
and making the library 996 ms.

- **A binary copy of the catalogue** (aleph_cweb_library.lua; LuaJIT's
  string.buffer): written beside the Lua file by the background read, or
  from the Lua file the first time it is read, and read instead of it while
  it is at least as new. The Lua file is kept as it was; without
  string.buffer, everything is as before. crash.log says which was read and
  how long it took. Test 138.

## 2026-11-24 — 1.3.39 Calibre-Web library: no 15-second wait after a pause

crash logs of 24 Nov (Colorsoft, 1.3.38 diagnostic): memory stayed flat over
20 + 13 Calibre-Web downloads (KOReader 147-151 MB, Lua back to 80 MB after
each), so 1.3.38 fixed the growth. But opening the Calibre-Web library took
15-18 s whenever its catalogue (8,281 books) was not in memory: after a
restart, and, new in 1.3.38, 3 minutes after it was last used (let go at
11:05:16, tapped at 11:07:37, shown at 11:07:55).

- **The catalogue is kept on a device with memory to spare**
  (aleph_cweb_library.lua, CL.release): it is let go only on a small device
  (a Paperwhite), after 15 minutes unused (was 3, on every device).
- **When it must be read, the library says so at once** (aleph_browser.lua):
  "Opening the Calibre-Web library…", then the library.
- **Timings in crash.log** for the next look: the catalogue read from its
  file (ms, KB, books), the library made from it (ms), the device books
  matched (CW.localIndex, processor ms). Translations. Test 137.

## 2026-11-24 — 1.3.38 Lighter and quicker: rebuilds, downloads, Goodreads, memory

From the 24 Nov review (speed, battery, memory) and the 23 Nov crash logs.

- **Home's rebuilds combined** (aleph_browser.lua, REBUILD_GAP): a rebuild
  answers at once; more asks within 0.5 s are made as one build at its end
  (Home was built in full for each download, scan, cover, setting). Library
  and book pages unchanged.
- **One library scan after downloads stop** (aleph_cweb_library.lua,
  CL.scanSoon, 15 s after the last download): the book downloaded is marked
  on the device in place; the scan, the device-file index and the
  Calibre-Web library are made again once.
- **Goodreads progress every 5%** while reading (aleph_goodreads_track.lua,
  Track.STEP; was every 1%, a background process and a request up to once a
  minute), and the exact percentage when the book closes or the e-reader
  goes to sleep (aleph_gr.lua, Core.sleep; main.lua onSuspend).
- **Calibre-Web's catalogue let go when unused** (CL.release, CL.touch;
  IDLE_RELEASE 180 s after the Calibre-Web library or a description was last
  used); what Home asks (when it was read, whether whole) is kept, so it is
  not read back for that.
- **Covers kept in memory halved on a small device** (aleph_board_ui.lua:
  24 covers / 6 MB on a Paperwhite, 48 / 12 MB elsewhere).
- **Home's minute clock stops under a book** or another full-screen window
  (it woke KOReader each minute to draw nothing); it starts again when Home
  shows.
- **Background work looked at once a second** where nobody waits: covers
  (was 0.3 s), weather (0.5 s), author portraits (0.3 s).
- **Removed**: BookOrbit's Next badge widget (it needed a server's
  achievements and was not offered; aleph_board_decor.lua,
  BoardData.badges), three unused test hooks.
- **Translations**: Aleph sync's messages (they were in English only),
  "Reading insights", "Apps" (es). Test 137.

## 2026-11-24 — 1.3.37 Aleph sync: sleep, Wi-Fi on, and books opened offline

Dark Rise was read to 40% on the Colorsoft and the Kindle went to sleep
with the book open; a book went up only when closed, so the Paperwhite
had nothing newer to offer the next morning.

- **Going to sleep with a book open** (aleph_cloud_sync.lua, Cloud.onSuspend;
  main.lua onSuspend): its place, highlights and bookmarks go up when Wi-Fi
  is on; otherwise the book waits for Wi-Fi.
- **Wi-Fi comes on** (Cloud.onNetworkConnected; main.lua onNetworkConnected):
  after 3 s, books waiting to go up are sent, the open one included when it
  waits; at most once every 20 s.
- **A book opened while offline** is looked up at Dropbox when Wi-Fi comes
  on, with the jump offer then (the open book's look is remembered once it
  has reached Dropbox). README, wiki. Test 136.

## 2026-11-24 — 1.3.36 Week starts on Monday or Sunday

The Reading calendar and the year heatmap began weeks on Sunday, while the
Goals widget's weekly goal began them on KOReader's statistics calendar's
first day (Monday unless set).

- **Settings → Home → Look → Week starts on: Monday / Sunday**
  (aleph_settings_page.lua; setting week_start). Until it is set, KOReader's
  statistics calendar's first day; Monday otherwise (Prefs.firstWeekday).
- **Followed by** the Goals widget's week (BoardData.weekStart), the
  Reading calendar (columns and day initials) and the year heatmap (each
  column a week from that day; BoardData.yearMinutes). This week, Streak and
  Today keep showing the last seven days. Translations. Test 135.

## 2026-11-23 — 1.3.35 Diagnostic: memory after each Calibre-Web download

KOReader grew from 184 to 267 MB over 42 Calibre-Web downloads on 23 Nov and
did not give it back. To find out whether Aleph keeps something per
download or KOReader keeps freed memory:

- **One crash.log line 5 s after each download** (aleph_mem.lua,
  Mem.diagnose; aleph_cweb_library.lua): "memory after download N: device
  has … MB left, KOReader A -> B MB, Lua C -> D MB" (before and after a full
  collection), covers kept and their size (BoardUI.coverStats), Calibre-Web's
  catalogue books, whether its library is built, descriptions kept
  (CL.memStats), book pages still held (Panel.liveCount, weak), heavy jobs
  tracked (Job.heavyCount). Nothing else changes. Test 134.

## 2026-11-23 — 1.3.34 Home not rebuilt behind another window

The end of the same crash.log: after reading Dark Heir (19:42–20:08),
KOReader held 260 MB and the Kindle had 160–190 MB free. Back on Home, the
Silverfish widget was tapped (20:08:50) and Silverfish's window opened over
Home; behind it Home was built twice more (Lua 93 -> 123 MB), and the second
build started Collections from Calibre, which read the 618 MB device file
(1.3.33). Free memory fell to 58 MB, a tap in Silverfish took 8 s to answer,
and the device froze.

- **Home waits while covered** (aleph_browser.lua, Browser:coveredByWindow):
  a rebuild asked for while a full-screen window of another plugin (or of
  KOReader) is open above Home is made once, when Home shows again. Toasts
  and Aleph's own sheets are not windows that cover it. Test 133.

## 2026-11-23 — 1.3.33 Collections from Calibre: no 618 MB read per download

crash.log, 23 Nov 19:18–20:09: 42 books downloaded from Calibre-Web in 18
minutes. After each, the library scan asked for a forced run of Collections
from Calibre; for a book with no #collections in its OPF that run opened
Calibre's device file (metadata.calibre), 618 MB on that Kindle, in a
background process (once at 121 MB free). KOReader itself grew from 184 to
267 MB over the downloads and did not give it back; at 20:08 another run
started at 191 MB free, free memory fell to 58 MB, and the device froze
mid-paint (forced restart).

- **Calibre's device file is not read above 40 MB**
  (aleph_calibre_collections.lua, CC.MAX_DEVICE_FILE, as aleph_cweb.lua's
  CW.MAX_DEVICE_FILE already did): said once in crash.log with its path; the
  OPF inside the EPUB still gives the collections.
- **Runs asked for close together are made once** (CC.SETTLE, 20 s): a
  forced run within 20 s of the last, or asked for while one runs, waits and
  is made 20 s after the last ask (forty downloads: one run at the end).
- **Heavy background work** (aleph_job.lua opts.heavy): not at the same time
  as covers or Calibre-Web's catalogue; tried again later.
- **Never moved into KOReader's own process** when the background process
  cannot start for memory: before, it was then read there, holding up the
  screen and taking KOReader's memory. Test 132.

## 2026-11-23 — 1.3.32 Heavy background work one at a time (Paperwhite killed)

crash.log, Paperwhite, 23 Nov 18:15: a search in the Library started a full
read of Calibre-Web's catalogue (4,440 books) at 147 MB free; the system
stopped that process without a word ("catalogue not read: nil"), covers were
then made at 160 MB free, the book opened for its cover, and KOReader was
killed. At 17:46 the same Kindle had been down to 42 MB, with Lua grown from
56 to 128 MB over a few Home rebuilds.

- **One heavy background job at a time** (aleph_job.lua, opts.heavy,
  Job.heavyBusy): making covers, reading Calibre-Web's catalogue and reading
  Calibre's device files wait while another of them runs (nil, "busy";
  crash.log "background work waits for another"). Lua's garbage is collected
  before a heavy one starts, so its copy of KOReader does not carry it.
  Lighter work (sync, weather, Goodreads) is not held up.
- **More free memory asked of a small device** (aleph_mem.lua, Mem.totalKB,
  Mem.small: under 700 MB in all, as a Paperwhite's 512): Calibre-Web's
  catalogue from 200 MB free (140 elsewhere), covers from 120 MB (80).
- **A read the system stopped is said so** (aleph_cweb_library.lua,
  aleph_cweb_page.lua): "Calibre-Web could not be read: the e-reader ran
  short of memory…", and not tried again on its own for half an hour (Check
  Calibre-Web now still can). A catalogue read waiting for covers is tried
  again in 20 s, with nothing shown.
- **Home gives back memory sooner** (Mem.relieve): on a small device from
  200 MB free (120 elsewhere), and on any device once Lua holds 90 MB.
- Translations. Test 131.

## 2026-11-23 — 1.3.31 Aleph sync: Sync sends the book you are reading

- **The open book goes up with Sync** (aleph_cloud_sync.lua, Cloud.syncAll):
  Sync now in the reader menu sends the book open now, with the place you are
  at, before bringing in the other e-reader's changes. Until now a book went
  up only when it was closed, so a Sync made while reading did not take your
  place to the other e-reader.
- **Home's button is called Sync with Aleph sync on** (aleph_actions.lua,
  aleph:refresh): it was "Refresh" unless KOSyncthing+ was installed, though
  it synced through Dropbox. Its description (Settings → Widget actions)
  names Aleph sync first. README, wiki. Translations (build.py reads tr/ and
  trx/ files up to 99, not 39). Test 130.

## 2026-11-23 — 1.3.30 Aleph sync: the jump offer sooner

crash.log of both Kindles, 23 Nov: Carrie opened on the Paperwhite at
17:45:14 and the offer to go to the Colorsoft's place came at 17:45:28. Of
those 14 seconds, 8 were Aleph's own wait before looking at Dropbox, and the
look (a new access token, the folder's list, the file) took about 4.

- **The look starts 1.5 s after the book is ready** (aleph_cloud_sync.lua,
  OPEN_LOOK_DELAY; was 8 s). It runs in a background process as before, so the
  first page is not held up.
- **Its answer is checked every half second** (Cloud.pull's new opts.every;
  other pulls still every 2 s).
- **The Dropbox access token is kept** (aleph_dropbox.lua returns how long it
  lasts; setting aleph_cloud_access): looks and uploads reuse it until five
  minutes before its four hours end, so most looks skip the token request.
  A kept token that does not work is replaced once in the same look.
- Expected: the offer about 4–6 s after opening instead of 14. Test 129.

## 2026-11-23 — 1.3.29 Settings pages use their space

A settings page too tall for the screen is shown in pages. A block of rows
(Settings → Library's Goodreads rows, for instance) that did not fit in what
was left of a page went whole to the next one, leaving the page half empty:
the Library settings took three pages, one of them only Goodreads.

- **Blocks are cut where the page ends** (aleph_settings_page.lua,
  Settings.split; aleph_menu_ui.lua, MenuUI.splitGroup's new first_room): the
  first rows fill what is left of the page, under the block's title, and the
  rest go on at the top of the next page. A block moves whole only when not
  even its first row and title fit. Pages that fit on the screen are
  unchanged; Book margins' pages benefit too. Test 128.

## 2026-11-23 — 1.3.28 Settings > Home > Games: names clear of their icons

The Games page's 40dp icon circles sat in list rows' 24dp icon column, so
each circle ran over the start of the plugin's name.

- **Icon column as wide as its icon** (aleph_menu_ui.lua, MenuUI.row): at
  least 24dp as before, wider for a larger icon, with the same 14dp gap
  before the label. Rows with ordinary icons are unchanged.
- **Hairlines** on the Games page start past the circles
  (aleph_games_page.lua). Test 127.

## 2026-11-23 — 1.3.27 A chosen widget colour keeps Accents

Choosing a colour for a widget (Customize Home → select it → Colour) with
Home's colours on Accents drew that tile as Tinted: washed background and
coloured edge.

- **Accents stays Accents** (aleph_board_colour.lua): Colour.tinted follows
  the scheme only. In Accents a chosen colour goes to the tile's marks (bars,
  dots, chart cells, header icon), as the widget's own colour does, on a white
  tile; in Tinted it washes the tile as before.
- **Ink tiles keep the 1.3.14 fix** (Colour.chosen, Colour.inkFill): Continue
  reading, the clocks and the moon take the chosen colour's deep shade in
  Accents too, since they have no marks to show it in. README, wiki.
  Test 114 brought in line.

## 2026-11-23 — 1.3.26 Aleph sync: the same book in two different files

Two copies of one book (Carrie on the Colorsoft and on the Paperwhite) never
synced: a book was found by KOReader's partial MD5 of the file, and Calibre
writes the EPUB again each time it embeds metadata (Polish, Send to device),
so the MD5 changes though the text does not.

- **Book identity** (aleph_cloud_sync.lua): Calibre's UUID and the Goodreads
  id from the EPUB's OPF; the file name is `u_<uuid>+gr_<id>.<device>.json`
  (MD5 only for a book with neither). Any shared key matches; old MD5 names
  still match by MD5. Of several files from one device for one book, the
  newest is used.
- **Places only where the text is the same**: each copy's spine (the size of
  every content document, in order) goes with its state. Highlights, notes,
  bookmarks, deletions and the position are taken only when their
  DocFragment has the same size in both copies (or the file is the same).
  Otherwise the position is offered on opening as an approximate percentage.
  Status and stars sync for the same book in any case.
- OPFs are read once per file (size and time) into
  `<settings>/aleph_cloud_ids.lua`; a library pull reads at most 300 at a
  time, in its background process. Books never opened here are included in
  the pull (their identity comes from the file).
- The jump offer on opening is translated now, with its new "approximate"
  wording (the Aleph sync file had no translations). README (Aleph sync,
  new), wiki Sync two e-readers. Translations. Test 126.

## 2026-11-23 — 1.3.25 Calibre-Web: the catalogue without running out of memory

crash.log, 2026-11-23: opening the Library on Calibre-Web held the screen
for 14 seconds (the kept catalogue read in, every book's description with
it), then the catalogue was read again in the background: free memory went
from 351 MB to 42 MB in five minutes (the read never finished; covers, a
download and Collections from Calibre each started another process
meanwhile) and the system closed KOReader ("Killed").

- **Books kept small** (aleph_cweb_library.lua, slim): the background
  process takes Calibre's lines apart as it reads (rating, series) and
  keeps no description in the catalogue; each page's descriptions go to a
  file of their own (cache/aleph/cweb/desc_<read>_<page>.lua), read when a
  book's page or its About opens (CL.fillDescription). Each page is let go
  of as soon as it is read. The catalogue is handed over in a file of its
  own and the old one is let go before the new is read in.
- **Stops when memory runs low** (CL.MIN_FREE_KB, 90 MB): the books read so
  far are kept and shown, the list says "Not all read: memory was low", and
  the next read starts over. Not started at all below CL.START_KB (140 MB):
  the Check button says why. The series lists are not read when memory is
  low or the read was cut short.
- **Most checks read one page** (firstOf): every ten minutes at most only the
  first page of the newest-first list is looked at, and the whole catalogue
  read again only when it changed, once a day, after a cut-short read, or
  with Check Calibre-Web now.
- **No covers while the catalogue is read** (Browser:fetchCwebCovers): one
  background process at a time; the page asks for them when it is done.
- A catalogue in 1.3.17–1.3.24's layout is dropped and read again.
- Tests 87, 98 and 99 brought in line with 1.3.20 (finishing a Currently
  reading book sends no extra dated reading). Translations (and the four
  Aleph sync texts 1.3.20 left untranslated). Test 123.

## 2026-11-23 — 1.3.24 Aleph sync: a book left out is a failure

- **Snapshot failures** (aleph_cloud_sync.lua, pushMany): a state that cannot
  be taken, encoded or written is counted. All failed -> false,
  "snapshot_failed" (syncAll, its last upload and uploadAll stop; only
  "nothing" goes on). Some failed -> the batch is sent, but on_done(ok) is
  false, so "up to date" / "all sent" is never shown with books left out.
  Books with no state yet (not rolling, no checksum) are still just skipped.

## 2026-11-23 — 1.3.23 Aleph sync: own Dropbox client, failures reported (second review included)

- **Own Dropbox client** (aleph_dropbox.lua, new). KOReader's Dropbox code is a
  private table inside the Cloud storage plugin (loaded with dofile, not
  require), and its methods use dot syntax, so the 1.3.20/21 `require()` and
  `api:method()` calls could not work. Aleph now calls Dropbox's HTTP API
  directly in the background process (token refresh, create folder, list,
  upload, download). Lua 5.1/LuaJIT syntax only.
- **Failed uploads stop the sync** (aleph_cloud_sync.lua, syncAll): the pull
  runs only after the pending states went up; the final upload of merged
  states must also work before "up to date" is reported.
- **Batch result is honest**: an upload batch is ok only if every book was
  sent; the books that were sent are still unmarked, the others stay pending.
  A failed download also makes a pull "not ok".
- **Could-not-send vs nothing-to-send** (pushMany returns false, "nothing" or
  "unavailable"): a push that cannot start (low memory) stops the sync, in
  syncAll, its final upload and uploadAll; "nothing to send" goes on.
- **Folder creation** accepts only path/conflict/folder as "exists" and stops
  the upload when it fails; a folder listing that is cut off is an error.
- **Open book**: another device's newer position is offered even if it is
  earlier in the book (change time decides, distance only sizes the prompt).

## 2026-11-23 — 1.3.20 Goodreads: no second reading; Aleph's own Dropbox sync

- **No duplicate Goodreads reading** (aleph_gr.lua, aleph_goodreads_send.lua,
  aleph_gr_legacy.lua, aleph_gr_parser.lua). Finishing a book that is on
  Currently Reading no longer adds a dated reading: Goodreads finishes the one
  it has (with the start date) when the book moves to Read. An unknown reading
  count is nil, no longer 0, so it cannot be taken for "none".
- **Aleph sync (Dropbox)** (aleph_cloud_sync.lua, new): position, highlights
  and notes, page bookmarks, status and stars kept the same on two e-readers
  without Syncery. One JSON file per book and device in <folder>/Aleph/;
  every request in a background process with a time limit (a Dropbox call on
  KOReader's own loop held the screen for 5 minutes on 2026-11-22). A book
  that is open is never edited from outside: its position is offered, the
  rest is put into the sidecar once it is closed. Tools > Aleph sync
  (Dropbox); Home's Sync button and the reader's Sync use it when it is on.
  Rolling documents only. 1.3.20 after a review of 1.3.19: uploads go one at
  a time, from a folder of their own, and a book's "still to send" mark is
  cleared only by its newest state; a deletion made here is tombstoned before
  anything is taken in; status and stars have their own change time; numeric
  bookmark pages get a key; the folder picker uses the Cloud storage plugin's
  list when there is one; the Dropbox client is looked for in both places;
  each failed file is logged; uploads of the whole library go twenty at a time.

## 2026-11-21 — 1.3.18 Bingo tags are not genres in Calibre-Web either

Calibre tags like "bingo: set in Africa" name a Book bingo square; the
device's library never showed them as genres, but the Library showing
Calibre-Web (1.3.17) did: as genre chips on a book's page and in the Genre
filter.

- **Left out of Calibre-Web's genres** (aleph_cweb_library.lua, genresOf),
  as aleph_local.lua leaves them out of the device's. Test 123.

## 2026-11-21 — 1.3.17 Calibre-Web in the Library

Calibre-Web had a page of its own: the server's lists as folders, books as
rows, a plain book page with Calibre's "RATING: / TAGS: / Genre:" lines in
the description. It is now in the Library, as the books on the device are.

- **This device / Calibre-Web** (aleph_browser.lua, librarySheetModel,
  setLibrarySource; aleph_library_view.lua, sortSheet): Sort and filter
  starts with a Library switch once a server is set. Saved for the library
  like the sort; Go to → Calibre-Web and the Calibre-Web widget open the
  Library on Calibre-Web. The toolbar's third button says Calibre-Web (a
  cloud) in place of Collection, which Calibre-Web has not. A list of one
  author, series, genre or a search made from Calibre-Web's list or a
  Calibre-Web book's page stays in Calibre-Web; the ones from Home are the
  device's.
- **The whole catalogue, kept** (aleph_cweb_library.lua, new): read once in
  a background process, every page of the server's newest-first list (its
  order is the order added; Calibre-Web's dates are the dates added), kept in
  cache/aleph/cweb/catalogue.lua and shown at once after that; read again
  in the background at most every ten minutes while the list is open (Check
  Calibre-Web now in the sheet; after a failure not again on its own for
  five minutes). Series from Calibre's "SERIES: Name [3]" lines when the
  books have them, otherwise from the server's Series lists (the "All"
  letter when there is one), read in the same process and kept until the
  catalogue changes or for a week. The first time, the page says how many
  books have arrived so far.
- **Sorted and filtered as the device's books** (Local.query and the rest
  on the catalogue's books): title, author (first or last name), series,
  added, read, progress; reading status, genre (Calibre's tags), format,
  and the extra filters language and released (from dcterms:language and
  dcterms:issued). A book that is on the device (Calibre's record of it,
  else title and author) carries the device mark, its cover, reading
  status, progress, last read and rating. Holding a book opens its page.
- **Covers** (Browser:prepareCwebCover, fetchCwebCovers): the device's own
  for a book that is here; else Calibre-Web's, asked for after the page is
  drawn (this page's, then the next's, 24 at most at a time), kept in the
  cache. A cover is asked for once a session (aleph_cweb.lua, CW.covers): a
  server without one is not asked again and again. Offline, books not on the
  device are greyed, as Home's are.
- **The book page as Aleph's** (aleph_detail.lua, Detail.buildCweb): cover,
  series (its list in Calibre-Web), title, authors, Calibre's rating (the
  device's, and settable, when the book is here) and status, Download (and
  the format, when there are several) or Read / Resume and Update; the
  facts (added, language, released, format and size); the description
  without Calibre's lead lines (CW.splitSummary: RATING, TAGS, SERIES and
  custom columns like Genre and Goodreads Shelves; the rating and series are
  used); genre chips and Similar books / More by, from Calibre-Web. The
  "…" menu and the status are the device's copy's.
- The old Calibre-Web page (aleph_cweb_page.lua) is no longer opened.
  Local.query's last tie-break works for books without a file (path or id).
  Translations. README. Tests 123, 124, 125.

## 2026-11-21 — 1.3.16 "Light" for the frontlight, not the colour

In Spanish, French and Italian the frontlight showed as Claro / Clair /
Chiaro ("light" as in a pale colour). Aleph asks KOReader's own catalogue
first, and KOReader's has the plain word "Light" as the colour.

- **The frontlight's "Light" has its own context** ("Frontlight"; the
  Light sheet, the Light widget and its editor entry, the Controls button,
  the top bar, Settings' Light section): KOReader has nothing for it, so
  Aleph's own word is used — Luz, Lumière, Luce. The text colour's
  "Light" (wallpaper) stays Claro / Clair / Chiaro. Translations. Test 122.

## 2026-11-21 — 1.3.15 Any colour for a widget, from the colour wheel

- **The colour wheel in Customize Home's colours** (aleph_board_host.lua,
  boardColourBar; aleph_board_edit.lua, edit-colour-wheel): after the
  eleven swatches, a last circle (a palette; once used, the colour picked,
  ringed) opens the colour wheel of the highlight colours
  (aleph_color_wheel.lua), starting at the widget's colour. Use keeps the
  colour with the widget as "#rrggbb" (item.colour); Reset gives the widget
  its own colour back. The bar names the colour (its hex) on the left.
- **Its shades** (aleph_board_colour.lua, Colour.familyFromHex, isHex): made
  as a cover's are, from the colour's hue: the deep shade dark enough for
  white text, the wash pale enough for black, the ink and tint between;
  a grey or beige keeps its little colour. Worked out once per colour and
  kept. Drawn like the eleven: tinted in Accents and Tinted alike, in the
  e-ink boost, turned for night mode.
- Nothing costs more than the eleven did: the wheel is drawn only while it
  is open. Translations. README. Test 114.

## 2026-11-21 — 1.3.14 A chosen widget colour shows in Accents too

GitHub issue #6 (Kobo Libra Colour, 1.3.0): a colour picked for a widget
(Customize Home → select it → Colour) showed only with Home's colours on
Tinted. In Accents (the default) the tile stayed white, and Continue
reading turned plain black instead of following its cover.

- **A chosen colour tints its tile in either scheme** (aleph_board_colour.lua,
  Colour.tinted(ctx, key)): a tile whose key is a colour family (one chosen
  for it) is drawn as Tinted draws it, wash, edge and all, the rest of Home
  staying in Accents; an ink tile (Continue reading, the clocks, the moon)
  takes that colour's deep shade instead of black. Colour.chrome and
  Colour.inkFill ask for the tile's own key. Widgets with their own colour
  are drawn as before. README. Test 114.

## 2026-11-21 — 1.3.13 Calibre-Web behind a proxy: redirections followed

A Calibre-Web on a seedbox (https, under /calibre-web) gave "Calibre-Web
answered with an error" every time.

- **Redirections followed** (aleph_cweb.lua, request): LuaSec does not
  follow them for https, and a server behind a proxy usually sends /opds on
  to /opds/ (or to its own address). Up to five are followed now, each try
  with a fresh sink; the login goes along only to the same server; links
  in the page are read against the address the answer came from.
- **The server's answer told**: the error says its status ("…an error
  (502)…"), and crash.log has "Aleph: Calibre-Web answered <status>
  <error> at <address>" (a download too), so the next problem can be found.
- Translations. Test 121.

## 2026-11-21 — 1.3.12 Calibre-Web's settings saved at once

- **Calibre-Web's settings** (aleph_cweb.lua, CW.set): written to KOReader's
  settings file as soon as one changes. They were kept in memory until
  KOReader next saved its settings, so the address, username and password
  were lost when the device froze (1.3.9-1.3.10) and was restarted by hand.

## 2026-11-21 — 1.3.11 Calibre-Web opened without stopping the device

A crash.log (Kindle): after Go to → Calibre-Web the device stopped
answering; the log ends as Aleph's menu closes, before the page was shown
or the server asked.

- **Calibre's device file read in the background** (aleph_cweb.lua,
  CW.localIndex): to know which books are already on the device, 1.3.9 read
  metadata.calibre (Calibre's record of every book it sent, which can be
  tens of megabytes) on the spot, in KOReader's own process. Now the page
  opens at once with matches by title and author, and the file is read in
  a background process (put off while memory is low), its uuids, places and
  dates kept in cache/aleph/cweb/index.lua; the page is redrawn when they
  arrive, and the next time the kept file is used, until metadata.calibre
  changes (date or size). Files over 40 MB together are not read: title
  and author only.
- crash.log says when Calibre-Web opens (with the number of books), when
  the server is asked (its address without the path), and when Calibre's
  file was read (books, seconds).

## 2026-11-21 — 1.3.10 Show the password while typing it

- **An eye in password prompts** (aleph_input.lua, Prompt:_eyeRow,
  _toggleEye): a prompt for a password (text_type "password": Settings →
  Library → Calibre-Web → Password) has "Show password" with an eye under
  the field; a tap shows what is typed, and "Hide password" (eye-off) turns
  it back to dots. Translations.

## 2026-11-21 — 1.3.9 Calibre-Web

- **Calibre-Web, browsed and downloaded from** (new aleph_cweb.lua,
  aleph_cweb_page.lua): through the server's OPDS catalogue (Calibre-Web's
  /opds, or Calibre's content server). One page with a stack of views: the
  catalogue's lists as the server offers them, their books (cover, title,
  authors, and "On this device" or "Update available"), Load more for the
  server's next page, a search (the feed's template, else /opds/search/…),
  and a book's page: cover, title, authors, series, formats with sizes,
  tags, the description (a tap shows it whole), and Download (EPUB first;
  Other format), or Open, and Update when there is one. Back goes up the
  stack.
- **Nothing runs until it is opened**: every request in a background
  process (aleph_job.lua), only while Wi-Fi is already on; covers fetched a
  page at a time into cache/aleph/cweb (put off while memory is low); a
  download saved as .part and renamed only once whole, then a library scan.
  Errors in words: Wi-Fi off, the login refused, no catalogue at the
  address, the server unreachable or answering with an error.
- **Already on the device** (CW.localIndex, CW.match): by Calibre's uuid in
  metadata.calibre (Calibre's USB or wireless device file, with when
  Calibre last changed the book), else by title and author (the author's
  longest name, so "Austen, Jane" is "Jane Austen"). **Update available**
  when the server's book changed more than five minutes after the later of
  Calibre's record and the file's date, and the server has the device's
  format; Update (after a confirmation) replaces the file at its place, so
  reading position, highlights and notes stay.
- **Doorways only**: Go to → Calibre-Web in Aleph's menu (aleph_menu_sheet.lua,
  shown once a server is set), and the **Calibre-Web** widget (Add widget →
  Library; S, M; brown): the server's name and Browse and download, nothing
  asked of the server; without a server, a hint where to set it up, and a
  tap opens Settings → Library.
- **Settings → Library → Calibre-Web** (aleph_settings_page.lua): Server
  address, Username, Password (typed as dots: aleph_input.lua text_type),
  Download folder (else the first library folder, else KOReader's home).
  Saved as aleph.cweb; the password as typed.
- Translations (pt_BR, es, fr, it). README.

## 2026-11-21 — 1.3.8 Highlight menu: the colours' names, if wanted

- **Names of the colours** (Settings → Reader → Highlight menu → Colours;
  off unless turned on; hl_menu_colour_names; aleph_hlmenu_page.lua): each
  colour's name under its circle in a highlight's menu (aleph_highlight.lua,
  actionsBuild), bold for the current one. A long name steps down in size
  from 11 to 9; one that does not fit even at 9 is left out (a blank line
  keeps the circles level). With names on, a colour's cell is 64 wide
  instead of 54, within the screen. Reset turns it off. Translations.

## 2026-11-21 — 1.3.7 Highlight menu: choose its colours and buttons

- **Settings → Reader → Highlight menu** (new aleph_hlmenu_page.lua;
  aleph_settings_page.lua): two tabs with a switch per item. Colours: each
  highlight colour, with its swatch and name; 4 to 9 shown, in KOReader's
  order (hl_menu_colours_off). Buttons: Style, Dictionary, Search, Note,
  Pin, Details, Copy, Wikipedia, Translate, X-Ray, Delete and More, 4 to 7
  shown, in that order; More is always there (it has the rest)
  (hl_menu_buttons). A switch past a limit says so ("At least four",
  "Up to seven buttons", "Up to nine colours"). Reset: every colour, and
  Style, Dictionary, Search, Note, Pin, Delete, More as before.
- **A highlight's menu** (aleph_highlight.lua: MENU_BUTTONS,
  Highlight.menuButtons / menuColours / setMenuButton / setMenuColour /
  resetMenu; actionsBuild): shows what was chosen. KOReader's own buttons
  (Dictionary, Search, Copy, Wikipedia, Translate) and X-Ray and Pin only
  when they are there for that highlight. Its width follows its rows (a
  button 76, a colour 54, at least 360), never more than the screen less
  12 on each side; circles and labels shrink to fit.
- **More from a highlight**: leaves out whatever the row has (and the
  KOReader buttons Note and Pin stand for); Details is in it unless the
  row has Details.
- Translations (pt_BR, es, fr, it). README.

## 2026-11-21 — 1.3.6 The top menu's Controls tab, editable

A reader (Kindle Basic 2024) changed the buttons in Settings → Widget
actions → Quick settings and expected the top menu's Controls tab to
follow; those are the Home widget's buttons, and the Controls tab's were
fixed.

- **Settings → Top menu → Controls tab → Buttons** (aleph_actions.lua,
  aleph_actions_page.lua: Page.openControls; aleph_settings_page.lua): the
  same editor as the Quick settings widget's (Action, Icon, Name, Remove,
  Earlier, Later, Add a button, Reset), for a list of its own, up to eight
  (aleph.top_controls). Its actions: the tab's own controls (Wi-Fi, Night,
  Rotate, Light, **Sleep** (new), Restart, Exit), Aleph's (those that are
  controls already left out; the others open Home and run there:
  TopBar.runAction) and KOReader's and plugins' gesture actions.
- **The Controls tab** (aleph_topbar.lua, TopBar:controls) is built from
  that list; without one, as before (Wi-Fi, Night, Rotate, Light, Restart,
  Exit). Controls keep what they did (Wi-Fi's hold lists networks, lit
  while on); a name chosen replaces theirs, an icon chosen replaces the
  bundled one (drawn from Aleph's icons, black, and white while on:
  aleph_topbar_panel.lua, tile.file / tile.white). Sleep runs KOReader's
  own Sleep (the gesture action "suspend") after the menu closes.
- The Quick settings widget's buttons and the Controls tab's are separate,
  and both pages say which they change. README.
- New icon (Lucide, ISC): power.

## 2026-11-20 — 1.3.5 Highlight menu: every colour in the row

- **A highlight's colour row** (aleph_highlight.lua, actionsBuild): every
  highlight colour, in KOReader's order (the order of the colour panel),
  instead of the five used most; circles of up to 40, smaller when nine
  need it. The colours stay in the same place each time. The count of
  colours chosen (highlight_colour_use, 1.3.3) is no longer kept.

## 2026-11-20 — 1.3.4 Games widget

- **Games** (new widget, Customize Home → Add widget → Device; sizes M, S,
  W, L; rose): the installed games as circles with their icon and name, as
  many as fit (cells of 72 or more; a tall tile has two rows); a small tile
  shows two by two, icons only. A tap on a game opens it; a tap beside
  them opens Settings → Home → Games. Without games, a hint says where to
  add one.
- **Which plugins are games** (new aleph_games.lua): every enabled plugin
  whose name, title or description has a game's word (game, sudoku,
  murdoku, minesweeper, chess, solitaire, 2048, wordle, crossword, puzzle,
  nonogram…). The reader can show or hide any plugin (games_shown); only
  what differs from the guess is saved.
- **Icons**: a known game gets one by its name (Sudoku grid-3x3,
  Minesweeper bomb, Murdoku search, Chess chess-knight, Solitaire
  playing-cards, 2048 hash, Tetris blocks, Wordle spell-check…), others
  gamepad-2. **Settings → Home → Games** (new aleph_games_page.lua) lists
  every plugin, games first: a switch for the widget and a pencil for the
  icon, from Aleph's icons (choosing the usual one goes back to it;
  games_icons).
- **Opening a game**: as its menu entry does, the one the top menu's Apps
  tab found for it; without the Apps tab, the entry the plugin adds to
  KOReader's menu. A game with a submenu opens its first entry. If none
  can be found, a message says to open it from KOReader's menu.
- New icons (Lucide, ISC): gamepad-2, bomb, dices, puzzle, crown, spade,
  club, diamond, brain, grid-2x2, hash, blocks, shapes, joystick, castle,
  chess-knight, chess-rook, playing-cards, ghost, square-asterisk,
  spell-check.
- Translations (pt_BR, es, fr, it).

## 2026-11-20 — 1.3.3 Highlight menu: colour row, new button order, arrows optional

- **A highlight's menu** (aleph_highlight.lua, actionsBuild):
  - The buttons, in this order: Style, Dictionary, Search, Note, Pin (with
    pins on), Delete, More. Dictionary and Search are KOReader's own
    buttons (run with the highlight as the selected text), shown only when
    KOReader has them. Labels step down in size to fit seven in a row; the
    menu is a little wider (540 instead of 500).
  - On a colour screen, a row of five colour circles above them, without
    names; the highlight's colour is checked, a tap recolours it and the
    menu stays. The five are the colours used most: each choice of colour
    in this menu or the style sheet is counted in Aleph's settings
    (highlight_colour_use), plus this book's highlights; ties in KOReader's
    order. The highlight's own colour is always among them.
  - The Start and End arrows and the Word / Letter step are gone, the posts
    at the ends doing the same. **Settings → Reader → Arrows in the
    highlight menu** (off unless turned on; highlight_arrows) brings them
    back, for PDFs or for those who use them.
- **More from a highlight** (onShowHighlightMenu with an index): leaves out
  what the row has (Dictionary, Search, Add note, Pin) and ends with
  **Details**. The menu for selected text is unchanged.
- Translations of the new setting (pt_BR, es, fr, it).

## 2026-11-20 — 1.3.2 Reading bingo is now Book bingo

- **Book bingo** (aleph_board_edit.lua, aleph_board_widgets.lua,
  aleph_bingo_page.lua, aleph_bingo.lua; README): the widget, its card's
  page, the book page's question and the toast are called Book bingo, the
  name readers know it by. Only the name changed: the widget's type
  (bingo) and the card kept in Aleph's settings are the same, so a card
  being filled carries on. Translations: Bingo de livros, Bingo de
  libros, Bingo de livres, Bingo dei libri.

## 2026-11-20 — 1.3.1 Way back stays until its chevron

- **The way back stays while reading** (aleph_search.lua, showBack). The
  strip at the foot ("Go to most recent page", after a jump or a search)
  went away at the first page turn or tap on the page. Now pages turn and
  taps reach the book under it as before, but only its chevron (or a Back
  key) puts it away. Its "From page … to …" follows the pages turned, and
  is redrawn only when the page shown changes.

## 2026-11-20 — 1.3.0 (release)

Everything from 1.2.8 to 1.2.59 (see below), released as 1.3.0:

- **Goodreads inside Aleph**: Aleph keeps Goodreads up to date itself (Currently reading, progress, Read with the day and stars, offline queue), never marks a book Read twice, and warns about advokatb's plugin, whose sign-in, settings and book links it takes over.
- **New widgets**: Goals (with rings on a large tile), Daily, Weekly and Monthly goal, Reading DNA, Monthly challenge, Reading rhythm, Year projection, Diversity score, Reading bingo, Weather, Hours read, Time read and Books and pages; every widget in its own colour.
- **X-Ray**: a name's card shows where it comes up (chapters, first seen, most mentions, latest) and who it is often with; Detailed descriptions for main characters with AI.
- **Library**: collections from Calibre's #collections column; rename and delete collections; sort Reading by progress; tap an author on a book's page.
- **Home**: fonts for Home and the top menu; Home's text readable over any wallpaper (Auto, Dark, Light, Outline); the wallpaper picker opens in the device's images folder; Finish forecast from a new book's real pace.
- **Reading**: a way back after any jump (contents, Go to page, links, bookmarks, pins); hold Wi-Fi in the top menu for the networks in range; Bluetooth switch with the Kobo plugin; pages follow the screen when it turns.
- **French and Italian**; Portuguese and Spanish checked.
- **Time read and Books and pages** (new in 1.3.0 itself; after the Reading Log plugin's charts of those names, written for Aleph; aleph_board_widgets.lua W.time_read and W.books_pages, aleph_board_data.lua year_months, aleph_stats_reader.lua Session:monthStats). Statistics, sizes XL and L like Year in reading. **Time read** (blue, picked at random): this year's hours month by month as bars, the year's total beside the title, the current month in the widget's ink with its hours over it, a scale of hours. **Books and pages** (green): books finished and pages read each month as two smooth lines (books on the left scale, pages on the right one, "15k" above 10,000), with the year's totals as the legend. Hours and pages come from KOReader's statistics in one query (each page at most ten minutes; a page counted once per book and month); books from the year's finished books, as the yearly goal counts them. Translated into Portuguese, Spanish, French and Italian. Tests: 113.
- **A colour for each widget** (new in 1.3.0 itself; aleph_board_colour.lua CHOICES, tileKey, choiceName; aleph_board_host.lua boardColourBar; aleph_board_edit.lua edit-colour, edit-colour-set; saved as `colour` with each widget in the layout, aleph_board_store.lua). In Customize Home, a selected widget's bar has **Colour** on a colour screen: Default (the widget's own colour) or Yellow, Orange, Green, Blue, Red, Purple, Gold, Teal, Pink, Brown or Dark blue, shown as swatches with the chosen one ringed. It is kept for that one widget on that page (two shelves can differ) and drawn at once. No cost while drawing: the tile's colour family is looked up as before, from the chosen name first. Hidden with Colour off or on a screen without colour, where a chosen colour does nothing. Translations. Tests: 114.
- **Wallpapers** (the repository's wallpapers folder and aleph-wallpapers.zip, not the plugin): seven, at the Kindle Colorsoft's 1264 × 1680, with Three Kings and St Patrick's Day new.
- **Lighter and steadier**: background work waits when memory is low, Home frees memory when it runs low, a memory diary and the background jobs in crash.log, a fixed timer that piled up while reading, a tap on a text field always brings the keyboard up.

## 2026-11-20 — 1.2.59 Gathering dust shows the book's cover

- **Gathering dust** (aleph_board_decor.lua): the book showed Aleph's made-up title card instead of its cover on the days its cover had not been made yet. Home asks for covers only for the first few books of each list, and the day's dusty book can be anywhere among the unopened ones (a book never opened has often never been shown anywhere else either). The widget now asks for its book's cover itself; when it arrives, Home is drawn again with it.

## 2026-11-20 — 1.2.58 Reading rhythm in orange

- **Reading rhythm** (aleph_board_colour.lua) is orange instead of green.

## 2026-11-20 — 1.2.57 Finish forecast: a new book's pace over the days it has been read

- **Finish forecast** (aleph_board_data.lua, aleph_stats_reader.lua): the minutes a day were the book's reading time in the last 14 days divided by 14, always. For a book started two days before, half read since, that gave about a seventh of the real pace ("4 h 38 min left at ~21 min a day", finishing in two weeks). Now that time is divided by the days from the first time the book was read in those two weeks to today, both counted (1 to 14; `BoardData.paceDays`); a book read for longer is unchanged. Still at least 5 minutes a day.
- Tests: 112 (112: the days counted and a forecast for a book started two days before).

## 2026-11-20 — 1.2.56 Hours read: since when and this year on a narrow tile again

- **Hours read** (aleph_board_widgets.lua): 1.2.55 left out a layout. On the small tile, where the books do not fit on the line and there is no room for a third line, it went down to this year alone. The layout 1.2.54 used there is back in the list: since when, then this year (without the books), tried before the one-line layouts.
- Tests: test111 also draws that tile.

## 2026-11-20 — 1.2.55 Hours read: its lines whole, in any tile

- **Hours read** (aleph_board_widgets.lua): on a tile a little shorter (a medium tile in a short row) the widget fell back to its smallest layout and left out since when and the books; on a narrow one the books were cut ("124 h this year · 1…"). Now a line is used whole or not at all, and the layouts tried are, in turn: since when, then this year · the books; since when, this year and the books on three lines; all three on one line under the number (a wide, short tile); this year · the books; this year; the number alone.
- Tests: test111 also draws a narrow, tall tile (three lines) and a wide, short one (one line).

## 2026-11-20 — 1.2.54 Hours read widget

- **Hours read** (Customize Home → Add widget → Statistics; small or medium; teal, picked at random): all the hours read on this device, since when ("since Mar 2024"), this year's hours and how many books they were spent on. Under 10 hours it shows a decimal (2.5 hours). Tapping it opens Reading insights. Each page counts for at most ten minutes, as in When you read, so a book left open does not add hours. New `Session:totalTime` / `StatsReader.getTotalTime` (one query over KOReader's statistics, kept until the database changes), `W.hours_total`.
- Translated into Portuguese, Spanish, French and Italian.
- Tests: 111 (111: the widget in four sizes, a decimal under 10 hours, the empty tile).

## 2026-11-20 — 1.2.53 A tap on a text field always brings the keyboard up

- **Aleph's text prompts** (search, owner information, collection names, keys and the rest, aleph_input.lua): a tap on the field now brings up the on-screen keyboard on a touchscreen. Reported: the keyboard did not come up to search or to type personal details. KOReader hides the on-screen keyboard, even when the field is tapped, when it thinks a keyboard is attached and Settings > Keyboard > Show virtual keyboard is off. A device with keys counts, and so does anything KOReader's External keyboard plugin takes for a keyboard (some Bluetooth page turners). KOReader's own fields behave the same way there; turning Show virtual keyboard on fixes those too. In Aleph's prompts the keyboard still does not open by itself in that case (for whoever really has a keyboard), but a tap on the field now opens it.

## 2026-11-19 — 1.2.52 Every background job named in crash.log

- **Background jobs started without a name are named after the file that started them** (aleph_job.lua): the test crash.log had "background job started: ?" three times (the library index going to sleep and at exit, the X-Ray descriptions); now "aleph_local", "aleph_xr_ai" and so on.
- Checked in that log (1.2.51, 18:36 to 19:42): the reading memory line came once every 10 minutes (18:55, 19:05, 19:17 after a sleep, 19:27, 19:37), never twice; Home pages 1 to 4 and the X-Ray page built and drawn in portrait and landscape with no error; memory stayed between 280 and 450 MB left all session.

## 2026-11-19 — 1.2.51 Low memory on Home: freed sooner, covers wait

A crash.log: KOReader started with three new books. While Home's first page was built six times in 14 s (covers arriving), the device went from 372 MB left to 141 MB, as the covers were made in other processes, then back to 206 MB; after swiping to Home's second page 63 MB were left, after the third 38 MB, and the next tap froze the device for three minutes (a Kindle with that little left spends its time reading its own programs back from storage). The log does not say what took the memory between the second and third page: KOReader's process or another one.

- **Home's line in crash.log says more** (aleph_board_host.lua, aleph_mem.lua): "Home page 2 built, device has 63 MB left, KOReader uses … MB, of which Lua … MB", so the next log tells whether Aleph's own process grew.
- **Below 120 MB left, a Home page that has just been built frees what is no longer used** (`Mem.relieve`): a full garbage collection (pictures of widgets no longer on screen are freed only then) and Aleph's cover cache down to the covers last drawn; how much that gave back goes into crash.log.
- **Covers wait below 80 MB left** (aleph_cover_job.lua): making them opens each book in another process, which took about 200 MB here; the books are tried again half a minute later.
- **Every background process in crash.log** (aleph_job.lua): "Aleph: background job started: covers (3) - 150 MB left".
- Version numbers go on from 1.2: 1.3.0 is now 1.2.49 and 1.3.1 is 1.2.50 (1.3 is not released yet).
- Tests: 110 (110: freeing on low memory, covers waiting, the summary line).

## 2026-11-19 — 1.2.50 This week's dots in its colour

- **This week** (the goal widget, aleph_board_widgets.lua): the days read are filled with the widget's own colour, the dark purple of its icon, instead of black. Days not read keep their grey ring; on a screen without colour they stay black.

## 2026-11-19 — 1.2.49 Checks before the 1.3 release

Everything from 1.2.8 to 1.2.47, plus a last check before the release:

- **The memory diary's timer piled up** (aleph_mem.lua). A block of the file had been pasted inside `Mem.availableKB()`, so each call defined the module's functions again with fresh state. The 10-minute "while reading" line lost track of its own timer: every book opened added one more that never stopped, and "changes since" compared with nothing. The file is whole again; one timer at a time.
- **Pages follow the screen when it turns** (aleph_menu_page.lua, aleph_panel.lua). KOReader tells only the reader or the file browser that the screen turned, not the windows over them, so a page opened from a book (contents, bookmarks, X-Ray, the reader menu's pages, settings) kept the old size until it was closed. Now a page lays itself out again for the new size when it is next drawn (or hears SetDimensions); a sheet over a picture of the old screen, and a small panel placed for the old shape, close instead.
- **What wakes KOReader many times a second is named** (aleph_redraw_watch.lua). A 1.2.47 crash.log had "not painting 1 covered widget(s)" 16 times a second while Home was open, with no redraw asked (so the watcher wrote nothing). That line is KOReader's, written each time its main loop wakes while Home covers the file browser, drawn or not. There it was a local server on port 8323 that HID Passthrough's page turner sends page turns to: a message queue, which KOReader looks at every 50 ms for as long as it is there (in the reader too, where the line is not written). Not Aleph's, and cheap. The watcher now also counts the loop's wake-ups (wrapping UIManager:_repaint) and, above 8 a second for 5 seconds, writes once which message queues and which scheduled task keep waking it.
- **The Goals widget split up** (aleph_board_widgets.lua): its ring and its cell are functions of their own (`goalRing`, `goalRingArt`, `goalCell`); the widget is the same.
- Checked: every file parses and luacheck finds no errors (53 style warnings: shadowed names and unused placeholders, none a fault); no function was left inside another by an edit; no leftover files; every text in the code is in the catalogue, and Portuguese, Spanish, French and Italian have all 1,670 (placeholders and line breaks match the English).
- Tests: 109, all passing (107: the wallpaper folder; 108: the memory timer and turned pages; 109: the wake-up report).

## 2026-11-19 — 1.2.47 The wallpaper picker opens in the images folder

- **Choose a picture…** (Customize Home → Wallpaper, aleph_wallpaper.lua) now opens in the `images` folder at the root of the device's storage (`/mnt/us/images` on a Kindle, `/mnt/onboard/images` on a Kobo; `Images` works too) instead of KOReader's home folder. After a picture is chosen, the picker opens next time in the folder it came from (kept as `wallpaper_dir`); if that folder is gone it goes back to `images`, and without an `images` folder to KOReader's home folder as before. New `WP.startFolder`.

## 2026-11-19 — 1.2.46 French and Italian; translation fixes

- **French and Italian.** New catalogues `l10n/fr/aleph.po` and `l10n/it/aleph.po`, with every one of Aleph's 1,670 texts (plurals by each language's rule: French counts 0 as singular, Italian as plural). KOReader set to French or Italian now shows Aleph in that language; fr_CA, fr_BE, it_CH and the like use them too. Where KOReader has its own translation of a word, KOReader's is still used first.
- **Portuguese and Spanish checked** against the English, text by text. Fixed: "score de diversidade" → "pontuação de diversidade" (twice); a Bingo text and a sleep text in Spanish; "Go to in book"; "Aqua" in Portuguese; the Goodreads sign-in screen's "a computer reached this e-reader"; "Home" left in English in three Portuguese and Spanish settings ("Igual à Home", "Home e widgets", "Home, widgets…") now "Início"/"Inicio"; Portuguese "Accents" no longer reads like "Highlights".
- `aleph_gettext.lua`'s notes and the README list the four languages.

## 2026-11-19 — 1.2.45 Rename and delete collections

- **The Collection list** (Home's Collections link, or Library → the
  collection button; aleph_browser.lua, aleph_library_view.lua): holding a
  collection offers Rename and Delete, through KOReader's own collections
  (aleph_local.lua), so the file browser shows the same. Deleting keeps the
  books. Favorites, KOReader's own, is neither renamed nor deleted. A line
  under the list says so: "Hold a collection to rename or delete it."
- **A collection from Calibre's #collections column** asks first: Aleph
  fills it from Calibre, so renamed or deleted on the device it comes back
  with its books, beside any new name; the way to change it for good is in
  Calibre. "Change here anyway" goes on; Aleph then forgets what it put in
  it (aleph_calibre_collections.lua, CC.forget), so a renamed collection is
  the device's own and is never emptied by the next run.

## 2026-11-19 — 1.2.44 Reading bingo: medium tile, bigger bold squares

- **Reading bingo widget** (aleph_board_widgets.lua): a 5 × 5 card in a
  medium tile has no room for even the marks-only card, and the tile said
  "Could not draw this widget". It now shows how many are read (3 / 24
  read), a bar, and the bingos (or the rule while there are none); at the
  smallest, the count beside the title.
- **The card's page** (aleph_bingo_page.lua): the challenges one size
  bigger (11 on a 5 × 5 card, 13 on a 4 × 3 one) and in bold.

## 2026-11-19 — 1.2.43 Edit Home's buttons without the wallpaper text outline

- **Edit Home** (aleph_board_host.lua): with "Text over the wallpaper" set
  to Outline (or Light), the Done button at the top and the Add widget and
  wallpaper buttons at the bottom took the outline (or the light colour)
  meant for Home's text over the picture. They are buttons on their own
  background, so they are now drawn as usual; the page title, its hint,
  the page name and Pages keep the wallpaper's text style.

## 2026-11-19 — 1.2.42 Goals rings: clear of the ring, names above

- **Goals, large** (aleph_board_widgets.lua): "/ 30 min" under the count was
  drawn from the left edge of the ring's inside and touched the ring; the
  count and the goal are now centred in the middle three quarters of the
  ring, the goal a size smaller or without its unit when it would not fit.
  Each goal's name is centred above its ring instead of under it, with the
  check right beside the name once the goal is met.

## 2026-11-19 — 1.2.41 Goodreads: its answer in crash.log; a book it will not shelve found again

- **What Goodreads answered** (aleph_gr_legacy.lua, aleph_gr.lua,
  aleph_goodreads_track.lua). A crash.log showed Milk Fed never put on
  Currently reading, with only "Could not parse the Goodreads response".
  Now every answer of 400 or more to a change is written to crash.log with
  its address, code and the start of its text ("POST /shelf/add_to_shelf
  answered HTTP 404: Page not found"), and the failure lines of the
  background tracking and of the waiting list end with it.
- **A book Goodreads will not shelve under its id** (the Goodreads id from
  Calibre, here 54310688): when shelving fails for a reason other than the
  sign-in, Goodreads is searched for the same title (up to a subtitle) and
  one of the author's names; a match on no shelf there is shelved instead,
  and the book linked to it. The id given up is kept in the book's link as
  unshelvable, so Send to Goodreads no longer goes back to it from Calibre's
  id. Logged as "Aleph: Goodreads: relinked … (Goodreads would not shelve …)".

## 2026-11-19 — 1.2.40 Colours for Reading DNA, Reading rhythm and Year projection

- **Colours** (aleph_board_colour.lua): Reading DNA teal, Reading rhythm
  green, Year projection orange. Monthly challenge, Reading bingo and
  Weather stay blue, now named so instead of falling back to it.

## 2026-11-19 — 1.2.39 Goals and Diversity score in their own colours; rings on a large Goals

- **Colours** (aleph_board_colour.lua): the widgets added since 1.2.24 had
  no colour family and all fell back to blue. Daily goal is now gold (like
  Pick back up), Weekly goal violet (like Series), Monthly goal rose (like
  Word of the day), Goals and Diversity score gold (like On device).
- **Goals, large** (aleph_board_widgets.lua): a ring for each goal that
  fills as the goal is reached (whole once met), done and / goal inside it,
  its name under it with a check once met; two by two on a tall tile, in
  one row on a wide, short one. Smaller tiles keep the bars and lines.

## 2026-11-18 — 1.2.38 Startup: covers never made while the screen waits; cleanup

- **Covers** (aleph_cover_job.lua, aleph_browser.lua). A crash.log showed
  KOReader stopping for 5 minutes 35 seconds just after starting, while
  Aleph drew a screen of covers, with the device so busy that drawing one
  small icon took 11 seconds. When the background process that makes
  covers could not be started once (memory short as KOReader starts, for
  example), Aleph gave it up for the whole run and made every missing cover
  in KOReader's own process, one after another every 0.02 seconds, the
  screen waiting each time. Now a failed start is written to crash.log and
  tried again after 30 seconds; covers are made in KOReader's process only
  on a device that has no background processes at all, then one each half
  second, with any cover taking 2 seconds or more written to crash.log.
- **Startup tasks that never ran** (main.lua). The Goodreads plugin warning
  and the memory diary's first line were in Board:onFileManagerReady, which
  KOReader never sends to Aleph: they now run from the file browser's
  first build, once a start.
- **Cleanup** (checked with luacheck): functions nothing called (Statistics
  reader's sync helpers from BookOrbit and their SQL, a title-bar
  stand-in, Settings' old Library folders menu, a pinned-shelf adder,
  a ZenOS check, a "time ago" formatter, an app-hiding setter, a cover
  aspect helper and its cache, a font helper), unused imports and
  variables, a list of name particles X-Ray never used, a duplicate icon
  definition, two unused icon files (chevron-first, chevron-last), and the
  translations of the removed menu.

## 2026-11-18 — 1.2.37 X-Ray: detailed descriptions; where a name comes up and who with

- **Detailed descriptions** (Settings → X-Ray, off unless turned on;
  aleph_xr_ai.lua), after BookOrbit's Constellations, whose character
  descriptions read better: ours came from two excerpts of a few words for
  each of up to 60 names, in at most two sentences. With it on, the
  question also holds the Story's chapter summaries (the latest 16,000
  characters of them, when there are any), and for the 15 names mentioned
  most: eight passages of a sentence or two each (the first mention, two in
  the chapter it comes up most, the three latest, some between) and the
  four names most often near it. Those 15 get 3–4 sentences (who, role,
  relationships, what they have done so far); the others as before. The
  question is several times longer: for accounts with a larger allowance.
  Nothing from a page not read is sent. The passages are read from the
  book in the background process with the question.
- **A name's card** (aleph_xr_page.lua, aleph_xr_more.lua), on the device
  with no AI, so not under the option: **Where it comes up**, a bar for each
  chapter read (grouped past 40 chapters; the chapter being read in grey)
  with First seen, Most mentions and Latest; **Often with**, the four names
  most often within four mentions of it, each opening its own card. The
  description shows up to 10 lines.

## 2026-11-18 — 1.2.36 Goodreads sign-in row says whether it is signed in

- **Settings → Library → Goodreads sign-in** shows "Signed in" or "Not
  signed in" underneath (a sign-in saved, by Aleph or by advokatb's plugin,
  in the shared Goodreads settings). Tapping it still opens the screen that
  receives a new sign-in from the computer.

## 2026-11-18 — 1.2.35 Who keeps asking for redraws; the Goodreads warning stays

- **aleph_redraw_watch.lua**: two crash.logs showed "not painting 1 covered
  widget(s)" about 16 times a second for as long as Home was open (once 37
  minutes in a row): something kept asking KOReader to redraw a screen
  hidden under another, keeping KOReader busy, and KOReader does not log who.
  Aleph now counts UIManager:setDirty calls; when they stay above 8 a second
  for 3 seconds, the next 40 are traced and the most frequent caller is
  written to crash.log once, as "Aleph: redraw asked N times a second …,
  mostly by <file:line> for widget "<name>"; traceback: …". Each caller once
  a run, five at most.
- **The "Goodreads is now part of Aleph" warning** (aleph_gr.lua) closes only
  with its Turn off / Later buttons: a tap outside it (a page turn, when it
  shows over a book) closed it before it was read. aleph_confirm.lua has a
  `modal` option for this.

## 2026-11-18 — 1.2.34 A memory diary in crash.log

- **aleph_mem.lua**: a crash.log showed KOReader killed as the Kindle went to
  sleep, with the memory left falling from about 340 MB to 46 MB over 44
  minutes of reading, and nothing to tell what took it. Aleph now writes a
  line when a book opens and closes, every 10 minutes while reading, as the
  device goes to sleep and wakes up, and when the file browser is ready:
  the memory the device has left, what KOReader's own process holds and how
  much of that is Lua, each with the change since the previous line (for
  example "Aleph: memory while reading: device has 260 MB left (-40),
  KOReader uses 150 MB (+30), of which Lua 20 MB — changes since 18:01").
  Memory falling while KOReader stays the same points at something outside
  KOReader; KOReader growing points at a plugin; Lua growing points at a
  plugin's Lua code. Below 50 MB the line is a warning.
- **Bottom line** (aleph_bookends.lua): the last page of the last chapter
  no longer leaves a warning in crash.log (KOReader gives no pages-left
  number there).

## 2026-11-18 — 1.2.33 Goodreads: warning about advokatb's plugin; only Aleph's own

- **A warning while advokatb's Goodreads plugin is on** (aleph_gr.lua,
  Core.warnPlugin): each time KOReader starts, a moment after the file
  browser or a book is ready, "Goodreads is now part of Aleph" says the
  plugin is no longer needed and that Aleph sends nothing while it is on.
  **Turn off** turns it off as Plugin management does and offers to restart;
  **Later** leaves it until the next start. Settings → Library has the same.
- **Aleph no longer works through the plugin at all.** Removed: the
  background tracking that stood in for the plugin's own calls (Track in the
  background, its setting and the code swapping the plugin's functions);
  sending the sign-in, Send to Goodreads and the reader menu's Goodreads
  button through the plugin's code. All of them use Aleph's own Goodreads.
  aleph_goodreads_track.lua now only tracks the open book for Aleph (and no
  longer sends Read from the percentage: Read goes with the book's status).
  Send to Goodreads is always in a book's ⋯ menu.
- Unused parts of the plugin's code taken in 1.2.32 removed (its menu's
  settings, status lists, removing a book from Goodreads, the connection
  test, reading identifiers from the open document).
- Tested end to end: opening, progress, Finished heard twice sent once,
  re-finishing a Read book sends nothing, stars, offline queue, failures.

## 2026-11-18 — 1.2.32 Goodreads inside Aleph

- **Aleph keeps Goodreads up to date itself** (aleph_gr.lua), in place of
  advokatb's Goodreads plugin, whose Goodreads code is taken in under MIT
  (aleph_gr_api, aleph_gr_legacy, aleph_gr_parser, aleph_gr_ids,
  aleph_gr_settings; THIRD_PARTY_NOTICES.md). It uses the plugin's own
  files, so the sign-in, settings, book links and anything waiting to be
  sent carry over as they are.
- **Why**: the plugin marked a finished book Read twice ("Read 2 times"):
  once from the end of the book, again from the status change, each time
  shelving and dating it. Aleph now asks Goodreads first, every time: a book
  that is Read there gets its stars only and is never shelved or dated
  again, and nothing moves a book off Read automatically. The same change
  heard twice (Aleph and KOReader) is put on the list once.
- What is sent, always in a background process: a book linked on opening by
  the Goodreads id in the book (Calibre) or its ISBN; Currently reading
  (asked first, as before); the percentage at most once a minute and when
  the book closes; status changes from the book page, Home or KOReader
  (Finished → Read with the day and the stars, Reading → Currently reading,
  On hold → Did not finish if the account has that shelf, Unread → Want to
  read only for a book Goodreads does not have); stars changed on a Read
  book. Not for many books changed at once.
- Offline: changes wait and go when Goodreads can be reached (Wi-Fi is not
  turned on); five failures put one aside. Settings → Library → Goodreads →
  Waiting to send shows them, sends now, or drops the failed ones.
- **Settings → Library → Goodreads**: Keep Goodreads up to date, Track every
  book, Send the percentage, Send the stars. While the plugin is still on,
  Aleph sends nothing and offers **Turn the plugin off** (as Plugin
  management does, then a restart).
- **The reader menu's Goodreads button**: this book on Goodreads, Send
  progress now, Track / Stop tracking this book.
- The background tracking of the plugin (while it is on) also asks Goodreads
  before marking Read now.
- Fixed in the plugin's code: the ISBN check (a pattern Lua does not
  understand, and a list that stopped at the first missing name).

## 2026-11-18 — 1.2.31 Goodreads: the book's own Goodreads id wins

- **Send to Goodreads** (aleph_goodreads_send.lua). The Goodreads id
  written for the book (Calibre's goodreads identifier) now always decides
  which Goodreads book is used. A link saved before to another edition (a
  search result, or a match made before the id was added) used to win and
  could put the book on Goodreads twice; now, when the id differs from the
  saved link, the book is looked up by its id, the old link and what the
  Goodreads plugin kept of that edition (review, status, shelf) are
  forgotten, and the new link is saved, so the plugin uses the right
  edition from then on too. Logged in crash.log.
- The id (and ISBN) is read from metadata.opf next to the book as well as
  from the EPUB's OPF, in both of Calibre's forms (opf:scheme="GOODREADS"
  and "goodreads:123"), so it works for books in a Calibre library folder
  and for other formats beside one.

## 2026-11-18 — 1.2.30 Tap an author on a book's page

- **A book's page** (aleph_detail.lua): tapping the author's name opens the
  list of that author's books, as "More by …" in the ⋯ menu does. With
  several authors that fit on the line, each name opens its own; otherwise
  the whole line opens the first author's.

## 2026-11-18 — 1.2.29 Low memory: background work waits; memory in crash.log

- **aleph_mem.lua**: memory available (MemAvailable in /proc/meminfo, or
  MemFree + Buffers + Cached), and "low" below 50 MB. A crash.log showed a
  Kindle at 23 MB drawing Home in 55 seconds (2 seconds an icon) and then
  stopping: out of memory, everything swapping.
- **Optional background work waits while memory is low** (aleph_job.lua,
  Job.start(fn, { optional = true })): the weather update, Collections from
  Calibre and Goodreads in the background are not started then (each
  background process is a copy of KOReader's), and are tried again later
  as usual (the weather after 15 minutes, collections at the next Home,
  Goodreads at its next step). Work you ask for (X-Ray, covers, the library
  index) is not held back.
- **crash.log** gets a line each time a Home page is built: the memory
  available and the widgets on it ("Aleph: Home page 1 built, memory
  available 212 MB: hero, weather, light, ..."), and one each time
  background work is put off.

## 2026-11-18 — 1.2.28 Reading bingo

- **Reading bingo** (Customize Home > Add widget > Stats; sizes L, XL, M;
  aleph_bingo.lua, aleph_bingo_page.lua, W.bingo). A card of 12 (4 x 3) or
  24 (5 x 5, free centre) challenges: half genre, a quarter places and
  cultures, a quarter literary experiments, drawn from pools of 36, 24 and
  24 and mixed so no row is all one kind; rows, columns and (5 x 5)
  diagonals are bingos. The widget shows the card (the challenges, or
  marks on a small tile; filled squares with the book's cover or title and
  a check; bingo lines framed heavier) and "7/24 read · 1 bingo". The full
  card page: per square Choose a book…, Another challenge, Write my own…,
  Empty this square; New card (12 or 24). Saved in aleph.bingo.
- **Filled by itself** when a book is finished (Local:setStatus, and
  Local.refreshClosing when a book closes finished): first a square named
  by Calibre, a #bingo column (read from the book's OPF, metadata.opf or
  USB metadata.calibre, with aleph_calibre_collections.lua, now asked for
  any column) or "bingo: …" tags (matched to a square's text, part of it,
  its English text or its id; these tags no longer count as genres); then
  a square whose rule the book meets (whole words among its genres and
  tags, comic files, page count, release year); else a question listing
  the open squares, with Not now. Several books marked Finished at once are
  placed but never asked about.
- Translatable pool texts are marked with N_ (the extractor reads them) and
  translated where shown, so Calibre can name squares in English too.
- New icon: grid-3x3 (Lucide). Translations (pt_BR, es).

## 2026-11-18 — 1.2.27 Monthly challenge, Reading rhythm, Year projection, Diversity score

- Four widgets after BookOrbit 3.8.0's of those names (Customize Home >
  Add widget > Stats; aleph_more_stats.lua for the rules, from BookOrbit's
  dashboard-widget.calculations.ts and .repository.ts; aleph_board_widgets.lua
  W.challenge, W.rhythm, W.projection, W.diversity):
  - **Monthly challenge** (M, S): one of BookOrbit's six, chosen from those
    that suit how you read and kept for the month (aleph.challenge): Quick
    Read, Genre Explorer, Clear the Backlog, Streak Builder, New Voice, Page
    Turner. Its title, what to do, a bar and done / target, or Complete!
    Genre Explorer and New Voice count only genres and authors you had not
    finished before (BookOrbit counts any of the month's).
  - **Reading rhythm** (M, W, L): the last 14 days as bars (a short line on
    a day without reading, the day's initials under them), active days, the
    consistency (their share) and the average a day.
  - **Year projection** (M, L): at the last 30 days' pace, books by the end
    of the year (finished so far plus the rest), pages and hours over a
    year; trending up or down when that pace is 15% above or below the
    year's own so far (BookOrbit's trend has nothing to compare with yet).
  - **Diversity score** (L, M): the average of genres read of the library's,
    authors per book, the span of release years (only when known, from the
    extra filters; left out of the average otherwise) and languages; the
    four as bars, a label (Deep Specialist to Literary Adventurer), from
    three finished books.
- Data: the dashboard hands over its finished and in-progress books (not
  copied) and the library's genre count; pages read come from one new
  statistics query (aleph_stats_reader.lua, pagesSince: distinct pages
  since the month's start and the last 30 days), the days from the year's
  heatmap. Each is worked out only when its widget is on Home.
- New icons: trending-up, trending-down, move-right, telescope (Lucide).
  Translations (pt_BR, es), close to BookOrbit's own.

## 2026-11-18 — 1.2.26 Reading DNA widget

- **Reading DNA** (Customize Home > Add widget > Stats; sizes L and M;
  aleph_dna.lua, aleph_board_widgets.lua W.dna). After BookOrbit 3.8.0's
  widget: the rules (scores, words and archetypes) are BookOrbit's
  computeReadingDna (server/src/modules/dashboard/
  dashboard-widget.calculations.ts), checked against BookOrbit's own test
  cases. A name in quotes ("Rapid Explorer"), five bars between the
  trait and its word (Length, Variety, Rhythm, Time, Speed), and "Based on
  N books". Shown once five books are finished, as in BookOrbit; a small
  tile shows the name alone. A tap opens Reading insights.
- Fed from this device: the finished books' average page count (Calibre's
  or KOReader's) and distinct genres from the library index (the
  dashboard's dnaBooks); the share of the last 182 days with reading
  (the year's heatmap); the hour read most in the last 90 days and pages an
  hour over the last year (already read for When you read and Reading
  records). Computed only when the widget is on Home.
- New icon: dna (Lucide). Translations (pt_BR, es), the trait names as
  BookOrbit's own Portuguese and Spanish have them.

## 2026-11-18 — 1.2.25 Daily, weekly and monthly goal widgets

- **Daily goal, Weekly goal, Monthly goal** (Customize Home > Add widget >
  Stats; sizes S and M; aleph_board_widgets.lua goalOne). Each goal of the
  Goals widget on its own (the yearly one is Goal pace): the label (Today,
  This week, the month's name) with a target, or a check once met; done /
  goal large; a bar; and what is left: "18 min to go", "2 days to go",
  "1 book to go · 12 days left" (the month's days left), or Goal met.
  The weekly one adds the week's days as dots under their initials:
  filled where you read, ringed where you did not, faint for days to come,
  today's initial in bold. Smaller tiles drop the line, then the bar.
  A goal set to 0 says where to set it; a tap opens Settings > Profile.
- aleph_board_data.lua: the week's goal also keeps each day of the week
  (read, not, to come), its initials and today's place.
- Translations (pt_BR, es); Spanish goal wording made "objetivo" throughout,
  as Goal pace has it.

## 2026-11-18 — 1.2.24 Goals widget: day, week, month and year

- **Goals** (Customize Home > Add widget > Stats; sizes L and M;
  aleph_board_widgets.lua W.goals). Four goals together, laid out like
  Reading records: minutes read today, days read this week, books finished
  this month and this year. Each shows done / goal, a bar and a check once
  met; a short tile shows one line a goal. A goal set to 0 is left out;
  with none set, the tile says where to set them. A tap opens
  Settings > Profile.
- **Settings > Profile > Goals widget**: Daily goal (minutes, 5 to 1440 in
  steps of 5), Weekly goal (days, 1 to 7), Monthly goal (books, 1 to 100);
  − below the least turns one off, + turns it on again, and the number can
  be typed. Defaults 30 minutes, 5 days, 2 books. The yearly goal is the
  Annual reading goal above them.
- Data: aleph_local.lua (Local.goalSetting; the dashboard's readingGoal
  gains the three goals and this month's finished books) and
  aleph_board_data.lua (BoardData.goals: today's minutes, this week's days
  with reading from this device's statistics, the week starting on the
  first day KOReader's statistics calendar uses, Monday unless set). No
  extra reading of the statistics.
- Translations (pt_BR, es); "day" and "book" now have their plurals.

## 2026-11-18 — 1.2.23 Sort by progress in Reading

- **Library > Sort and filter** (aleph_browser.lua, sortsFor; the sheet in
  aleph_library_view.lua). With Show set to Reading, Sort by has a sixth
  choice, Progress, ordered Most read or Least read first (the library's
  own progress sort, Local:query). Its toolbar label says which. Showing
  anything else again puts Progress back to Last read. The six labels are
  set a size smaller so they fit.
- Translations (pt_BR, es).

## 2026-11-18 — 1.2.22 Hold Wi-Fi in the top menu: networks in range

- **Holding the Wi-Fi tile** in the top menu's Controls tab
  (aleph_topbar.lua, TopBar:controls) does what holding KOReader's own
  Wi-Fi item does instead of opening the icon chooser: with Wi-Fi off it
  comes on and the list of networks in range follows (NetworkMgr's long
  press); with it on, the list at once (reconnectOrShowNetworkMenu with the
  long-press flag). The other tiles still change their icon when held.
- **Settings > Top menu > Wi-Fi icon** changes that tile's icon now
  (aleph_settings_page.lua, same setting as before).
- Translations (pt_BR, es).

## 2026-11-18 — 1.2.21 Fonts for Home and the top menu

- **Settings > Home > Font** (aleph_fonts.lua; aleph.font_home). The font
  of Home, its widgets, the library, book pages, sheets and Aleph's
  windows, from KOReader's fonts (its own and its fonts folder, read from
  its font cache, one per family, with its italic when there is one). Each
  name is shown in its own font, a page at a time, so only the fonts on the
  page are opened. Noto Sans unless chosen; a font no longer there falls
  back to it. Only the sans faces change; quotes keep Noto Serif.
  - aleph_board_metrics.lua: setSans swaps the sans faces; a line's height
    follows the font (measured once against Noto Sans, never shorter than
    Noto's, at most 1.9 em) so tall letters are not cut. font_gen counts
    changes.
  - aleph_board_ui.lua: BoardUI.resetFits forgets measured sizes and chosen
    layouts after a change; text() takes a face (the picker's previews).
- **Settings > Top menu > Font and Text size** (aleph.font_menu: Same as
  Home unless chosen; aleph.menu_scale, 80% to 150%). The size scales the
  whole top menu with its text (aleph_topbar_style.lua, Style.px and
  Style.face): rows, icons, tabs and the Controls and Apps panels, whose
  columns already follow the width. Takes effect the next time the menu
  opens.
- Light: KOReader opens a font once and keeps it; drawing is no slower.
- New icon: a-large-small (Lucide). Translations (pt_BR, es).

## 2026-11-18 — 1.2.20 Bluetooth switch with the Kobo plugin

- **The reader menu's Bluetooth switch** (aleph_reader_sheet.lua,
  Sheet.bluetooth) now also works with OGKevin's Kobo plugin
  (kobo.koplugin), which turns a Kobo's own Bluetooth on and off and
  handles page turners itself. On a Kobo it supports Bluetooth on (Libra 2
  and the MTK models: its KoboBluetooth:isDeviceSupported), the switch shows
  whether Bluetooth is on (isBluetoothEnabled) and a tap calls its
  toggleBluetooth; elsewhere, BT Manager - HID Passthrough as before.
  Turning on runs in the background in the plugin (a few seconds, Wi-Fi on
  for it as the plugin does), so the switch is checked again after 3.5 and
  7 seconds rather than at once. Nothing of the plugin is changed.

## 2026-11-18 — 1.2.19 Home's text over a dark wallpaper

- **Text over the wallpaper** (aleph_wallpaper.lua sheet: Auto, Dark,
  Light; Outline). Home's own text, drawn straight over the wallpaper and
  not on a widget (the greeting, date, Wi-Fi, battery, clock, search and
  menu at the top; the arrows, page dots and page name at the foot, and the
  same in Customize Home), was always black, so a dark picture hid it.
  - **Auto** (the default) looks once at how light the picture is behind
    the top and behind the foot, as drawn after the wallpaper opacity, and
    uses light text over a dark part. Dark and Light choose it.
  - **Outline** draws an edge in the other colour round each text, icon and
    dot: the same thing painted in that colour a pixel away in eight
    directions, then itself. No images or fonts are made.
  - Done by an "ink" the board's drawing parts follow while only the header
    and the foot are built (aleph_board_ui.lua: BoardUI.withInk, inkCol,
    inkHex, Halo): grays inverted, colour-scheme colours kept. Nothing
    changes without a wallpaper or with dark text and no outline; the
    status corner's redraw each minute keeps the ink it was built with.
  - Settings: aleph.wallpaper.text ("dark", "light"; none for Auto),
    aleph.wallpaper.outline.
- Widgets keep their own background, so their text is unchanged; over a
  dark picture, a higher Widget opacity keeps them light.

## 2026-11-18 — 1.2.18 Goodreads: Read never sent twice

- **Send to Goodreads** (aleph_goodreads_send.lua, Send.send). A finished
  book sent from its page could still show as read twice. Read is now
  never sent on a guess:
  - The book counts as Read already when Goodreads' page says so, or when
    the Goodreads plugin has it as Read in the sidecar (marked by the
    plugin or by Aleph's background tracking when the book was finished),
    unless Goodreads' page says it is on another shelf. Goodreads' page can
    come back without its shelf when its layout changes, which let Aleph
    shelve and date the book again.
  - A book already Read gets its rating only: no shelving and no date, not
    even when no reading date is found (an extra date is the second
    reading).
  - When what Goodreads has cannot be asked at all, nothing is sent and the
    page says so.
  - What Goodreads had before sending (shelf, number of readings, review)
    is written to crash.log, to tell what happened if it happens again.

## 2026-11-17 — 1.2.17 Collections from Calibre; Aleph above Bookshelf

- **Collections from Calibre** (aleph_calibre_collections.lua; Settings >
  Library > Collections from Calibre, on unless turned off). A Calibre
  column with the lookup name "collections" (#collections; "collection"
  too), a list like tags or text split on commas, puts each book in the
  KOReader collections of those names (made when missing), which are
  Aleph's collections. Read from metadata.opf next to the book, the OPF
  inside an EPUB (written by Calibre when it sends, saves or polishes with
  metadata, OPF 2 and OPF 3), or Calibre's USB metadata.calibre. Calibre
  is mirrored for what Aleph placed: a book sent again without a collection
  leaves it; books added on the device and collections made there are never
  touched. Each book is read once and again only when its file (or its
  metadata.opf) changes, in a background process (sliced on the UI loop
  where there is none), after each library scan and when Home opens, at
  most once a minute; state in settings/aleph_calibre_collections.lua.
- **Aleph stays up with Bookshelf** (aleph_shelf_guard.lua; main.lua
  Board:onShowAleph). Bookshelf stays under a book opened from it and puts
  itself back on top when that book closes, so Aleph Home from the reader
  menu flashed Aleph and returned to Bookshelf. When Aleph is asked for
  (reader menu, "Aleph: open" gesture, menu item, top-bar tab), Bookshelf's
  screen is closed if it is above Aleph, then and for 3 seconds after, the
  way Bookshelf's own "Bookshelf: open or close" closes it. Not at startup
  (Bookshelf's Start with decides), not while Bookshelf has a book parked
  under its screen, and nothing at all without Bookshelf loaded.
- Translations (pt_BR, es).

## 2026-11-16 — 1.2.16 Weather widget

- **Weather** (aleph_weather.lua; Customize Home > + Add widget > Device >
  Weather; sizes S, M, W). The temperature now, the sky in words and an
  icon (sun or moon at night, cloud, rain, drizzle, snow, fog, storm),
  today's high and low; a wide tile adds the next two days. A tap opens
  Update now, the place (typed once and picked from Open-Meteo's places)
  and °C or °F.
- **Kept light.** The module is loaded only when the widget is on Home. It
  never turns Wi-Fi on: it asks only when Home is drawn with Wi-Fi already
  connected, at most once an hour (not again for 15 minutes after a
  failure), in a background process (aleph_job.lua) so Home never waits.
  No timers. The answer (about 1 KB) is kept in settings/aleph_weather.lua
  and shown with its time when it is more than 6 hours old.
- **Privacy.** Data from Open-Meteo (open-meteo.com, no account or key,
  CC BY 4.0). Only the place's latitude and longitude, rounded to about a
  kilometre, and the units are sent.
- Seven Lucide weather icons added (aleph_icon_data.lua). Translations
  (pt_BR, es); the weather words have the context "Weather" so "Clear"
  does not clash with the button.

## 2026-11-16 — 1.2.15 Go to most recent page after any jump

- **A way back after every jump in a book** (aleph_search.lua,
  Search.installJumpBack; Settings > Reader > Way back after a jump, on
  unless turned off). The strip that searching leaves at the foot of the
  page ("‹ Go to most recent page", "From page 102 to 1688", then "Return
  to page 102 ›") now also comes after any jump KOReader keeps in its Go
  back history: the table of contents, Go to page, a link or footnote, a
  bookmark or highlight, a pin, the page browser, an X-Ray mention, a
  chapter's "Go to chapter". KOReader notes the place left just before
  each of them (ReaderLink:addCurrentLocationToStack); Aleph notes it too
  and, once the jump is done and the page changed, shows the strip. Its
  chevron, a tap on the page or a page turn put it away. While searching,
  the search's own bar and way back are used instead.
- New icon (Lucide, ISC): undo-2.

## 2026-11-16 — 1.2.14 Time left: one estimate for Home and the book

- **Continue reading and the book's own status bar now agree on the time
  left** (aleph_stats_reader.lua, aleph_board_data.lua, aleph_bookends.lua).
  They were worked out two ways:
  - In the book, KOReader's statistics (and Aleph's "time left in book"):
    the time on each page of the book's present layout, each page counted
    at most 2 minutes (KOReader's "max_sec" setting), divided by the pages
    read, times the pages after the one shown.
  - On Home: every reading event counted up to 10 minutes, divided by the
    page numbers ever read whatever the layout, times the largest page
    count the book ever had. A long pause on a page, or a change of font
    size (other page numbers), made it drift from the book's figure. It
    was also worked out once a day, so it did not follow the reading.
  KOReader's way is the fairer one (a pause on a page does not count as
  reading, and pages are those of the layout read now), so Home now uses
  it: the same capped time per page from the statistics' page_stat view,
  the book's present page count, and the pages after the one reached. It
  is worked out again whenever the statistics change. Aleph's own margin
  counted the page shown as still to read; it now counts as KOReader does.

## 2026-11-16 — 1.2.12 Goodreads: no second reading; Calibre page count

- **Send to Goodreads no longer makes a book "read 2 times"**
  (aleph_goodreads_send.lua). The Goodreads plugin marks a book Read when it
  is finished. Sending from the book page then added it to the Read shelf
  again, which Goodreads keeps as another reading. Aleph now asks Goodreads
  for the book's state first (the plugin's own get_review_state); a book
  already Read is not shelved again: its rating is sent when it differs, and
  its finished day only when it has no reading session yet (the plugin's
  set_date_finished adds a session only then). A book not yet Read is sent
  as before. Books already doubled on Goodreads are not touched: delete the
  extra reading on goodreads.com (the book's page, Reading sessions).

- **Calibre's page count is found in an OPF that writes `<opf:meta>`**
  (aleph_pages.lua, Pages.fromOpf). The parser looked only for `<meta`, so an
  OPF whose Calibre columns are in `<opf:meta property="calibre:user_metadata">`
  was missed and KOReader's own count (1,137 for one book) was shown instead of
  Calibre's (306). A namespace prefix on the tag is accepted now, for both the
  one-blob form (OPF 3) and the one-tag-per-column form (OPF 2).
  A second fault was behind it: the first column whose name mentions "page" was
  taken, and Calibre users often have "#npages", a text column of page-count
  buckets whose value is "300s"; its leading digits were read as 300. A
  column's value must now be a plain number, and a column named just "pages"
  wins over one that only mentions pages. Tried on the OPF of the book above
  (306) and on both forms, with and without the prefix.

## 2026-11-16 — 1.2.11 (testing)

Speed and battery:

- **The reading page's minute tick repaints only when a line changed**
  (aleph_bookends.lua, Bookends.stale). With battery, Wi-Fi or light on the
  top or bottom line but no clock, the e-ink refresh every minute is gone;
  with a clock it still happens each minute.
- **The page turner's battery is asked without waiting** (new
  aleph_local_get.lua; aleph_page_turner.lua). HID Passthrough's daemon was
  asked from KOReader's own process, holding it up to two seconds when the
  daemon was slow; now the question goes out and the answer is looked for
  from KOReader's loop, the bottom line drawn again if the level changed.
- **Without HID Passthrough, no page-turner work at all**
  (aleph_page_turner.lua): a few seconds after a book opens Aleph looks
  once; with the plugin not installed nothing is asked, nor looked for on
  touches or paints, for that book.
- **One paint hook for the page** (new aleph_reader_paint.lua): the margins
  in scroll mode, the top and bottom lines, the pin badge and X-Ray's
  underlines each wrapped KOReader's page paint; they now share one, in the
  same order, and a part that fails no longer stops the others.

Code shape (nothing meant to look or work differently):

- **Background jobs and data files in one place** (new aleph_job.lua and
  aleph_file.lua): X-Ray's scan, descriptions and story, Goodreads
  tracking, covers, portraits and the library index each had their own
  copy of starting a background process, watching it and stopping one that
  takes too long, and four their own file reader and writer.
- **Long functions split**: none is over 100 lines now (21 were, the
  longest 299: Home's book being read). Among them the sync chain (one
  function per step), the pin drawer and badge placer, the highlight sheet
  and actions menu, the dictionary's restyling, the reader menu's buttons
  (one function each instead of one long chain), Home's Add a widget
  sheet, the series page, the bookmarks page and filter bar, the wallpaper
  sheet, the Goodreads cookie receiver, the icon picker and the hero, link,
  heatmap, forecast, goal and badge tiles. Nothing is nested deeper than
  seven levels (three functions were at eight or nine).
- **Long lines**: 71 lines over 200 characters broken after commas (the
  rest are single texts to translate, kept whole).

How this was checked: every reworked part was driven through its cases
(screen sizes, tabs, data, taps, gestures, failures) in both 1.2.10 and
1.2.11 and every widget it built and call it made recorded; the twelve
recordings (about 400,000 lines) are identical. The line breaks change no
token of the program.

## 2026-11-15 — 1.2.10 (testing)

GitHub issue #5 (N9TailedFOX, Kobo Libra Colour):

- **Goal pace said only how far behind pace** (aleph_board_widgets.lua). The
  count was right (pace is where the goal says you should be by today: 12
  books a year is about 10.5 by 15 November, so 2 read is 8 behind pace)
  but read as if it were what is left. It now says both when there is
  room: "10 to go · 8 behind pace" (and "ahead"), down to "8 behind" when
  narrow.
- **Customize Home's bar at a large interface size** (aleph_board_host.lua):
  the Pages button, right of + Add wallpaper, went off the screen. When the
  bar does not fit, the page's name and the word "Pages" go first (an icon
  is left), then + Add wallpaper becomes an icon.
- **Empty pages are skipped** (aleph_board_store.lua, aleph_board_host.lua,
  aleph_browser.lua): outside Customize Home a page with no widgets is not
  turned to and has no dot (the first page always shows). Customizing still
  shows all four, so widgets can be put on an empty one.
- **Rename a page** (aleph_board_edit.lua): Customize Home > Pages > Rename
  this page. The name is kept in Aleph's settings (page_names) and shows
  under Home and on the dots' line; an empty name brings the usual one back.

## 2026-11-15 — 1.2.9 (testing)

- **Pins survive KOReader's Reset** (aleph_pins.lua). Pins are kept in the
  book's own settings, which KOReader's Reset (book information or the file
  browser: "document settings, progress, bookmarks, highlights, notes")
  deletes, its .old backup included; a pin was lost with them. Aleph now
  keeps a copy of every book's pins in settings/aleph_pins_backup.lua, by
  the book's checksum (partial_md5_checksum), updated whenever a pin is
  added or removed, and made the first time a book with pins opens. A book
  that opens with no pins but a copy asks "Bring back this book's pins?":
  Bring back restores them (picture pins too, their files being in
  cache/aleph/pins), Forget them drops the copy, a tap outside asks again
  next time. Removing pins by hand updates the copy, so it never asks for
  pins that were removed on purpose.

## 2026-11-15 — 1.2.8 (testing)

- **X-Ray Story: the story so far, whole** (aleph_xr_page.lua). On the
  Story tab the story so far is cut at 11 lines with "…", and nothing
  showed the rest. Now a tap on it, or "Read all ›" beside "The story up to
  page …" (shown only when it is cut), opens it whole: titled "The story so
  far", with the page it reaches, in pages when it is longer than the sheet
  holds (cut between sentences; the arrows, a swipe or the page keys turn
  them), and The story to go back.

## 2026-11-15 — 1.2.7 (release)

Released as 1.2.7: everything from 1.2.1 to 1.2.7 below, since the 1.2.0
release.

- **X-Ray Story: one row of buttons under a chapter's summary**
  (aleph_xr_page.lua): ‹ · The story · Go to chapter · ›, instead of two
  rows (Previous chapter / Next chapter, then The story / Go to chapter).
  The arrows are round buttons with a chevron only; an arrow with no
  summary that way is drawn faint and does nothing. On a narrow screen the
  two middle buttons drop their icons to keep their words. The summary
  shows up to 14 lines again. Swipes and the page keys still go to the
  summary before or after.

## 2026-11-15 — 1.2.6 (testing)

- **Settings at a large interface size** (GitHub issue #4, a Kobo Libra
  Colour at 1.2x and up): the Settings list itself, and Shortcut, had no
  pages; taller than the screen, the page was centred by KOReader's
  container (LeftContainer centres what overflows), so its top, with the
  back arrow, went off the screen and Settings could not be left.
  - Every Settings view now comes in pages when too tall (aleph_settings_page.lua),
    the list included; the version line under it shows when there is room.
  - A group of rows taller than a page is cut into smaller groups
    (MenuUI.splitGroup; MenuUI.group and MenuUI.section keep their rows for
    it), so a page can always be made to fit.
  - BoardUI.vstack takes `top = true`: content taller than its box is drawn
    from the top. Every full page (Settings, Book margins, Widget actions,
    Top menu, Goodreads import, Bookmarks, Owner information, search results,
    the page browser, long texts) uses it, so a header and its back arrow
    stay on screen whatever the size.
  - Book margins (aleph_bookends_page.lua) comes in pages too when too tall,
    with the arrows at its foot and the page keys (swipes still change tab).

## 2026-11-15 — 1.2.5 (testing)

- **Book margins could not be turned on again once off** (GitHub issue #3,
  reported by tomdolhs, who also found the line): aleph_bookends_page.lua
  stored `action.value and nil or false`, which in Lua is always false. On
  is now kept as no setting (the default) and off as false.
- The same slip in two other places, found by looking for it:
  - **Tapping a book's current rating did not clear it** (aleph_browser.lua,
    rateBook), as the README says it does.
  - **Tapping the selected widget in Customize Home did not unselect it**
    (aleph_board_edit.lua).
  - Goodreads tracking in the background passed a missing Goodreads status
    as nothing instead of "none" (aleph_goodreads_track.lua); the same
    result either way, now written plainly.

## 2026-11-15 — 1.2.4 (testing)

- **Reader menu** (aleph_reader_sheet.lua): the Contents tile is now
  **Search**, which opens the book's search (Aleph's prompt and results
  page with Search like a Kindle on, KOReader's search box with it off). The
  table of contents opens from a tap on the card's Chapter line (the
  chapter and its pages left).

## 2026-11-15 — 1.2.3 (testing)

- **X-Ray Story: the chapter before and after** (aleph_xr_page.lua). A
  chapter's summary has "‹ Previous chapter" and "Next chapter ›" under it,
  to the summaries just before and after it in the book (only those that
  exist: the first has no Previous, the last read no Next). A sideways
  swipe and the page keys do the same. The summary shows up to 12 lines
  (14 before) to leave room for them. Translated into Portuguese and
  Spanish.

## 2026-11-15 — 1.2.2 (testing)

- **Search like a Kindle** (new aleph_search.lua; main.lua; Settings >
  Reader > Search like a Kindle, on unless turned off). KOReader's search
  goes from match to match, or lists them in a plain menu. Now:
  - Aleph's prompt ("Search this book") replaces KOReader's box, from the
    page browser's search, a gesture or the top menu; selected text's
    Search does the same. Both find every match (KOReader's findAllText,
    case ignored), in KOReader's background process that a tap cancels.
  - The results come on a page of their own: "46 results", tabs
    Annotations (highlights and notes holding the words) and Text, each
    match with two lines around it, the word in bold, its chapter and page.
    Swipes, ‹ › and the page keys turn its pages. Holding the search button
    opens KOReader's own search box with its options.
  - A result opens the book there with the match highlighted, and a bar at
    the foot of the page: the page, ‹ Result 3 of 46 ›, ×. Holding an arrow
    goes to the first or last result. The page still turns under it (taps
    and keys go on to the book); "Result 3 of 46" brings the list back at
    that result, whose back arrow returns to the bar.
  - × closes the bar. When the page is not the one being read before the
    search, a strip offers "Go to most recent page" with "From page 53 to
    11"; once there it turns into "Return to page 53". Its chevron, a tap
    on the page or a page turn put it away. The first result opened is also
    put on KOReader's own Go back list.
  - Off, or if the page cannot be shown, KOReader's own search is used.
  - New icon (Lucide, ISC): arrow-left.
- Bookmarks page: the day of each bookmark ("13 Sep") in the reader's
  language too (aleph_dates.lua).
- The new texts are in the Portuguese and Spanish catalogues.

## 2026-11-15 — 1.2.1 (testing)

- **Aleph in Brazilian Portuguese and Spanish** (new aleph_gettext.lua,
  l10n/pt_BR/aleph.po, l10n/es/aleph.po, l10n/aleph.pot). KOReader's gettext
  only translates the texts KOReader itself has, so with KOReader set to
  another language Aleph showed half its screens in English. Aleph now has a
  catalogue of its own for every one of its texts (1,302), in KOReader's .po
  format. Every file requires aleph_gettext instead of gettext (_meta.lua
  excepted: it is read before the plugin's folder is on the path). For each
  text KOReader's translation is used first when it has one, so Aleph's
  words match the rest of KOReader and the texts Aleph looks for on
  KOReader's buttons keep matching; the catalogue fills in the rest.
  The language is KOReader's (Settings > Language); pt_PT takes pt_BR and
  es_* takes es. Plural forms (ngettext) and contexts (pgettext) are read.
  The catalogue is read once, when the first text is asked for.
- The two places that compare Aleph's words with the text on KOReader's own
  buttons (aleph_bookmark.lua, the highlight menu in aleph_highlight.lua)
  ask KOReader's gettext directly.
- **Dates in the reader's language** (new aleph_dates.lua): os.date wrote
  month and day names in English (the bottom line's date, a book's Added
  and last-read dates, highlight dates, Goodreads import days, finished
  dates). Names now come from KOReader's translated tables and the order
  from the catalogue ("15 de nov." / "15 nov"). BoardData's weekday and
  month helpers use the same module.
- "Read" has three meanings in Aleph; the button that opens a book, the
  library's Sort by and the Read widget now each have a context of their
  own, so they can be translated apart.
- Texts made from tables (the book margins' samples, page-count bands,
  Goodreads statuses, the X-Ray provider "Other") are in the catalogue too;
  the provider names in Settings > X-Ray are now translated where shown.
- Not translated on purpose: the legal notices in About, the requests sent
  to an AI provider (they ask for answers in the book's language), and the
  Literary clock's quotes.
- Adding a language: copy l10n/aleph.pot to l10n/<KOReader's code>/aleph.po
  and fill in the msgstr lines.

## 2026-11-15 — 1.2.0 (release)

1.1.60, released as 1.2.0: everything from 1.1.1 to 1.1.60 below, since the
1.1.0 release. For the release only:

- The version is 1.2.0 (_meta.lua); the modification date in README.md, the
  About box (aleph_browser.lua) and the title of this file is 15 November
  2026.
- README.md: the screenshots from the repository's page; the features added
  since 1.1.0 (Literary clock, Owner information, Page turner battery, Night
  profile) in their sections instead of at the end; Night profile, By the
  clock and Owner information in the settings table; Author by first or last
  name in the library's sorting; the Literary Clock's code and quotes in the
  credits.
- A stray compiled file (texluac.out) left at the plugin's top level by a
  syntax check is gone.

## 2026-11-15 — 1.1.60 (testing)

- **Owner information moved** (aleph_menu_sheet.lua): in the menu it now
  comes between Settings and About.

## 2026-11-15 — 1.1.59 (testing)

- **Owner information** (aleph_owner.lua, aleph_menu_sheet.lua,
  aleph_browser.lua, aleph_icon_data.lua): the menu has "Owner
  information" after Settings and About (between them from 1.1.60). Its page shows the owner's name,
  email and phone large under "If you find this e-reader, please contact:",
  with a row to change each (Aleph's text prompt). The menu row shows the
  name once set. Kept in Aleph's settings ("owner"), on the device only;
  emptied fields are removed. New icons (Lucide, ISC): mail, phone,
  contact.

## 2026-11-15 — 1.1.58 (testing)

- **Goodreads tracking in the background** (new aleph_goodreads_track.lua;
  main.lua, onReaderReady; aleph_settings_page.lua): Settings > Library >
  Track in the background, off unless turned on, shown with advokatb's
  Goodreads plugin (0.5.0). That plugin asks goodreads.com from KOReader's
  own process on page turns, on opening and on closing a book; in a log,
  on Wi-Fi with no internet behind it, the reader stood still 15 to 47
  seconds eight times in seven minutes. With the switch on, the plugin's
  automatic calls for the open book (_maybeAutoTrackProgress,
  _runPendingEnsure, _refreshRemoteState, _sendProgress when not asked by
  hand, _flushQueue) are answered by Aleph on that running copy only: one
  question a minute at most, asked in a background process with the
  plugin's own code and sign-in, the answer written to the plugin's
  records after. A failure waits 5, 10, 20, then 30 minutes; a refused
  sign-in is said once and nothing more is asked until it is renewed; a
  book on another shelf on the site asks once, as the plugin does. Asked
  by hand, the plugin works as before. Its files are not changed, and a
  version without those functions is left alone.
- One line per background question in crash.log
  ("Aleph: Goodreads in the background: 34% sent").

## 2026-11-15 — 1.1.57 (testing)

- **X-Ray: "the book is closed" with the book open** (aleph_xr.lua,
  XR.target; aleph_xr_ai.lua; aleph_xr_story.lua): KOReader closes and
  reopens a book by itself when its layout changes; in the log, the night
  profile turned bolder text on at 22:00 while Describe with AI was waiting
  for its answer, and the answer then came back to a reader that no longer
  existed. Results of Describe with AI, Update the story and Find names now
  go to the reader showing that book when they arrive; with the book
  closed in the meantime they are saved with the book all the same.
- **X-Ray writes its outcome to crash.log** (one line per request:
  how many names or chapters, or why it failed, with provider and model).

## 2026-11-14 — 1.1.56 (testing)

- **X-Ray: Story** (new aleph_xr_story.lua; aleph_xr_page.lua): the X-Ray
  sheet has two tabs, Names and Story. Update the story reads the chapters
  up to the page shown (never past it) in a background process, sends
  their text to the AI provider set in Settings, and keeps a summary of
  each chapter and "the story so far" in the book's settings folder
  (aleph_xray_story.lua). A later update sends only the chapters read
  since, with the story so far for context; a chapter being read is
  summarised as far as it was read and done again once finished. Chapters
  come from the book's contents (top level only when there are more than
  150 entries; pieces of 20 pages when there are none). A long book is
  asked about in up to 10 requests per update; a note says to update again
  for the rest. A failure keeps what was already written.
- **X-Ray: The book before** (aleph_xr_story.lua, Story.previous): for a
  book with a series number above 1. Written from the earlier book's own
  chapter summaries when it is in the library and has them; otherwise the
  model is asked what it knows by title, is told it may say it does not
  know, and the answer is marked "can be wrong".
- **X-Ray: recap after a break** (aleph_xr_story.lua, Story.offer;
  aleph_xr.lua; aleph_settings_page.lua): opening a book last read more
  than "Offer a recap after a break" ago (Never, 1 week, 2 weeks, 1 month;
  2 weeks unless changed), or one that was On hold, asks once "Welcome
  back" three seconds after it opens. Only with X-Ray on and a key set,
  and past the book's first pages. Yes opens the Story tab and updates it.
- Nothing is added to page turns; with X-Ray off none of it is loaded.

## 2026-11-14 — 1.1.55 (testing)

- **X-Ray: Describe with AI gave up after 20 seconds** (aleph_xr_ai.lua):
  with Gemini it ended in "no descriptions (no answer (wantread))". A model
  sends nothing until its whole answer is written, and the wait for the
  first byte was 20 seconds. It is now as long as the wait for the answer
  (3.5 minutes; the question is stopped at 4). A wait that runs out says
  "the provider took too long to answer". Gemini is asked for its answer as
  JSON (responseMimeType), so nothing comes around the list.

## 2026-11-14 — 1.1.54 (testing)

- **Night profile page fits** (aleph_settings_page.lua): with the profile
  and By the clock both on, the page was taller than the screen and its
  foot (Bolder text at night) was cut off. The page now tightens up like the
  others when it does not fit (the notes under the rows go, rows are lower).
- **Settings pages in pages** (aleph_settings_page.lua, Settings.split,
  Settings.turn): any Settings page still too tall once tightened (a large
  interface size, a long page) is shown in pages, never cut: groups are
  kept whole, a page does not start with a gap, and the arrows at the foot,
  a swipe left or right, or the page keys turn them. Each page of Settings
  opens at its first.

## 2026-11-14 — 1.1.53 (testing)

- **Night mode by the clock** (aleph_night.lua, aleph_settings_page.lua,
  main.lua): Settings > Home > Night profile > By the clock. "Turn night
  mode on by itself" with From and To times (steps of 15 minutes, 21:00 to
  07:00 by default; a period over midnight is the usual one). As each
  period starts, night mode is set to match (SetNightMode, the event
  KOReader's own controls use), so the night profile follows if it is on;
  night mode switched by hand in between stays as it is until the next
  period starts. Looked at on the minute a period starts, when the device
  wakes (a period that started while it slept is set then) and when
  KOReader starts. Works with the night profile on or off. The Home
  settings row shows the times.

## 2026-11-14 — 1.1.52 (testing)

- **Night profile** (aleph_night.lua, aleph_settings_page.lua, main.lua):
  Settings > Home > Night profile. When KOReader's night mode turns on, the
  front light goes to a night brightness and warmth, and the text of books
  KOReader lays out itself is drawn a little bolder; when it turns off, the
  light goes back to what it was and the text to its own weight. After the
  "Night Profile" user patch (2-night-profile.lua), made into settings:
  the profile on or off (off by default); Change the light; Night
  brightness (5–100 %, steps of 5) and Night warmth (0–100, on devices with
  warm light), shown on the screen at once when night mode is on; Use the
  light as it is now; Remember changes made at night (light changed while
  night mode is on becomes the night light next time); Bolder text at night
  (Off, +0.5, +1, +1.5). A light that is off stays off. Every way of
  switching night mode goes through Screen:toggleNightMode, which is
  watched; the weight chosen in the reader is kept and the boost added on
  top only at night (CreDocument:setFontBaseWeight). While the patch is
  installed in koreader/patches, the profile stays off and the page says
  so, so the two never act at once.

## 2026-11-14 — 1.1.51 (testing)

- **Up next in series waits for the book before** (aleph_local.lua,
  Local.upNext): the shelf showed the book after the one being read (book 2
  while book 1 was Reading). It now shows, for each series with a book
  already finished, the first book in series order that is not finished,
  and only when that book is unread and every earlier book of the series on
  the device is finished. A series whose next book is Reading or On hold
  shows nothing until that book is finished; a series with nothing finished
  shows nothing. Books finished and deleted since (the record of finished
  books) count as finished; earlier books never on the device do not hold a
  series back; books without a series number are left out. Series read
  most recently come first.

## 2026-11-14 — 1.1.50 (testing)

- **Library sorted by author's last name** (aleph_local.lua,
  aleph_browser.lua, aleph_library_view.lua): in the library's Sort and
  filter, choosing Author shows a First name / Last name row under it. Last
  name (sort "author_last") orders books by their first author's surname,
  the way Authors' "Last name" does (Local.surnameOf: "Ursula K. Le Guin"
  under L, "Martin Luther King Jr." under K, "Austen, Jane" under A), then
  the whole name, then the title; A–Z and Z–A as before. The letters down
  the side go by surname, the toolbar says "Last name A–Z", and the choice
  is saved with the library's other sorting. The filter rows are a little
  lower while that row shows, so the sheet still fits with the extra
  filters on.

## 2026-11-14 — 1.1.49 (testing)

- **X-Ray, Aleph's own** (aleph_xr.lua, aleph_xr_names.lua,
  aleph_xr_page.lua, aleph_xr_ai.lua, main.lua, aleph_reader_sheet.lua,
  aleph_highlight.lua, aleph_settings_page.lua): the people, places and
  other names of the book being read, and where each was mentioned up to
  the page one is on. Off unless turned on (Settings > X-Ray); off, none
  of its code is loaded. For books KOReader lays out itself (EPUB and the
  like), not PDFs or comics.
  - *Made not to slow reading.* Nothing runs when a page is turned. A book
    is read for its names once, when asked ("Find names in this book"), by
    a background process, as covers are; what it finds is three small files
    in the book's settings folder (aleph_xray.lua, aleph_xray_hits.lua,
    aleph_xray_text.lua), loaded only when X-Ray is opened.
  - *Names from the text alone* (aleph_xr_names.lua): a name is a word
    written with a capital where a sentence does not ask for one, again and
    again, and hardly ever without it. Words that stand together with
    capitals are one name ("Elizabeth Bennet"), a title before a name marks
    a person (Mr, Doña...). Latin with accents, Greek and Cyrillic; no
    network, no dictionary. Up to 120 names a book.
  - *Where they are mentioned*: found with KOReader's own search
    (findAllText), the way the xray.koplugin by Jimmy Pautz (MIT) does; no
    code of it is used. Mentions are kept in the book's order, so "up to
    this page" is a few comparisons, not a pass through the book.
  - *The sheet* (aleph_xr_page.lua): the names met so far, the most
    mentioned first; a name's card with its other spellings and its
    mentions (page, chapter, the words around); a mention goes to its place
    and KOReader's "back" returns. "Not a name" hides a wrong one. Opens
    from the reader menu (This book > X-Ray), from the X-Ray button of the
    text menu on the word selected, from the gesture "Aleph: X-Ray", and
    from a tap on an underlined name. With the xray.koplugin also
    installed, its row is named "X-Ray plugin".
  - *Underlined names*, an option (Settings > X-Ray, or the sheet): a thin
    line under each name on the page; a tap on one opens it. A turned page
    then looks up its own names only (found by halving the list, a position
    asked for each), once per page. Off by default.
  - *Show the whole book*, an option: names and mentions from pages not
    read yet too.
  - *Descriptions with AI*, optional (aleph_xr_ai.lua): "Describe with AI"
    in a book's X-Ray asks a language model, once, what each name met so
    far is. It uses one's own key with Claude, OpenAI, Gemini, or any
    service speaking OpenAI's chat format at an address of one's own
    (Settings > X-Ray). Sent: the book's title and author, how far one is,
    and for up to 60 names two short excerpts from the pages already read;
    never the whole book or pages not read. Asked by a background process;
    the answer adds a kind (person, place, group, thing) and a sentence or
    two to each name, and the sheet's People / Places / Other filters. The
    key is kept in KOReader's settings file, as typed.

## 2026-11-14 — 1.1.48 (testing)

- **Page turner battery** (aleph_page_turner.lua, aleph_bookends.lua,
  aleph_bookends_page.lua, main.lua): with BT Manager / HID Passthrough
  running a Bluetooth page turner, the bottom line's right-hand slot ends
  with " · <bluetooth> 80%". It is added after what the slot already shows
  (time left, by default), and neither the dot nor the level appears while no
  device reports a battery. The level is HID Passthrough's own reading or
  Aleph's look at its daemon (GET /status, the lowest battery_level of the
  devices connected): every 5 minutes while a book is open, and, while no
  level is known, at most every 20 seconds as pages turn, so a page turner
  that was asleep when the book opened shows its level with its first page
  turn instead of 5 minutes later (HID Passthrough asks only 2 seconds after
  a book opens, then every 5 minutes). A page turner that goes away
  disappears at the next look. With the daemon down, only the 5-minute look
  runs. Book margins > Page turner battery turns it off.

## 2026-11-14 — 1.1.47 (testing)

- **Changing books and quitting no longer wait for the library index**
  (aleph_local.lua, main.lua, aleph_delete.lua, aleph_goodreads_import.lua):
  since 1.1.45 the index (aleph_index.lua: every book, with its description
  and highlights) was written when KOReader saved its settings, which it
  does as every book closes and as it quits. On a Kindle with several
  hundred books that took about 12 seconds each time (crash.log: "close
  widget: ReaderUI", then nothing for 11–12 s). Now:
  - it is not written as a book closes; the library kept in memory is what
    Home shows meanwhile;
  - it is written as the device goes to sleep, and as KOReader quits or
    restarts (after the open book closes, so its new state is in);
  - it is written by a background process (KOReader's runInSubProcess, as
    for covers), so nothing waits for it; where none can be started it is
    written in place;
  - it is written by Aleph's own writer (Local.indexText), compact and in
    one go, to a new file put in place of the old one when complete,
    instead of KOReader's LuaSettings:flush, which sorts every table's keys,
    checks each table against the ones around it, indents every line and
    copies the old file aside first (about 2.5 times slower on a test
    library of 900 books). Two writes never run at once: one asked for
    while another runs follows it.
  An index that missed a write (a crash, the battery running out) is put
  right by the scan at the start of the next session, as before.

## 2026-11-14 — 1.1.46 (testing)

Tidying after the review of 1.1.44, and the direction keys. Nothing looks
different on a touch screen.

- **One name** (across the plugin, aleph_migrate.lua): what was still named after
  the projects Aleph grew out of is Aleph's now. In the code: `_rb_*` and
  `_qtb_*` fields are `_aleph_*` and `_aleph_topbar_*`; `QuickTopBar` is
  `TopBar` and its `quicktopbar_*` marks `aleph_topbar_*`;
  `BookOrbitStatsReader` is `StatsReader`; `CatalogBoard` is `BoardHost`;
  aleph_catalog_util.lua is aleph_board_util.lua; the event
  `RBSetPageBackground` is `AlephSetPageBackground`. Credits to BookOrbit,
  ZenOS and the others stay as they were. What is saved is moved once, and
  never over a newer value (Migrate.names, Migrate.pageBackground):
  `catalog_board` → `board_layout` (Home's layout), `catalog_board_dust` →
  `board_dust`, `catalog_dashboard_tap_resumes` → `board_tap_resumes`; the
  top menu's settings are copied from `quicktopbar` to `aleph_topbar` (the
  Quick Top Bar plugin keeps its own); the page background option
  `rb_page_background` → `aleph_page_background`, in KOReader's default, in
  each book as it opens, and in gestures bound to it. Custom top menu icons
  are looked for in koreader/aleph-topbar-icons, and in
  koreader/quicktopbar-icons when only that folder is there.
- **Helpers written once** (aleph_prefs.lua, aleph_override.lua,
  aleph_board_ui.lua): Aleph's settings are read, checked and set through
  aleph_prefs.lua (Prefs.get, table, on, is, set) where files each did it
  their own way; KOReader's fonts and tab icon size are answered
  with Aleph's through aleph_override.lua (Override.fonts, tabIcons) in the
  five files that each patched and restored them; the battery is drawn by
  BoardUI.battery in Home's header and in a book's top and bottom lines.
  aleph_catalog_widgets.lua (a wrapper that did nothing here) is gone.
- **Long chains split** (aleph_browser.lua, aleph_settings_page.lua,
  aleph_board_data.lua): Home's actions (boardRun) and Settings' (onAction)
  were one long if-chain each (about 35 and 40 branches); each kind now has a function of its
  own in a table (BOARD_ACTIONS, ACTIONS). BoardData.build is four named
  parts (boardBooks, readingWeek, setFingerprint, lazyFields) and what
  joins them.
- **Translation** (aleph_browser.lua, aleph_local.lua, main.lua,
  aleph_migrate.lua, aleph_bookends_page.lua): about 200 pieces of text on
  Home, the library and a book's page were plain English strings; they go
  through KOReader's translation call like the rest, and sentences put
  together from pieces ("3 results for …") are whole sentences with places
  for the values. aleph_browser.lua and aleph_local.lua used `_` for values
  they threw away; those are `_i` now, so `_` is the translation call there
  as everywhere else. (KOReader only has translations for its own text, so
  most of Aleph's still shows in English.)
- **Direction keys** (aleph_keynav.lua, aleph_browser.lua, aleph_panel.lua,
  aleph_menu_page.lua, aleph_settings_page.lua): on a device with Up, Down,
  Left, Right and Press, a mark moves between everything that can be tapped
  on Home, in the library, on a book's page and in Aleph's panels, and
  Press taps it (the menu pages already had this). Past the left or right
  edge Home turns its page. On by itself where the device has the keys;
  Settings > About > Button navigation turns it on elsewhere, to try it with
  a keyboard or a controller. Menu pages choose the next control the same
  way now: one straight ahead before one off to the side.

## 2026-11-14 — 1.1.45 (testing)

Speed and battery work after a review of 1.1.44. Nothing looks different,
except one new switch in Settings > About.

- **The library is read once per session** (aleph_local.lua,
  aleph_reader_sheet.lua): Home is opened again each time a book closes, and
  each time it read aleph_index.lua (every book's description and
  highlights) from storage. Local.new now gives the same library for the
  whole session. It stays in memory while a book is read.
- **The book that closes is read again by itself** (main.lua,
  aleph_local.lua, aleph_browser.lua): as a book closes, its entry is made
  again from the reader's own settings (Local.refreshClosing), so Home is
  right the first time it is drawn: it was drawn with the old progress, the
  whole library scanned, then drawn again. The scan of the whole library on
  opening Home now runs only when it is due (Local.scanDue): the first time
  in a session, ten minutes after the last one, or when a library folder
  itself changed. Settings > Library > Refresh, a change of folders and the
  sync button still scan at once.
- **The index file is written less** (aleph_local.lua, aleph_delete.lua,
  main.lua): a change of state (a book read further, a status, a rating)
  marks the index instead of writing every book again; it is written when
  KOReader saves its settings (as the device goes to sleep). Books added or
  removed are still written at once. An index that missed a write (a crash)
  is put right by the next scan.
- **Covers stay decoded when Home closes** (aleph_board_ui.lua,
  aleph_browser.lua): the 16 drawn last (6 MB at most) are kept for the next
  time Home opens, instead of all being decoded again.
- **The page's top and bottom lines keep their widgets**
  (aleph_bookends.lua): each slot's widget is kept until what it shows
  changes, instead of being made on every paint (every page turn, every
  step of a text selection). Only widgets are kept, not a picture, so they
  are still drawn over whatever the page has under them.
- **Covers and author portraits are made in a background process**
  (aleph_cover_job.lua, aleph_local.lua, aleph_browser.lua,
  aleph_portraits.lua): a book was opened for its cover, and the network
  asked for a portrait, in KOReader's own process, and the screen waited.
  Both now run in a process of their own (KOReader's runInSubProcess, as its
  Cover browser and Wikipedia lookups use); where one cannot be started,
  they are done as before.
- **Less work per redraw of Home** (aleph_browser.lua, aleph_board_data.lua):
  the lookup of every book by its id and Home's lists of board books are
  kept until a cover arrives or the library's entries change
  (Browser:boardEpoch, Local.revision); they were made on every tap.
- **Minute ticks stop when not needed** (aleph_bookends.lua, aleph_browser.lua,
  main.lua): the reader's tick runs only while the lines show something
  that changes with time; it and Home's stop while the device sleeps and
  start again on waking.
- **Troubleshooting log, behind a switch** (aleph_debug.lua, main.lua,
  aleph_settings_page.lua): the two lines written to crash.log for each
  step of opening a book are written only while Settings > About >
  Troubleshooting log is on (aleph.debug_log; off by default). Failures are
  always written.

Fixes:

- A cover that could not be made once was never tried again (the "no cover"
  mark was saved in the index): it is now tried again each session.
- A cover whose file is gone (KOReader's cache folder cleared) stayed gray:
  it is made again.
- Opening a book wrote an empty list of pins into its settings: the list is
  now written with the first pin.
- The version number is written in one place (_meta.lua); aleph_prefs.lua
  reads it from there.
- The dates in README.md, the legal notice and this file's title; _meta.lua
  no longer says "Local only" (author portraits and the Goodreads cookie
  screen, both optional, use the network).

## 2026-11-14 — 1.1.44 (testing)

- **Safety nets that speak** (aleph_try.lua, 37 files): the 163 protected
  calls whose failure was thrown away (`pcall(...)` as a statement) now use
  `try(...)`, which works the same but writes the failure to crash.log as
  "Aleph: <file>:<line> failed: <error>". Each place and message is written
  once per session and at most 200 lines in all, so a failure on every page
  turn or every minute cannot flood the log. Left silent: closing files,
  databases and sockets, freeing pictures and fonts, and the optional
  "random" module, whose failures mean nothing.
- **Needless ones removed**: reading Aleph's own settings and bookmark
  colours (aleph_bookmarks.lua, aleph_reader_sheet.lua,
  aleph_goodreads_import.lua, aleph_remote_progress.lua) is no longer
  wrapped: those cannot fail, and a mistake there should show.

## 2026-11-14 — 1.1.43 (testing)

Tidying, no change in behaviour:

- **One name in crash.log**: every log line Aleph writes now starts with
  "Aleph:" (the statistics reader, chapter map, board data, board art and
  widget messages said "BookOrbit:", the top bar's "QuickTopBar:", now
  "Aleph: Quick Top Bar:"; the layout debug lines "Aleph: BOARDFIT").
- **One code style**: aleph_browser.lua and main.lua, written in a compact
  style (a=b, f(a,b), {w=w}), are spaced like the other files (a = b,
  f(a, b), { w = w }). Only spaces inside lines changed: the compiled code
  is identical (checked by comparing the bytecode of the old and new files).
  The install function of aleph_board_host.lua is indented by four spaces.

## 2026-11-14 — 1.1.42 (testing)

Speed work, nothing that looks different:

- **Clock widgets redrawn on their own** (aleph_browser.lua,
  aleph_board_host.lua, aleph_board_data.lua, aleph_board_widgets.lua): with
  a Clock, Analog clock or Literary clock on Home, each minute rebuilt the
  whole page and refreshed the whole screen. Now each clock widget sits in a
  slot (TileSlot) that remembers where it was painted; the minute tick moves
  the board's time (BoardData.tickTime), builds a new tile for each clock
  widget only, and refreshes only their rectangles and the header's clock.
  The whole page is still built on the hour (greeting, date, reading buddy)
  and whenever the in-place redraw cannot be done.
- **Home's lists kept between refreshes** (aleph_local.lua): Local:dashboard
  sorted the library about six times and searched it again for every series
  being read on each refresh (back to Home, closing a book, a goal change).
  Those lists (dashboardLists) are now kept with the author and series lists
  until the books change: a scan or a saved status drops them, and a number
  made from each book's status, progress, last opened, added and finished
  day (stateSignature) catches changes made in place. Discover is still
  shuffled on every refresh; the reading streak, the record of finished
  books and the collections are still read each time. The next book in each
  series is now found from one pass over the library.
- **"60% on Colorsoft" without rereading Syncery's titles**
  (aleph_remote_progress.lua): the index of Syncery's title.txt files was
  rebuilt every minute while the library was open; it is now rebuilt only
  when Syncery's folder or one of its shard folders changed, and every ten
  minutes in any case.
- **Sorting** (aleph_local.lua): lists sorted by name (books after a scan,
  authors and series, collections, genres, similar books) work out each
  lower-cased name once instead of on every comparison (Local.sortByKey).
  A partial rescan that replaced books in place now also drops the author
  and series lists made from the old entries.
- **Widget opacity** (aleph_wallpaper.lua): one scratch picture is kept and
  reused for every widget drawn over the wallpaper, instead of one made and
  freed per widget per redraw; it is freed with the wallpaper.

## 2026-11-14 — 1.1.41 (testing)

- **Literary clock widget** (aleph_literary_clock.lua, aleph_literary_clock/,
  aleph_board_widgets.lua, aleph_board_edit.lua, aleph_browser.lua): a Decor
  widget (sizes L, W, XL, M) showing the quote for the current minute with
  the time in bold and the title and author under it, filling the tile at
  the largest size that fits (Noto Serif; Aleph's interface size applies).
  Among a minute's quotes it picks one readable in the tile, moving on from
  day to day; not-safe-for-work quotes are left out (props.sfw = false shows
  them); minutes with no quote get a fallback line with the time in words.
  Redrawn each minute with the other clocks. Adapted from readinpixels'
  Literary Clock (MIT); the quotes (1.1 MB, one file per hour, only the
  current hour in memory) are CC BY-NC-SA 2.5: credits in NOTICE,
  THIRD_PARTY_NOTICES.md and aleph_literary_clock/NOTICE.md.

## 2026-11-13 — 1.1.40 (testing)

- **Reader menu closes with the top menu** (aleph_reader_sheet.lua): when a
  swipe or tap opens KOReader's top menu, KOReader also opens the bottom
  menu (its "Auto-show bottom menu" setting), which Aleph's reader menu
  stands in for. KOReader closes the bottom menu as soon as an item of the
  top menu runs (a plugin's window, such as Capitulares) or the top menu is
  closed by a tap outside it, but Aleph's reader menu stayed open and hid
  the page under that window. It now closes then too.

## 2026-11-13 — 1.1.39 (testing)

- **Goodreads import: choosing finished dates** (aleph_goodreads_import.lua):
  books Finished both here and on Goodreads but on different days are
  listed on the import's summary ("N were finished on another day here than
  on Goodreads: … keep this device's day, … take Goodreads'"), with a
  "Choose finished dates" button. Its page shows each book with both days
  (Here: 3 Mar 2024 / Goodreads: 10 Mar 2024) to pick one, All from this
  device / All from Goodreads, pages for long lists, and Done back to the
  summary. This device's day is kept unless Goodreads' is chosen. A book
  Finished here with no day now gets Goodreads' Date Read.

## 2026-11-13 — 1.1.38 (testing)

- **Goodreads sign-in moved** (aleph_settings_page.lua): receiving the
  Goodreads cookie is no longer a row of its own on Settings; it is
  "Goodreads sign-in" in Settings → Library → Goodreads, under Import from
  Goodreads (still shown only with advokatb's Goodreads plugin installed).

## 2026-11-13 — 1.1.37 (testing)

- **Bookmarks filtered by colour** (aleph_bookmarks.lua): on the bookmarks
  page's Bookmarks tab the colour dots are the bookmarks' own colours (Red,
  Orange, Yellow, Green, Aqua, Blue, Purple, Pink) and the highlight styles
  are hidden; a dot shows the bookmarks of that colour (tap it again for
  all). On All, a highlight colour now also shows the bookmarks of the same
  colour (Aqua counts as Cyan; Pink has no highlight colour). A colour chosen
  carries across when switching between the tabs where both sets have it.
  Bookmarks made before the colours count as Blue.

## 2026-11-13 — 1.1.36 (testing)

- **Bookmark colours from the page** (aleph_bookmark_colors.lua): adding a
  bookmark by tapping the page's top-right corner (or any gesture bound to
  "Toggle bookmark") now shows the list of colours. The list was opened but
  never put on the e-ink screen: it was shown without a refresh of its own,
  and only the reader menu closing (which refreshes that part of the screen)
  made it appear. It now refreshes its own rectangle. The wallpaper sheet
  (aleph_wallpaper.lua) is shown the same way.

## 2026-11-13 — 1.1.35 (testing)

- **Larger interface sizes** (aleph_board_metrics.lua, aleph_settings_page.lua,
  aleph_topbar_style.lua): Settings → Home → Interface size now goes from 1x
  to 1.5x (1, 1.05, 1.1, 1.15, 1.2, 1.25, 1.3, 1.4, 1.5) for readers who find
  the text too small. With nine sizes the row is a − / + stepper instead of
  segments; − stops at 1x and + at 1.5x. Layout choices (columns, margins)
  stay those of the device at 1x, so a larger size draws the same layout
  bigger. A size saved by another version is taken to the nearest one
  offered (1.25, which older versions turned into 1.2, is now kept). The
  top bar style follows the same sizes without Aleph's metrics loaded.

## 2026-11-13 — 1.1.34 (testing)

- **Wallpaper on Home** (aleph_wallpaper.lua): Customize Home has "+ Add
  wallpaper" beside "+ Add widget". Its sheet picks a picture on the device
  (JPG, PNG, WebP, GIF, BMP, SVG; copied to settings/aleph_wallpaper.*),
  and sets Fit (Fill: the screen, edges trimmed; Whole: all of it, white
  around), Wallpaper opacity (10–100%: faded toward white) and Widget
  opacity (40–100%: each widget mixed with the wallpaper under it), Change
  picture and Remove. The picture is drawn behind every page of Home,
  scaled once per screen size and freed when Aleph closes; widgets keep
  their tap areas (painted in place, then mixed by Blitbuffer.addblitFrom).
  Settings: aleph.wallpaper = { file, fit, opacity, widgets }.

## 2026-11-13 — 1.1.33 (testing)

- **Authors by last name:** the Authors list's Sort and filter offers First
  name, Last name and Most books (A–Z / Z–A for the first two), saved for
  the list. The surname is the part before a comma ("Collins, Suzanne"),
  else the last word, with Jr., Sr., II… set aside and particles kept
  ("Le Guin", "van Gogh") (Local.surnameOf). The letter rail and Jump follow
  the surname's first letter; the names are shown as they are.

## 2026-11-13 — 1.1.32 (testing)

- **Read widget** (Customize Home > Add widget > Library > Read, small):
  like Library, but with the share of the library finished ("37%", "<1%"
  for a start, 100% only when every book is) over "of your books", and the
  covers of finished books. A tap opens the library with every finished
  book (Browser:loadReadBooks: all of them, the library's saved filters
  left aside, so the list holds what the percentage counts).
  The dashboard counts finished books (browseCounts.read) and keeps them as
  a "read" shelf.

## 2026-11-13 — 1.1.31 (testing)

- Bookmark colours, tidied: the reader menu's Bookmark colour row is gone.
  Adding a bookmark with the menu's switch closes the menu first, so the
  list of colours stands alone under the ribbon. A bookmark added on the
  page itself (corner tap, gesture, or any call for the page shown, also
  when the page is passed explicitly) always brings up the list (unless
  turned off in Settings > Reader).

## 2026-11-13 — 1.1.30 (testing)

- **Coloured bookmarks**, as in the Kindle app (aleph_bookmark_colors.lua):
  Red, Orange, Yellow, Green, Aqua, Blue, Purple, Pink.
  - KOReader's dog-ear in the top-right corner is drawn as a ribbon in the
    page bookmark's colour (grey shades on black-and-white screens).
  - A new bookmark of the page shown (corner tap, gesture, the reader
    menu's switch) takes the colour used last, and the list of colours
    drops from the ribbon, with the current one ticked and Remove bookmark
    at its foot. Settings > Reader > Choose a colour when bookmarking turns
    the list off.
  - The bookmarks page draws each page bookmark's icon in its colour.
  - Kept on KOReader's bookmark itself (annotation field aleph_color);
    older bookmarks show the default colour (Blue).

## 2026-11-13 — 1.1.29 (testing)

- **The reader menu's "Bookmark this page" switch shows the bookmark.** It
  asked KOReader for isCurrentPageBookmarked, which does not exist, so it
  always read "off": each tap did add or remove the bookmark, but the switch
  never moved, and the menu looked stuck (the crash log shows seven taps,
  each toggling the bookmark). Now asked with ReaderBookmark:isPageBookmarked
  (what the dog-ear uses); the chip ("page bookmarked") follows too.

## 2026-11-13 — 1.1.28 (testing)

- **Aleph Home (and All books) from the reader menu leave the book.** They
  opened Aleph over the book, which stayed open underneath, so the top menu
  was still the reader's (Typeset, Navigation…). Now the book closes the
  way KOReader's own Home does, the file browser comes back and Aleph opens
  over it, whatever "When KOReader starts" is set to (aleph_opening.lua,
  Opening.goHome; main.lua's openOver takes the request). The book reopens
  at the same page from Resume or Continue reading.

## 2026-11-13 — 1.1.27 (testing)

- Reader menu, the row of plugin buttons:
  - **Sync now** is shown with Syncery and/or KOSyncthing+ installed and
    does what Home's Sync button does: the whole chain with Syncery
    (aleph_sync_chain.lua), Syncthing started with KOSyncthing+ alone,
    Syncery's own Sync now with Syncery alone.
  - **Goodreads** replaces Syncery's Progress button: shown only with the
    Goodreads plugin by advokatb installed, it sends the reading progress to
    Goodreads through the plugin's own Update progress (Wi-Fi turned on as
    it does); a book not linked yet goes through its Link book first.

## 2026-11-13 — 1.1.26 (testing)

- **Discover offers books to start** (Local.discoverable): only unread books
  (not finished, being read or on hold), and in a series only the next one
  to read: every earlier book of the series on the device must be finished
  (series names compared without case or spaces around them). Earlier books
  not on the device do not hold a series back; books without a series
  number are offered as they are. The same list feeds the "Pick a book to
  start" card. Before, Discover was a shuffle of the whole library.

## 2026-11-12 — 1.1.25 (testing)

- **The cover in the reader menu opens the book's page** (Aleph's book
  information: details, stars, status, highlights, ⋯ menu), over the book;
  Back returns to the page being read (Board:showBookPage). A book not yet
  in the library index says so.

## 2026-11-11 — 1.1.24 (testing)

- **The yearly goal answers at once.** The crash log showed each tap on − or
  + rebuilding the whole Home behind the Settings page (dashboard and every
  widget, about a second on a Kindle), one after another for a burst of
  taps. Now the page shows the new number at once and Home is rebuilt once,
  1.5 seconds after the last tap.
- **Type the goal:** tapping the number opens a number prompt (1 to 100,000).
  MenuUI.stepper takes an optional action for its number; the Aleph prompt
  and Browser:input take an input type.

## 2026-11-11 — 1.1.23 (testing)

- **Sync with Syncery's cloud** (Dropbox, WebDAV or FTP): the one-tap chain
  follows Syncery's transports. Cloud only: Wi-Fi with internet, Syncery's
  Sync now, then a wait until its cloud sync has finished
  (`_sync_all_in_progress`), then the jump check or the library rescan;
  Syncthing is not started. Cloud and Syncthing: a nearby device is looked
  for 20 seconds only, then the cloud carries it. The chain is offered with
  Syncery's cloud on even without KOSyncthing+.

## 2026-11-11 — 1.1.22 (testing)

- **Sync e-readers in one tap** (aleph_sync_chain.lua), with KOSyncthing+
  and Syncery both installed: the Quick settings Sync button and the reader
  menu's Sync now run one chain, shown step by step in a panel with Stop:
  Wi-Fi; Syncthing started and waited for; Syncery's Sync now (saves the
  open book's position); Syncthing scans its folders and waits for another
  device of them (up to 3 minutes: tap Sync on the other e-reader); waits
  until the files are exchanged both ways (Syncthing's db/status and
  db/completion, up to 3 minutes); in a book, Syncery's checkRemote (its
  jump offer), on the home screen a library rescan; Syncthing stopped again
  if the chain started it. Found from two crash logs: the e-readers' Syncthing
  never ran at the same time, Syncery's pushes ran out of retries, and its
  Quick Sync ran 20 seconds with no peer.
- **The other e-reader's progress** (aleph_remote_progress.lua): the library
  (row and grid) and the book's page show "60% on Colorsoft" when another
  device is further on, read from Syncery's syncery-progress.json (hash or
  sdr storage). Found by KOReader's partial MD5; when the two e-readers hold
  different copies of the file, by the title Syncery writes beside it, and
  the page adds "another copy of the file". A book not started here says
  "Not started here".

## 2026-11-11 — 1.1.21 (testing)

- **Send to Goodreads** from a book's page (⋯ menu, aleph_goodreads_send.lua),
  only with the Goodreads plugin by advokatb installed. Sends the book's
  status (Finished → Read with the day it was finished as the date read,
  Reading → Currently reading, Unread → Want to read, On hold → Did not
  finish when the account has that shelf) and, for a read book, its stars
  (a half star rounded up). The book need not be open: it is found by the
  link the plugin keeps in its sidecar, else the Goodreads id or ISBN in
  the EPUB, else a search by title and author with the results to choose
  from in the page's sheet (and a search with other words). The link is
  saved where the plugin keeps it. A confirmation shows the Goodreads book
  and what will be sent, with "Not this book? Choose another…". All calls go
  through the plugin's own modules and session; asks to receive the cookie
  first when it has none.
- aleph_confirm takes a third, full-width choice (`extra_label`, `on_extra`).

## 2026-11-11 — 1.1.20 (testing)

- **Import from Goodreads** (Settings → Library → Goodreads,
  aleph_goodreads_import.lua), for everyone, with or without a Goodreads
  plugin. Reads Goodreads' library export (goodreads_library_export.csv,
  or the same file saved from Excel as .xlsx or as CSV with semicolons),
  found in the home folder, the library's folders, the Kindle's documents
  or a Downloads folder, or chosen by hand. Shows what it would change, and
  on Import:
  - Books on the device, found by ISBN (when their OPF was read) or by
    title and author's surname (accents, subtitles, series notes and
    leading articles ignored): only what is empty is filled in. A book still
    unread here takes Goodreads' shelf (Read → Finished with Date Read as
    the finished day, Currently reading → Reading, a "did not finish"-like
    shelf → On hold); a book with no rating here takes Goodreads' stars.
  - Books read on Goodreads and not on the device go on the record of
    finished books (aleph_finished_log.lua, keys "goodreads:<id>") with
    their Date Read, so they count in that year's goal. Read books without
    a date are left out; a book already on the record (read and deleted)
    is not added twice, and one imported that later arrives on the device
    counts once, as the device's book. Importing again updates, never
    duplicates.
- The library's OPF reading also keeps the ISBN (aleph_pages.lua), for
  matching.
- aleph_confirm takes `lines` for longer texts.

## 2026-11-11 — 1.1.19 (testing)

- **Extra highlight styles** (added by a user patch or a modified KOReader file, e.g. Crosshatch, Wavy underline, Outline thick): the Highlight sheet, the bookmarks page filter and KOReader's own bookmarks list filter no longer squeeze every style into one row. Each shows as many style tiles as fit; when there are more, the row scrolls (swipe it sideways) and its last tile, More…, opens every style in a grid (`aleph_highlight.lua`: `styleWindow`, `moreTile`, `openStylePicker`; `aleph_bookmarks.lua`: `lookRows`; `aleph_menu_skin.lua`). Samples for styles Aleph does not know are guessed from their name (underline, double, dashed or wavy line, strike, outline, or a tinted fill).
  (Made in a separate chat on top of 1.1.16 and released there as 1.1.17;
  joined here with the Goodreads cookie work of 1.1.17 and 1.1.18.)

## 2026-11-11 — 1.1.18 (testing)

- **Receive Goodreads cookie works when the browser keeps extensions off the
  local network.** A normal tab could reach the e-reader but the extension
  could not (Chrome's Local Network Access, Firefox's mixed-content rules).
  The screen now also serves a small page of its own (/aleph); extension
  1.0.2 opens it in a background tab, sends the cookie from inside it as
  that page (an ordinary same-origin request), and closes the tab. It tries
  the direct way first. Needs the new "scripting" permission.
- Extension 1.0.3: when the direct request is left hanging (not only when
  it is refused), it also goes the background-tab way, after 4 seconds.

## 2026-11-11 — 1.1.17 (testing)

- **Receive Goodreads cookie, easier to troubleshoot:** the screen says when
  a computer reaches it ("A computer reached this e-reader at …"), and
  crash.log records the address it listens on, the Kindle firewall commands'
  results and every request that arrives, with where it came from.
- Extension 1.0.1: it first checks that the e-reader answers, then sends.
  When it can't, it says whether the e-reader never answered (network: VPN,
  guest network, router isolation, e-reader asleep) or the connection was
  refused at once (browser or computer firewall), with the error, and how
  to test the address in a normal tab.

## 2026-11-11 — 1.1.16 (testing)

- **Receive Goodreads cookie** (aleph_goodreads.lua): Settings → Goodreads,
  shown only when the Goodreads plugin by advokatb (goodreads.koplugin
  0.5.0) is installed, recognised by its settings object keeping the cookie
  under "session_cookie".
  - The screen listens on the local network (port 8769, or the next free one
    of five) with the device's address and a random four-digit code, turning
    Wi-Fi on first if needed. On a Kindle the firewall is opened for the
    port and closed after, the way KOReader's HTTP inspector does it.
  - The companion browser extension (aleph-goodreads-cookie.zip, Chrome,
    Edge and Firefox, Manifest V3) reads the browser's cookies for
    www.goodreads.com, HttpOnly ones included, drops jwt_token, and sends
    them with the code (POST /goodreads-cookie).
  - Aleph saves them through the plugin's own setCookie, in every open
    instance, clears its cached user id, resets its CSRF token and lets it
    flush its queue, as its Session cookies menu does.
  - Stops on success, after five wrong codes, after ten minutes, or when the
    screen closes. The cookies cross the network unencrypted; the screen and
    the extension say so.

## 2026-11-11 — 1.1.15 (testing)

- **Half stars** on a book's page: the left half of a star gives a half
  star, the right half the whole star; tapping the current rating clears
  it. KOReader keeps whole stars, so its own rating (summary.rating) holds
  the whole stars below and the half is kept beside it
  (summary.aleph_rating): KOReader's screens show 4 for 4.5, and a rating
  changed in KOReader later wins over Aleph's half.

## 2026-11-11 — 1.1.14 (testing)

- The book page's ⋯ menu has one **Delete book** entry, which opens a sheet
  with the two ways (keep its data, or with its data); each still asks
  before deleting.
- **Filter lists fit their contents:** a list too long for one column is
  split into two of about the same length (15 decades: 8 and 7, not 14 and
  1), so the sheet is only as tall as it needs to be.

## 2026-11-11 — 1.1.13 (testing)

- **Turning the screen redraws the board at once.** The log showed two
  causes. KOReader rebuilds the whole file browser when the screen turns
  (its cover grid decoded and scaled again, about a second) though the
  board covers it; and the board itself never heard of the turn (KOReader
  tells only the file browser and its plugins), so it stayed laid out for
  the old shape until the next tap or the clock's minute.
  - While the board is up, the file browser is only told the new size;
    it is rebuilt when the board closes (main.lua, FileManager.rotate).
  - Aleph's plugin passes the turn on: the board is laid out again with a
    full refresh, full pages of Aleph (Settings and the like) are resized,
    and sheets over the board (they keep a picture of the old screen) close.

## 2026-11-11 — 1.1.12 (testing)

- **Deleting a book from its page** (⋯ menu, aleph_delete.lua), two ways,
  each with a warning first that says what goes, what stays and that it
  cannot be undone:
  - Delete book, keep its data: only the file. The sidecar (highlights,
    notes, bookmarks, last page, status, rating) stays; the same file put
    back in the same folder finds it again.
  - Delete book and its data: the file, its sidecar, custom cover and
    custom metadata, as KOReader's own Delete.
  Either way the reading statistics stay, a finished book stays on the
  record of finished books, KOReader's file browser cache, history and
  collections are told, and the book leaves the library at once; the page
  goes back to where it was opened from. A book open in the reader is not
  deleted (the warning says to close it first).

## 2026-11-11 — 1.1.11 (testing)

- **Finished books stay counted after they are deleted**
  (aleph_finished_log.lua). The books finished this year (the yearly goal,
  Goal pace, Finished this year) were counted from the books on the device,
  and KOReader deletes a book's sidecar with it, so deleting books once
  read made the count go down. Every book seen finished is now kept in
  settings/aleph_finished.lua (title, authors, series, the day it was
  finished, rating, and what finds its saved cover), written on each
  library scan and when a finished book is closed in the reader (for a
  book deleted before the next scan). An entry stays when the file is
  gone; while the book is on the device its own status decides, so
  marking it unread or reading again takes it off. Books are told apart by
  KOReader's MD5, so a moved or renamed book stays one.
- A deleted book on the Finished this year shelf keeps its cover (when
  Aleph had made one); a tap says when it was finished and offers "Remove
  from record". Reading statistics were never affected (KOReader keeps them
  apart from the books).

## 2026-11-10 — 1.1.10 (testing)

- Settings > Library folders is now **Library**: it holds the folders, the
  library refresh, Covers and the extra filters. The folders have a
  Folders heading, and the line in the list adds the cover shape and the
  extra filters when they are set ("Books · covers filled · extra
  filters").

## 2026-11-10 — 1.1.9 (testing)

- **Settings > Reader**, a category of its own for what Aleph adds to a
  book's screens: Reader menu at the bottom, Page browser on swipe up and
  Pinned pages (they were under Opening Aleph > Dialogs). Its line in the
  list says which reader menu is used and whether the swipe is on.
- **Aleph dialogs** moved to Settings > Home, under Look.
- Opening Aleph keeps When KOReader starts and Shortcut. The categories
  are in this order: Profile, Opening Aleph, Home, Widget actions, Reader,
  Book margins, Top menu, Library folders, Author portraits.

## 2026-11-10 — 1.1.8 (testing)

- Settings > Buttons and taps is now **Widget actions**: it sets what the
  widgets do, the Quick settings widget's buttons included ("What each
  widget and Quick settings button opens").

## 2026-11-10 — 1.1.7 (testing)

- **Page-turn buttons turn the board's pages** (the Home pages, the
  library, authors, series and a book's neighbours), on a Kobo Libra
  Colour, a Kindle Oasis or a keyboard. The board listened for keys named
  "PageForward" and "PageBack", which no device has; it now uses KOReader's
  own page-key groups (RPgFwd / LPgFwd, RPgBack / LPgBack).
- **Covers all the same size** (Settings > Library folders > Covers):
  Whole (as before: each cover at its own shape, one close to the box's
  shape still fills it), Fill (every cover fills its box; the edges of
  other shapes are trimmed) or Stretch (every cover is stretched to its
  box, nothing trimmed). Everywhere covers are drawn; changing it clears
  the cover cache.

## 2026-11-10 — 1.1.6 (testing)

- **Settings > Widget actions** (aleph_actions.lua, aleph_actions_page.lua),
  after the idea in Neo QuickSettings (neo_quicksetting.koplugin):
  - Quick settings: the widget's buttons, up to five. For each: its action,
    its icon (a grid of Aleph's icons, with a search) and its name (the
    action's own unless one is typed); move it earlier or later, remove it,
    add a button, reset to Wi-Fi, Light, Night, Rotate and Sync / Refresh.
  - Widget taps: every widget, with what a tap on it opens where no button
    of its own is under the finger: its usual page, nothing, or an action.
  - Actions: Aleph's own (the five above, Library, Series, Authors,
    Collections, History, Search, the Aleph menu) and every plain gesture
    action of KOReader and its installed plugins that works outside a book,
    read from KOReader's Dispatcher as Neo QuickSettings reads it, and run
    with the file browser listening (aleph_plugins.dispatch). An action
    whose plugin was removed shows "Missing" and does nothing.
- The Quick settings widget draws the chosen buttons; Wi-Fi, Night and Sync
  still light up while on. In the 2x2 size it shows the first four.

## 2026-11-10 — 1.1.5 (testing)

- **Crash opening Sort and filter** (crash.log: aleph_local.lua:776
  "invalid order function for sorting", in languages()). The language
  list was sorted with "a and b or c", which is not a valid order when
  counts differ; LuaJIT's sort stopped with an error. Now an explicit
  comparison: most books first, then by name.
- **The extra filters are opt-in:** Settings > Library folders > Extra
  filters > "Language, pages and release date", off by default. Turning it
  on asks first, with a warning: Aleph reads every book's details once,
  which takes time, memory and battery the first time, more so with a big
  library (the warning gives the book count); then a library scan starts.
  While it is off, no book's OPF is opened and Language, Pages and
  Released are not in Sort and filter. Turning it off clears those filters.

## 2026-11-10 — 1.1.4 (testing)

- **Library filters: Language, Pages and Released**, in the sort and
  filter sheet under Format, remembered like the others.
  - Language: the languages in the library by name (en, en-US and eng
    are all English), most books first.
  - Pages: Under 200, 200–399, 400–599, 600 or more. Calibre's page
    count where there is one, KOReader's otherwise.
  - Released: by decade (2020s, 2010s… Before 1900), from the book's
    publication date (dc:date in metadata.opf or the EPUB's OPF, not a
    modification date; Calibre's "no date" is left out), or a comic's
    ComicInfo Year.
  - Each list shows only what the library has, with counts. The rows are
    a little lower so the sheet still fits.
- The library index keeps each book's page count and release year
  (book.opf, read once per file). The first scan after updating reads
  every EPUB's OPF once, so it takes longer that one time.

## 2026-11-10 — 1.1.3 (testing)

- **Page count on the book's page**, between Language and the file
  (aleph_pages.lua). From Calibre first: a custom column whose name says
  pages (Count Pages' "#pages", "#page_count"...), read from metadata.opf
  next to the book, else from the OPF inside an EPUB (Calibre writes its
  columns there when it sends a book), else from Calibre's metadata.calibre
  in a folder above the book. Without one, KOReader's own count, captioned
  "Pages in KOReader" (it changes with font and margins). Looked up when a
  book's page opens and kept until the files change.

## 2026-11-10 — 1.1.2 (testing)

- **Languages by name.** Book details showed the language as the book's
  code ("en-US", as Calibre writes it, or "eng", "fre"). It now shows the
  language's name, "English", in KOReader's language where KOReader has it
  translated (aleph_language.lua, over KOReader's own ISO 639 list). The
  region is left out, so en-US, en-GB and en all read English; anything
  that is not a known code shows as it is.

## 2026-11-10 — 1.1.1 (testing)

- **New highlights came out yellow, now and then, whatever colour was
  picked** (long-press set to select, with the style and colour prompt).
  KOReader's saveHighlight(true) first stretches the selection to whole
  words and sentence ends, by replacing the selection with the stretched
  one, which has no style or colour; whenever the stretch changed something
  (a selection starting or ending inside a word), the highlight took the
  default colour. Aleph now does the stretch first, keeping the chosen
  style, colour and note, then saves it; and checks the saved highlight
  carries the choice. The log records each new highlight's choice and what
  was saved ("Aleph: new highlight").

## 2026-11-10 — 1.1.0

Everything since 1.0.1, tested as 1.0.2 to 1.0.7.

- **Reader menu shortcuts to other plugins.** With BT Manager - HID
  Passthrough installed, the reader menu has a small Bluetooth button with a
  switch that starts or stops its daemon (the plugin's own toggle, with its
  messages; the switch is checked again once it is done). With Syncery
  installed, Sync now and Progress (its progress browser) sit beside it.
  They sit in one row under Style, Contents, Bookmarks and Pages, only for
  the plugins installed; with neither, the menu is as before.
- **Book margins: text colour and weight.** Settings > Book margins > Look
  has two new choices: Text colour (Light gray, Gray as before, Black, and on
  a colour screen a colour of one's own from the colour wheel; one too light
  to read is refused) and Text weight (Regular or Bold). The preview and the
  book's top and bottom lines follow them; icons and the battery take the
  same colour. A custom colour shows as its gray on a black-and-white screen.
- **Top menu slider:** at full or lowest brightness (or warmth) the knob
  touched the + and - buttons. The rail is now a little shorter at both
  ends, so the knob keeps clear of them; touches near the ends still move it.
- **Comic books (CBZ) and their metadata.** KOReader reads no metadata from
  comic archives, so comics showed as their file names. The library now
  reads the ComicInfo.xml most comic tools put inside the archive: title
  (or "Series #Number" when an issue has none), series and number, writers,
  genres, summary and language. Each archive is read once and kept in the
  library's index until the file changes. CBZ, CBR, CB7 and CBT.
- **Series and titles of opened books.** Once a book had been opened, the
  library used only what KOReader stored when opening it, which for a
  comic has no title or series: comics marked Reading or Finished dropped
  out of the Series view and lost their titles. That stored data is now
  completed from the book's other sources (ComicInfo.xml, KOReader's book
  information) instead of replacing them.
- **Metadata set by hand in KOReader** (Book information > Set custom) is
  now used by the library for every book, as KOReader's own book
  information does, and a change to it is picked up on the next scan.
- The reader menu shows the library's title, so an open comic shows its
  ComicInfo title rather than its file name.
- **Book margins: the bottom line sat too high.** It is placed above
  KOReader's own status bar, and KOReader keeps that bar's height even when
  the bar shows nothing (every item and the progress bar turned off). An
  empty bar is now left out, so the line goes back to the foot of the page.
- **Book margins: distance from the edge.** The Top and Bottom tabs have a
  Distance from the top / from the bottom setting with − and + (steps of 2,
  from 6 nearer the edge to 40 further in).
- **Highlight menu, trimmer:** the five buttons are smaller and joined by
  Pin (Unpin when the page is pinned); the start and end arrows and the
  Word / Letter step share one line; the two hint lines are gone (holding
  an arrow still moves by a letter, and the posts can still be dragged).
- **More, from a highlight:** a Back button at the top returns to the
  highlight's menu.
- **Wikipedia's icon** is a serif W (in the text menu and the dictionary)
  instead of the globe.
- **Dictionary: Highlight did nothing visible.** KOReader's Highlight
  button in the dictionary only marks the word, to be highlighted when the
  pop-up closes, and shows it by changing its words to "Unhighlight". In
  Aleph's row of icons those words never show, so a tap seemed to do
  nothing, and the next tap took it back (the log shows three taps on it,
  each one turning it on or off). A tap now highlights the word and closes
  the pop-up, so the highlight is on the page at once.
- **A warning when ZenOS or Simple UI is on.** ZenOS (or Zen UI) replaces the same parts
  of KOReader as Aleph (the home screen built when a book closes, the
  reader's menus, the page browser, the dictionary, the status bars); with
  both on, closing a book builds two home screens and their covers at once,
  and a Kobo Clara Colour was reported freezing and crashing. Simple UI
  also puts its own home screen over the file browser (ZenOS's own check
  turns it off for that reason). At startup Aleph now says so
  (aleph_conflicts.lua), once per start of KOReader, one warning naming
  whichever is on, with "Don't show again" kept for each. Nothing else
  changes: Aleph runs as usual.
- The board's confirmation (aleph_confirm.lua) can run something for its
  cancel button (used for "Don't show again").
- **README: Other plugins.** Not compatible: ZenOS and Simple UI. Works
  alongside: Bookshelf (use one of them as the start-up screen), Project:
  Title and the Cover browser (the list view uses less memory), the
  Bookends plugin. Menu restyling plugins: turn off Aleph dialogs.
- README: the new features in their sections; Bluetooth (HID Passthrough)
  and Syncery among the optional integrations.

## 2026-11-10 — 1.0.1 fixes

- **Silverfish: the whole speech.** When the Silverfish widget's bubble has
  to cut its text short, a tap opens a sheet in Aleph's style with the
  companion drawn larger and everything it says, plus "Open Silverfish" for
  its own screen. When the text fits, a tap opens Silverfish as before.
- **Page colour and night mode:** a book with a page colour chosen in
  Reading settings > Background kept that colour in night mode, where
  KOReader inverts the whole screen; a black custom colour came out as a
  white page that flashed on every turn, for that book only. The page is now
  KOReader's own white in night mode (the colour comes back when night mode
  is switched off), and a colour too dark to read on is never used (the
  colour wheel says so).
- **Top menu check marks** no longer touch their text: KOReader sizes the
  mark's slot to its own check glyph, narrower than Aleph's round mark at
  Aleph's font sizes. The slot now holds the mark and a gap, and the text
  gives up the room. A submenu row's "▸" is also removed as a whole
  character (it was matched byte by byte and could be cut in half).

## 2026-11-09 — 1.0.0 first release

- Version 1.0.0, kept in one place (`aleph_prefs.lua` VERSION, and
  `_meta.lua` so KOReader's plugin list shows it); Settings, the menu and
  About read it from there. README rewritten at the top for the release.
- `_meta.lua` no longer has a `name` field: KOReader takes the plugin's name
  from main.lua and logged a deprecation warning for it.
- **Faster:**
  - The minute's clock and a battery change redraw only the status corner
    (`BoardUI.refreshStatus`), not the whole board; the page is rebuilt
    only on a new hour (greeting, buddy, date) or when it shows a clock
    tile.
  - Board books are kept between redraws for the same dashboard instead of
    copying every book of the library on each one; "last read" is worked
    out when shown. The year heatmap is kept until the day or the
    statistics change.
  - Library queries test the cheap conditions first and keep each book's
    lower-cased search text between queries (not in the index file).
  - Text fitting (`BoardUI.fitSize`) remembers its answers, so lists do not
    measure the same labels again on every refresh.
  - Page margins: their settings are kept until saved (`Bookends.current`)
    instead of copied twice per page turn, and the chapter marks are worked
    out once per book and drawn as plain rectangles.
  - The icon drawings moved to `aleph_icon_data.lua`, loaded only when an
    icon file has to be written; once the icons in use are cached, they are
    never loaded.
- Final check: every file compiles, no accidental globals, no missing or
  unreferenced modules, no unused locals, no leftover debug output; all 26
  stub tests pass (new: board data, status corner, text fitting, icons).
## 2026-11-09 — 0.1.66 crash at startup with Aleph dialogs on

- **The crash** (crash.log: blitbuffer.lua:601 "attempt to index local
  'color' (a nil value)", from aleph_theme.lua, when KOSyncthing+ showed a
  message right after KOReader started): the dialog-border hook compared a
  frame's colour with nil. KOReader's colours are cdata with their own
  comparison, which fails when the other side is nil, and on a colour screen
  the frame's colour is such a value. The border colour is now read as a gray
  level (`Theme.isBlackBorder`) and never compared with ==, and the hook is
  wrapped so it can never stop a window from opening.

## 2026-11-09 — 0.1.65 KOReader's own windows in Aleph's style

Everything Aleph already restyled stays as it was; this reaches the
KOReader windows it had not touched.

- **`aleph_theme.lua`**, a style layer over the parts KOReader builds its
  windows from, so info messages, questions, button dialogs, text input,
  number and date pickers, the text viewer, sort lists, notifications,
  check boxes and the title bars of full pages come out in Aleph's style:
  - KOReader's named UI fonts at Aleph's sizes (same Noto Sans; book text,
    the status bar's fonts and the keyboard untouched), including the fonts
    some widget classes fetched at startup;
  - Aleph's rounder corners for windows and buttons;
  - a light gray rule under title bars, a gray border around dialogs;
  - close, chevrons, check, plus, edit, info, question, warning, bookmark
    and move arrows drawn with Aleph's icons.
  Nothing is built twice and nothing is copied: only sizes, fonts and icon
  files change, before a window is built. Follows Settings > Opening >
  Aleph dialogs (off puts KOReader's values back) and the interface size.
- **Sheets cost less memory.** A sheet's dimmed background was a full copy
  of the screen at the screen's depth; it is now kept in gray, a quarter of
  the size on a colour screen (about 2 MB instead of about 8.5 MB on a
  Colorsoft), drawn back by KOReader's fast blitter.

## 2026-11-09 — 0.1.64 Top menu settings in Aleph

- **Settings > Top menu** replaces KOReader's Tools > QuickTopBar entry
  (removed): the Controls and Apps tabs on or off (moved from Opening),
  Apps, Outline around icons, the Controls and Apps tab icons (with a
  preview of the one in use), and the brightness and warmth slider styles
  as segmented controls. Same stored values as before ("quicktopbar").
- **Apps page** (`aleph_topmenu_page.lua`): every app with its icon, a
  toggle to show or hide it and a pencil to change its icon; an Order mode
  moves apps with arrows. Replaces KOReader's checklist, its sort list and
  the per-app icon submenu.
- **Icon picker** rebuilt as an Aleph page: header with search, a filter
  chip with Clear, rounded tiles with the one in use checked, Aleph's pager
  and swipes. Replaces aleph_topbar_icon_grid.lua (removed).
- A held app in the Apps tab opens an Aleph sheet (Change icon, Hide app)
  instead of KOReader's button dialog; Restart asks in Aleph's dialog.
- **Top menu over Settings:** Aleph's full pages took every swipe, so
  nothing could open KOReader's top menu while Settings (or another full
  page) was open. A swipe down from the top edge now opens it, as on the
  board.
- New icons: arrow-up, pencil, panel-top, square.

## 2026-11-09 — 0.1.63 picture pins found again after the rename

- **Picture pins showed "…" forever.** A picture pin keeps the path of its
  saved picture, and pins made before 0.1.60 pointed into
  cache/readingboard/pins, which the rename moved to cache/aleph/pins.
  `Pins.imageFile` now finds such a picture by its file name in the new
  folder and corrects the path in the book's settings.
- **No more retry loop:** a picture that cannot be loaded was decoded again
  on every redraw of the drawer (13 failed attempts in one log). It is now
  tried once; the drawer says the file is missing, and tapping the picture
  no longer tries to open it full screen.
- **Removing a pin** showed the removed pin's picture for the next one (the
  drawer kept pictures by place in the list); pictures are drawn again from
  the new list.

## 2026-11-09 — 0.1.62 code review: faster board, less memory

- **Library scan only reads what changed.** Opening the board scanned every
  book's KOReader sidecar each time. Each entry now remembers its sidecar's
  stamp; an unchanged book is taken from the index as it is, so a scan of an
  unchanged library is a file-date check per book. When nothing visible
  changed, the board is neither rebuilt nor redrawn and the index file is not
  written.
- **Statistics answers are kept** until KOReader's statistics database (or
  its write-ahead log) changes: the whole-history query behind the streak,
  the heatmap, hours, records and the finish forecast no longer runs on
  every board build.
- **Cover cache bounded by memory**, 12 MB as well as 48 covers, least
  recently drawn first (it was first-in first-out by count only).
- **The bottom reader menu** keeps only the few fields it shows of each book
  for the reading session, instead of the whole library index with every
  highlight and description.
- **Memory handed back** after the board, the page browser and the pin
  drawer close (a garbage collection once the screen underneath is drawn).
- **Clean-up:** 25 unused requires and dead locals removed (fewer modules
  loaded at startup); six copies of the "Aleph style for dialogs" check now
  share `aleph_prefs.lua`.
- Checked: every file compiles, no accidental globals, every Aleph module
  required exists, 19 stub tests pass (new: incremental scan, statistics
  memo, picture memory).

## 2026-11-09 — 0.1.61 picture pins no longer run KOReader out of memory

- **The crash** (crash.log ending in "Killed", after closing a picture pin):
  the pin drawer, the page browser and the reader sheet rebuild their
  widgets on every refresh, and each picture widget made its own scaled copy
  of the bitmap that was never freed. Zoomed in on a picture pin the copy was
  the whole picture at up to 4× (tens of megabytes) per step or swipe; the
  page browser left about three screen-size copies per page turned. Memory
  piled up until the next big allocation got KOReader killed.
- **`aleph_picture.lua`**: draws only the part of a bitmap that shows, at the
  size it fills (a zoomed picture now costs about its size on screen), and
  frees each screen's pictures before it is rebuilt and when it closes.
- **Picture pins** are decoded once and kept no bigger than the screen (the
  full-screen viewer: 1.5× the screen), instead of at the photo's full size.

## 2026-11-09 — 0.1.60 the folder and files renamed to Aleph

- **Folder and files:** `readingboard.koplugin` → `aleph.koplugin`, every
  `readingboard_*.lua` → `aleph_*.lua`, `readingboard_pets/` → `aleph_pets/`,
  `icons/tab-readingboard.svg` → `icons/tab-aleph.svg`. Inside: the plugin
  name, settings key, events, gesture actions (`aleph_open`, `aleph_pins`,
  `aleph_page_browser`, `aleph_this_book`), widget names, cache folder
  (`cache/aleph`) and library index (`settings/aleph_index.lua`).
- **Migration** (`aleph_migrate.lua`), run before anything reads a setting:
  copies the `readingboard` settings to `aleph`; renames
  `settings/readingboard_index.lua` and `cache/readingboard`; renames
  `readingboard_*` actions in the Gestures plugin's bindings (reader and file
  browser); moves a book's `readingboard_pins` to `aleph_pins` when it is
  opened. Nothing is deleted except the moved pins key.
- If `readingboard.koplugin` is still installed alongside, a one-time message
  asks to delete it.

## 2026-11-09 — 0.1.59 finding X-Ray, KOSyncthing+ and Reading insights

- **One way to find other plugins** (`aleph_plugins.lua`), the way
  Reading log does and more: the reader or file browser Aleph is on, then
  every open ReaderUI / FileManager, by the plugin's name and among their
  modules by the names KOReader gives them ("xray", "readerxray",
  "filemanagerxray"); then PluginLoader; then, if the plugin's code is
  loaded, its gesture actions through the Dispatcher with the reader /
  file browser listening. A miss is logged with what was searched.
- **X-Ray** (`aleph_xray.lua`): found that way; with only its code
  loaded, a stand-in runs its actions (xray_characters, xray_timeline,
  xray_historical_figures, xray_locations, xray_terms,
  xray_open_image_gallery, xray_full_menu), so the X-Ray row, its sheet and
  the author link show whenever X-Ray is installed and on.
- **KOSyncthing+** (`aleph_integrations.lua`), names from its source
  (kosyncthing_plus.koplugin: isRunning, runManualStart, onSyncthingQuickSync,
  _G.KOSyncthingPlusAPI, toggle_syncthing_server, syncthing_quick_sync):
  found the same way, then its public API, then its actions. The Quick
  controls button now **syncs**: while Syncthing runs it asks for a quick
  sync ("Syncing now…"); while it does not, it starts it (which syncs).
- Reading insights uses the same lookup.

Checked: every file parses; KOSyncthing+ found by module name, through its
API and through its actions (start and quick sync), X-Ray found by module
name and as a stand-in, Reading insights unchanged, all with stand-in
objects. Not tested on a device.

## 2026-11-09 — 0.1.58 the plugin is now called Aleph

- Every name shown to the reader says **Aleph** instead of Reading Board:
  the Tools entry, page and sheet titles, settings, the reader menu, gesture
  action titles ("Aleph: open", "Aleph: this book", "Aleph: page browser",
  "Aleph: pinned pages"), messages and the plugin manager (`_meta.lua`:
  fullname and description). The portrait lookup's user agent says Aleph.
- Kept on purpose: the folder `aleph.koplugin`, the plugin and module
  names, the settings key `aleph`, gesture action ids, cache folders
  and file names, so settings, layouts, pins, shortcuts and gestures carry
  over.
- Icon (`icons/tab-aleph.svg`): the filled tile on the right page is
  now a four-pointed star, the aleph, the point where everything is seen.
- README and NOTICE say so; older entries below keep the old name.

Checked: every file parses; no "Reading Board" is left in any Lua file.

## 2026-11-09 — 0.1.57 Reading Board button in the reader's top menu

- In a book, the top menu (with the Quick Top Bar on) has a Reading Board
  tab just before KOReader's main menu tab (`aleph_topbar.lua`). It is
  a button: a tap closes the menu and opens Reading Board's settings over
  the book (`QuickTopBar.openBoardSettings`); the board opened underneath
  closes with them, so Back returns to the page. Hooked in
  TouchMenu:switchMenuTab; other tabs are unchanged.
- New icon `icons/tab-aleph.svg`, the plugin's mark: an open book
  with a ribbon bookmark and one filled tile of the board on its right page,
  drawn on Lucide's 24-unit grid and 2-unit stroke like the other tab icons.

Checked: the file parses. Not tested on a device.

## 2026-11-09 — 0.1.56 X-Ray in the reader menu

- **X-Ray sheet** (`aleph_xray.lua`), when the X-Ray plugin
  (xray.koplugin) is installed and on: six tiles, two to a row, each with
  its icon, name and how many entries X-Ray has — Characters, Timeline,
  Historical Figures, Locations, Glossary, Images & Maps — then About the
  author and All X-Ray options (its full menu: fetch, update, settings).
  Without X-Ray data yet, a note and Fetch X-Ray data sit above the tiles.
  Each opens X-Ray's own view after the sheet closes; only X-Ray's methods
  are called, guarded.
- **Reader menu** (`aleph_reader_sheet.lua`): This book gains an
  X-Ray row under Book details (with "42 characters · 12 locations"), and
  the author's name at the top, with a chevron, opens X-Ray's author info.
  Without X-Ray neither appears.
- Icons users, map-pin, landmark and image added (Lucide).

Checked: every file parses; the X-Ray row, its summary, the sheet, a tile
and the author link tested with stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.55 book margins: stats at the top and bottom of pages

- **Book margins** (`aleph_bookends.lua`): a header and a footer
  painted after ReaderView in the page's margins, each with left, middle
  and right slots of up to three items joined by " · ": progress, page,
  page of pages, pages / time left in the chapter, time left in the book,
  chapter, title, author, clock, date, battery (the board's drawn battery),
  Wi-Fi, front light, time read this sitting. Optional line under the top:
  a hairline with the read part inked, or with chapter ticks. Defaults copy
  the Bookends layout in the photos (progress · clock · battery over a
  progress line; time left in chapter · this sitting · time left in book).
  Page view only (as ZenOS's header); never in the forked thumbnail
  renderer; KOReader's own status bar can be hidden (applyFooterMode off).
  Nothing is painted while the Bookends plugin is on.
- A minute tick (aligned to the clock's minute) repaints the two bands whole,
  page included, and only while the reader is uncovered: no old clock is left
  beside a new one (the ghost clock seen with Bookends).
- **Settings** (`aleph_bookends_page.lua`): a page with a live preview
  of a book page and tabs Top / Bottom / Look; a slot opens a sheet of chips,
  tapped in the order to show them (up to three). Opened from Settings >
  Book margins and from a book's Tools > Book margins (pinned under Reading
  Board); in a book the page follows each change.
- The pin badge sits above the bottom line when it shows.
- Designs from Bookends 5.31 and ZenOS; see THIRD_PARTY_NOTICES.md and
  ZENOS_NOTICE.md.

Checked: every file parses; every item's value, time formats, slots and
their limits, line ticks, staying off while Bookends is on, the repaint
regions and the settings page (tabs, picker, reset) tested with stand-in
objects. Not tested on a device.

## 2026-11-09 — 0.1.54 Controls tab: room under the status line

- Quick Top Bar's Controls tab (`aleph_topbar_panel.lua`): the quick
  actions, the brightness/warmth switch and the slider sit 16 lower, so
  there is more space between them and the Wi-Fi, battery and clock line.
  The Apps tab is unchanged.

Checked: the file parses. Not tested on a device.

## 2026-11-09 — 0.1.53 goal widget opens the finished books

- A tap on the **goal** widget (Goal pace, "2026 goal") opens the library
  with the books finished this year — the ones that count toward the goal —
  through the same "shelf" action as the Finished this year shelf
  (`aleph_board_host.lua`), instead of Reading insights.

Checked: the file parses. Not tested on a device.

## 2026-11-09 — 0.1.52 reader menu: each tab its own height

- The reader menu kept the height of the tallest tab it had shown, so after
  Also reading the This book tab had an empty band at the bottom. Each tab
  now sizes the sheet (`aleph_reader_sheet.lua`); MenuPage repaints
  the whole screen, backdrop included, when the sheet changes height.

Checked: the file parses. Not tested on a device.

## 2026-11-09 — 0.1.51 Statistics widgets: finding Reading insights

- Every Statistics widget said to install Reading insights: the plugin was
  only looked for on the board's own file browser (and PluginLoader). Now
  (`aleph_integrations.lua`), the way Reading log does it: on the
  board's file browser, then `FileManager.instance` and `ReaderUI.instance`,
  then PluginLoader. If found under other method names, its gesture action
  runs through KOReader's Dispatcher with the file browser / reader set to
  listen for the call (Reading log's readerpanel trick: the board is the top
  window). Without Reading insights, KOReader's own Reading statistics opens:
  its calendar (Streak, Year in reading, Reading calendar, When you read) or
  Reading progress (This week, Goal pace, Today, Reading records). Only with
  neither plugin does the tap say so. A line in crash.log says whether Reading
  insights was found.

Checked: every file parses; found on FileManager.instance, the statistics
fallback and the message tested with stand-in objects. Not tested on a
device.

## 2026-11-09 — 0.1.50 reader menu at the bottom

- **Reader menu** (`aleph_reader_sheet.lua`), after BookOrbit's "This
  book" sheet: replaces KOReader's bottom menu (ReaderConfig:onShowConfigMenu,
  so a tap at the bottom of the page and the bottom swipe while the page
  browser's swipe is off). A sheet over the dimmed page: the cover, title,
  author and a progress chip; a card with the book (18%, page 214 of 542) and
  the chapter (title, pages left); tabs **This book** and **Also reading**.
  This book: tiles for Style (KOReader's own bottom menu: fonts, margins,
  contrast…), Contents, Bookmarks and Pages (the page browser); Bookmark this
  page (switch); Book details (the Reading Board page, with highlight and
  bookmark counts); Reading Board Home. Also reading: up to four other books
  in progress from the library index, newest first, with cover, author,
  progress and a bar — tap to switch to it (ReaderUI:switchDocument) — and
  All books (the library). Swipe sideways to change tab, down to close. The
  sheet keeps the taller tab's height.
- The index is read again only when its file changed. `Local.cachedCover`
  finds a cover already on disk without opening the book.
- Settings > Opening > Dialogs > **Reader menu at the bottom** (on by
  default) brings KOReader's own menu back. The page browser's Aa tab opens
  KOReader's menu directly.

Checked: every file parses; data (progress, chapter, counts, other books),
both tabs and the bookmark switch tested with stand-in objects. Not tested
on a device.

## 2026-11-09 — 0.1.49 page browser opens without flashing

- Each preview that arrived redrew the whole screen (a "partial" full-screen
  refresh), three in a row as the browser opened, which flashed the e-ink
  screen. Now (`aleph_page_browser.lua`) a preview is drawn in its
  own rectangle only, with KOReader's quiet "ui" refresh, and previews
  arriving within 0.15 s share one repaint. The first preview is asked for
  at once (no 0.3 s wait) so the middle page shows sooner; later ones still
  wait for moving to stop.

Checked: every file parses; the repaint regions tested with stand-in
objects. Not tested on a device.

## 2026-11-09 — 0.1.48 more Statistics widgets open Reading insights

- `aleph_board_host.lua` boardItemAction: **Reading records** opens
  Records, **When you read** Reading habits, **Reading calendar** Reading
  calendar, **Goal pace** and **Today** the Reading insights popup (Goal pace
  used to open the In progress list). Same `Integrations.openInsights` path
  as 0.1.45; without the plugin the tap says to install or enable it.

Checked: every file parses. Not tested on a device.

## 2026-11-09 — 0.1.47 page browser: memory, ⋮, swipe up

- **Crash** (supplied crash.log, ends in "Killed": the kernel ended KOReader
  for memory). The page browser kept a full-size color copy of every page
  preview it had shown and asked for two more on each step; after scrolling
  through the book, and with renders still running after it closed (the log
  shows pages 1530–1534 and 875–877 being drawn behind KOReader's menu),
  memory ran out. Now (`aleph_page_browser.lua`) only the middle page
  and its two neighbours are kept, others are freed at once; previews are
  asked for one at a time, middle page first, 0.3 s after the browser stops
  moving; pending renders are cancelled and everything freed on close.
- **⋮** opened KOReader's main menu straight away. It now opens a "More"
  sheet: Go to page…, This book (its Reading Board page), Reading Board, and
  KOReader menu.
- **Swipe up** opened KOReader's style menu: the touch zone lost to
  KOReader's own. As ZenOS does, `ReaderConfig.onSwipeShowConfigMenu` is now
  hooked (`PageBrowser.install`, from the reader steps in `main.lua`): a
  swipe up opens the page browser while the setting is on; other swipes and
  the setting off keep KOReader's behaviour.

Checked: every file parses; previews kept, freed and requested one at a time
across 30 quick steps tested with stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.46 pin badge anywhere on the page

- **Pin badge position** (`aleph_pins.lua`, `Pins.openPlacer`): a
  panel with a small page and its eight places (corners and edge middles),
  arrows that move the badge 8 at a time from there, the side the drawer
  opens on, Reset and Done. Saved as `pins_badge = { anchor, dx, dy }`
  (default: the bottom corner on the drawer's side, as before). Over a book
  the page stays in view and the badge moves as you choose; the panel keeps
  to the half away from it. The badge's tap and hold zones follow it.
- Reached from Tools > **Pin badge position** in a book (pinned right under
  Reading Board) and from Settings > Opening > Dialogs > **Pinned pages**,
  which replaces the "panel on the left" switch (now in the same panel).

Checked: every file parses; placement at every anchor, nudging, keeping on
screen, saving and labels tested with stand-in objects. Not tested on a
device.

## 2026-11-09 — 0.1.45 Statistics widgets open Reading insights

- A tap on **Streak** opens Reading insights' Reading calendar, on **Year in
  reading** its Reading habits, on **This week** its Reading insights popup
  (`aleph_board_host.lua` boardItemAction, `aleph_browser.lua`
  "insights" action, `Integrations.openInsights` in
  `aleph_integrations.lua`). The plugin is found on the file
  browser / reader (`ui.readinginsights`, else PluginLoader) and its own
  methods are called, the same ones its Tools menu uses; its popups open over
  the board. Without the plugin the tap says to install or enable it.
  Records, Reading shelf and Achievements are mapped too, ready for widgets.

Checked: every file parses. Not tested on a device.

## 2026-11-09 — 0.1.44 bookmarks page: its own options

- ≡ on the bookmarks page (`aleph_bookmarks.lua`) no longer swaps to
  KOReader's list (which looked like the page had reverted). It opens a
  sheet in the board's style: **Find** (Search bookmarks — passages, notes and
  chapters — and Clear search), **Go to** (Current page: page order, at the
  item nearest the reading position; Latest bookmark: its page and its
  sheet), **More** (Export annotations through KOReader's exporter; Select,
  edited text and more in KOReader's own list, the only way there now).
- A search in force shows as a chip under the colors; tap it to clear.

Checked: every file parses; search filtering and clearing tested with
stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.43 page browser

- **Page browser** (`aleph_page_browser.lua`), after ZenOS's (see
  ZENOS_NOTICE.md), in Reading Board's parts, font and sizes: ⋮ (KOReader's
  menu), a tab bar (Pages, Reading settings, Bookmarks, Highlights, Contents,
  Pinned pages; the active tab inked), × ; a carousel of KOReader page
  thumbnails (focused page two thirds of the width with its number on a
  dark pill, neighbours cropped at the sides); the chapter and "Page X of Y ·
  Z%", the page grid (KOReader's own page browser) and search; a slider
  between ‹ ›. Swipe or tap a side page to move, tap the middle page to read
  from it, tap the slider to jump, hold ‹ › for the previous / next chapter,
  swipe down or Back to close. Tabs close the browser and open Reading
  Board's bookmarks page (on Bookmarks or Highlights), its table of contents,
  the pins list, or KOReader's reading settings.
- Opened by a swipe up from the bottom seventh of a book (ZenOS's zone,
  overriding KOReader's bottom swipes; Settings > Opening > Dialogs > Page
  browser on swipe up, on by default) or the "Reading Board: page browser"
  action. Zone registered on ReaderReady.
- `Bookmarks.open` takes an initial type; `MenuPage` keeps `last_tap`.

Checked: every file parses; progress text, slider positions, stepping,
chapter skips, thumbnails arriving and opening a page tested with stand-in
objects. Not tested on a device.

## 2026-11-09 — 0.1.42 bookmarks page, sort, header fix

- **Bookmarks page** (`aleph_bookmarks.lua`, installed from
  `aleph_menu_skin.lua`), after Annotations Viewer's list: each item
  whole — chapter · day and the page, the passage in its highlight color (a
  tint for Lighten/Invert, a colored rule for Underline/Strikeout), the note
  under it; over six lines it ends in "…". Pages are packed by measured
  height. Filters (type with counts, styles, colors, centred rows) are the
  page's own. Tap an item: a sheet with the whole passage, paged when long,
  the note, **Edit** (KOReader's details) and **Go to in book**; hold an item
  to go straight there. ≡ opens KOReader's own list (select, export, search,
  its filters); while one of its filters, a search or a selection is on,
  KOReader reopens its own list as before.
- **Sort**: the header's sort button cycles Page order, Newest first, Oldest
  first (remembered as `bookmarks_sort`). In page order the list opens at the
  item nearest the reading position.
- **KOReader's list**: its header keeps the subtitle line even when empty, so
  a style or color filter (which adds "Highlight style: …") no longer makes
  the header taller than the list was laid out for (the gray rule over the
  first item); more space under the color row.
- `MenuPage` takes `on_hold`.

Checked: every file parses; entries, filters, counts, sorting, paging and
opening near the reading position tested with stand-in objects. Not tested
on a device.

## 2026-11-09 — 0.1.41 pin drawer: zoom and a large size

- **Zoom in the drawer** (`aleph_pins.lua`): − level + under the
  picture (1×, 1.5×, 2×, 3×, 4×); spread and pinch on the picture step the
  zoom too, a swipe on a zoomed picture moves around it (never past an
  edge), and tapping the level returns to the whole page. Drawn with
  KOReader's ImageWidget (scale factor and centre ratios) from one bitmap
  rendered at the screen's size, so zoom stays sharp. Changing pin resets it.
- **Large drawer**: the resize icon in the header switches between the small
  drawer (240) and a large one (440, at most 80% of the screen width, the
  picture up to 62% of its height); remembered as `pins_large`. The expand
  icon and a tap on the picture still open the full screen viewer.
- `Panel` takes `on_gesture` (swipe, pinch, spread). Icons zoom-in,
  zoom-out, maximize-2 and minimize-2 added (Lucide).

Checked: every file parses; zoom steps and keeping the view inside the
picture tested with stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.40 bookmarks list: pager, filter rows, options sheet

- **Pager** (`aleph_menu_skin.lua`, `MenuSkin.pageLabel`): the table
  of contents' and bookmarks list's "Page 4 of 4" is painted as "4 / 4" in
  the board's font (14, bold). KOReader's button keeps its size, text and tap
  (type a page number); only its painting changed. Replaces 0.1.39's
  setText, which did not take.
- **Quick filter**: the style samples (larger, 64 x 40) on one row and the
  nine colors (40) on the row below, each row centred.
- **Options sheet** (`aleph_dialog_sheet.lua`): the ≡ button's
  KOReader dialog (bookmarks: type filters, edited / style / color filters,
  export, current page, latest bookmark, select, search; the table of
  contents' own options too) opens as a Reading Board sheet: title and close,
  section labels with a rule under them after Annotations Viewer's Filter &
  sort, rows of two buttons as outlined tiles and single buttons as card
  rows, an icon on every button, KOReader's font-symbols dropped. The dialog
  is still built (its buttons close it by name) but never shown; taps run
  its callbacks. Falls back to the dialog if the sheet fails.

Checked: every file parses; label cleaning, icons, grouping at separators
and the capture (dialog replaced, empty dialog shown as before) tested with
stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.39 posts under menus, table of contents panel, one-row dictionary buttons

- **Highlight posts** (`aleph_panel.lua`): the posts are painted
  before the panel, so where a post runs under the highlight menu or the
  More list the menu covers it. Touches on the menu were already the menu's.
- **Table of contents** (`aleph_toc.lua`, installed from
  `aleph_menu_skin.lua`): ReaderToc:onShowToc opens a Reading Board
  panel laid out like the Genre picker: a bordered panel with margins over the
  dimmed page, Back / title / ≡, the chapters in outlined cards with
  hairlines (two columns when every title fits on one line), the page as a
  plain number on the right, "‹ 1 / 7 ›" below. Opens on the current
  chapter's page (bold); nested entries indented; swipes and page keys turn
  pages. Jumps as KOReader does (location stack, GotoXPointer / GotoPage).
  ≡ opens KOReader's own table of contents (settings, expand, hold), which
  also falls back if the panel fails; it now has no dotted leaders, and its
  pager and the bookmarks list's read "1 / 7".
- **Dictionary** (`aleph_dictionary.lua`, `aleph_cell.lua`):
  buttons with words (Add to vocabulary builder, plugin buttons) each on a
  full-width row with the words centred; every icon button (dictionaries back
  and forward, Wikipedia, Highlight, Search, Close) in one row of bare icons
  (split into two rows only past seven); hairlines between rows. The pop-up
  is shorter by the row it no longer needs. `Cell` gained `center`.

Checked: every file parses; the table of contents' paging, columns, current
page and jumps tested with stand-in objects. Not tested on a device.

## 2026-11-09 — 0.1.38 this-book action, gesture shortcut, Tools pin, highlight drawer and text pages

Five features compared with BookOrbit's plugin and brought over:

- **"Reading Board: this book"** (`main.lua`): a reader action that opens the
  open book's page through `aleph_topbar_book.showDetails`, the same
  path as the Quick Top Bar's cover (Bookshelf's page or KOReader's Book
  information for a book outside the library).
- **Gesture shortcut** (`aleph_shortcut.lua`, from
  `bookorbit_shortcut.lua`): Settings > Opening > Shortcut binds one of four
  gestures to "Reading Board: open" through the running Gestures plugin, names
  what a gesture did before and asks before replacing it. Gesture drawings
  added to `MenuUI.gesture` (cache: `cache/aleph/icons`). On a short
  screen the Opening page shows the shortcut as a row.
- **Tools pin** (`aleph_menu_pin.lua`, from `bookorbit_menu_pin.lua`):
  the entry goes right below calibre in Tools, reader and file browser, by
  changing KOReader's cached menu-order tables in place. BookOrbit's menu-bar
  tab is left out (the Quick Top Bar covers it) and, unlike BookOrbit, no menu
  order file is written or migrated.
- **Highlight of the day drawer** (`aleph_highlight_sheet.lua`, from
  `bookorbit_highlight_sheet.lua`): the Home tile opens a sheet with the whole
  passage, paged, plus its chapter, date and note and a Book details button.
- **Text pages** (`aleph_text_pages.lua`, from
  `bookorbit_text_pages.lua`): About this book (from the description, opened
  by tapping it or its new "Read all"), Highlights (replaces KOReader's text
  viewer, which stays as the fallback) and Genres & tags (from "+N" on the
  book page; its chips list a genre's books, as the page's own chips do).
  The sheet parts they use are in `aleph_sheet_ui.lua`, taken from
  `bookorbit_dialog_ui.lua`.
- The index now keeps each highlight's date, and its chapter under the name
  the Home tile reads (`chapterTitle`), so the tile's chapter line shows; the
  next library scan fills them in for existing books.

Checked: every file parses; menu pin, shortcut binding/describe/apply, page
packing, highlight view and page windows tested with stand-in objects. Not
tested on a device.

## 2026-11-09 — 0.1.37 Quick Top Bar built in

Quick Top Bar 0.1.3 (the user's own plugin) is part of Reading Board:
`aleph_topbar.lua` and `aleph_topbar_*.lua` (the plugin's files,
renamed, with `require` names updated), and the line icons in `icons/`. Reading
Board starts it from `Board:init`, in the file browser and in a book, and
Settings > Opening > Quick top bar turns it on or off (on by default; the tabs
come and go the next time the top menu opens). The saved choices of the
standalone plugin (`quicktopbar` in settings, `quicktopbar-icons/`) are read as
they are. If the standalone quicktopbar plugin is enabled it keeps the top
menu and the setting says so; remove or disable one of the two to avoid
duplicate tabs. Added `QuickTopBar.start/stop/sync/standalone/wanted`; nothing
else in the plugin changed. Checked with stand-in objects (app discovery by
instance, path and name, start/stop/sync); not on a device.

## 2026-11-09 — 0.1.36 highlight posts and pins after ZenOS

Compared with ZenOS's highlight handles and pinned pages and rebuilt both the
same way, in Reading Board's look (see ZENOS_NOTICE.md):

- Posts (`aleph_handles.lua`, `aleph_viewport.lua`): a post is
  drawn by the menu panel and the panel offers it every gesture first
  (`Panel:handleEvent`); there is no window of its own over the page. A drag
  works on a draft copy (the highlight is redrawn live from it) and is written
  to the annotation once, on release, with the same AnnotationsModified event
  KOReader's own editing sends. The menu is hidden while a post is dragged and
  shown again, placed for the new highlight, afterwards. Dragging to a corner
  scrolls or turns the page; scroll mode and PDF/CBZ are handled; text-edited
  highlights show no posts. A short pause on page taps after a drag or menu
  stops the finger that lifted from also turning the page.
- Pins (`aleph_pins.lua`): the edge tab and its window are replaced by a
  badge (pin and count) painted by ReaderView above the status bar and reached
  through touch zones, as ZenOS does for its footer count: a tap opens the
  drawer, a hold the list. KOReader's own Pin page and Go to pinned page use
  these pins. The drawer, list and image viewer keep their look.
- Tested with stand-in objects only (drag, release, crossing ends, taps passing
  through); not on a device.

## 2026-11-08 — 0.1.35 highlight posts: no freeze, menu steps aside

Cause of the freeze, read from the supplied log (no Lua error; touches were
still detected but nothing repainted or reacted): the drag posts were a
full-screen window shown on top of the highlight menu. KOReader sends a touch
only to the topmost window, and the posts used only hold and pan, so every tap
and swipe was swallowed and the reader looked frozen. The posts are no longer a
window: the menu panel draws them and passes its touches to them
(`Panel.extra`), so taps and swipes reach the menu again.

Dragging a highlight's post (`Handles` in `aleph_highlight.lua`) now
hides the highlight menu (`Panel:setHidden`) so the whole text is in view; the
menu returns, placed again beside the highlight, when the finger lifts.
Finger positions are no longer handled one by one: the latest is kept and one
update runs every 0.05 s, and the word lookup only moves the end positions.
The text, page and chapter are worked out once on release. The screen boxes of
the highlight are cached per pair of ends. Errors in a drag step are caught.
Not tested on a device.

## 2026-11-08 — 0.1.32 bottom-corner pin panel

Anchor the expanded pin panel to the bottom-right screen edges instead of
centering it vertically. The existing left-side preference mirrors it to
the bottom-left. Panel size and controls are retained. The collapsed badge
still sits above the status bar. Includes the 0.1.30 redraw correction and
0.1.31 thumbnail callback crash fix.

## 2026-11-08 — 0.1.31 pin thumbnail crash

The supplied crash log identifies aleph_pins.lua:158: attempt to call
method 'copy' (a nil value). ReaderThumbnail passes a TileCacheItem to its
callback, with the image in tile.bb. The plugin incorrectly treated the
item itself as a bitmap. Copy tile.bb instead, preserving ownership of the
cached original and handling nil tiles on generation failure.

The corrected mock uses KOReader's TileCacheItem callback format. It
reproduces the logged crash on 0.1.30 and tests delayed delivery after X,
immediate cache hits, failed generation, and repeated open/close cycles.
The 0.1.30 redraw correction is retained, but was not a fix for this crash.
All Lua files are syntax checked; physical-device behavior remains untested.

## 2026-11-08 — 0.1.30 pin close redraw

Based on the local 0.1.29 pin-badge ZIP. Repaint the underlying reader as well
as the transparent dock when its panel changes size or closes. Previously
only the dock was repainted, leaving the old panel visible with inactive
controls. The refresh region covers both the old panel and the new badge.
Dock teardown now releases its view before its thumbnail cache and is safe
to call twice.

All 61 Lua files compile with LuaJIT. Mocked regression tests exercise the
real open/close actions, the X tap, the old-panel refresh region, page tap
passthrough after closing, late thumbnail delivery, ten repeated open/close
cycles, and teardown. The close repaint assertion fails on 0.1.29 and passes
on this version. Physical-device behavior and the reported full freeze have
not been reproduced; a crash log is needed if unresponsiveness persists.

## 2026-11-08 — 0.1.29 pin badge

Based on the supplied local 0.1.28 syntax-fix package. The pin dock is now
shown on the next UI tick, after ReaderUI has been shown, so the reader cannot
cover the badge during startup. Removed the separate plain-text "Pins N"
footer contribution. The rounded badge uses a filled diagonal pushpin, the
page background colour, and the selected left/right side. Its existing
position above the status bar is retained; the reading percentage remains
KOReader's own footer content.

Pending startup display is cancelled on detach; late thumbnail callbacks
cannot revive a closed dock. LuaJIT syntax checks pass for all 61 Lua files,
with mocked lifecycle/stacking and badge tests. Physical-device rendering
has not been verified.

## 2026-11-08 — 0.1.12 KOSyncthing+ button

When the KOSyncthing+ plugin is installed and enabled, the Refresh button of the quick-controls widget is labelled Sync and runs KOSyncthing+ > Start Syncthing (`Integrations.startSyncthing`, which calls the plugin's own `onToggleSyncthingServer` only when Syncthing is not running; it never stops it). The button is drawn lit while Syncthing runs. Without the plugin the button still rescans the library; the Settings row "Look for new, moved and removed books" always does.

## 2026-11-08 — 0.1.11 charging indicator

The original BookOrbit plugin never showed charging. The status cluster (`BoardUI.statusCluster`) now draws a filled bolt in front of the battery while `powerd:isCharging()` is true. The board redraws its header on KOReader's Charging, NotCharging and Charged events (`Browser:chargingChanged`), and the once-a-minute clock redraw covers a missed event.

## 2026-11-08 — 0.1.10 light-popup fix

Brightness is now converted between KOReader's raw device levels (`powerd.fl_max`, about 24 on a Kindle) and the 0-100 scale used by the bars (`BoardData.light`, `BoardData.adjustLight`), so the bar fills at maximum and each tap moves at least one level. The light popup repaints its panel with a "ui" refresh instead of "partial" plus a second colour refresh, which removes the flashing. The dashboard Light tile uses the same helpers. The popup also has a Frontlight on/off switch (a `MenuUI.row` with the menu's toggle in a card, `BoardData.toggleLight`); raising brightness while the light is off turns it on first.

## 2026-11-08 — 0.1.9 light-popup patch

Based on the supplied 0.1.8 about/genres/icons package. Added
`aleph_light_sheet.lua`, reusing the existing Light tile and MenuPage modal
for the quick-controls sun button. Brightness/warmth changes are local and clamped
to 0–100. The popup redraws itself after a change and refreshes the dashboard when
closed. The browser closes its popup when it is closed. Other runtime files from
the supplied package are unchanged.

This is a modified version of BookOrbit and is not an official BookOrbit release.

Based on the user's saved `koreader-plugin/bookorbit.koplugin` source, whose main module reports plugin version 2.1.0, and the accompanying BookOrbit 3.6.0 distribution's license notices.

- Replaced the lifecycle/controller with `main.lua`, `aleph_browser.lua` and `aleph_local.lua`.
- Reused and namespaced the native board drawing, geometry, editing, themes, icons, companion sprites, chapter maps and read-only statistics helpers.
- Omitted the API, authentication, provisioning, server catalog, download/upload, sync/conflict handling and update modules.
- Replaced remote navigation with local indexing, book details, author/series grouping, search, sorting and filters.
- Replaced the sync action with local refresh. Removed server-only widget choices and starter tiles. Read statistics exclusively from KOReader's local database.
- Added cancel-safe indexing, local cover extraction and caching, separate settings, tests and packaging scripts.

The original downloaded source folders are reference material and are not part of the installable plugin. The distributed Lua files are the exact runtime source; no compiled application or hidden server component is required.
- Added an optional Silverfish widget (`aleph_silverfish.lua`, `aleph_integrations.lua`) that reads the separately installed Silverfish plugin.
- Added genre filtering and a Genres list using book tags (EPUB subjects or Calibre metadata.opf).
- Faster first load: time-sliced library scan, cover thumbnails (cache/aleph/thumbs), next-page cover prefetch and progressive cover redraw.
- Swipe down from the top edge opens KOReader's top menu while the board is open.
- Rebuilt the book page after the BookOrbit detail layout without any server state (`aleph_detail.lua`); holding a cover opens it; Book information shows a progress notice and reports failures; the back button returns to where the page was opened.
- Rebuilt the library page after BookOrbit's list page (`aleph_library_view.lua`, `aleph_list_data.lua`; adapted from BookOrbit's list view and list data, modified 2026-11-07): header with Wi-Fi, battery and clock, Search and menu; toolbar with Sort, Filter and Collection buttons and the List / Grid switch; A–Z thumb index; pager with Jump; top sheets for sort and filter. The Collection button (BookOrbit's Library button) chooses the whole library or one of KOReader's collections.
- `aleph_local.lua`: query now takes `order`, `collection` and `format`, sorts by series then volume, and reports collections and formats.
- `main.lua`: "Open at file browser startup" no longer waits for a FileManagerReady event (KOReader does not send one); the plugin opens the board itself shortly after it loads inside the file browser, which also covers returning from a book.
- `aleph_list_data.lua`: a finished book's date is converted before it is parsed (fixes a crash when opening the library).
- Series page: opening a series now shows BookOrbit's series page instead of the plain library grid (`aleph_library_view.lua`: `seriesLayout`, `seriesBody`, `stackFit`, adapted from BookOrbit's list pages and list view, modified 2026-11-07; `aleph_list_data.lua`: `distinctTitles`; `aleph_browser.lua`: `buildSeriesPage`). It shows the stacked covers, "x of N read" with one ruler segment per book, Up next with Continue, and the numbered Reading order list or grid.
- Menu and settings restyled after BookOrbit: the menu button opens a BookOrbit-style sheet (`aleph_menu_sheet.lua`, `aleph_menu_page.lua`, `aleph_menu_ui.lua`, adapted from BookOrbit's menu sheet, menu page and menu UI kit, modified 2026-11-07) with Customize/History/Files tiles, a Go to card with counts and Settings and About rows. Settings is now a BookOrbit-style page (`aleph_settings_page.lua`, adapted from BookOrbit's settings page): groups for Profile (your name, yearly goal), Opening, Home (layout, tile style, colour, interface size, reset), Library folders and About. `aleph_browser.lua`: `showMenu`, `menuRun`, `loadHistory`, `showSettings` now use them.
- Authors and Series lists: opening Authors or Series from the menu or Home now shows BookOrbit's index pages instead of a plain pop-up list (`aleph_library_view.lua`: `authorRow`, `seriesRow`, `authorCell`, `seriesCell`, `groupsGeometry`, `groupsBody`, `fan`, `seriesStrip`, `seriesBar`; `aleph_list_data.lua`: series and author rules; `aleph_local.lua`: `groupEntries`; `aleph_browser.lua`: `loadIndex`, `buildIndexPage`, `indexRun`; adapted from BookOrbit's list view, list pages and list data, modified 2026-11-07). Rows show stacked covers, a status or series progress bar on the right, the A–Z thumb index with letter marks, Sort (Name A–Z, Name Z–A, Most books) and Show (Everyone / Reading now / Read, All series / In progress / Finished) controls, the List / Grid switch and the Jump pager. Back from an author's or series' books returns to the list.
- Book page: the stars and the status are tappable. A star sets the rating (the same star again clears it) and the status opens Unread / Reading / Finished / On hold; both are written to KOReader's own sidecar through `Local:setRating` and `Local:setStatus`. Unread is stored as KOReader's own "new" status.
- `main.lua`: opening at startup and after closing a book now waits until the file browser is the topmost screen (checked every quarter second for up to 15 seconds) instead of opening after a fixed delay, and also starts when a book is closed. The Opening setting is written to disk as soon as it is changed.
- Book page: the status and the … menu are Reading Board sheets (`ListView.optionsSheet` / `ListView.withSheet` in `aleph_library_view.lua`) instead of KOReader's plain menus; added Add to collection (switches per collection, New collection…) through KOReader's own collections (`Local:setInCollection`, `Local:createCollection`). Not in the original BookOrbit plugin, whose collections live on its server. Collections and History link tiles are back in the widget catalog and the default Library pages, with counts and names.
- `main.lua`: opening at startup and after closing a book now follows ZenOS: a class-level hook on KOReader's `FileManager:showFiles` shows the board right after the file browser is built, plus one opening from the plugin's own start for the first browser of a session. Each file browser opens the board once. If opening fails, a message with the reason is shown.
- Select several books: in the library list, holding a book starts a selection, tapping others adds or removes them (checkboxes on covers and rows, "N selected" header, ✕ ends it, Back closes the menu then ends the selection). The "…" in the header opens a Reading Board sheet (same style as the book page's) with Reading status (Unread / Reading / Finished / On hold for all selected), Add to collection (a switch per collection, showing "2 of 3" when only some are in it, plus New collection…) and Select all. `aleph_browser.lua`: `selectHold`, `selectRun`, `selectSheetModel`; `aleph_library_view.lua`: books pass `select`/`selected` to rows and covers, the header menu uses the "…" icon; `aleph_local.lua`: `collectionCounts`, `setManyInCollection`.
- Menu sheet: the title is now "Dashboard" (it showed the user's name); the name still greets on Home.
- Home and library headers: the Wi-Fi icon is larger with a heavier stroke, the battery outline is a solid line of at least 2 px with square fill edges and a darker percentage (`aleph_board_ui.lua`, `statusCluster`). Silverfish widget: the bubble text is centred vertically (`aleph_silverfish.lua` measured the text with a fixed height before, which kept it at the top).
- About page: the pill reads "Based on BookOrbit's plugin" (still links to the BookOrbit project) because Reading Board does not use BookOrbit's server; the Legal notices keep the required "Powered by BookOrbit" notice unchanged. Library filter: the Genre, Collection and Format pick sheets are paged (two columns per page, a pager under the list) so long lists fit the screen (`ListView.pickSheet`, `Browser:libraryRun`). Status icons: the Wi-Fi icon is a little smaller (15) so its top and bottom line up with the battery.
- Dialogs in the board's style: `aleph_panel.lua` (a pop-up host that draws only its panel, over a book too), `aleph_opening.lua` (the "Opening file" message becomes a card with cover, title and author, through a hook on `ReaderUI:showReaderCoroutine`), `aleph_input.lua` (a subclass of KOReader's InputDialog with a rounded panel, field and pill buttons; used for the search prompt and the board's other prompts), `aleph_highlight.lua` and `aleph_color_wheel.lua` (one sheet for a highlight's style and color with icon tiles, renamable colors and a color wheel; the highlight dialog's Style and Color buttons are merged). A Dialogs switch in Settings turns it off.
- Select several books also works on a series page: hold a book to start, tap others to add or remove them, the same "…" menu sets the reading status of all, adds them to a collection or selects the whole series. The Continue button rests while selecting (`aleph_browser.lua`: `buildSeriesPage`; `aleph_library_view.lua`: `seriesBody`). Opening another list ends a selection.
- Quick controls: the Syncthing button now lights while Syncthing runs even when KOSyncthing+'s isRunning says no (the process list is checked, kept 3 seconds), and the board looks again 2, 5, 10 and 20 seconds after Start Syncthing (`aleph_integrations.lua`: `syncthingRunning`, `watchSyncthing`).
- Dictionary pop-up restyled (`aleph_dictionary.lua`, hook on `DictQuickLookup:init`): board font and frame, header, pencil, rounded button cells with icons for Previous / Next dictionary, Highlight, Wikipedia, Search and Close. `BoardMetrics.faceFile` added.
- Highlight menu restyled (`aleph_highlight.lua`: `openActions`, replaces `ReaderHighlight:showHighlightDialog`), and the highlight prompt setting (style, color, style and color) opens the style and color sheet for a new highlight (`showHighlightPrompt` hook; `openSheet` with `new`).
- Author portraits (optional, Settings > Author portraits): `aleph_portraits.lua` looks authors up on Open Library and Wikipedia, caches the photos and draws them round; the Authors list (`aleph_library_view.lua`: `authorRow`, `authorCell`; `aleph_browser.lua`: `buildIndexPage`) shows them; Settings has the switch, Download all, Stop and Remove.
- Header status: the Wi-Fi and battery icons are BookOrbit's again; the charging bolt is a thin outline as tall as the Wi-Fi icon (`BoardUI.statusCluster`).
- Highlight More / selected-text menu (`aleph_highlight.lua`: `openMenu`, replaces `ReaderHighlight:onShowHighlightMenu`) and the highlight Details viewer (`aleph_bookmark.lua`, restyles KOReader's TextViewer for bookmark details only) in the board's style; the tappable cell is shared (`aleph_cell.lua`).
- A diagonal swipe on a Reading Board page does a full screen refresh (`Browser:onSwipe`).
- Start Syncthing (quick controls): the call to KOSyncthing+ now passes something that works as both its touch menu and a callback, uses only the plugin's own isRunning to decide Syncthing is already up (the process list only lights the button), tries the plugin's plain start if the menu routine fails, shows the error text if both fail, and says after 8 seconds if Syncthing is still not running (`aleph_integrations.lua`).
- Start Syncthing (quick controls) now calls KOSyncthing+'s start-only `runManualStart` (the menu entry's toggle can stop Syncthing, so it is no longer used); KOSyncthing+ itself shows its progress and any error. Reviewed against KOSyncthing+'s source.
- KOReader's Exit and Restart now also close the board (and its open pages, sheets and panels): the board was keeping KOReader running because it stayed on screen after the file browser closed (`main.lua`: `Board:onCloseWidget`).
- Start Syncthing (quick controls): the page is no longer redrawn every few seconds after the tap, only when Syncthing's state changes; the tap now shows "Starting Syncthing…" (or says it is already starting or running); KOSyncthing+ is also found by its methods when it is not registered under its usual name.
- KOSyncthing+ is also found through its global interface (`KOSyncthingPlusAPI`), not only on the file browser; the button says when it is not found and rescans the library instead (`aleph_integrations.lua`: `syncthing`).
- Author portrait questions use a Reading Board dialog (`aleph_confirm.lua`). The dictionary pop-up is docked to the bottom of the screen and set in the board's body size, and footnote popups use the board's font and size (`aleph_dictionary.lua`, reading KOReader's settings through an override only while they are built). Pinned pages (`aleph_pins.lua`): Pin in the text menu, Pin image on pictures, a side dock, a list, a full screen viewer through KOReader's image viewer, a gesture action and a status bar count; the newest pin is KOReader's own pinned page. Existing highlights can be stretched or shortened by holding an end and dragging (`aleph_highlight.lua`: `installDrag`). A vertical swipe on the left or right edge of any board page changes brightness or warmth (`Browser:adjustLight`).
- Pinned pages: a picture can be pinned again (a bitmap is a cdata, which the pin code did not recognise), and the collapsed dock is a chip with a pin and the count at the bottom right of the page, above the status bar (`aleph_pins.lua`). Highlights: while a highlight's menu is open a post and knob marks each end (`Handles` in `aleph_highlight.lua`) and dragging a knob stretches or shrinks the highlight; the menu is placed beside the highlight, not over it. The earlier hold-the-edge hook was removed.
- Reader screens in the board's style: the image viewer's button row (`aleph_imageviewer.lua`), the table of contents and the bookmarks list with a quick type, style and color filter (`aleph_menu_skin.lua`), and the reader controls panel with a new Background tab (`aleph_config.lua`: tab icons, fonts, choice buttons, White / Paper / Sepia / Gray / Custom page color). `aleph_cell.lua` gained active, swatch and sample cells. Icons settings, crop, type and contrast added.
- `Board:showBookPage(path)` and `Browser:openBookPage` open the board's book page over the reader for one book (used by QuickTopBar's cover); Back closes the board.
- Reader hang hunt (no cause confirmed): the pinned pages dock is now a window only while the book has pins (before, every book got an invisible full-screen window over the page); it appears when the first pin is added and closes with the last (`aleph_pins.lua`: `Pins.ensureDock`). Each step Reading Board takes when a book opens is logged to koreader/crash.log as "Reading Board: reader step <name>" and "... done", so the last line before a hang names the step (`main.lua`, `aleph_opening.lua`).
- Pinned pages dock: its window now covers only the chip or the open panel (`Dock:syncArea`), not the whole screen, so it no longer sits in front of every gesture on the page. Found while reading a crash log: the earlier "attempt to call method copy" crash when a pinned page's thumbnail arrived is the one `Pins.render` already fixes by copying `tile.bb`.
