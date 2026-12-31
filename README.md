# SafePC-CheckUP

<p align="center"><img src="https://raw.githubusercontent.com/leonardosilvam76/SafePC-CheckUP/diagramas/portada-es.jpg" alt="Portada de SafePC-CheckUP al estilo de una revista de computación de los años 90" width="360"></p>

**Español** | [English](README.en.md)

**SafePC-CheckUP es una herramienta para Windows que revisa tu PC, te explica qué mejorar y no cambia nada sin tu permiso. Funciona sola o con Claude Code.**

![Cómo funciona SafePC-CheckUP](https://raw.githubusercontent.com/leonardosilvam76/SafePC-CheckUP/diagramas/diagrama-es.png)

> **Versión 1.10** (diciembre de 2026). [Ver cambios](CHANGELOG.md). Empieza siempre con el modo `-SoloRevisar` y respalda tus archivos importantes.

## ¿Qué es?

Es un script de PowerShell: un programa que se usa desde una ventana de texto, sin instalar nada. No es una skill ni un agente, y no lleva una IA adentro. Este repositorio guarda el código, las instrucciones y el historial de versiones.

Es como un taller mecánico:

- **Repositorio:** el taller donde se guarda todo.
- **SafePC-CheckUP:** el escáner que revisa el auto.
- **Claude Code (opcional):** el mecánico que lee el resultado y te lo explica.
- **Tú:** el dueño, que autoriza cada reparación.

## Cómo funciona

1. **Diagnostica.** Esta parte solo lee información.
2. **Explica cada cambio:** qué hace, qué riesgo tiene y cómo deshacerlo.
3. **Pregunta.** Solo continúa si escribes `SI`. Enter o cualquier otra respuesta significa no.
4. **Guarda dos informes** en la carpeta `informes`, dentro de tu equipo: uno inicial y uno final. Al terminar, abre esa carpeta.

No hay una opción para aceptar todo a la vez ni para ejecutarla sin preguntas.

## Requisitos

- Windows 10 (versión 1607 o posterior) o Windows 11, con Windows PowerShell 5.1, que viene incluido.
- Permisos de administrador solo para algunos cambios. La herramienta te lo pregunta.

### Compatibilidad

| Windows | ¿Funciona? |
|---|---|
| Windows 11 (Home, Pro, Enterprise, LTSC), hasta 26H2 | Sí. Probado en Enterprise LTSC 2024 |
| Windows 10, versión 1607 o posterior | Sí. Probado en Windows 10 Pro 22H2 |
| Windows con procesador ARM | Debería funcionar. Falta probarlo; no reconoce todos los chips de audio |
| Windows posterior a 11 26H2 | Por confirmar. Microsoft retirará Windows PowerShell 5.1 en una versión futura; entonces habrá que adaptar la herramienta |
| Windows en modo S | No. Bloquea PowerShell |
| Equipo administrado que limita PowerShell | No. Consulta a su administrador |
| Windows Server | No. No tiene puntos de restauración |
| Windows 7, 8 y 8.1 | No. Le faltan funciones que usa la herramienta y ya no tienen soporte de Microsoft |

Si el equipo no es compatible, el programa lo avisa y no cambia nada. En modo S, el aviso lo muestra Windows.

## Descarga

Elige una opción.

**Con Git** (crea una carpeta llamada `SafePC-CheckUP`):

```powershell
cd "$env:USERPROFILE\Documents"
git clone https://github.com/leonardosilvam76/SafePC-CheckUP.git
cd .\SafePC-CheckUP
```

**Sin Git:** elige **Code > Download ZIP**, descomprímelo y cambia el nombre de la carpeta `SafePC-CheckUP-main` a `SafePC-CheckUP`. Windows puede crear una carpeta dentro de otra: entra hasta la que contiene `Iniciar.bat`.

## Uso

1. Para revisar sin cambiar nada, abre PowerShell en esa carpeta y ejecuta:

   ```powershell
   .\Iniciar.bat -SoloRevisar
   ```

2. Para revisar y decidir los cambios, haz doble clic en `Iniciar.bat`.

La búsqueda de archivos grandes puede tardar varios minutos. Para omitirla, agrega `-SinArchivosGrandes`.

`Iniciar.bat` usa `-ExecutionPolicy Bypass`, que permite abrir el script solo en esa ventana y no cambia la configuración de Windows. Puedes leer todo el código en `SafePC-CheckUP.ps1` antes de usarlo.

## Informe inicial y final

| Informe | Cuándo se crea | Qué muestra |
|---|---|---|
| `...-1-inicial.txt` | Antes del primer cambio | Espacio libre, memoria, programas, último arranque, fallas y soluciones |
| `...-2-final.txt` | Al terminar los cambios | Tabla de antes y después con porcentajes, cambios, problemas pendientes con soluciones y una copia del informe inicial |

Para comparar la rapidez de arranque hace falta reiniciar:

1. Elige **Reiniciar** (no "Apagar").
2. Espera 5 minutos después de iniciar sesión.
3. Abre `Informe-Final.bat` y autoriza los permisos de administrador.

El informe final se completa con el arranque inicial, el final y la diferencia. El tiempo varía entre un arranque y otro, así que es orientativo. Con `-SoloRevisar` se crea solo el informe inicial, porque no hay cambios que comparar.

### Soluciones para fallas

Por cada problema, el informe indica qué hacer primero y qué hacer **si no se puede reparar**: por ejemplo, reemplazar un disco dañado, usar un adaptador USB si falla la red o reinstalar Windows. Revisa señales en discos, batería, dispositivos, errores graves de hardware, apagados inesperados, programas que se cierran y archivos internos de Windows.

Son señales, no un diagnóstico definitivo. No detecta todas las fallas: consulta a un técnico antes de comprar una pieza.

### Punto de restauración antes de reparar Windows

Antes de reparar Windows, la herramienta siempre recomienda un punto de restauración. La reparación reemplaza archivos del sistema; si después algo falla, el punto permite volver al estado anterior.

Muestra si ya hay uno de las últimas 24 horas y siempre ofrece crear uno nuevo, porque volver a un punto anterior también deshace drivers y programas instalados después. Abre la pantalla **Protección del sistema**, muestra los pasos, espera y comprueba que se haya creado. Recién entonces pregunta por la reparación. Si no se crea un punto nuevo, lo advierte en cada reparación y lo anota en el informe, pero la decisión es tuya.

Un punto de restauración **no respalda tus documentos**. Para volver atrás, busca **Restaurar sistema** en el menú Inicio.

### Memoria y trabajo con IA

La herramienta separa dos formas de usar IA:

- **En la nube:** ChatGPT, Gemini, Claude, DeepSeek, Copilot, Grok y Perplexity. El modelo corre en internet: importan la RAM, el navegador, la conexión y tener un Windows con soporte. No hace falta una tarjeta de video.
- **Local:** Ollama o LM Studio. El modelo corre en tu equipo: importan la memoria de la tarjeta de video (VRAM), la RAM y el espacio en disco.

| RAM instalada | IA en la nube | IA local sin tarjeta de video dedicada |
|---|---|---|
| Menos de 8 GB | Puede ser lenta o inestable | No recomendable |
| 8 a 15 GB | Básica, con pocos programas abiertos | No recomendable |
| 16 a 31 GB | Cómoda | Modelos de 3B a 8B, lentos |
| 32 GB o más | Cómoda | Modelos de 7B a 14B, lentos |

| Memoria de la tarjeta de video | IA local |
|---|---|
| 4 a 7 GB, con 16 GB de RAM | Modelos de 3B a 4B |
| 8 a 11 GB | Modelos de 7B a 8B |
| 12 a 15 GB | Modelos de hasta unos 14B |
| 16 a 23 GB | Modelos de hasta unos 20B |
| 24 GB o más | Modelos de unos 30B |

"B" son miles de millones de parámetros: indica el tamaño del modelo. Son estimaciones para modelos comprimidos a 4 bits.

Requisitos publicados, consultados en diciembre de 2026: [Claude Code](https://code.claude.com/docs/en/setup), Windows 10 versión 1809 y 4 GB de RAM; [Ollama](https://docs.ollama.com/windows), Windows 10 22H2 y, con NVIDIA, driver 551.61 o posterior; [LM Studio](https://lmstudio.ai/docs/app/system-requirements), procesador con AVX2, y recomienda 16 GB de RAM y 4 GB de VRAM. Pueden cambiar.

Es una guía general. Optimizar el equipo libera memoria, pero no aumenta la instalada. Si hay menos de 16 GB, el informe muestra los módulos, las ranuras, el tipo, la velocidad y el máximo que informa el equipo, y aconseja agregar un módulo o reemplazarlos por dos iguales.

Antes de comprar, confirma el máximo total, el máximo por ranura, el tipo, el voltaje y la velocidad. Consulta primero el **manual oficial de tu modelo** y compara con un buscador de memorias, como [Memory-Up](https://memory-up.com/) (tienda de Estados Unidos, sin relación con este proyecto) o [Crucial](https://www.crucial.com/). El máximo que informa Windows a veces es incorrecto.

## Uso con Claude Code

Abre esta carpeta con Claude Code y escribe:

```text
Revisa este computador y explícame qué conviene mejorar.
```

Claude Code lee `CLAUDE.md`, ejecuta solo el diagnóstico y explica el informe. Los cambios los autorizas tú, en tu propia ventana, con `Iniciar.bat`.

## Qué revisa

- Modelo, versión de Windows, procesador y memoria.
- Espacio libre, estado de los discos, desgaste, temperatura y errores (si el disco los informa), carpetas que más ocupan y archivos de más de 500 MB.
- Programas que más memoria usan, los que se abren con Windows y cuáles son opcionales.
- Red: cable o WiFi, señal, respuesta del router y de internet, uso actual y programas conectados.
- Tiempo de los últimos arranques (requiere administrador).
- Programas instalados que más ocupan y los que podrían ser innecesarios, no deseados u obsoletos.
- Navegadores instalados, sus perfiles y las extensiones de cada perfil: Chrome, Edge, Brave, Vivaldi, Opera, Chromium, Yandex, Epic y Firefox.
- Qué extensiones merecen precaución, cuáles conviene revisar y cuáles no muestran alertas, con la razón de cada una.
- Tareas programadas y servicios que no son de Windows.
- Programas de control remoto instalados y licencia de Windows.
- Archivo hosts, proxy, DNS, escritorio remoto y cantidad de administradores.
- Antivirus registrado y amenazas en el historial de Microsoft Defender.
- Procesador, tarjeta de video y su memoria, y versión de la BIOS.
- Dispositivos con errores y chips de audio que usan el driver genérico de Microsoft.
- Señales de respaldo, actualizaciones pendientes o fallidas, firewall, control de cuentas y cifrado.
- Cierres incorrectos de Windows y su posible causa.
- Preparación para usar IA en la nube y local.
- Soporte de Windows y, si terminó, requisitos de Windows 11 y opciones de mejora para el equipo.

## Qué cambios propone

| Cambio | Administrador | ¿Se puede deshacer? |
|---|---|---|
| Crear un punto de restauración | Sí | Sí |
| Borrar temporales de más de 7 días | No | No |
| Cerrar programas que usan mucha memoria, uno por uno | No | Sí, volviendo a abrirlos |
| Evitar que un programa opcional se abra con Windows, uno por uno | Solo algunos | Sí, desde el Administrador de tareas |
| Vaciar la Papelera | No | No |
| Borrar archivos atascados de la Papelera, si hay | No | No |
| Buscar errores en el disco de Windows, sin repararlos | Sí | No cambia nada |
| Abrir la prueba de memoria RAM de Windows, si hay señales de falla | No | No cambia nada; la prueba reinicia el equipo |
| Desactivar la hibernación y el inicio rápido | Sí | Sí, con `powercfg /hibernate on` |
| Buscar malware con un análisis rápido de Microsoft Defender, si está activo | Sí | Lo que ponga en cuarentena se puede restaurar |
| Abrir Seguridad de Windows para analizar con otro antivirus, si Defender no está activo | No | No cambia nada por sí solo |
| Limpiar componentes antiguos de Windows | Sí | No |
| Reparar la imagen de Windows con DISM, si está dañada (descarga archivos de Windows Update) | Sí | Con un punto de restauración |
| Reparar archivos de Windows con `sfc` | Sí | Con un punto de restauración |
| Buscar memoria compatible en internet, si hay menos de 16 GB y se puede ampliar | No | No cambia nada; envía el modelo al buscador |
| Ver los equipos conectados a tu red | No | No cambia nada; la lista solo se muestra en pantalla |
| Abrir la página del router o medir la velocidad de internet | No | No cambia nada por sí solo |
| Abrir las páginas de respaldo, programas, inicio, sonido, energía y uso de internet | No | No cambia nada por sí solo |

### Rapidez y red

Al final del diagnóstico, el **Plan para dejarlo más rápido** resume en orden lo que más ayuda: espacio, limpieza, programas de inicio y memoria.

La sección **Red e internet** ayuda a saber si la lentitud está en tu equipo, en el WiFi o en el proveedor. Ten en cuenta que:

- Un PC solo puede medir **su propio** consumo. Para ver cuánto usa cada equipo, o limitarlo, hay que entrar al router.
- La búsqueda de equipos se hace con tu autorización y no se ofrece en redes marcadas como públicas. Úsala solo en tu red o con permiso de quien la administra.
- La herramienta no entra en otros equipos, no los desconecta y no pide la clave del WiFi ni la del router.

### Si Windows ya no tiene soporte

El informe explica por qué conviene actualizar y compara el equipo con los requisitos de Windows 11: valor actual, mínimo y recomendado. Después muestra las opciones según el hardware: actualizar, qué activar en la BIOS, qué pieza cambiar o si conviene reemplazar el equipo. Si hay fallas de hardware, recomienda corregirlas primero.

La compatibilidad del procesador es orientativa. Confírmala con la app de Microsoft **Comprobación de estado del PC**. La herramienta no instala Windows ni cambia la BIOS.

## Revisión física

Hay fallas que ningún programa puede confirmar. El informe termina con una lista para marcar, ordenada según las señales del equipo, que indica qué puedes revisar tú y qué necesita un técnico:

- Fuente de poder, enchufe y cables; o cargador y batería en un notebook.
- Polvo, ventiladores, pasta térmica y temperatura del procesador.
- Placa madre, módulos de RAM y tarjeta de video.
- Ruidos del disco, pantalla, teclado, cámara, sonido y puertos.

Desenchufa el equipo antes de abrirlo. **Nunca abras la fuente de poder** ni manipules una batería hinchada.

## Qué no hace

- No descarga ni instala drivers o programas.
- No borra documentos, descargas ni archivos grandes: solo los muestra.
- No desinstala programas ni fuerza su cierre.
- No desactiva tareas, servicios ni extensiones: solo los muestra. De los navegadores lee los perfiles, y el nombre y los permisos de cada extensión, y busca en la configuración del perfil si las que no pudo leer siguen registradas; no lee el historial, los favoritos ni las claves.
- No desactiva ni configura el antivirus.
- No confirma que un programa sea malicioso por su nombre: lo señala para que lo revises. No reemplaza a un antivirus.
- No limita ni desconecta otros equipos de la red.
- El script no envía datos personales por internet. Hace una prueba de conexión (ping) a `1.1.1.1` y, si autorizas buscar memoria compatible, envía el modelo del equipo al buscador.

## Privacidad

El informe reemplaza la ruta de tu carpeta personal por `%USERPROFILE%`, pero puede incluir nombres de archivos, programas, tareas y extensiones. Revísalo antes de compartirlo. La lista de equipos de tu red y los nombres de los administradores y de los perfiles del navegador se muestran solo en pantalla: el informe guarda la cantidad. Git ignora la carpeta `informes` para no publicarla por accidente.

Si usas Claude Code, Claude lee el informe para explicártelo, así que su contenido se procesa en los servicios de Anthropic. Para que nada salga de tu equipo, usa solo `Iniciar.bat`.

## Reportar un problema

Abre un *issue* con la versión de Windows, el modelo del equipo y el mensaje de error. No adjuntes el informe completo sin revisarlo.

## Apoya este proyecto

SafePC-CheckUP es gratis y está completo para todas las personas. Si te sirvió, puedes apoyar su desarrollo con una donación voluntaria en [GitHub Sponsors](https://github.com/sponsors/leonardosilvam76). Donar no desbloquea funciones ni incluye soporte.

## Licencia y titularidad

Copyright (c) 2026 Leonardo César Silva Muñoz ([leonardosilvam76](https://github.com/leonardosilvam76)).

Se distribuye con la [licencia MIT](LICENSE): puedes usarlo, modificarlo y compartirlo si conservas el aviso de titularidad y la licencia. Se entrega sin garantía.
