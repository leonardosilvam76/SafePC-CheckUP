# Historial de versiones

Correcciones y mejoras suben el segundo número (1.1, 1.2). Los cambios grandes suben el primero (2.0).

## 1.10 (diciembre de 2026)

Lista de extensiones más corta y precisa.

- Los restos de navegadores que Windows no muestra como instalados aparecen aparte y ya no se cuentan como extensiones activas ni de precaución.
- Cada extensión ocupa una línea, las que no tienen alertas se agrupan y el aviso de acceso bloqueado se muestra una sola vez.
- Reconoce dos extensiones más: MyJDownloader y Gemini Watermark Remover (PureGemini). Ya son 18.

## 1.9 (diciembre de 2026)

Recomendaciones sobre las extensiones del navegador.

- Clasifica cada extensión en PRECAUCIÓN, REVISAR, SIN DATOS o SIN ALERTAS, y explica por qué.
- Evalúa los permisos que pide: leer todas las páginas, cookies, historial, portapapeles, tráfico o controlar el navegador.
- Reconoce 16 extensiones frecuentes por su identificador, aunque el antivirus impida leerlas.
- Las extensiones con precaución aparecen también en "Problemas y soluciones", con su navegador y perfil.
- Avisa si un perfil pertenece a un navegador que Windows no muestra como instalado.
- Es una orientación: no quita extensiones ni afirma que una sea maliciosa.

## 1.8 (diciembre de 2026)

Explica por qué no se pudo leer una extensión.

- Corrige un error: la versión 1.7 decía "puede ser un resto" de extensiones activas cuando el acceso a sus archivos estaba bloqueado.
- Ahora indica el motivo: acceso bloqueado, archivo que no se pudo abrir, formato no reconocido o carpeta sin archivos. Solo habla de un posible resto si la carpeta no tiene archivos y tampoco figura en la configuración.
- Si el acceso está bloqueado, el programa no intenta saltarse la protección y aconseja no desactivarla.
- Reconoce por su identificador algunas extensiones frecuentes, aunque no pueda leerlas.

## 1.7 (diciembre de 2026)

Corrección de la lista de extensiones y primera versión preparada para publicarse.

- Corrige un error: la versión 1.6 omitía sin avisar las extensiones que no podía leer, y podía mostrar "0" aunque hubiera extensiones activas.
- Ahora muestra cada extensión que no pudo leer, con su identificador, e indica si figura en la configuración del perfil. También advierte que la lista puede estar incompleta.
- Si una versión de la extensión no se puede leer, prueba con las demás versiones guardadas.

## 1.6 (diciembre de 2026)

Todos los navegadores y sus perfiles, y mejoras aprendidas en el segundo uso real.

- Nueva sección "Navegadores, perfiles y extensiones": muestra los navegadores instalados y el predeterminado, y revisa cada perfil por separado. Lee Chrome, Edge, Brave, Vivaldi, Opera, Opera GX, Chromium, Yandex, Epic y Firefox.
- Indica en qué perfil está cada extensión, su último uso y si puede leer todas las páginas. Avisa si un perfil no se usa hace más de 6 meses.
- El nombre visible de cada perfil se muestra solo en pantalla, porque puede ser el de una persona.
- Papelera: detecta archivos atascados que Windows no muestra y permite borrarlos con autorización. Ya no dice "Papelera vacía" si quedó algo.
- Avisa si hay programas de control remoto instalados, como ShowMyPC, TeamViewer o AnyDesk.
- Muestra si la licencia de Windows está activada.

## 1.5 (diciembre de 2026)

Programas ocultos, cambios sospechosos y correcciones del primer uso completo en un equipo real.

- Nueva sección "Programas ocultos y cambios sospechosos": tareas programadas y servicios que no son de Windows, con su firma digital; extensiones de Chrome, Edge y Brave; archivo hosts, proxy, DNS, escritorio remoto y cantidad de administradores. Solo informa: no desactiva ni borra nada.
- Marca como "REVISAR" lo que se ejecuta desde carpetas temporales o públicas, o con scripts ocultos.
- Reconoce si Windows 10 ya tiene instaladas actualizaciones de seguridad extendidas (ESU).
- Muestra la fecha del último cierre incorrecto, para saber si el problema sigue.
- Nombres claros en el arranque, como "Epson" o "Google Chrome", y reconoce Epson Event Manager como opcional.
- Corregido: si ya hay un punto de restauración de las últimas 24 horas, muestra un aviso con su fecha en vez de un error.
- Corregido: una variación mínima de internet o de memoria ya no se marca como "Empeoró".
- Corregido: no sugiere mover archivos a otro disco interno si también está lleno.

## 1.4 (diciembre de 2026)

Análisis más completo, preparación para IA y revisión física.

- Nueva sección "Preparación para IA": indica cómo funcionarán en el equipo las IA más usadas en la nube (ChatGPT, Gemini, Claude, DeepSeek, Copilot, Grok y Perplexity), y si es compatible con Claude Code, Ollama y LM Studio. Ordena qué conviene mejorar y qué no hace falta comprar.
- Discos: temperatura, desgaste, horas de uso y errores, si el disco los informa. Permite buscar errores en el sistema de archivos.
- Nueva sección "Procesador, video y BIOS", con la memoria real de la tarjeta de video y los avisos de velocidad limitada.
- Nueva sección "Respaldos, actualizaciones y protección": señales de respaldo, actualizaciones pendientes o fallidas, firewall, control de cuentas y cifrado.
- Prueba de la memoria RAM con la herramienta de Windows, si hay señales de falla. Lee el resultado en la revisión siguiente.
- Nueva sección "Revisión física recomendada": lista de lo que un programa no puede confirmar, con las prioridades según el equipo y quién puede revisarlo.
- Nuevo orden del diagnóstico: equipo, disco, memoria, arranque, programas, red, drivers, Windows e IA. "Inicio" ahora se llama "Arranque".

## 1.3 (diciembre de 2026)

Rapidez, memoria RAM y red.

- Nueva sección "Plan para dejarlo más rápido": resume en orden lo que más ayuda en ese equipo.
- Inicio de Windows: muestra qué programas están activos y cuáles conviene mantener, revisar o desactivar. Permite desactivar los opcionales uno por uno, con el mismo método del Administrador de tareas.
- Memoria: indica qué programas no se deben cerrar y cómo reducir el uso de los navegadores.
- Lista los programas instalados que más ocupan.
- Nueva sección "Red e internet": tipo de conexión, señal y banda del WiFi, respuesta del router y de internet, uso actual y programas conectados.
- Consejos para liberar ancho de banda según lo que se midió.
- Con autorización: ver los equipos conectados a la red propia, abrir la página del router y medir la velocidad de internet.
- El informe final compara los programas que inician con Windows y la respuesta de internet.

## 1.2 (diciembre de 2026)

Mejoras encontradas al ejecutar la versión 1.1 en un equipo de escritorio.

- Muestra las carpetas que más ocupan, no solo los archivos grandes.
- Revisa también otros discos del equipo cuando les queda poco espacio, y avisa si están casi llenos.
- Distingue las unidades virtuales o en la nube, como Google Drive, de los discos reales.
- Detecta bien la hibernación y muestra cuánto espacio liberaría desactivarla.
- Identifica si el equipo arranca en modo UEFI o BIOS heredado, dato necesario para Windows 11.
- Ya no presenta como falla de hardware los cierres que ocurrieron mientras Windows se apagaba.
- Recomienda un SSD de tamaño acorde con el disco actual.
- Indica cuando un archivo grande está en la Papelera.

## 1.1 (diciembre de 2026)

Mejoras encontradas al probar la herramienta en un segundo equipo, de escritorio y con Windows 10 Pro.

- Nueva sección "Actualización de Windows y del equipo": si Windows ya no tiene soporte, explica las razones para actualizar, compara el equipo con los requisitos de Windows 11 (actual, mínimo y recomendado) y ofrece opciones según su hardware.
- Revisa procesador, memoria, disco, UEFI, arranque seguro y TPM.
- Fechas de fin de soporte para Windows 10, Windows 11 y LTSC.
- Informa las actualizaciones de seguridad extendidas (ESU) de Windows 10.
- Clasifica los cierres incorrectos: mientras se apagaba, pantalla azul, botón de encendido o sin causa registrada.
- Los consejos distinguen entre notebook y equipo de escritorio.
- Muestra la placa base cuando el equipo es armado.
- Muestra el espacio de las demás unidades internas.
- No repite programas en la lista de inicio.
- Identifica mejor cada ranura de memoria.
- Diagramas actualizados en español e inglés, con el número de versión.

## 1.0 (diciembre de 2026)

Primera versión.

- Diagnóstico de disco, memoria, inicio, drivers, programas, seguridad y fallas.
- Autorización con `SI` antes de cada cambio.
- Informes inicial y final, con comparación en porcentajes y soluciones.
- Punto de restauración guiado y advertencia si no se crea antes de reparar.
- Resultado real de las reparaciones de Windows (`DISM` y `sfc`).
- Consejo para ampliar la memoria y trabajar con IA.
- Aviso cuando la versión de Windows no es compatible.
