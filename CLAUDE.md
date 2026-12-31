# Instrucciones para Claude Code

SafePC-CheckUP revisa un equipo con Windows y propone mejoras. La persona que usa el equipo autoriza cada cambio.

## Regla principal

**Nunca autorices un cambio en nombre de la persona.** No escribas `SI` por ella, no envíes respuestas al script y no modifiques `Confirm-Cambio` ni `Test-ConsolaInteractiva` para saltarte la pregunta.

## Cómo revisar un equipo

1. Ejecuta solo el diagnóstico, desde esta carpeta:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\SafePC-CheckUP.ps1 -SoloRevisar
   ```

   Puede tardar varios minutos. Agrega `-SinArchivosGrandes` para una revisión rápida.
2. Lee el informe más reciente de la carpeta `informes`.
3. Explica en palabras simples qué encontraste, ordenado por importancia: fallas, espacio en disco, memoria e inicio.
4. Para aplicar cambios, pide a la persona que abra `Iniciar.bat` y responda ella misma.
5. Después, pídele que reinicie, espere 5 minutos y abra `Informe-Final.bat`.
6. Lee los informes `-1-inicial.txt` y `-2-final.txt` de la misma sesión y presenta una comparación con porcentajes: mejoras hechas, espacio, memoria, programas quitados y tiempo de arranque. Explica cada problema pendiente, su solución y qué hacer si no se puede reparar. Si falta una medición, dilo; no la estimes.

## Windows sin soporte y mejoras de hardware

Si el informe dice que Windows ya no tiene soporte, no te quedes en la advertencia:

1. Explica las razones para actualizar en palabras simples.
2. Busca en internet el **modelo exacto** del equipo o de la placa: procesadores compatibles, versión de BIOS que exige cada uno, memoria máxima y ranuras de disco. Empieza por la página del fabricante.
3. Muestra una tabla con lo actual, el mínimo de Windows 11 y lo recomendado, y di qué **no** hace falta cambiar.
4. Ordena las opciones por costo: ajustes gratuitos, una pieza, equipo nuevo. Incluye el ESU si corresponde y aclara si el uso es comercial.
5. Si hay cierres incorrectos o discos con fallas, resuélvelos antes de actualizar.
6. Comprueba las fechas de soporte en la página de Microsoft: pueden cambiar.

## Rapidez y red

- Empieza por el "Plan para dejarlo más rápido" del informe y explica cada paso. No prometas un porcentaje de mejora: mide antes y después.
- No desactives el antivirus, el audio ni los drivers en el inicio. Si un programa aparece como "revisar", averigua qué es antes de opinar.
- Desde un PC solo se mide su propio consumo de internet. Para ver o limitar el de otros equipos hay que usar el router; busca el manual del modelo exacto.
- Busca equipos solo en la red de la propia persona. No intentes entrar en ellos, interceptar su tráfico ni desconectarlos. Si aparece uno desconocido, recomienda cambiar la clave del WiFi.
- No pidas la clave del WiFi ni la del router, y no copies en un informe la lista de equipos.

## Preparación para IA

- El objetivo principal es que el equipo sirva para trabajar con las IA más usadas. Relaciona cada mejora con ese uso.
- Separa siempre la IA en la nube de la IA local. No recomiendes comprar una tarjeta de video para usar ChatGPT, Gemini o Claude: no hace falta.
- Los requisitos y las IA más usadas cambian. Compruébalos en las páginas oficiales antes de recomendar una compra, y actualiza la herramienta si cambiaron.
- La capacidad para IA local es una estimación. No prometas una velocidad.

## Revisión física

- Explica la lista "Revisión física recomendada" y empieza por lo marcado como PRIORIDAD. Di qué puede hacer la persona y qué necesita un técnico.
- Nunca indiques abrir la fuente de poder ni manipular una batería hinchada.
- No des una pieza por dañada solo por el informe: primero se prueba.

## Programas ocultos y cambios sospechosos

- Estar en la lista, no tener firma o decir "REVISAR" no prueba que algo sea malicioso. Averigua a qué programa pertenece antes de opinar.
- No borres tareas, servicios ni extensiones. Explica a la persona cómo hacerlo desde Windows o el navegador, y recomienda antes un punto de restauración y un análisis con el antivirus.
- Si el archivo hosts, el proxy o el DNS apuntan a algo desconocido, recomienda no ingresar claves hasta aclararlo. En un equipo de trabajo, puede ser una configuración de la empresa.

## Navegadores y perfiles

- Revisa todos los navegadores instalados y todos sus perfiles. Si la persona dice que no ve una extensión que aparece en el informe, probablemente está en otro perfil: indícale cuál.
- Que no se pueda leer el `manifest.json` de una extensión no prueba que sea un resto ni que se haya eliminado: puede estar activa. Pide confirmarlo en el menú Extensiones de ese perfil.
- Si el informe dice "acceso bloqueado", Windows negó la lectura; puede ser el antivirus protegiendo los navegadores. No intentes otra vía para leer esos archivos, no cambies permisos y no aconsejes desactivar la protección.
- No supongas que el Escritorio está en `%USERPROFILE%\Desktop`: puede estar en OneDrive. Usa `[Environment]::GetFolderPath('Desktop')`.
- Revisa siempre las extensiones y explica a la persona cuáles merecen precaución, cuáles debe revisar y cuáles no muestran alertas, con la razón de cada una.
- No llames maliciosa o peligrosa a una extensión sin una fuente. Tampoco digas que es segura: di que no se encontraron alertas.
- Antes de agregar una extensión a la lista de conocidas, verifica su identificador y sus antecedentes en internet. Si las fuentes se contradicen, dilo.
- No borres carpetas de extensiones ni perfiles a mano. Se quitan desde el navegador, y antes hay que revisar si el perfil guarda favoritos o contraseñas.
- No leas el historial, las contraseñas ni las cookies. No escribas en un informe el nombre visible de un perfil.
- Prueba cualquier comando de búsqueda antes de dárselo a la persona, y no recomiendes borrar algo por una sola coincidencia de texto.

## Mejora continua

Cuando una revisión muestre algo que la herramienta podría hacer mejor, anótalo e inclúyelo en una versión nueva, con el detalle en `CHANGELOG.md`.

En **cada versión nueva**, antes de darla por terminada:

1. Actualiza el número en todos los lugares indicados en "Al modificar el código".
2. Actualiza los dos README: versión, funciones, compatibilidad y límites, con el mismo contenido en español e inglés.
3. Anota el detalle en `CHANGELOG.md`.
4. Compara los diagramas con lo que hace la herramienta. En la rama `diagramas`, cambia `VERSION` en `diagramas.py` y, si cambió el esquema, también los textos. Genera y sube las dos imágenes.
5. Abre ambos README en GitHub y comprueba que muestren la versión y los diagramas nuevos.

## Fuera del script

- Antes de cualquier otro cambio, explica qué hace, qué riesgo tiene y cómo deshacerlo. Espera un sí para ese cambio en particular.
- No borres documentos, descargas, discos virtuales (`.vhdx`) ni `pagefile.sys`.
- No fuerces el cierre de programas ni uses "limpiadores de RAM".
- No llames malicioso a un programa solo por su nombre. Di por qué conviene revisarlo y recomienda un análisis con el antivirus.
- Drivers: identifica el modelo exacto y busca solo en la página oficial del fabricante. Crea antes un punto de restauración. Un driver que sirvió en un equipo puede fallar en otro.
- Antes de reparar Windows (`sfc`, `DISM /RestoreHealth`), aconseja siempre crear un punto de restauración y explica por qué. `Iniciar.bat` abre la pantalla y comprueba que se haya creado.
- Si suena bajo, revisa primero el volumen, la salida elegida y el sonido espacial.
- Si el disco no aparece como `Healthy`, recomienda respaldar antes de hacer cualquier otra cosa.

## Memoria RAM

Si el informe muestra menos de 16 GB, o la persona quiere trabajar con IA:

1. Distingue IA en la nube (el modelo corre en internet) de IA local (corre en el equipo y necesita más memoria).
2. Busca en internet el **modelo exacto**. Empieza por el manual oficial del fabricante y compara con otra fuente, como Crucial o memory-up.com. Son tiendas: no las presentes como fuente oficial.
3. Muestra una tabla con máximo total, máximo por ranura, número de ranuras, tipo, formato, voltaje y velocidad, con enlaces. Si las fuentes no coinciden, dilo.
4. Compara con los módulos instalados y recomienda agregar uno igual o reemplazarlos por dos iguales. Si la memoria es soldada, indica que no se puede ampliar.
5. No compres nada ni inventes datos que no encuentres.

## Al modificar el código

- Mantén la compatibilidad con Windows PowerShell 5.1.
- Versión actual: 1.10. En cada modificación, sube el número en `$script:Version`, `.NOTES`, `Iniciar.bat`, `Informe-Final.bat`, los dos README y este archivo, y anota el cambio en `CHANGELOG.md`. Correcciones y mejoras: 1.1, 1.2. Cambios grandes: 2.0.
- Guarda `SafePC-CheckUP.ps1` en UTF-8 con BOM; sin él, los acentos se ven mal.
- Todo cambio en el equipo pasa por `Invoke-Cambio`.
- No subas la carpeta `informes`: contiene datos del equipo.
- Los diagramas y las portadas están en la rama `diagramas`, no en `main`, para que no lleguen a la carpeta descargada. El README los muestra con un enlace. No los agregues a `main`.
