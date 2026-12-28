# ClippingPoint by Water v1.2

**ClippingPoint** es un menú para Assetto Corsa pensado para las sesiones de drift en
servidores online. Reúne en una sola ventana lo que un piloto necesita durante la
sesión —cambiar de coche, votar el circuito, probar una skin o volver a un punto
seguro— y, para quien administra el servidor, las herramientas para gestionarlo
sin salir del juego.

Funciona con Custom Shaders Patch (CSP). Con el plugin para AssettoServer obtiene
toda su potencia; sin él, el menú sigue funcionando y las pestañas que dependen del
servidor muestran un aviso de conexión.

## Lo que ofrece

- **Cambio de coche:** lista de los coches del servidor con su imagen y las plazas
  libres de cada uno, para elegir antes de reconectarte. Si hay muchos coches, la lista
  tiene su propio scroll, igual que la de skins.
- **Votación de circuito:** propón un circuito, vota a favor o en contra y sigue la
  votación desde una ventana discreta que aparece en la esquina mientras dura.
- **Layouts de drift:** descarga los layouts publicados por el servidor para el
  circuito que estás corriendo y cárgalos en DriftZonesEditor.
- **Skin local:** prueba cualquier skin instalada; el cambio solo lo ves tú.
- **Teletransporte:** guarda un punto, vuelve a él cuando quieras o ve a pits con una
  tecla asignada.
- **Grabar pasadas (fantasma):** graba una pasada con un botón del menú o con una
  tecla asignada, sin abrir el menú. Al parar, el menú pregunta si quieres guardarla o
  descartarla. Las pasadas guardadas se listan por circuito y layout. Puedes cargar una
  como coche fantasma en pista para correr contra ella, quitarla o borrarla. Solo hay un
  fantasma a la vez, y la función es solo para administradores.
- **Espectador:** elige a cualquier piloto del servidor y síguelo con una cámara cenital
  tipo dron que encuadra también al coche más cercano (ideal para batallas). Al empezar, tu
  coche va a pits. Dos casillas independientes muestran su telemetría: barras de acelerador,
  freno, embrague y freno de mano, y un esquema del volante con su giro. El freno, el
  embrague y el freno de mano solo se ven en pilotos que tienen el menú cargado; el resto
  llega por la red de AC. Si los dos coches del plano se tocan, el fondo de la telemetría
  parpadea dos veces en rojo. El espectador lo detecta él mismo cuando las carrocerías se
  solapan (sirve también con el fantasma), y además lo avisa el menú del piloto que choca. El fantasma cargado también aparece en la lista, para
  estudiar su pasada, con la misma telemetría que un piloto. El freno, el embrague y el freno
  de mano solo están en las pasadas grabadas con el menú y el plugin del servidor
  actualizados; en las antiguas salen sin datos. Entre pasadas la cámara espera en su sitio
  hasta que vuelve a salir.
- **Competición de drift (juez):** un administrador abre una competición desde la pestaña
  Competición y pasa a ser el juez. Todos reciben una invitación en pantalla para unirse o
  rechazarla. El juez dirige todo desde un panel flotante, que se ve también con el menú
  cerrado y encima de la cámara de espectador: cierra la inscripción y, en la clasificación,
  llama a cada piloto a la salida, da una salida con semáforo sincronizado y pone la nota
  (0-100) de cada una de las dos pasadas. Manda la mejor pasada; si hay empate, la segunda, y
  si sigue el empate lo decide el juez. Al cerrar la clasificación se genera el cuadro (Top N o
  con byes para los mejores), con emparejamientos 1.º contra último y el 1 y el 2 en mitades
  opuestas. En cada batalla el mejor clasificado lidera la primera pasada; el juez elige
  ganador u OMT, y el cuadro avanza solo. Hay batalla por el 3.er puesto y podio final. Todas
  las decisiones salen en pantalla para todos los jugadores.
- **Administración:** las opciones de admin solo aparecen para los administradores
  reconocidos, y permiten cambiar de preset del servidor con aviso previo a todos los
  jugadores. Desde "Gestionar jugadores" se abre una ventana con todos los conectados para
  espectarlos, advertirlos, expulsarlos o banearlos (el baneo es permanente);
  expulsar y banear piden confirmación en una ventana aparte. La advertencia
  solo la ve el piloto advertido, en un cuadro en pantalla.
- **Aviso de cambio:** cuando el servidor va a cambiar de circuito o de preset, todos los
  jugadores ven un cuadro con el nombre y la cuenta atrás, aunque tengan el menú cerrado.
- **Interfaz a tu medida:** ventana arrastrable, tema oscuro, opacidad del fondo y color de
  acento ajustables, y español o inglés según prefieras. Tus ajustes se guardan en tu
  propio equipo.

## La interfaz

- **Cabecera:** el circuito actual, los pilotos conectados y el botón Cerrar con la tecla que
  abre y cierra el menú. Desde ella se arrastra la ventana.
- **Barra lateral:** las pestañas se ven siempre con su nombre, en dos grupos: Conducir (coche y
  skin, teletransporte, fantasma y espectador) y Servidor (circuito, layouts, competición y
  administrar). Ajustes queda abajo del todo. Fantasma y Administrar solo aparecen para
  administradores. Un punto rojo en Circuito avisa de que hay una votación en curso.
- **Coche y skin:** comparten pestaña, con un selector arriba para pasar de uno a otra.
- **Barra de acción:** en las pestañas con lista, primero eliges y después confirmas con el
  botón de abajo a la derecha, que siempre está en el mismo sitio. A su izquierda se lee qué has
  elegido y qué va a pasar, o por qué el botón está desactivado.
- **Avisos:** los mensajes del menú aparecen unos segundos encima de la barra de acción. Los
  cuadros en pantalla (votación, cambio de circuito, advertencias, competición) se colocan uno
  debajo de otro, sin taparse.
- **Color de acento:** marca lo seleccionado y la acción principal de cada ventana. El verde y el
  ámbar se reservan para estados (libre, activo, aviso).
- **Opacidad del fondo:** por defecto es del 92 %, para que el texto se lea sobre cualquier
  circuito. Quien ya usaba el menú conserva la que tenía guardada; el botón Restablecer de
  Ajustes aplica la nueva.
- **Listas largas:** ocupan el espacio que queda en la ventana y hacen scroll por dentro. Las de
  circuitos y skins tienen buscador, y los trazados se agrupan por circuito.

## Instalación

1. Carga el menú como script online de CSP desde el archivo `dist/acs_drift_menu.lua`.
2. Si administras un servidor, instala el plugin `AcsDriftServerPlugin` en AssettoServer
   siguiendo la guía incluida en `server-plugin/LEEME.md`.

Para generar el archivo del menú desde el código fuente, ejecuta `build.ps1` (o
`build.bat`); `build.py` ofrece el mismo resultado si prefieres Python 3.

## Notas

- Los cambios de skin son locales: no afectan a la vista de los demás jugadores.
- Los layouts son scripts de DriftZonesEditor: descárgalos solo de servidores de
  confianza.
- Cambiar de circuito y cambiar de preset son cosas distintas. El primero pasa por la
  votación y mantiene la lista de coches; el segundo lo decide un administrador y es la
  vía para cambiar los coches disponibles.
- El menú se entrega en inglés por defecto y puede cambiarse a español desde Ajustes.
- El fantasma necesita el plugin de servidor y una plaza libre del mismo coche en el
  servidor, que queda reservada mientras está cargado. Al guardar, la parada inicial se
  recorta a 1 s. Una pasada sin confirmar se descarta si su autor se va o pasan
  5 minutos.

## Novedades en la v1.2

- Interfaz rediseñada: barra lateral con nombres, coche y skin en una sola pestaña, acción
  principal siempre abajo a la derecha y fondo más opaco.
- Buscador de circuitos y de skins, y trazados agrupados por circuito.
- Ventanas flotantes (votación, avisos, espectador, juez) con el mismo estilo que el menú.
- Modo espectador con cámara de dron y telemetría del piloto, también para el fantasma.
- Competición de drift con juez: inscripción, clasificación, cuadro de batallas y podio.
- Gestión de jugadores para administradores: advertir, expulsar y banear.
- Aviso en pantalla con cuenta atrás antes de cambiar de circuito o de preset.
- Mensaje de bienvenida con la tecla que abre el menú.

## Novedades en la v1.1

- Nuevo menú con barra lateral de iconos que se despliega al pasar el ratón.
- Ventana más ancha, botones e iconos más grandes y nombres de pestaña en negrita.
- Pestaña de coche rediseñada con la misma estructura que la de skins y con la imagen
  de cada coche.
- Grabación de pasadas (fantasma) para administradores, con confirmación antes de
  guardar.
