#Requires -Version 5.1
<#
.SYNOPSIS
    SafePC-CheckUP: diagnostica un equipo con Windows y propone mejoras, una por una.
.DESCRIPTION
    Primero solo lee. Después explica cada cambio posible y lo ejecuta únicamente
    si la persona escribe SI. No existe una opción para aceptar todo a la vez.
.PARAMETER SoloRevisar
    Muestra el diagnóstico y los cambios posibles, sin ejecutar ninguno.
.PARAMETER SinArchivosGrandes
    Omite la búsqueda de archivos de más de 500 MB, que puede tardar varios minutos.
.PARAMETER InformeFinal
    Después de reiniciar, completa el informe final con el tiempo de arranque. No cambia nada.
.NOTES
    Versión 1.10 (diciembre de 2026). Los cambios de cada versión están en CHANGELOG.md.
    Copyright (c) 2026 Leonardo César Silva Muñoz (github.com/leonardosilvam76).
    Licencia MIT. Consulta el archivo LICENSE.
#>
[CmdletBinding()]
param(
    [switch]$SoloRevisar,
    [switch]$SinArchivosGrandes,
    [switch]$InformeFinal
)

# Una política de la organización puede limitar PowerShell. En ese caso el script no puede funcionar.
if ("$($ExecutionContext.SessionState.LanguageMode)" -ne 'FullLanguage') {
    Write-Host 'La organización que administra este equipo limita PowerShell. SafePC-CheckUP no puede funcionar aquí; consulta a su administrador.'
    return
}

$script:Version = '1.10'
$script:ExtensionesPrecaucion = @()
$script:ModoSoloRevisar = [bool]$SoloRevisar
$script:Informe = New-Object 'System.Collections.Generic.List[string]'
$script:Cambios = New-Object 'System.Collections.Generic.List[object]'
$script:CarpetaInformes = Join-Path $PSScriptRoot 'informes'
$script:PuntoNuevo = $false
$script:RutaInforme = ''

# ---------------------------------------------------------------- Utilidades

function Write-Linea {
    param([string]$Texto = '', [string]$Color = 'Gray')
    # El informe no guarda la ruta personal, que contiene el nombre de usuario.
    $limpio = $Texto
    if ($env:USERPROFILE) {
        $limpio = $limpio -ireplace [regex]::Escape($env:USERPROFILE), '%USERPROFILE%'
    }
    $script:Informe.Add($limpio)
    Write-Host $Texto -ForegroundColor $Color
}

function Write-Titulo {
    param([string]$Texto)
    Write-Linea ''
    Write-Linea "== $Texto ==" 'Cyan'
}

function Format-Tamano {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return '{0:N1} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N0} MB' -f ($Bytes / 1MB) }
    return '{0:N0} KB' -f ($Bytes / 1KB)
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $rol = [Security.Principal.WindowsBuiltInRole]::Administrator
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole($rol)
}

function Test-ConsolaInteractiva {
    return ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected)
}

function Get-Incompatibilidad {
    # Devuelve el motivo si este Windows no es compatible. Vacío si se puede usar.
    param($Sistema)
    $build = 0
    [void][int]::TryParse(("$($Sistema.Version)" -split '\.')[2], [ref]$build)
    if ([int]$Sistema.ProductType -ne 1) { return 'Windows Server no tiene los puntos de restauración que esta herramienta usa para reparar con seguridad.' }
    if ($build -lt 14393) { return 'Se necesita Windows 10 versión 1607 o posterior, o Windows 11.' }
    return ''
}

function Get-EspacioLibre {
    return (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace
}

function Get-ArchivosSeguro {
    # Recorre carpetas sin entrar en enlaces ni uniones, para no salir de la raíz.
    param([Parameter(Mandatory)][string]$Raiz)
    $pendientes = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $pendientes.Push((New-Object IO.DirectoryInfo $Raiz))
    $enlace = [IO.FileAttributes]::ReparsePoint
    while ($pendientes.Count -gt 0) {
        $carpeta = $pendientes.Pop()
        try { $elementos = $carpeta.GetFileSystemInfos() } catch { continue }
        foreach ($e in $elementos) {
            if (($e.Attributes -band $enlace) -eq $enlace) { continue }
            if ($e -is [IO.DirectoryInfo]) { $pendientes.Push($e) } else { $e }
        }
    }
}

function Invoke-Programa {
    param([string]$Ruta, [string[]]$Argumentos, [int[]]$CodigosCorrectos = @(0))
    $p = Start-Process -FilePath $Ruta -ArgumentList $Argumentos -NoNewWindow -Wait -PassThru
    if ($CodigosCorrectos -notcontains $p.ExitCode) {
        throw "$Ruta terminó con el código $($p.ExitCode)."
    }
}

# ------------------------------------------------------------- Autorización

function Confirm-Cambio {
    # Única puerta de entrada a los cambios. Todo lo que no sea SI significa no.
    if ($script:ModoSoloRevisar) { return $false }
    if (-not (Test-ConsolaInteractiva)) { return $false }
    $respuesta = Read-Host 'Escribe SI para autorizar, o presiona Enter para omitir'
    return (@('SI', "S$([char]0xCD)") -contains "$respuesta".Trim())
}

function Invoke-Cambio {
    param(
        [Parameter(Mandatory)][string]$Titulo,
        [Parameter(Mandatory)][string]$QueHace,
        [Parameter(Mandatory)][string]$Riesgo,
        [Parameter(Mandatory)][string]$Deshacer,
        [Parameter(Mandatory)][scriptblock]$Accion,
        [bool]$NecesitaAdmin = $false,
        [bool]$EsAdmin = $false,
        [bool]$SoloAbrePagina = $false,
        [string]$Nota = ''
    )
    Write-Linea ''
    Write-Linea "--- $Titulo ---" 'Yellow'
    Write-Linea "Qué hace:   $QueHace"
    Write-Linea "Riesgo:     $Riesgo"
    Write-Linea "Deshacer:   $Deshacer"

    if ($script:ModoSoloRevisar) {
        $estado = 'No ejecutado (modo solo revisar)'
    }
    elseif ($NecesitaAdmin -and -not $EsAdmin) {
        $estado = 'Omitido (requiere permisos de administrador)'
    }
    elseif (-not (Confirm-Cambio)) {
        $estado = 'Omitido (sin autorización)'
    }
    else {
        try {
            $detalle = & $Accion
            $estado = 'Hecho'
            if ($detalle) { $estado = "Hecho: $($detalle -join ' ')" }
            if ("$detalle" -like 'Aviso:*') { $estado = "$detalle" }
            if ($SoloAbrePagina) { $estado = 'Página abierta (los ajustes los hace la persona)' }
        }
        catch { $estado = "Error: $($_.Exception.Message)" }
        if ($Nota) { $estado = "$estado $Nota" }
    }
    $color = 'Gray'
    if ($estado -like 'Hecho*') { $color = 'Green' }
    if ($estado -like 'Error*') { $color = 'Red' }
    if ($estado -like 'Aviso*') { $color = 'Yellow' }
    Write-Linea "Resultado:  $estado" $color
    $script:Cambios.Add([pscustomobject]@{ Cambio = $Titulo; Resultado = $estado })
}

# ------------------------------------------------- Diagnóstico (solo lectura)

function Show-Equipo {
    Write-Titulo 'Equipo'
    $os = Get-CimInstance Win32_OperatingSystem
    $pc = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $nombre = Get-NombreEquipo
    if ($nombre -ne "$($pc.Manufacturer) $($pc.Model)".Trim() -and $pc.Manufacturer -notmatch 'Lenovo') { $nombre = "equipo armado | placa: $nombre" }
    Write-Linea "Modelo:       $nombre"
    Write-Linea "Windows:      $($os.Caption) ($($os.Version))"
    Write-Linea "Procesador:   $($cpu.Name)"
    Write-Linea ('Memoria:      {0:N1} GB disponibles de {1:N1} GB' -f `
        ($os.FreePhysicalMemory / 1MB), ($os.TotalVisibleMemorySize / 1MB))
}

function Get-LetrasReales {
    # Letras con una partición en un disco del equipo. Las unidades virtuales, como Google Drive, no tienen.
    return @(Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter } | ForEach-Object { "$($_.DriveLetter):" })
}

function Get-OtrasUnidades {
    # Unidades fijas distintas de la de Windows. Virtual indica que no es un disco del equipo.
    $reales = @(Get-LetrasReales)
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        $letra = $d.Name.TrimEnd('\')
        if ("$($d.DriveType)" -ne 'Fixed' -or -not $d.IsReady -or $letra -eq $env:SystemDrive) { continue }
        [pscustomobject]@{ Nombre = $d.Name; Libre = [double]$d.AvailableFreeSpace; Total = [double]$d.TotalSize
            Virtual = ($reales.Count -gt 0 -and $reales -notcontains $letra) }
    }
}

function Get-DetalleDiscos {
    # Contadores propios del disco. Requieren administrador y no todos los discos los entregan.
    foreach ($d in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        $c = $null
        try { $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { continue }
        if (-not $c) { continue }
        $temperatura = $null; if ([int]$c.Temperature -gt 0) { $temperatura = [int]$c.Temperature }
        $desgaste = $null; if ($null -ne $c.Wear -and "$($d.MediaType)" -ne 'HDD') { $desgaste = [int]$c.Wear }
        $horas = $null; if ([double]$c.PowerOnHours -gt 0) { $horas = [double]$c.PowerOnHours }
        [pscustomobject]@{ Nombre = "$($d.FriendlyName)"; Temperatura = $temperatura; Desgaste = $desgaste; Horas = $horas; Errores = [double]$c.ReadErrorsUncorrected + [double]$c.WriteErrorsUncorrected }
    }
}

function Format-DetalleDisco {
    param($Detalle)
    $t = 'no informada'; if ($null -ne $Detalle.Temperatura) { $t = "$($Detalle.Temperatura) °C" }
    $w = 'no informado'; if ($null -ne $Detalle.Desgaste) { $w = "$($Detalle.Desgaste) %" }
    $h = 'no informadas'; if ($null -ne $Detalle.Horas) { $h = '{0:N0}' -f $Detalle.Horas }
    return "$($Detalle.Nombre) | temperatura: $t | desgaste: $w | horas de uso: $h | errores sin corregir: $($Detalle.Errores)"
}

function Show-Discos {
    param([bool]$EsAdmin)
    Write-Titulo 'Disco'
    $d = New-Object IO.DriveInfo $env:SystemDrive
    $pct = 100 * $d.AvailableFreeSpace / $d.TotalSize
    Write-Linea ('Espacio libre: {0} de {1} ({2:N0} %)' -f `
        (Format-Tamano $d.AvailableFreeSpace), (Format-Tamano $d.TotalSize), $pct)
    if ($pct -lt 15) { Write-Linea 'Queda poco espacio libre.' 'Yellow' }
    foreach ($u in @(Get-OtrasUnidades)) {
        if ($u.Virtual) { Write-Linea "Unidad virtual o en la nube: $($u.Nombre) No es un disco de este equipo."; continue }
        Write-Linea ('Otra unidad: {0} {1} libres de {2} ({3:N0} %)' -f $u.Nombre, (Format-Tamano $u.Libre), (Format-Tamano $u.Total), (100 * $u.Libre / $u.Total))
    }
    foreach ($f in @(Get-PhysicalDisk)) {
        Write-Linea "$($f.FriendlyName) | $($f.MediaType) | estado: $($f.HealthStatus)"
        if ("$($f.HealthStatus)" -ne 'Healthy') {
            Write-Linea 'Respalda tus archivos antes de seguir: Windows no reporta este disco como sano.' 'Red'
        }
    }
    foreach ($x in @(Get-DetalleDiscos)) { Write-Linea "  $(Format-DetalleDisco $x)" }
    if (-not $EsAdmin) { Write-Linea 'El desgaste, la temperatura y los errores del disco requieren permisos de administrador.' }
}

function Get-ConsejoArchivo {
    param([string]$Ruta)
    $nombre = ($Ruta -split '[\\/]')[-1]
    if (@('pagefile.sys', 'swapfile.sys') -contains $nombre) { return 'No borrar: memoria virtual de Windows' }
    if ($nombre -eq 'hiberfil.sys') { return 'No borrar a mano: usa la opción de hibernación' }
    if ($nombre -match '\.(vhd|vhdx|vmdk|vdi)$') { return 'No borrar a mano: disco de una máquina virtual' }
    if ($Ruta -match '\\\$Recycle\.Bin\\') { return 'Está en la Papelera: se libera al vaciarla' }
    if ($Ruta -match '^[A-Za-z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData)\\' -or $Ruta -match '\\AppData\\') {
        return 'No borrar a mano: pertenece a Windows o a un programa'
    }
    return 'Revisar: decide tú si lo necesitas'
}

function Get-CarpetaPrincipal {
    # C:\Juegos\x\y -> C:\Juegos | C:\Users\Ana\Downloads\x -> C:\Users\Ana\Downloads
    param([string]$Ruta)
    $partes = $Ruta.Split('\')
    if ($partes.Count -le 2) { return '' }
    if ($partes[1] -eq 'Users') {
        if ($partes.Count -le 4) { return '' }
        return ($partes[0..3] -join '\')
    }
    return "$($partes[0])\$($partes[1])"
}

function Get-ConsejoCarpeta {
    param([string]$Ruta)
    if ($Ruta -match '\\\$Recycle\.Bin$') { return 'Es la Papelera' }
    if ($Ruta -match '^[A-Za-z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData|Recovery|System Volume Information|\$.*)$' -or $Ruta -match '\\AppData$') {
        return 'No borrar a mano: pertenece a Windows o a programas'
    }
    return 'Revisar: decide tú qué conservar'
}

function Show-ArchivosGrandes {
    Write-Titulo 'Qué ocupa el espacio'
    Write-Linea 'Buscando. Puede tardar varios minutos.'
    # Además del disco de Windows, revisa otros discos del equipo si les queda poco espacio.
    $raices = @("$env:SystemDrive\") + @(Get-OtrasUnidades | Where-Object { -not $_.Virtual -and $_.Libre / $_.Total -lt 0.15 } | ForEach-Object { $_.Nombre })
    foreach ($raiz in $raices) {
        $carpetas = @{}; $grandes = New-Object 'System.Collections.Generic.List[object]'
        Get-ArchivosSeguro $raiz | ForEach-Object {
            $principal = Get-CarpetaPrincipal $_.FullName
            if ($principal) { $carpetas[$principal] = [double]$carpetas[$principal] + $_.Length }
            if ($_.Length -gt 500MB) { $grandes.Add($_) }
        }
        Write-Linea ''
        Write-Linea "Carpetas de $raiz que más ocupan:"
        $lista = @($carpetas.GetEnumerator() | Where-Object { $_.Value -ge 1GB } | Sort-Object Value -Descending | Select-Object -First 12)
        if ($lista.Count -eq 0) { Write-Linea '  Ninguna supera 1 GB.' }
        foreach ($c in $lista) { Write-Linea "  $(Format-Tamano $c.Value) | $($c.Key) | $(Get-ConsejoCarpeta $c.Key)" }
        Write-Linea ''
        Write-Linea "Archivos de más de 500 MB en ${raiz}:"
        if ($grandes.Count -eq 0) { Write-Linea '  No se encontraron.' }
        foreach ($a in @($grandes | Sort-Object Length -Descending | Select-Object -First 20)) {
            Write-Linea "$(Format-Tamano $a.Length) | $($a.FullName)"
            Write-Linea "    $(Get-ConsejoArchivo $a.FullName)" 'DarkGray'
        }
    }
    Write-Linea 'Los tamaños son aproximados. Esta herramienta no borra ninguno de estos archivos.'
}

function Get-ConsejoPrograma {
    param([string]$Nombre)
    if ($Nombre -match '^(msedge|chrome|brave|opera|vivaldi|firefox)$') { return 'Cierra pestañas y extensiones que no uses, y activa el ahorro de memoria del navegador' }
    if ($Nombre -match '^(svchost|explorer|dwm|csrss|lsass|services|System|Registry|Memory Compression|SearchApp|SearchHost|StartMenuExperienceHost|vmmem.*)$') { return 'No cerrar: parte de Windows' }
    if ($Nombre -match '^(MsMpEng|ekrn|egui|avast.*|avg.*|avp|bdservicehost|mbam.*|mcshield)$') { return 'No cerrar: antivirus' }
    return ''
}

function Show-Memoria {
    Write-Titulo 'Programas que más memoria usan (aproximado)'
    Get-Process | Group-Object ProcessName | ForEach-Object {
        [pscustomobject]@{ Nombre = $_.Name; Bytes = ($_.Group | Measure-Object WorkingSet64 -Sum).Sum }
    } | Sort-Object Bytes -Descending | Select-Object -First 8 | ForEach-Object {
        $consejo = Get-ConsejoPrograma $_.Nombre
        if ($consejo) { $consejo = " | $consejo" }
        Write-Linea "$(Format-Tamano $_.Bytes) | $($_.Nombre)$consejo"
    }
    Write-Linea 'La memoria compartida se cuenta en cada proceso: el uso real de un navegador suele ser menor.'
}

function Get-Arranques {
    # Requiere administrador. Windows registra cada medición minutos después de encender.
    param([int]$Cantidad = 1, [datetime]$Desde = [datetime]::MinValue)
    $filtro = @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 }
    if ($Desde -gt [datetime]::MinValue) { $filtro.StartTime = $Desde }
    foreach ($ev in @(Get-WinEvent -FilterHashtable $filtro -MaxEvents $Cantidad -ErrorAction SilentlyContinue)) {
        $datos = @{}
        ([xml]$ev.ToXml()).Event.EventData.Data | ForEach-Object { $datos[$_.Name] = $_.'#text' }
        [pscustomobject]@{
            Fecha = $ev.TimeCreated.ToString('o')
            Escritorio = [math]::Round([double]$datos['MainPathBootTime'] / 1000)
            Total = [math]::Round([double]$datos['BootTime'] / 1000)
        }
    }
}

function Format-Arranque {
    param($Arranque)
    return ('{0:dd-MM-yyyy HH:mm} | escritorio: {1} s | total: {2} s' -f [datetime]$Arranque.Fecha,
        $Arranque.Escritorio, $Arranque.Total)
}

function Get-ValoresRegistro {
    # Lee todos los valores de una clave. Raiz: HKCU o HKLM. Solo lectura.
    param([string]$Raiz, [string]$Clave)
    $base = [Microsoft.Win32.Registry]::CurrentUser; if ($Raiz -eq 'HKLM') { $base = [Microsoft.Win32.Registry]::LocalMachine }
    $valores = @{}
    $abierta = $base.OpenSubKey($Clave)
    if ($abierta) {
        try { foreach ($n in $abierta.GetValueNames()) { if ($n) { $valores[$n] = $abierta.GetValue($n) } } } finally { $abierta.Close() }
    }
    return $valores
}

function Set-ValorBinario {
    param([string]$Raiz, [string]$Clave, [string]$Nombre, [byte[]]$Valor)
    $completa = 'HKEY_CURRENT_USER'; if ($Raiz -eq 'HKLM') { $completa = 'HKEY_LOCAL_MACHINE' }
    [Microsoft.Win32.Registry]::SetValue("$completa\$Clave", $Nombre, $Valor, [Microsoft.Win32.RegistryValueKind]::Binary)
}

function Get-TipoInicio {
    # Clasifica por nombre y comando. Solo se ofrece desactivar lo Opcional y lo de Nube.
    param([string]$Texto)
    $mantener = 'SecurityHealth|egui|ESET|Avast|AVG|Kaspersky|Norton|McAfee|Bitdefender|Malwarebytes|Realtek|RtkAud|RAVCpl|SysTrayApp|IDT\\|Synaptics|ETDCtrl|NVIDIA|igfx|Radeon|AMDNoise|Waves|Dolby|Nahimic'
    $nube = 'OneDrive|GoogleDriveFS|Dropbox|iCloudDrive|MEGAsync'
    $opcional = 'EdgeAutoLaunch|ChromeAutoLaunch|BraveSoftware|Opera|Teams|Skype|Spotify|Discord|Steam|EpicGames|EADM|EADesktop|Battle\.net|GogGalaxy|Zoom|Slack|Telegram|WhatsApp|' +
        'uTorrent|BitTorrent|qBittorrent|Adobe|AcroTray|iTunesHelper|CCleaner|BlueStacks|EPLTarget|EPPCCMON|EEventManager|E_YATI|HP ?Smart|CanonQuickMenu|Cortana|jusched'
    if ($Texto -match $mantener) { return 'Mantener' }
    if ($Texto -match $nube) { return 'Nube' }
    if ($Texto -match $opcional) { return 'Opcional' }
    return 'Revisar'
}

function Get-NombreInicio {
    param([string]$Nombre)
    if ($Nombre -like 'EPLTarget*') { return 'Epson: monitor de la impresora (EPLTarget)' }
    if ($Nombre -eq 'EPPCCMON') { return 'Epson: programa auxiliar (EPPCCMON)' }
    if ($Nombre -eq 'EEventManager') { return 'Epson Event Manager: botones del escáner (EEventManager)' }
    if ($Nombre -like 'GoogleChromeAutoLaunch*') { return 'Google Chrome: apertura automática' }
    if ($Nombre -like 'MicrosoftEdgeAutoLaunch*') { return 'Microsoft Edge: apertura automática' }
    if ($Nombre -eq 'GoogleDriveFS') { return 'Google Drive (GoogleDriveFS)' }
    if ($Nombre -eq 'egui') { return 'ESET (egui)' }
    if ($Nombre -eq 'SecurityHealth') { return 'Seguridad de Windows (SecurityHealth)' }
    return $Nombre
}

function Get-ProgramasInicio {
    # Programas de las claves Run y si están activos, igual que en el Administrador de tareas.
    $run = 'Software\Microsoft\Windows\CurrentVersion\Run'
    $aprobado = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $origenes = @(@('HKCU', $run, "$aprobado\Run"), @('HKLM', $run, "$aprobado\Run"),
        @('HKLM', 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', "$aprobado\Run32"))
    foreach ($o in $origenes) {
        $valores = Get-ValoresRegistro $o[0] $o[1]
        $estados = Get-ValoresRegistro $o[0] $o[2]
        foreach ($n in @($valores.Keys | Sort-Object)) {
            $estado = @($estados[$n])
            # Un primer byte impar (03) significa desactivado.
            $activo = -not ($estado.Count -gt 0 -and $null -ne $estado[0] -and ([int]$estado[0] % 2) -eq 1)
            [pscustomobject]@{ Nombre = $n; Activo = $activo; Tipo = Get-TipoInicio "$n $($valores[$n])"; Raiz = $o[0]; Clave = $o[2] }
        }
    }
}

function Disable-ProgramaInicio {
    # Mismo método del Administrador de tareas: no borra el programa ni su entrada.
    param($Programa)
    $valor = New-Object byte[] 12; $valor[0] = 3
    Set-ValorBinario $Programa.Raiz $Programa.Clave $Programa.Nombre $valor
    $leido = @((Get-ValoresRegistro $Programa.Raiz $Programa.Clave)[$Programa.Nombre])
    if ($leido.Count -eq 0 -or [int]$leido[0] -ne 3) { throw 'Windows no guardó el cambio.' }
    return 'no se abrirá en el próximo inicio.'
}

function Show-Inicio {
    param([bool]$EsAdmin)
    Write-Titulo 'Arranque: programas que se abren con Windows'
    $lista = @(Get-ProgramasInicio)
    Write-Linea "Programas que se abren solos: $(@($lista | Where-Object { $_.Activo }).Count) activos, $(@($lista | Where-Object { -not $_.Activo }).Count) desactivados."
    $explica = @{ Mantener = 'mantener: seguridad, audio o driver'; Nube = 'opcional: sincroniza archivos y usa internet'
        Opcional = 'opcional: ábrelo solo cuando lo necesites'; Revisar = 'revisar: decide tú si lo necesitas' }
    foreach ($p in @($lista | Sort-Object @{ e = { -not $_.Activo } }, Tipo, Nombre)) {
        $estado = 'activo'; if (-not $p.Activo) { $estado = 'desactivado' }
        Write-Linea "  $(Get-NombreInicio $p.Nombre) | $estado | $($explica[$p.Tipo])"
    }
    foreach ($c in @(Get-CimInstance Win32_StartupCommand | Where-Object { "$($_.Location)" -match '^(Common )?Startup$' } | Group-Object Name)) {
        Write-Linea "  $($c.Name) | carpeta Inicio | $($explica['Revisar'])"
    }
    if (-not $EsAdmin) { Write-Linea 'El tiempo de arranque requiere permisos de administrador.'; return }
    $arranques = @(Get-Arranques 3)
    if ($arranques.Count -eq 0) { Write-Linea 'Windows no tiene mediciones de arranque guardadas.' }
    foreach ($a in $arranques) { Write-Linea (Format-Arranque $a) }
}

# ---------------------------------------------------------------- Red

function Measure-Latencia {
    # Envía 5 avisos (ping). Devuelve el promedio en ms y cuántos se perdieron.
    param([string]$Destino)
    $tiempos = @(); $perdidos = 0
    $ping = New-Object Net.NetworkInformation.Ping
    try {
        for ($i = 0; $i -lt 5; $i++) {
            try {
                $respuesta = $ping.Send($Destino, 1000)
                if ("$($respuesta.Status)" -eq 'Success') { $tiempos += [double]$respuesta.RoundtripTime } else { $perdidos++ }
            }
            catch { $perdidos++ }
        }
    }
    finally { $ping.Dispose() }
    $promedio = $null; if ($tiempos.Count -gt 0) { $promedio = [math]::Round(($tiempos | Measure-Object -Average).Average) }
    return [pscustomobject]@{ Promedio = $promedio; Perdidos = $perdidos }
}

function Get-RedActiva {
    # Conexión que Windows usa para salir a internet.
    $ruta = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { [int]$_.RouteMetric + [int]$_.InterfaceMetric } | Select-Object -First 1
    if (-not $ruta) { return }
    $adaptador = Get-NetAdapter -InterfaceIndex $ruta.InterfaceIndex -ErrorAction SilentlyContinue
    $ip = Get-NetIPAddress -InterfaceIndex $ruta.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
    $perfil = Get-NetConnectionProfile -InterfaceIndex $ruta.InterfaceIndex -ErrorAction SilentlyContinue | Select-Object -First 1
    return [pscustomobject]@{
        Indice = $ruta.InterfaceIndex; Router = "$($ruta.NextHop)"; Adaptador = "$($adaptador.Name)"; Descripcion = "$($adaptador.InterfaceDescription)"
        EsWifi = ([int]$adaptador.NdisPhysicalMedium -eq 9 -or "$($adaptador.PhysicalMediaType)" -match '802\.11'); Enlace = [double]$adaptador.ReceiveLinkSpeed
        Virtual = [bool]$adaptador.Virtual; Ip = "$($ip.IPAddress)"; Prefijo = [int]$ip.PrefixLength; Categoria = "$($perfil.NetworkCategory)"
    }
}

function Get-TextoWifi { return (@(netsh.exe wlan show interfaces 2>$null) -join "`n") }

function Get-DatosWifi {
    # No lee ni guarda el nombre de la red ni su clave.
    param([string]$Texto)
    $datos = [pscustomobject]@{ Senal = $null; Banda = ''; Canal = $null }
    if ($Texto -match ':\s*(\d{1,3})\s?%') { $datos.Senal = [int]$Matches[1] }
    if ($Texto -match '(?m)^\s*(Canal|Channel)\s*:\s*(\d+)') { $datos.Canal = [int]$Matches[2] }
    if ($Texto -match '(?m):\s*(2[.,]4|5|6) ?GHz') { $datos.Banda = ($Matches[1] -replace ',', '.') + ' GHz' }
    elseif ($null -ne $datos.Canal) { $datos.Banda = '5 GHz'; if ($datos.Canal -le 14) { $datos.Banda = '2.4 GHz' } }
    return $datos
}

function Measure-Trafico {
    # Tráfico de este equipo durante unos segundos, en Mbps.
    param([int]$Indice, [int]$Segundos = 5)
    $a = Get-NetAdapter -InterfaceIndex $Indice -ErrorAction SilentlyContinue | Get-NetAdapterStatistics -ErrorAction SilentlyContinue
    if (-not $a) { return }
    $reloj = [Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Seconds $Segundos
    $b = Get-NetAdapter -InterfaceIndex $Indice | Get-NetAdapterStatistics
    $s = $reloj.Elapsed.TotalSeconds
    return [pscustomobject]@{ Baja = 8 * ([double]$b.ReceivedBytes - [double]$a.ReceivedBytes) / $s / 1e6; Sube = 8 * ([double]$b.SentBytes - [double]$a.SentBytes) / $s / 1e6 }
}

function Test-IpLocal { param([string]$Ip) return [bool]($Ip -match '^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|0\.0\.0\.0|::1?$|fe80|f[cd])') }

function Get-ProgramasConectados {
    # Programas de este equipo con conexiones abiertas hacia internet.
    $nombres = @{}; Get-Process | ForEach-Object { $nombres[[int]$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Where-Object { -not (Test-IpLocal $_.RemoteAddress) } |
        ForEach-Object { $n = $nombres[[int]$_.OwningProcess]; if ($n) { $n } } | Group-Object | Sort-Object Count -Descending | Select-Object -First 8
}

function Get-ProgramasAnchoBanda {
    # Programas abiertos que suelen descargar o subir archivos en segundo plano.
    Get-Process | Where-Object { $_.ProcessName -match '^(OneDrive|GoogleDriveFS|Dropbox|MEGAsync|iCloudDrive|qbittorrent|uTorrent|BitTorrent|utweb|steam|EpicGamesLauncher|EADesktop|Battle\.net)$' } |
        ForEach-Object { $_.ProcessName } | Sort-Object -Unique
}

function Get-ConsejosRed {
    param($Red, $Wifi, $Local, $Internet, [string[]]$Programas, [bool]$Portatil)
    if ($Red.EsWifi) {
        if (-not $Portatil) { 'Este es un equipo de escritorio con WiFi: un cable de red al router suele ser más rápido y estable, y deja el WiFi libre para los demás.' }
        if ($Wifi.Banda -eq '2.4 GHz') { 'Está en la banda de 2.4 GHz, más lenta y congestionada. Si tu router tiene 5 GHz y está cerca, conéctate a esa red.' }
        if ($null -ne $Wifi.Senal -and $Wifi.Senal -lt 60) { 'La señal WiFi es débil: acerca el equipo al router, evita obstáculos o usa cable.' }
    }
    elseif ($Red.Enlace -gt 0 -and $Red.Enlace -lt 500e6 -and -not $Red.Virtual) { 'El cable está conectado a menos de 1 Gbps. Si contrataste más de 100 Mbps, prueba con otro cable (Cat 5e o superior) u otro puerto del router.' }
    $localMal = $Local.Perdidos -gt 0 -or ($null -ne $Local.Promedio -and $Local.Promedio -gt 20)
    if ($localMal -and $null -ne $Local.Promedio) { 'La conexión con el router es lenta o pierde datos: el problema está dentro de tu casa u oficina (señal, cable o router). Reinicia el router.' }
    elseif ($null -eq $Internet.Promedio) { 'No hubo respuesta de internet a la prueba. Algunas redes la bloquean: si navegas bien, no es un problema.' }
    elseif ($Internet.Perdidos -gt 0 -or $Internet.Promedio -gt 100) { 'El router responde bien, pero internet no: puede haber un equipo descargando o un problema del proveedor.' }
    if ($Programas.Count -gt 0) { "Pausa cuando necesites más velocidad: $($Programas -join ', '). Pueden subir o descargar archivos en segundo plano." }
    'Para saber cuánto consume cada equipo o limitarlo, usa la página o la app del router. Desde un PC solo se puede medir su propio consumo.'
}

function Show-Red {
    Write-Titulo 'Red e internet'
    $red = Get-RedActiva
    if (-not $red) { Write-Linea 'No hay una conexión a internet activa.' 'Yellow'; return }
    $tipo = 'cable'; if ($red.EsWifi) { $tipo = 'WiFi' }; if ($red.Virtual) { $tipo = 'virtual o VPN' }
    Write-Linea ('Conexión: {0} | velocidad del enlace: {1:N0} Mbps' -f $tipo, ($red.Enlace / 1e6))
    $wifi = [pscustomobject]@{ Senal = $null; Banda = ''; Canal = $null }
    if ($red.EsWifi) {
        $wifi = Get-DatosWifi (Get-TextoWifi)
        if ($null -eq $wifi.Senal) { Write-Linea 'Señal WiFi: no disponible. Windows 11 puede pedir activar la ubicación para mostrarla.' }
        else { Write-Linea "Señal WiFi: $($wifi.Senal) % | banda: $($wifi.Banda) | canal: $($wifi.Canal)" }
    }
    $local = Measure-Latencia $red.Router; $internet = Measure-Latencia '1.1.1.1'
    foreach ($x in @(@('router', $local), @('internet', $internet))) {
        $texto = 'sin respuesta'; if ($null -ne $x[1].Promedio) { $texto = "$($x[1].Promedio) ms" }
        Write-Linea "Respuesta de $($x[0]): $texto | perdidos: $($x[1].Perdidos) de 5"
    }
    $trafico = Measure-Trafico $red.Indice
    if ($trafico) { Write-Linea ('Uso de este equipo ahora: baja {0:N1} Mbps | sube {1:N1} Mbps' -f $trafico.Baja, $trafico.Sube) }
    $conectados = @(Get-ProgramasConectados)
    if ($conectados.Count -gt 0) { Write-Linea "Programas con conexiones a internet: $(($conectados | ForEach-Object { "$($_.Name) ($($_.Count))" }) -join ', ')" }
    Write-Linea 'Consejos para liberar ancho de banda:'
    foreach ($c in @(Get-ConsejosRed $red $wifi $local $internet @(Get-ProgramasAnchoBanda) (Test-Portatil))) { Write-Linea "  - $c" }
}

function Get-DireccionesRed {
    # Direcciones de la red local. Solo para redes de hasta 254 equipos.
    param([string]$Ip, [int]$Prefijo)
    if ($Prefijo -lt 24 -or $Prefijo -gt 30) { return }
    $bytes = ([Net.IPAddress]::Parse($Ip)).GetAddressBytes()
    $tamano = [int][math]::Pow(2, 32 - $Prefijo); $inicio = [int]([math]::Floor($bytes[3] / $tamano) * $tamano)
    for ($i = $inicio + 1; $i -lt $inicio + $tamano - 1; $i++) { "$($bytes[0]).$($bytes[1]).$($bytes[2]).$i" }
}

function Get-NotaMac {
    # Los teléfonos suelen usar una dirección privada, que cambia y no revela el fabricante.
    param([string]$Mac)
    if ($Mac -match '^.[26AEae]') { return 'dirección privada, típica de teléfonos' }
    return ''
}

function Find-EquiposRed {
    param($Red)
    $direcciones = @(Get-DireccionesRed $Red.Ip $Red.Prefijo)
    if ($direcciones.Count -eq 0) { throw 'La red es demasiado grande para revisarla. Usa la página del router.' }
    $tareas = @($direcciones | ForEach-Object { (New-Object Net.NetworkInformation.Ping).SendPingAsync($_, 1500) })
    try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]$tareas, 8000) } catch { Write-Verbose 'Algunas direcciones no respondieron.' }
    $vecinos = @(Get-NetNeighbor -InterfaceIndex $Red.Indice -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $direcciones -contains $_.IPAddress -and "$($_.State)" -notin @('Unreachable', 'Incomplete') -and $_.LinkLayerAddress -notmatch '^(00-?){6}$|^(FF-?){6}$' })
    Write-Host ''
    Write-Host 'Equipos encontrados (esta lista solo se muestra en pantalla):'
    Write-Host "  $($Red.Ip) | este equipo"
    foreach ($v in @($vecinos | Sort-Object { [int]($_.IPAddress -split '\.')[3] })) {
        $nombre = 'sin nombre'
        if ($v.IPAddress -eq $Red.Router) { $nombre = 'router' }
        else {
            try { $consulta = [Net.Dns]::GetHostEntryAsync($v.IPAddress); if ($consulta.Wait(1500)) { $nombre = $consulta.Result.HostName } } catch { $nombre = 'sin nombre' }
        }
        $nota = Get-NotaMac $v.LinkLayerAddress; if ($nota) { $nota = " | $nota" }
        Write-Host "  $($v.IPAddress) | $nombre | $($v.LinkLayerAddress)$nota"
    }
    Write-Host 'Compara la lista con tus teléfonos, televisores, consolas y cámaras. Algunos equipos en reposo pueden no aparecer.'
    Write-Host 'Si hay uno que no reconoces, cambia la clave del WiFi desde el router: eso desconecta a todos.'
    return "$($vecinos.Count + 1) equipos encontrados, contando este. La lista no se guarda en el informe."
}

function Get-FabricanteAudio {
    param([string]$IdDispositivo)
    $fabricantes = @{
        '10EC' = 'Realtek'; '111D' = 'IDT'; '8384' = 'SigmaTel'; '14F1' = 'Conexant'
        '1013' = 'Cirrus Logic'; '1102' = 'Creative'; '1106' = 'VIA'; '11D4' = 'Analog Devices'
    }
    if ($IdDispositivo -match 'VEN_([0-9A-Fa-f]{4})') { return $fabricantes[$Matches[1].ToUpper()] }
}

function Show-Drivers {
    Write-Titulo 'Drivers'
    $malos = @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 })
    if ($malos.Count -eq 0) { Write-Linea 'Windows no reporta dispositivos con errores.' 'Green' }
    foreach ($m in $malos) { Write-Linea "$($m.Name) | código $($m.ConfigManagerErrorCode)" 'Yellow' }

    $audio = @(Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceID -like 'HDAUDIO\*' })
    foreach ($a in $audio) {
        Write-Linea "Audio: $($a.DeviceName) | $($a.DriverProviderName) $($a.DriverVersion)"
        $marca = Get-FabricanteAudio $a.DeviceID
        if ($marca -and $a.DriverProviderName -like 'Microsoft*') {
            Write-Linea "El chip es $marca, pero usa el driver genérico de Microsoft." 'Yellow'
            Write-Linea 'Solo si suena mal o bajo: revisa antes el volumen, la salida elegida y el sonido espacial.'
            Write-Linea 'Si sigue igual, busca el driver por modelo en la página oficial del fabricante del equipo.'
            Write-Linea "Identificador: $(($a.DeviceID -split '\\')[1])"
        }
    }
    Write-Linea 'Esta herramienta nunca descarga ni instala drivers.'
}

function Get-ProgramasInstalados {
    $claves = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*')
    Get-ItemProperty -Path $claves -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and -not $_.ParentKeyName } |
        ForEach-Object { "$($_.DisplayName)".Trim() } | Sort-Object -Unique
}

function Get-ProgramasRevisar {
    # Coincidencias por nombre: son señales para revisar, no un diagnóstico de malware.
    param([string[]]$Programas)
    $reglas = @(
        @('\b(Segurazo|SAntivirus|ByteFence|Wave ?Browser|OneLaunch|Web ?Companion|PC Accelerate)\b',
            'Suele instalarse junto con otros programas, sin que la persona lo busque'),
        @('\b(Toolbar|Barra de herramientas)\b', 'Barra para el navegador, normalmente innecesaria'),
        @('\b(Driver (Booster|Updater|Update|Support)|DriverUpdate|PC Optimizer|Registry Cleaner|Advanced SystemCare|SlimCleaner|Reimage|Restoro|Outbyte)\b',
            'Optimizador o actualizador de drivers, normalmente innecesario'),
        @('\b(Adobe Flash Player|Adobe Shockwave|QuickTime|Microsoft Silverlight)\b',
            'Programa antiguo, sin actualizaciones de seguridad'),
        @('\b(ShowMyPC|TeamViewer|AnyDesk|RustDesk|HopToDesk|(Ultra|Tight|Real|Tiger)VNC|VNC (Server|Connect)|LogMeIn|Supremo|Ammyy|Splashtop|Chrome Remote Desktop|RemotePC|Radmin|ScreenConnect)\b',
            'Permite controlar el equipo a distancia: quítalo si no lo usas o no lo instalaste tú')
    )
    foreach ($programa in $Programas) {
        foreach ($regla in $reglas) {
            if ($programa -match $regla[0]) {
                [pscustomobject]@{ Nombre = $programa; Motivo = $regla[1] }
                break
            }
        }
    }
}

function Get-Amenazas {
    # Historial de Microsoft Defender. Con otro antivirus activo puede no estar disponible.
    try { return @(Get-MpThreat -ErrorAction Stop) } catch { return @() }
}

function Test-DefenderActivo {
    try { return [bool](Get-MpComputerStatus -ErrorAction Stop).AntivirusEnabled } catch { return $false }
}

function Get-Antivirus {
    # Antivirus registrados en Windows. El registro no garantiza que estén activos.
    Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue |
        ForEach-Object { $_.displayName } | Sort-Object -Unique
}

function Get-ProgramasGrandes {
    # Tamaño declarado por cada instalador. Puede no incluir los datos del programa.
    $claves = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*')
    Get-ItemProperty -Path $claves -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and [double]$_.EstimatedSize -ge 500KB } |
        Group-Object DisplayName | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name; Bytes = [double]$_.Group[0].EstimatedSize * 1KB } } |
        Sort-Object Bytes -Descending | Select-Object -First 10
}

function Show-ProgramasRevisar {
    param([string[]]$Programas)
    $revisar = @(Get-ProgramasRevisar $Programas)
    Write-Linea "Programas instalados: $($Programas.Count) (sin contar aplicaciones de Microsoft Store)."
    if ($revisar.Count -eq 0) { Write-Linea 'Ninguno coincide con la lista de programas no deseados, obsoletos o de control remoto.' 'Green' }
    foreach ($p in $revisar) { Write-Linea "Revisar: $($p.Nombre) | $($p.Motivo)" 'Yellow' }
    $programasGrandes = @(Get-ProgramasGrandes)
    if ($programasGrandes.Count -gt 0) {
        Write-Linea 'Programas que más ocupan. Desinstala solo los que reconozcas y ya no uses:'
        foreach ($p in $programasGrandes) { Write-Linea "  $(Format-Tamano $p.Bytes) | $($p.Nombre)" }
    }
}

function Show-Seguridad {
    param([string[]]$Programas)
    Write-Titulo 'Programas y seguridad'
    Show-ProgramasRevisar $Programas
    $antivirus = @(Get-Antivirus)
    if ($antivirus.Count -gt 0) { Write-Linea "Antivirus registrado: $($antivirus -join ', ')" }
    else { Write-Linea 'No se encontró un antivirus registrado.' 'Yellow' }
    $amenazas = @(Get-Amenazas)
    foreach ($a in $amenazas) {
        if ($a.IsActive) { Write-Linea "Amenaza activa según Microsoft Defender: $($a.ThreatName)" 'Red' }
        else { Write-Linea "Amenaza anterior, ya no activa según Microsoft Defender: $($a.ThreatName)" }
    }
    if ($amenazas.Count -eq 0) { Write-Linea 'No hay amenazas en el historial disponible de Microsoft Defender.' }
    Write-Linea 'Esta revisión no reemplaza un análisis completo con tu antivirus.'
}

# ------------------------------------------------- Memoria instalada (solo lectura)

function Get-NombreEquipo {
    # Modelo del equipo. Si es armado y no tiene modelo, usa la placa base.
    $pc = Get-CimInstance Win32_ComputerSystem
    $nombre = "$($pc.Manufacturer) $($pc.Model)".Trim()
    if ($nombre -match 'To be filled|System Product Name|System manufacturer|Default string|O\.E\.M' -or -not $pc.Model) {
        $placa = Get-CimInstance Win32_BaseBoard
        return "$($placa.Manufacturer) $($placa.Product)".Trim()
    }
    if ($pc.Manufacturer -match 'Lenovo') {
        # En Lenovo, el nombre comercial está en otro campo.
        $comercial = "$((Get-CimInstance Win32_ComputerSystemProduct).Version)".Trim()
        if ($comercial) { return "$comercial $($pc.Model)" }
    }
    return $nombre
}

function Get-MemoriaFisica {
    $tipos = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
    $formas = @{ 8 = 'DIMM (escritorio)'; 12 = 'SODIMM (notebook)' }
    $modulos = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
        $tipo = $tipos[[int]$_.SMBIOSMemoryType]; if (-not $tipo) { $tipo = 'tipo no informado' }
        $forma = $formas[[int]$_.FormFactor]; if (-not $forma) { $forma = 'formato no informado' }
        [pscustomobject]@{
            Ranura = "$($_.BankLabel) $($_.DeviceLocator)".Trim(); Bytes = [double]$_.Capacity; Tipo = $tipo; Forma = $forma
            Velocidad = [int]$_.Speed; EnUso = [int]$_.ConfiguredClockSpeed
            Marca = "$($_.Manufacturer)".Trim(); Parte = "$($_.PartNumber)".Trim()
        }
    })
    $ranuras = 0; $maximo = [double]0
    foreach ($a in @(Get-CimInstance Win32_PhysicalMemoryArray | Where-Object { $_.Use -eq 3 -or $null -eq $_.Use })) {
        $ranuras += [int]$a.MemoryDevices
        $kb = [double]$a.MaxCapacityEx; if ($kb -le 0) { $kb = [double]$a.MaxCapacity }
        $maximo += $kb * 1KB
    }
    return [pscustomobject]@{
        Modulos = $modulos; Total = [double]($modulos | Measure-Object Bytes -Sum).Sum
        Ranuras = $ranuras; Maximo = $maximo; Soldada = [bool]($modulos | Where-Object { $_.Tipo -like 'LPDDR*' })
    }
}

function Get-ConsejoMemoria {
    # Consejo según la memoria instalada, las ranuras y el máximo que informa el equipo.
    param($Memoria)
    $gb = [math]::Round($Memoria.Total / 1GB)
    if ($gb -le 0) { return 'Windows no entregó los datos de los módulos. Revisa el manual del equipo.' }
    if ($gb -ge 16) { return 'No hace falta ampliarla para uso general ni para IA en la nube.' }
    if ($Memoria.Soldada) { return 'La memoria es de tipo soldado (LPDDR): normalmente no se puede ampliar. Reduce programas abiertos o planifica otro equipo.' }
    $maximo = [math]::Round($Memoria.Maximo / 1GB)
    if ($maximo -gt 0 -and $maximo -le $gb) { return "El equipo informa un máximo de $maximo GB, que ya tiene. Confírmalo en el manual: ese dato a veces es incorrecto." }
    $meta = 16
    if ($maximo -gt 0 -and $maximo -lt 16) { $meta = $maximo }
    $m = $Memoria.Modulos[0]
    $tipo = "$($m.Tipo) $($m.Forma)"; if ($m.Velocidad -gt 0) { $tipo += " de $($m.Velocidad) MT/s" }
    $libres = $Memoria.Ranuras - $Memoria.Modulos.Count
    if ($libres -gt 0) {
        $agregar = $meta - $gb
        if ($agregar -eq [math]::Round($m.Bytes / 1GB) -and $Memoria.Modulos.Count -eq 1) {
            return "Hay $libres ranura(s) libre(s). Agrega un módulo de $agregar GB igual al actual ($tipo) para llegar a $meta GB."
        }
        return "Hay $libres ranura(s) libre(s). Para llegar a $meta GB, lo más estable son dos módulos iguales de $($meta / 2) GB ($tipo)."
    }
    return "No quedan ranuras libres. Reemplaza los módulos actuales por dos iguales de $($meta / 2) GB ($tipo) para llegar a $meta GB."
}

function Test-MemoriaAmpliable {
    param($Memoria)
    return ($Memoria.Total -gt 0 -and $Memoria.Total -lt 15.5GB -and -not $Memoria.Soldada -and
        ($Memoria.Maximo -le 0 -or $Memoria.Maximo -gt $Memoria.Total))
}

function Show-MemoriaInstalada {
    Write-Titulo 'Memoria instalada'
    $mem = Get-MemoriaFisica
    $maximo = 'no informado'; if ($mem.Maximo -gt 0) { $maximo = Format-Tamano $mem.Maximo }
    Write-Linea "Instalada: $(Format-Tamano $mem.Total) | módulos: $($mem.Modulos.Count) | ranuras: $($mem.Ranuras) | máximo informado: $maximo"
    foreach ($m in $mem.Modulos) {
        Write-Linea "  $($m.Ranura): $(Format-Tamano $m.Bytes) $($m.Tipo) $($m.Forma) | $($m.Velocidad) MT/s (en uso: $($m.EnUso)) | $($m.Marca) $($m.Parte)"
    }
    Write-Linea "Consejo: $(Get-ConsejoMemoria $mem)"
    if (Test-MemoriaAmpliable $mem) {
        Write-Linea "Antes de comprar, confirma para '$(Get-NombreEquipo)': máximo total, máximo por ranura, tipo, voltaje y velocidad."
    }
}

# ------------------------------------------- Problemas y soluciones (solo lectura)

function New-Problema {
    param([string]$Tipo, [string]$Problema, [string]$Solucion, [string]$SiNoSeRepara)
    return [pscustomobject]@{ Tipo = $Tipo; Problema = $Problema; Solucion = $Solucion; SiNoSeRepara = $SiNoSeRepara }
}

function Get-DispositivosConError {
    Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 } | ForEach-Object {
        [pscustomobject]@{ Nombre = "$($_.Name)"; Codigo = [int]$_.ConfigManagerErrorCode; Clase = "$($_.PNPClass)" }
    }
}

function Get-SolucionDispositivo {
    param($Dispositivo)
    $oficial = 'Instala el driver de tu modelo desde la página oficial del fabricante del equipo.'
    $soluciones = @{
        10 = "El dispositivo no inicia. Reinicia. Si sigue igual: $oficial"
        12 = 'Conflicto de recursos con otro dispositivo. Desconecta los que no uses y actualiza el BIOS solo si el fabricante lo indica.'
        14 = 'Falta reiniciar el equipo para que funcione.'
        22 = 'Está desactivado. Actívalo en el Administrador de dispositivos, si lo necesitas.'
        24 = 'Windows no lo encuentra o le falta el driver. Revisa la conexión.'
        28 = "No tiene driver. $oficial"
        43 = 'El dispositivo informó una falla. Apaga el equipo, desconéctalo y vuelve a conectarlo. Prueba otro puerto si es externo.'
        45 = 'Está desconectado. Conéctalo si lo necesitas.'
        52 = "Windows no puede comprobar la firma del driver. $oficial"
    }
    if ($soluciones.ContainsKey($Dispositivo.Codigo)) { return $soluciones[$Dispositivo.Codigo] }
    return "Problema con el driver o su configuración. $oficial"
}

function Get-ReemplazoDispositivo {
    param([string]$Clase)
    $reemplazos = @{
        'Net' = 'usa un adaptador de red USB'; 'Bluetooth' = 'usa un adaptador Bluetooth USB'
        'MEDIA' = 'usa una tarjeta de sonido o audífonos USB'; 'Camera' = 'usa una cámara web USB'
        'Image' = 'usa una cámara web USB'; 'Keyboard' = 'usa un teclado USB'; 'Mouse' = 'usa un mouse USB'
    }
    $texto = 'Si falla también con el driver oficial, puede ser un daño físico. Llévalo a un servicio técnico'
    if ($reemplazos.ContainsKey($Clase)) { return "$texto o $($reemplazos[$Clase])." }
    return "$texto o reemplaza la pieza."
}

function Get-EventosRecientes {
    param([string]$Registro, [string]$Proveedor, [int]$Id)
    $filtro = @{ LogName = $Registro; ProviderName = $Proveedor; Id = $Id; StartTime = (Get-Date).AddDays(-30) }
    try { return @(Get-WinEvent -FilterHashtable $filtro -MaxEvents 200 -ErrorAction Stop) } catch { return @() }
}

function Get-SaludBateria {
    # Porcentaje de la capacidad original. Muchos equipos no entregan este dato.
    try {
        $original = (Get-CimInstance -Namespace root/wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1).DesignedCapacity
        $actual = (Get-CimInstance -Namespace root/wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1).FullChargedCapacity
        if ($original -gt 0 -and $actual -gt 0) { return [math]::Min(100, [math]::Round(100 * $actual / $original)) }
    }
    catch { return }
}

function Get-EstadoImagen {
    # Healthy, Repairable o NonRepairable. Requiere administrador.
    try { return "$((Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState)" } catch { return '' }
}

function Test-Portatil {
    if ([int](Get-CimInstance Win32_ComputerSystem).PCSystemType -eq 2) { return $true }
    $chasis = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)
    return [bool]($chasis | Where-Object { @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32) -contains [int]$_ })
}

function Get-Apagados {
    # Separa los apagados inesperados según lo que Windows alcanzó a registrar.
    $azul = 0; $boton = 0; $alApagar = 0; $sinCausa = 0; $codigos = @(); $ultimo = $null
    foreach ($ev in @(Get-EventosRecientes 'System' 'Microsoft-Windows-Kernel-Power' 41)) {
        if ($ev.TimeCreated -and ($null -eq $ultimo -or $ev.TimeCreated -gt $ultimo)) { $ultimo = $ev.TimeCreated }
        $datos = @{}
        try { ([xml]$ev.ToXml()).Event.EventData.Data | ForEach-Object { $datos[$_.Name] = $_.'#text' } } catch { $datos = @{} }
        if ("$($datos['BugcheckCode'])" -notin @('', '0')) { $azul++; $codigos += '0x{0:X}' -f [int64]$datos['BugcheckCode'] }
        elseif ("$($datos['PowerButtonTimestamp'])" -notin @('', '0')) { $boton++ }
        # 4 = suspender, 5 = hibernar, 6 = apagar: el corte ocurrió durante ese proceso.
        elseif ("$($datos['SleepInProgress'])" -in @('2', '3', '4', '5', '6')) { $alApagar++ }
        else { $sinCausa++ }
    }
    return [pscustomobject]@{ Total = $azul + $boton + $alApagar + $sinCausa; PantallaAzul = $azul; Boton = $boton; AlApagar = $alApagar; SinCausa = $sinCausa
        Codigos = @($codigos | Sort-Object -Unique); Ultimo = $ultimo }
}

function Get-ConsejoApagados {
    param($Apagados, [bool]$Portatil)
    $texto = 'Respalda tus archivos.'
    if ($Apagados.PantallaAzul -gt 0) {
        $texto += " Hubo pantallas azules (código $($Apagados.Codigos -join ', ')): actualiza los drivers y ejecuta Diagnóstico de memoria de Windows."
    }
    if ($Apagados.Boton -gt 0) { $texto += ' Algunos fueron con el botón de encendido: si se congela, anota qué estabas usando; si no, apaga desde Inicio.' }
    if ($Apagados.AlApagar -gt 0) {
        $cuantos = 'Algunos ocurrieron'; if ($Apagados.AlApagar -eq $Apagados.Total) { $cuantos = 'Todos ocurrieron' }
        $texto += " $cuantos mientras Windows se apagaba o suspendía: espera a que se apaguen las luces antes de cortar la corriente. " +
            'Si ya lo haces, prueba desactivar Inicio rápido y actualiza los drivers del chipset.'
    }
    if ($Apagados.SinCausa -gt 0) {
        if ($Portatil) { $texto += ' En los que no tienen causa, revisa el cargador, la batería, la ventilación y si se agotó la carga.' }
        else { $texto += ' En los que no tienen causa, revisa cortes de luz, el enchufe o la zapatilla, el cable, el polvo, la temperatura y la fuente de poder.' }
    }
    $partes = @((Get-MemoriaFisica).Modulos | ForEach-Object { $_.Parte } | Sort-Object -Unique)
    if ($partes.Count -gt 1 -and ($Apagados.PantallaAzul + $Apagados.SinCausa) -gt 0) { $texto += ' Hay módulos de memoria de distinto modelo: prueba también la memoria.' }
    $final = 'Si continúa, pide a un técnico que pruebe la fuente de poder, la memoria y la temperatura antes de comprar piezas.'
    if ($Portatil) { $final = 'Si continúa, pide a un técnico que revise la batería, el cargador, la memoria y la ventilación.' }
    if ($Apagados.AlApagar -eq $Apagados.Total) { $final = 'Si continúa aunque esperes, anota si la pantalla se apaga pero el equipo sigue encendido, y pide a un técnico que revise la BIOS, los drivers y la fuente de poder.' }
    return [pscustomobject]@{ Solucion = $texto; SiNoSeRepara = $final }
}

function Find-ProblemasHardware {
    param([object[]]$Dispositivos)
    foreach ($d in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        if ("$($d.HealthStatus)" -and "$($d.HealthStatus)" -ne 'Healthy') {
            New-Problema 'Hardware' "Disco $($d.FriendlyName): Windows lo reporta como $($d.HealthStatus)" `
                'Respalda hoy tus archivos en otro disco. No sigas usando este disco para datos importantes.' `
                'Un disco dañado no se repara con programas. Reemplázalo por un SSD compatible e instala Windows en él.'
        }
        if ("$($d.MediaType)" -eq 'HDD') {
            New-Problema 'Hardware' "Disco $($d.FriendlyName): es mecánico" `
                'Si Windows está en este disco, eso limita mucho la velocidad.' 'No es una falla. Cambiarlo por un SSD es la mejora más notoria.'
        }
    }
    foreach ($x in @(Get-DetalleDiscos)) {
        if ($x.Errores -gt 0 -or ($null -ne $x.Desgaste -and $x.Desgaste -ge 80)) {
            New-Problema 'Hardware' "Disco $($x.Nombre): desgaste $($x.Desgaste) %, errores sin corregir $($x.Errores)" `
                'Respalda tus archivos y vuelve a medirlo en unos días.' 'Si los números suben, reemplázalo antes de que falle. El desgaste no se revierte.'
        }
        if ($x.Temperatura -ge 65) {
            New-Problema 'Hardware' "Disco $($x.Nombre): temperatura alta ($($x.Temperatura) °C)" `
                'Mejora la ventilación, limpia el polvo y mide otra vez con el equipo en reposo.' 'Si es un SSD M.2, un disipador ayuda. Compara con el máximo que publica el fabricante.'
        }
    }
    $pruebas = @(@(Get-EventosRecientes 'System' 'Microsoft-Windows-MemoryDiagnostics-Results' 1202) | Where-Object { $_ })
    if ($pruebas.Count -gt 0) {
        New-Problema 'Hardware' 'La prueba de memoria de Windows encontró errores' `
            'Respalda. Quita cualquier overclock y prueba los módulos de a uno para saber cuál falla.' 'Un módulo dañado no se repara. Reemplázalo por uno compatible.'
    }
    if (@(Get-EventosRecientes 'System' 'disk' 7).Count -gt 0) {
        New-Problema 'Hardware' 'Un disco registró sectores dañados en los últimos 30 días' `
            'Respalda tus archivos. Puede ser un disco externo: revisa cuál estaba conectado.' `
            'Los sectores dañados no se recuperan. Reemplaza ese disco.'
    }
    if (@(Get-EventosRecientes 'System' 'Microsoft-Windows-WHEA-Logger' 18).Count -gt 0) {
        New-Problema 'Hardware' 'Windows registró errores graves de hardware en los últimos 30 días' `
            'Limpia la ventilación, quita cualquier overclock y ejecuta Diagnóstico de memoria de Windows.' `
            'Puede ser memoria, procesador o placa. Pide un diagnóstico técnico antes de comprar piezas.'
    }
    $apagados = Get-Apagados
    if ($apagados.Total -ge 3) {
        $consejo = Get-ConsejoApagados $apagados (Test-Portatil)
        # Si todos ocurrieron al apagar, suele ser un corte de corriente anticipado o un driver, no una pieza dañada.
        $tipo = 'Hardware'; if ($apagados.AlApagar -eq $apagados.Total) { $tipo = 'Software' }
        $fechaUltimo = ''; if ($apagados.Ultimo) { $fechaUltimo = ' Último: {0:dd-MM-yyyy HH:mm}.' -f $apagados.Ultimo }
        New-Problema $tipo ("Windows no se cerró correctamente $($apagados.Total) veces en 30 días (mientras se apagaba o suspendía: $($apagados.AlApagar), " +
            "pantalla azul: $($apagados.PantallaAzul), botón de encendido: $($apagados.Boton), sin causa registrada: $($apagados.SinCausa)).$fechaUltimo") `
            $consejo.Solucion $consejo.SiNoSeRepara
    }
    foreach ($d in $Dispositivos) {
        New-Problema 'Hardware' "$($d.Nombre) (código $($d.Codigo))" (Get-SolucionDispositivo $d) (Get-ReemplazoDispositivo $d.Clase)
    }
    $mem = Get-MemoriaFisica
    if ($mem.Total -gt 0 -and $mem.Total -lt 15.5GB) {
        New-Problema 'Hardware' "Memoria limitada para trabajar con IA: $(Format-Tamano $mem.Total) instalados" `
            'Cierra programas pesados, reduce los que inician con Windows y usa menos pestañas.' (Get-ConsejoMemoria $mem)
    }
    $bateria = Get-SaludBateria
    if ($null -ne $bateria -and $bateria -lt 60) {
        New-Problema 'Hardware' "La batería conserva $bateria % de su capacidad original" `
            'Úsalo conectado cuando necesites más tiempo. Si la batería está hinchada, deja de usar el equipo.' `
            'El desgaste no se revierte. Reemplázala por una compatible con tu modelo.'
    }
}

function Get-ConsejoMover {
    # Solo sugiere otro disco interno si tiene lugar de sobra.
    $destino = @(Get-OtrasUnidades | Where-Object { -not $_.Virtual -and $_.Total -gt 0 -and $_.Libre -gt 100GB -and $_.Libre / $_.Total -gt 0.2 } | Sort-Object Libre -Descending)[0]
    if ($destino) { return "a $($destino.Nombre), que tiene $(Format-Tamano $destino.Libre) libres" }
    return 'a un disco externo: ningún otro disco de este equipo tiene espacio suficiente'
}

function Find-ProblemasSoftware {
    param([bool]$EsAdmin, [string[]]$Programas, [double]$PorcentajeLibre)
    if ($EsAdmin) {
        $imagen = Get-EstadoImagen
        if ($imagen -eq 'Repairable') {
            New-Problema 'Software' 'Windows tiene archivos internos dañados que se pueden reparar' `
                'Autoriza "Reparar la imagen de Windows" en Iniciar.bat y después la comprobación con sfc.' `
                'Instala las actualizaciones, reinicia y repite. Si sigue igual y sfc no encuentra daños, no suele ser urgente. Si fallan las actualizaciones, usa el instalador oficial de tu misma edición, conservando archivos y programas.'
        }
        elseif ($imagen -eq 'NonRepairable') {
            New-Problema 'Software' 'Windows tiene daños internos que no se pueden reparar con sus herramientas' `
                'Respalda tus archivos.' 'Reinstala Windows con el instalador oficial. Primero intenta la opción que conserva archivos y programas.'
        }
    }
    foreach ($a in @(Get-Amenazas | Where-Object { $_.IsActive })) {
        New-Problema 'Software' "Amenaza activa: $($a.ThreatName)" `
            'No ingreses claves en este equipo. Ejecuta un análisis completo y luego Microsoft Defender sin conexión.' `
            'Si vuelve a aparecer, respalda solo documentos, reinstala Windows desde cero y cambia tus claves en otro equipo.'
    }
    # En estos eventos, el dato 0 es el nombre del programa y el 10 su ubicación.
    $caidas = @(Get-EventosRecientes 'Application' 'Application Error' 1000 | ForEach-Object {
        [pscustomobject]@{ Nombre = "$($_.Properties[0].Value)"; Ruta = "$($_.Properties[10].Value)" }
    } | Where-Object { $_.Nombre } | Group-Object Nombre | Where-Object { $_.Count -ge 3 } |
        Sort-Object Count -Descending | Select-Object -First 3)
    foreach ($c in $caidas) {
        $ruta = $c.Group[0].Ruta
        $texto = "$($c.Name) se cerró por errores $($c.Count) veces en 30 días"
        if ($ruta) { $texto += " | $ruta" }
        if ($ruta -match '\\DriverStore\\|\\drivers\\' -or $c.Name -match 'Service\.exe$') {
            New-Problema 'Software' $texto `
                'Parece un servicio de Windows o de un driver. No borres el archivo. Identifica a qué dispositivo pertenece y actualiza su driver desde la página oficial del fabricante del equipo.' `
                'Si el equipo no tiene ese dispositivo o no lo usa, pide ayuda a un técnico para desactivar el servicio. Crea antes un punto de restauración.'
        }
        else {
            New-Problema 'Software' $texto `
                'Actualiza ese programa. Si sigue igual, desinstálalo y vuelve a instalarlo desde su página oficial.' `
                'Reemplázalo por una alternativa que tenga soporte para tu versión de Windows.'
        }
    }
    foreach ($p in @(Get-ProgramasRevisar $Programas)) {
        New-Problema 'Software' "$($p.Nombre): $($p.Motivo.ToLower())" 'Si no lo necesitas, desinstálalo desde Configuración > Aplicaciones.' `
            'Si no se deja desinstalar, usa el desinstalador oficial del fabricante y analiza el equipo con el antivirus.'
    }
    $soporte = Get-SoporteWindows (Get-CimInstance Win32_OperatingSystem)
    if ($soporte.Vencido) {
        New-Problema 'Software' "$($soporte.Nombre) ya no recibe soporte estándar desde el $($soporte.Texto)" `
            'Actualízalo. Las razones y las opciones para este equipo están en "Actualización de Windows y del equipo".' `
            'Si el equipo no es compatible, esa misma sección indica qué pieza cambiar o si conviene reemplazarlo.'
    }
    foreach ($u in @(Get-OtrasUnidades | Where-Object { -not $_.Virtual -and $_.Total -gt 0 -and $_.Libre / $_.Total -lt 0.1 })) {
        New-Problema 'Software' ('Queda poco espacio en {0} ({1:N0} %)' -f $u.Nombre, (100 * $u.Libre / $u.Total)) `
            "Revisa ""Qué ocupa el espacio"". Borra lo que no uses o muévelo $(Get-ConsejoMover)." 'Si necesitas conservarlo todo, agrega un disco o usa uno externo.'
    }
    if ($PorcentajeLibre -lt 15) {
        New-Problema 'Software' ('Queda poco espacio en el disco de Windows ({0:N0} %)' -f $PorcentajeLibre) `
            "Desinstala lo que no uses y mueve fotos y videos $(Get-ConsejoMover)." 'Si sigue lleno, cambia el disco por uno de mayor capacidad.'
    }
}

function Show-Problemas {
    param([object[]]$Problemas)
    Write-Titulo 'Problemas y soluciones'
    if ($Problemas.Count -eq 0) { Write-Linea 'No se detectaron problemas.' 'Green' } else { Write-Problemas $Problemas }
}

function Write-Problemas {
    param([object[]]$Problemas)
    foreach ($tipo in @('Hardware', 'Software')) {
        $lista = @($Problemas | Where-Object { $_.Tipo -eq $tipo })
        Write-Linea "${tipo}: $($lista.Count)"
        foreach ($x in $lista) {
            Write-Linea "  - $($x.Problema)" 'Yellow'
            Write-Linea "      Solución:        $($x.Solucion)"
            Write-Linea "      Si no se repara: $($x.SiNoSeRepara)"
        }
    }
}

# ------------------------------------------------- Actualización de Windows y del equipo

function Get-SoporteWindows {
    # Fechas de fin de soporte publicadas por Microsoft. Revisarlas en cada versión de la herramienta.
    param($Sistema)
    $build = 0
    [void][int]::TryParse(("$($Sistema.Version)" -split '\.')[2], [ref]$build)
    $nombre = "$($Sistema.Caption)" -replace '^Microsoft ', ''
    $fecha = $null
    if ($nombre -match 'LTSC|LTSB') {
        $fecha = @{ 14393 = '2026-10-13'; 17763 = '2029-01-09'; 19044 = '2027-01-12'; 26100 = '2029-10-09' }[$build]
    }
    elseif ($nombre -match 'Windows 10') { $fecha = '2025-10-14' }
    else {
        $fechas = @{ 22000 = @('2023-10-10', '2024-10-08'); 22621 = @('2024-10-08', '2025-10-14'); 22631 = @('2025-11-11', '2026-11-10')
            26100 = @('2026-10-13', '2027-10-12'); 26200 = @('2027-10-12', '2028-10-10')
            26300 = @('2028-10-10', '2029-10-09'); 28000 = @('2028-03-14', '2029-03-13') }[$build]
        if ($fechas) { $fecha = $fechas[[int]($nombre -match 'Enterprise|Education|Educaci' -and $nombre -notmatch 'Pro Educa')] }
    }
    $vencido = $false; $texto = ''
    if ($fecha) {
        $dia = [datetime]::ParseExact($fecha, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $vencido = (Get-Date) -ge $dia.AddDays(1); $texto = $dia.ToString('dd-MM-yyyy', [Globalization.CultureInfo]::InvariantCulture)
    }
    return [pscustomobject]@{ Nombre = $nombre; Build = $build; Texto = $texto; Vencido = $vencido; Es10 = ($nombre -match 'Windows 10') }
}

function Get-CpuWindows11 {
    # Orientación según las listas de Microsoft: 'Sí', 'No' o 'Por confirmar'.
    param([string]$Nombre)
    $n = $Nombre -replace '\((R|TM|C)\)|™|®', ' ' -replace '\s+', ' '
    if ($n -match 'Core Ultra|Core [3579] \d{3}') { return 'Sí' }
    if ($n -match '\bi[3579][- ](\d{3,5})') {
        $num = $Matches[1]
        if ($num.Length -eq 3) { return 'No' }
        $gen = [int]$num.Substring(0, 1)
        if ($num.Length -eq 5 -or $gen -eq 1) { $gen = [int]$num.Substring(0, 2) }
        if ($gen -ge 8) { return 'Sí' }
        if ($gen -eq 7) { return 'Por confirmar' }
        return 'No'
    }
    if ($n -match 'Core ?2|Atom|Phenom|\bFX|AMD A\d+|Athlon (II|X\d)') { return 'No' }
    if ($n -match 'Ryzen (AI|Z)') { return 'Sí' }
    if ($n -match 'Ryzen Threadripper') { return 'Por confirmar' }
    if ($n -match 'Ryzen \d (PRO )?(\d)(\d{3})([A-Z]*)') {
        $serie = [int]$Matches[2]; $sufijo = $Matches[4]
        if ($serie -ge 4) { return 'Sí' }
        if ($serie -eq 3) { if ($sufijo -match '^GE?$') { return 'Sí' }; return 'Por confirmar' }
        if ($serie -eq 2 -and $sufijo -match '^(X|E|)$') { return 'Por confirmar' }
        return 'No'
    }
    return 'Por confirmar'
}

function Get-Firmware {
    # Windows arranca desde un disco GPT solo en modo UEFI, y desde uno MBR solo en modo BIOS heredado.
    if ($env:firmware_type -eq 'UEFI') { return 'UEFI' }
    if ($env:firmware_type -eq 'Legacy') { return 'BIOS heredado' }
    $estilo = "$((Get-Disk -ErrorAction SilentlyContinue | Where-Object { $_.IsBoot } | Select-Object -First 1).PartitionStyle)"
    if ($estilo -eq 'GPT') { return 'UEFI' }
    if ($estilo -eq 'MBR') { return 'BIOS heredado' }
    return ''
}

function Get-EstadoWindows11 {
    # Compara este equipo con los requisitos mínimos de Windows 11. Solo lectura.
    param([bool]$EsAdmin)
    $control = 'HKLM:\SYSTEM\CurrentControlSet\Control'
    $firmware = Get-Firmware
    $seguro = Get-ItemProperty -Path "$control\SecureBoot\State" -Name UEFISecureBootEnabled -ErrorAction SilentlyContinue
    $arranque = 'No informado'
    if ($firmware -eq 'BIOS heredado') { $arranque = 'No disponible en modo BIOS heredado' }
    elseif ($seguro) { $arranque = 'Inactivo'; if ([int]$seguro.UEFISecureBootEnabled -eq 1) { $arranque = 'Activo' } }
    $tpm = 'No se pudo leer (abre la herramienta como administrador)'
    if ($EsAdmin) {
        $tpm = 'No detectado'
        try {
            $dato = Get-CimInstance -Namespace root/cimv2/Security/MicrosoftTpm -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1
            if ($dato) { $tpm = 'Versión ' + ("$($dato.SpecVersion)" -split ',')[0].Trim() }
        }
        catch { $tpm = 'No se pudo leer' }
    }
    $cpu = "$((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)".Trim()
    $disco = New-Object IO.DriveInfo $env:SystemDrive
    return [pscustomobject]@{
        Cpu = $cpu; CpuCompatible = Get-CpuWindows11 $cpu; Memoria = (Get-MemoriaFisica).Total
        Disco = [double]$disco.TotalSize; Libre = [double](Get-EspacioLibre)
        Firmware = $firmware; ArranqueSeguro = $arranque; Tpm = $tpm
    }
}

function Get-PendientesWindows11 {
    # Lo que falta para cumplir los requisitos, sin contar el procesador.
    param($Estado)
    if ($Estado.Firmware -eq 'BIOS heredado') {
        'El equipo arranca en modo BIOS heredado. Hay que pasar a UEFI y convertir el disco a GPT: respalda todo y pide ayuda a un técnico.'
    }
    elseif (-not $Estado.Firmware) { 'No se pudo comprobar si arranca en modo UEFI. Ejecuta msinfo32 y mira "Modo de BIOS".' }
    if ($Estado.Tpm -eq 'No detectado') {
        'No se detectó TPM. Muchas veces solo está desactivado: búscalo en la BIOS como AMD fTPM, Intel PTT o Security Device.'
    }
    elseif ($Estado.Tpm -match '^Versión 1') { 'El TPM es anterior a 2.0. Consulta en la página del fabricante si se puede actualizar.' }
    elseif ($Estado.Tpm -like 'No se pudo leer*') { 'No se pudo comprobar el TPM 2.0. Ejecuta tpm.msc para verlo.' }
    if ($Estado.ArranqueSeguro -eq 'Inactivo') { 'El arranque seguro está inactivo. El equipo debe admitirlo; conviene activarlo en la BIOS (Secure Boot).' }
    if ($Estado.Memoria -gt 0 -and $Estado.Memoria -lt 4GB) { 'Tiene menos de 4 GB de memoria: hay que ampliarla.' }
    if ($Estado.Disco -lt 60GB) { 'El disco de Windows tiene menos de 64 GB: hay que cambiarlo por uno mayor.' }
}

function Get-MejorasEquipo {
    # Mejoras de hardware que este equipo necesita. No sugiere cambiar lo que ya alcanza.
    param($Estado, [bool]$Portatil, [object[]]$Unidades)
    if ($Estado.CpuCompatible -eq 'No') {
        if ($Portatil) { 'Procesador: en un notebook no conviene cambiarlo. Para usar Windows 11 con soporte, planifica reemplazar el equipo.' }
        else { "Procesador: revisa en la página de la placa ($(Get-NombreEquipo)) si admite uno compatible con Windows 11. Si no, cambia placa, procesador y, si hace falta, memoria." }
    }
    if ($Estado.Memoria -gt 0 -and $Estado.Memoria -lt 15.5GB) { "Memoria: $(Get-ConsejoMemoria (Get-MemoriaFisica))" }
    if (@(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { "$($_.MediaType)" -eq 'HDD' }).Count -gt 0) {
        'Disco: si Windows está en el disco mecánico, pásalo a un SSD.'
    }
    if ($Estado.Disco -gt 0 -and $Estado.Libre / $Estado.Disco -lt 0.2) {
        $otra = @($Unidades | Where-Object { -not $_.Virtual } | Sort-Object Libre -Descending)[0]
        if ($otra -and $otra.Libre -gt 100GB) {
            "Espacio: antes de comprar otro disco, mueve archivos personales a $($otra.Nombre) ($(Format-Tamano $otra.Libre) libres). No muevas carpetas de Windows ni de programas."
        }
        else {
            $nuevo = '500 GB'; if ($Estado.Disco -gt 400GB) { $nuevo = '1 TB' }; if ($Estado.Disco -gt 800GB) { $nuevo = '2 TB' }
            "Espacio: primero libera archivos. Si no alcanza, cambia el disco de Windows por un SSD de al menos $nuevo."
        }
    }
}

function Test-EsuInstalado {
    # Windows 10 22H2 dejó de recibir actualizaciones normales en octubre de 2025 (19045.6456; 6466 corrigió la inscripción).
    # Un número mayor solo llega con las actualizaciones extendidas.
    param([int]$Build, [int]$Revision)
    return ($Build -eq 19045 -and $Revision -gt 6466)
}

function Get-RevisionWindows { return [int](Get-ValoresRegistro 'HKLM' 'SOFTWARE\Microsoft\Windows NT\CurrentVersion')['UBR'] }

function Show-Actualizacion {
    param([bool]$EsAdmin, [object[]]$Problemas = @())
    Write-Titulo 'Actualización de Windows y del equipo'
    $soporte = Get-SoporteWindows (Get-CimInstance Win32_OperatingSystem)
    if (-not $soporte.Vencido) {
        if ($soporte.Texto) { Write-Linea "$($soporte.Nombre) tiene soporte hasta el $($soporte.Texto)." 'Green' }
        else { Write-Linea "No se conoce la fecha de fin de soporte de $($soporte.Nombre). Consulta la página de Microsoft." }
        return
    }
    $e = Get-EstadoWindows11 $EsAdmin
    $portatil = Test-Portatil
    $firmware = $e.Firmware; if (-not $firmware) { $firmware = 'No informado' }
    Write-Linea "$($soporte.Nombre) ya no recibe soporte estándar desde el $($soporte.Texto)." 'Yellow'
    $revision = Get-RevisionWindows
    $esu = Test-EsuInstalado ([int]$soporte.Build) $revision
    if ($esu) { Write-Linea "Pero tiene instaladas actualizaciones de seguridad extendidas (ESU): versión $($soporte.Build).$revision. Confirma en Windows Update que siga inscrito." 'Green' }
    Write-Linea ''
    Write-Linea 'Por qué conviene actualizar:'
    Write-Linea '  1. Seguridad: sin actualizaciones, las fallas nuevas quedan sin corregir. Importa más si usas banco, correo o datos de clientes.'
    Write-Linea '  2. Compatibilidad: programas, navegadores y drivers dejan de admitir versiones antiguas con el tiempo.'
    Write-Linea '  3. Soporte: Microsoft ya no entrega ayuda técnica ni corrige errores de esta versión.'
    Write-Linea ''
    Write-Linea 'Este equipo frente a Windows 11 (actual | mínimo | recomendado):'
    Write-Linea "  Procesador:      $($e.Cpu) | compatible: $($e.CpuCompatible)"
    Write-Linea "  Memoria:         $(Format-Tamano $e.Memoria) | 4 GB | 16 GB"
    Write-Linea "  Disco Windows:   $(Format-Tamano $e.Disco) ($(Format-Tamano $e.Libre) libres) | 64 GB | SSD de 500 GB con 20 % libre"
    Write-Linea "  Firmware:        $firmware | UEFI | UEFI"
    Write-Linea "  Arranque seguro: $($e.ArranqueSeguro) | compatible | activo"
    Write-Linea "  TPM:             $($e.Tpm) | 2.0 | 2.0"
    Write-Linea 'El valor recomendado es una sugerencia de esta herramienta para oficina e IA en la nube.'

    Write-Linea ''
    Write-Linea 'Opciones para este equipo:'
    $n = 1
    $faltan = @(Get-PendientesWindows11 $e)
    if ($e.CpuCompatible -ne 'No') {
        $que = 'Actualizar gratis a Windows 11'; if (-not $soporte.Es10) { $que = 'Instalar la versión más reciente de Windows 11' }
        $cuando = ''; if ($faltan.Count -gt 0) { $cuando = ', cuando resuelvas lo pendiente' }
        Write-Linea "  $n. $que, desde Windows Update$cuando (recomendada)." 'Green'
        if ($e.CpuCompatible -eq 'Por confirmar') { Write-Linea '     Primero confirma el procesador con la app gratuita de Microsoft "Comprobación de estado del PC".' }
        if ($faltan.Count -eq 0) { Write-Linea '     No se detectó nada pendiente en los requisitos revisados.' }
        foreach ($f in $faltan) { Write-Linea "     - $f" }
        if ($faltan.Count -gt 0) { Write-Linea '     Antes de tocar la BIOS, guarda la clave de recuperación de BitLocker si el disco está cifrado.' }
    }
    else {
        Write-Linea "  $n. Windows 11 con soporte requiere otro procesador: el actual no figura entre los compatibles." 'Yellow'
        Write-Linea '     No recomendamos forzar la instalación: Microsoft no garantiza actualizaciones en equipos no compatibles.'
    }
    if ($soporte.Es10 -and $soporte.Build -eq 19045 -and $soporte.Nombre -notmatch 'LTSC|LTSB|Enterprise|Education' -and (Get-Date) -lt [datetime]'2027-10-12') {
        $n++
        $accionEsu = 'Temporal: inscribirte en'; if ($esu) { $accionEsu = 'Temporal, ya en uso: mantener' }
        Write-Linea "  $n. $accionEsu las actualizaciones de seguridad extendidas (ESU) hasta el 12-10-2027, desde Windows Update."
        Write-Linea '     La inscripción personal no es para uso comercial ni para equipos en un dominio. Las empresas usan un ESU comercial de pago.'
    }
    $n++
    Write-Linea "  $n. Mejorar el equipo:"
    $mejoras = @(Get-MejorasEquipo $e $portatil @(Get-OtrasUnidades))
    if ($mejoras.Count -eq 0) { Write-Linea '     No hace falta comprar piezas para actualizar.' }
    foreach ($m in $mejoras) { Write-Linea "     - $m" }

    Write-Linea ''
    Write-Linea 'Antes de actualizar: respalda tus archivos, conecta el equipo a la corriente y libera espacio.'
    if (@($Problemas | Where-Object { $_.Tipo -eq 'Hardware' -and $_.Problema -match 'no se cerró|errores graves|sectores|lo reporta' }).Count -gt 0) {
        Write-Linea 'IMPORTANTE: corrige primero las fallas de hardware indicadas arriba. Un apagado durante la actualización puede dañar Windows.' 'Red'
    }
}

# ------------------------------------------------ Procesador, video y BIOS

function Get-Avx2 {
    # LM Studio exige AVX2. Devuelve $null si no se puede saber.
    try {
        if (-not ('SafePC.Cpu' -as [type])) {
            Add-Type -Namespace SafePC -Name Cpu -MemberDefinition '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);'
        }
        if ([SafePC.Cpu]::IsProcessorFeaturePresent(40)) { return $true }
    }
    catch { return $null }
    # Las versiones antiguas de Windows no informan este dato: un "no" no es seguro.
    return $null
}

function Test-VideoIntegrado {
    param([string]$Nombre)
    return [bool]($Nombre -match 'Intel.*\b(HD|UHD|Iris)\b|Intel\(R\) (Arc\(TM\) )?Graphics|Vega (3|6|7|8|9|10|11)( Mobile)?( Graphics)?$|Radeon(\(TM\))? Graphics|Radeon(\(TM\))? \d{3}M')
}

function Get-VideoRegistro {
    # Win32_VideoController no informa más de 4 GB: la memoria real está en el registro.
    $base = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $memorias = @{}
    foreach ($i in 0..15) {
        try { $v = Get-ValoresRegistro 'HKLM' ('{0}\{1:0000}' -f $base, $i) } catch { continue }
        if ($v['DriverDesc'] -and $v['HardwareInformation.qwMemorySize']) { $memorias["$($v['DriverDesc'])"] = [double]$v['HardwareInformation.qwMemorySize'] }
    }
    return $memorias
}

function Get-Video {
    $memorias = Get-VideoRegistro
    foreach ($v in @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' })) {
        $bytes = [double]$v.AdapterRAM; if ($memorias["$($v.Name)"]) { $bytes = $memorias["$($v.Name)"] }
        $version = "$($v.DriverVersion)"
        # NVIDIA usa las últimas cinco cifras: 32.0.15.6636 es 566.36.
        $cifras = $version -replace '\D', ''
        if ($v.Name -match 'NVIDIA' -and $cifras.Length -ge 5) { $version = $cifras.Substring($cifras.Length - 5).Insert(3, '.') }
        [pscustomobject]@{ Nombre = "$($v.Name)"; Bytes = $bytes; Integrado = Test-VideoIntegrado $v.Name; Version = $version; Fecha = $v.DriverDate }
    }
}

function Show-Componentes {
    Write-Titulo 'Procesador, video y BIOS'
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    Write-Linea "Procesador: $("$($cpu.Name)".Trim()) | núcleos: $($cpu.NumberOfCores) | hilos: $($cpu.NumberOfLogicalProcessors) | velocidad base: $($cpu.MaxClockSpeed) MHz"
    $frenos = @(Get-EventosRecientes 'System' 'Microsoft-Windows-Kernel-Processor-Power' 37).Count
    if ($frenos -gt 0) { Write-Linea "Windows registró $frenos avisos de velocidad limitada en 30 días. Puede ser calor, energía o un ajuste de la BIOS." 'Yellow' }
    else { Write-Linea 'Sin avisos de velocidad limitada en 30 días.' }
    foreach ($v in @(Get-Video)) {
        $tipo = 'dedicado'; if ($v.Integrado) { $tipo = 'integrado: comparte la RAM del equipo' }
        $fecha = ''; if ($v.Fecha) { $fecha = ' ({0:MM-yyyy})' -f $v.Fecha }
        Write-Linea "Video: $($v.Nombre) | $tipo | memoria: $(Format-Tamano $v.Bytes) | driver $($v.Version)$fecha"
        if ($v.Fecha -and $v.Fecha -lt (Get-Date).AddYears(-2)) { Write-Linea '  El driver de video tiene más de 2 años: revisa si el fabricante tiene uno nuevo.' 'Yellow' }
    }
    $bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
    if ($bios) {
        $fecha = 'fecha no informada'; if ($bios.ReleaseDate) { $fecha = '{0:dd-MM-yyyy}' -f $bios.ReleaseDate }
        Write-Linea "BIOS: $($bios.SMBIOSBIOSVersion) | $fecha"
        Write-Linea 'Actualiza la BIOS solo si resuelve un problema o la exige un procesador nuevo. Un corte de luz durante el proceso puede dejar el equipo sin encender.'
    }
}

# ------------------------------------- Respaldos, actualizaciones y protección

function Get-SenalesRespaldo {
    # Señales de un respaldo automático. No comprueban que los archivos se puedan recuperar.
    param([string[]]$Programas)
    $historial = Get-ValoresRegistro 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\FileHistory'
    if ($historial['ProtectedUpToTime']) { 'Historial de archivos de Windows' }
    if ([Environment]::GetFolderPath('MyDocuments') -match '\\OneDrive') { 'Documentos en OneDrive' }
    if (@(Get-Process | Where-Object { $_.ProcessName -eq 'GoogleDriveFS' }).Count -gt 0) { 'Google Drive abierto (confirma qué carpetas incluye)' }
    foreach ($p in $Programas) { if ($p -match 'Acronis|Macrium Reflect|Veeam Agent|EaseUS Todo|AOMEI Backupper|Backblaze|Carbonite|Duplicati|IDrive') { $p } }
}

function Get-Actualizaciones {
    # Usa lo que Windows Update ya sabe: no se conecta a buscar.
    $pendientes = $null; $fallidas = 0; $ultima = $null
    try {
        $buscador = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
        $buscador.Online = $false
        $pendientes = [int]$buscador.Search('IsInstalled=0 and IsHidden=0').Updates.Count
        $total = [math]::Min(100, $buscador.GetTotalHistoryCount())
        if ($total -gt 0) {
            $historial = @($buscador.QueryHistory(0, $total) | Where-Object { $_.Title })
            $buenas = @($historial | Where-Object { $_.ResultCode -eq 2 })
            $fallidas = @($historial | Where-Object { $_.ResultCode -eq 4 -and $_.Date -gt (Get-Date).AddDays(-30) } | ForEach-Object { $_.Title } |
                Sort-Object -Unique | Where-Object { @($buenas | ForEach-Object { $_.Title }) -notcontains $_ }).Count
            # Las definiciones del antivirus se instalan a diario y no cuentan como actualización de Windows.
            $ultima = ($buenas | Where-Object { $_.Title -match 'Windows' -and $_.Title -notmatch 'Defender|Antivirus|malintencionado|Malicious' } | Sort-Object Date -Descending | Select-Object -First 1).Date
        }
    }
    catch { Write-Verbose "Windows Update no respondió: $($_.Exception.Message)" }
    $reinicio = Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    return [pscustomobject]@{ Pendientes = $pendientes; Fallidas = $fallidas; Ultima = $ultima; Reinicio = $reinicio }
}

function Get-CortafuegosApagado {
    return @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Where-Object { "$($_.Enabled)" -eq 'False' } | ForEach-Object { "$($_.Name)" })
}

function Get-OtroCortafuegos {
    try { return @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName FirewallProduct -ErrorAction Stop | ForEach-Object { "$($_.displayName)" } | Where-Object { $_ }) } catch { return @() }
}

function Get-Cifrado {
    try { $n = [int](New-Object -ComObject Shell.Application).NameSpace("$env:SystemDrive\").Self.ExtendedProperty('System.Volume.BitLockerProtection') } catch { return 'no informado' }
    if ($n -in 1, 3, 5) { return 'activado' }
    if ($n -eq 2) { return 'desactivado' }
    return 'no informado'
}

function Test-ControlCuentas {
    $v = Get-ValoresRegistro 'HKLM' 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    return -not ($null -ne $v['EnableLUA'] -and [int]$v['EnableLUA'] -eq 0)
}

function Find-ProblemasProteccion {
    param([string[]]$Programas, $Actualizaciones)
    if (@(Get-SenalesRespaldo $Programas).Count -eq 0) {
        New-Problema 'Software' 'No se encontró una señal de respaldo automático' `
            'Copia hoy lo importante a un disco externo o a la nube. Lo ideal son 3 copias, en 2 medios distintos y 1 fuera de casa.' `
            'Si ya respaldas a mano, prueba abrir un archivo de esa copia: un respaldo sirve solo si se puede recuperar.'
    }
    if ($Actualizaciones.Fallidas -gt 0) {
        New-Problema 'Software' "Actualizaciones de Windows que fallaron en 30 días: $($Actualizaciones.Fallidas)" `
            'Libera espacio, reinicia y vuelve a intentar en Windows Update.' 'Si se repite, anota el código de error y repara la imagen de Windows, con un punto de restauración antes.'
    }
    $apagado = @(Get-CortafuegosApagado)
    if ($apagado.Count -gt 0 -and @(Get-OtroCortafuegos).Count -eq 0) {
        New-Problema 'Software' "El firewall de Windows está apagado en: $($apagado -join ', ')" `
            'Actívalo en Seguridad de Windows > Firewall y protección de red.' 'Si se vuelve a apagar, analiza el equipo con el antivirus. En un equipo de trabajo, consulta a su administrador.'
    }
    if (-not (Test-ControlCuentas)) {
        New-Problema 'Software' 'El Control de cuentas de usuario está desactivado' `
            'Actívalo: busca "Cambiar configuración de Control de cuentas de usuario" en Inicio y reinicia.' 'Si un programa exige tenerlo apagado, busca una versión actual de ese programa.'
    }
}

function Get-LicenciaWindows {
    $filtro = "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL"
    try { $x = @(Get-CimInstance -ClassName SoftwareLicensingProduct -Filter $filtro -ErrorAction Stop)[0] } catch { return 'no informada' }
    if (-not $x) { return 'sin clave instalada' }
    if ([int]$x.LicenseStatus -eq 1) { return 'activada' }
    if (@(2, 3, 4, 6) -contains [int]$x.LicenseStatus) { return 'en período de gracia' }
    return 'no activada'
}

function Show-Proteccion {
    param([string[]]$Programas, $Actualizaciones)
    Write-Titulo 'Respaldos, actualizaciones y protección'
    $respaldos = @(Get-SenalesRespaldo $Programas)
    if ($respaldos.Count -gt 0) { Write-Linea "Señales de respaldo: $($respaldos -join ', '). Prueba recuperar un archivo para confirmarlo." }
    else { Write-Linea 'No se encontró una señal de respaldo automático.' 'Yellow' }
    $pendientes = 'no informadas'; if ($null -ne $Actualizaciones.Pendientes) { $pendientes = "$($Actualizaciones.Pendientes)" }
    $ultima = 'no informada'; if ($Actualizaciones.Ultima) { $ultima = '{0:dd-MM-yyyy}' -f $Actualizaciones.Ultima }
    Write-Linea "Windows Update: pendientes $pendientes | fallidas en 30 días: $($Actualizaciones.Fallidas) | última de Windows: $ultima"
    Write-Linea "Licencia de Windows: $(Get-LicenciaWindows)"
    if ($Actualizaciones.Reinicio) { Write-Linea 'Hay una actualización esperando que reinicies.' 'Yellow' }
    $apagado = @(Get-CortafuegosApagado); $otro = @(Get-OtroCortafuegos)
    $firewall = 'activo'; if ($apagado.Count -gt 0) { $firewall = "apagado en $($apagado -join ', ')" }; if ($otro.Count -gt 0) { $firewall += " | otro registrado: $($otro -join ', ')" }
    Write-Linea "Firewall de Windows: $firewall"
    $cuentas = 'activo'; if (-not (Test-ControlCuentas)) { $cuentas = 'desactivado' }
    $cifrado = Get-Cifrado
    Write-Linea "Control de cuentas: $cuentas | cifrado del disco de Windows: $cifrado"
    if ($cifrado -eq 'activado') { Write-Linea 'Guarda la clave de recuperación fuera de este equipo antes de cambiar la BIOS o una pieza.' }
}

# ------------------------------- Lo que no aparece en el arranque ni en la lista

function Get-RutaEjecutable {
    param([string]$Comando)
    $c = [Environment]::ExpandEnvironmentVariables("$Comando").Trim()
    if ($c -match '^"([^"]+)"') { return $Matches[1] }
    if ($c -match '^(.+?\.exe)') { return $Matches[1] }
    return $c
}

function Get-Firma {
    # Quién firmó el programa. Sin firma no significa peligroso: muchos programas pequeños no la tienen.
    param([string]$Ruta)
    if ($Ruta -and $Ruta -notmatch '\\') { $Ruta = "$((Get-Command -Name $Ruta -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source)" }
    if (-not $Ruta -or -not (Test-Path -LiteralPath $Ruta -PathType Leaf)) { return 'archivo no encontrado' }
    $f = Get-AuthenticodeSignature -LiteralPath $Ruta -ErrorAction SilentlyContinue
    if ("$($f.Status)" -ne 'Valid') { return 'sin firma válida' }
    if ("$($f.SignerCertificate.Subject)" -match 'O="?([^",]+)') { return "firmado por $($Matches[1])" }
    return 'firmado'
}

function Test-OrigenDudoso {
    # Programas que se abren desde carpetas temporales o públicas, o scripts ocultos.
    param([string]$Ruta, [string]$Argumentos)
    if ("$Ruta $Argumentos" -match '\\Temp\\|\\Users\\Public\\') { return $true }
    return [bool]($Ruta -match '(powershell|pwsh|wscript|cscript|mshta)(\.exe)?"?$' -and $Argumentos -match 'hidden|http|encoded|\.vbs|\.js\b')
}

function Get-TareasAjenas {
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and "$($_.State)" -ne 'Disabled' })) {
        $a = @($t.Actions | Where-Object { $_.Execute })[0]
        if (-not $a) { continue }
        $ruta = Get-RutaEjecutable $a.Execute
        [pscustomobject]@{ Nombre = "$($t.TaskName)" -replace '\{?[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\}?', '' -replace 'S-1-5-21[-\d]+', ''
            Ruta = $ruta; Dudoso = Test-OrigenDudoso $ruta "$($a.Arguments)" }
    }
}

function Get-ServiciosAjenos {
    # Servicios que inician solos y no viven en la carpeta de Windows.
    foreach ($s in @(Get-CimInstance Win32_Service | Where-Object { $_.StartMode -eq 'Auto' -and $_.PathName })) {
        $ruta = Get-RutaEjecutable $s.PathName
        if ($ruta -match '^([A-Z]:)?\\Windows\\' -or $ruta -match '\\Windows Defender') { continue }
        [pscustomobject]@{ Nombre = "$($s.DisplayName)"; Ruta = $ruta; Dudoso = Test-OrigenDudoso $ruta '' }
    }
}

function Get-NavegadoresRegistrados {
    # Navegadores que Windows reconoce como instalados.
    foreach ($clave in 'HKLM:\SOFTWARE\Clients\StartMenuInternet', 'HKLM:\SOFTWARE\WOW6432Node\Clients\StartMenuInternet', 'HKCU:\SOFTWARE\Clients\StartMenuInternet') {
        foreach ($k in @(Get-ChildItem -Path $clave -ErrorAction SilentlyContinue)) {
            $nombre = "$($k.GetValue(''))"; if (-not $nombre) { $nombre = $k.PSChildName }
            if ($nombre -ne 'IEXPLORE.EXE' -and $nombre -ne 'Internet Explorer') { $nombre }
        }
    }
}

function Get-NavegadorPredeterminado {
    $id = "$((Get-ValoresRegistro 'HKCU' 'Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice')['ProgId'])"
    foreach ($x in @(@('Chrome', 'Google Chrome'), @('MSEdge', 'Microsoft Edge'), @('Firefox', 'Mozilla Firefox'), @('Brave', 'Brave'), @('Opera', 'Opera'), @('Vivaldi', 'Vivaldi'))) {
        if ($id -like "$($x[0])*") { return $x[1] }
    }
    return 'no informado'
}

function Read-Json {
    param([string]$Ruta)
    try { return Get-Content -LiteralPath $Ruta -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { return $null }
}

function Get-PerfilesNavegador {
    # Cada perfil tiene sus propias extensiones. La etiqueta es el nombre que ve la persona en el navegador.
    $familia = @(
        @('Google Chrome', $env:LOCALAPPDATA, 'Google\Chrome\User Data'), @('Microsoft Edge', $env:LOCALAPPDATA, 'Microsoft\Edge\User Data'),
        @('Brave', $env:LOCALAPPDATA, 'BraveSoftware\Brave-Browser\User Data'), @('Vivaldi', $env:LOCALAPPDATA, 'Vivaldi\User Data'),
        @('Chromium', $env:LOCALAPPDATA, 'Chromium\User Data'), @('Yandex', $env:LOCALAPPDATA, 'Yandex\YandexBrowser\User Data'),
        @('Epic Privacy Browser', $env:LOCALAPPDATA, 'Epic Privacy Browser\User Data'),
        @('Opera', $env:APPDATA, 'Opera Software\Opera Stable'), @('Opera GX', $env:APPDATA, 'Opera Software\Opera GX Stable'))
    foreach ($f in $familia) {
        if (-not $f[1]) { continue }
        $base = Join-Path $f[1] $f[2]
        if (-not (Test-Path -LiteralPath $base)) { continue }
        $estado = Read-Json (Join-Path $base 'Local State')
        $carpetas = @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(Default|Profile \d+)$' -or ($_.Name -notmatch '^(System|Guest) Profile$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'Preferences'))) })
        # Las versiones antiguas de Opera guardan el perfil en la misma carpeta base.
        if ($carpetas.Count -eq 0 -and (Test-Path -LiteralPath (Join-Path $base 'Preferences'))) { $carpetas = @(Get-Item -LiteralPath $base) }
        foreach ($c in $carpetas) {
            $uso = (Get-Item -LiteralPath (Join-Path $c.FullName 'Preferences') -Force -ErrorAction SilentlyContinue).LastWriteTime
            [pscustomobject]@{ Navegador = $f[0]; Tipo = 'Chromium'; Perfil = $c.Name; Ruta = $c.FullName; Uso = $uso; Etiqueta = "$($estado.profile.info_cache.($c.Name).name)" }
        }
    }
    if ($env:APPDATA) {
        foreach ($c in @(Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles') -Directory -ErrorAction SilentlyContinue)) {
            $uso = (Get-Item -LiteralPath (Join-Path $c.FullName 'prefs.js') -Force -ErrorAction SilentlyContinue).LastWriteTime
            if ($uso) { [pscustomobject]@{ Navegador = 'Mozilla Firefox'; Tipo = 'Firefox'; Perfil = $c.Name; Ruta = $c.FullName; Uso = $uso; Etiqueta = ($c.Name -replace '^[^.]+\.', '') } }
        }
    }
}

function Get-NombreExtension {
    param($Manifiesto, [string]$Carpeta)
    $nombre = "$($Manifiesto.name)"
    if ($nombre -match '^__MSG_(.+)__$') {
        $clave = $Matches[1]
        $nombre = "$((Read-Json (Join-Path $Carpeta "_locales\$($Manifiesto.default_locale)\messages.json")).$clave.message)"
        if (-not $nombre -and "$($Manifiesto.short_name)" -notlike '__MSG_*') { $nombre = "$($Manifiesto.short_name)" }
    }
    return $nombre
}

function Get-TextoPerfil {
    # Configuración del perfil: solo se usa para saber si una extensión sigue registrada.
    # Devuelve $null si no pudo leer los dos archivos: en ese caso no se puede afirmar que falte.
    param([string]$Ruta)
    $texto = ''
    foreach ($a in 'Preferences', 'Secure Preferences') {
        $archivo = Join-Path $Ruta $a
        if (-not (Test-Path -LiteralPath $archivo)) { continue }
        try { $texto += Get-Content -LiteralPath $archivo -Raw -Encoding UTF8 -ErrorAction Stop } catch { return $null }
    }
    if (-not $texto) { return $null }
    return $texto
}

function Read-Manifiesto {
    # Distingue por qué no se pudo leer. Si el acceso está bloqueado, no intenta otra vía.
    param([string]$Ruta)
    if (-not (Test-Path -LiteralPath $Ruta)) { return [pscustomobject]@{ Datos = $null; Motivo = 'sin archivos' } }
    try { $texto = Get-Content -LiteralPath $Ruta -Raw -Encoding UTF8 -ErrorAction Stop }
    catch {
        $motivo = 'no se pudo abrir'
        if ($_.Exception -is [UnauthorizedAccessException] -or $_.Exception.InnerException -is [UnauthorizedAccessException]) { $motivo = 'acceso bloqueado' }
        return [pscustomobject]@{ Datos = $null; Motivo = $motivo }
    }
    try { return [pscustomobject]@{ Datos = ($texto | ConvertFrom-Json); Motivo = '' } }
    catch { return [pscustomobject]@{ Datos = $null; Motivo = 'formato no reconocido' } }
}

function Get-FichaExtension {
    # Extensiones frecuentes, por identificador: nombre, nivel y razón. Revisado en diciembre de 2026.
    # El nivel describe acceso y antecedentes publicados. No afirma que una extensión sea maliciosa.
    param([string]$Id)
    $fichas = @{
        'dpadflhmiohjfhhaehelneimpllfbpcg' = @('TeraBox Download Assistant', 'PRECAUCIÓN', 'accede a todas las páginas, a las cookies y a las descargas')
        'gkojfkhlekighikafcpjkiklfbnlmeio' = @('Hola VPN', 'PRECAUCIÓN', 'VPN gratuita que ve por dónde navegas; fue nombrada en un informe de seguridad de 2015')
        'mjnbclmflcpookeapghfhapeffmpodij' = @('UltraSurf VPN', 'PRECAUCIÓN', 'VPN gratuita; su función Safe Browsing puede enviar a la empresa las direcciones que visitas')
        'fbcohnmimjicjdomonkcbcpbpnhggkip' = @('MyJDownloader', 'PRECAUCIÓN', 'accede a todas las páginas y al tráfico; fue retirada de la tienda de Chrome')
        'eccadcnpplfeojakfkjbpicbcndnaekc' = @('Gemini Watermark Remover (PureGemini)', 'REVISAR', 'trabaja dentro de Gemini y descarga archivos: consérvala solo si la usas')
        'jplgfhpmjnbigmhklmmbgecoobifkmpa' = @('Proton VPN', 'REVISAR', 'VPN conocida: tu navegación pasa por ella cuando está activa')
        'hnmpcagpplmpfojmgmnngilcnanddlhb' = @('Windscribe VPN', 'REVISAR', 'VPN conocida: accede a todas las páginas y tu navegación pasa por ella cuando está activa')
        'gighmmpiobklfepjocnamgkkbiglidom' = @('AdBlock', 'REVISAR', 'bloqueador conocido: necesita acceso a todas las páginas para quitar anuncios')
        'cjpalhdlnbpafiamejdnhcphjbkeiagm' = @('uBlock Origin', 'REVISAR', 'bloqueador conocido: necesita acceso a todas las páginas para quitar anuncios')
        'fcoeoabgfenejglbffodgkkbkcdhcgfn' = @('Claude', 'REVISAR', 'asistente de IA: puede leer páginas y actuar en los sitios que autorices')
        'bckjlihkmgolmgkchbpiponapgjenaoa' = @('Jungle Scout', 'REVISAR', 'herramienta para vender en Amazon: consérvala solo si la usas')
        'amjmjholfoknokffkiolahocokcaecnc' = @('Send Anywhere for Gmail', 'REVISAR', 'trabaja dentro de Gmail y sube archivos a un servidor externo')
        'jjphmlaoffndcnecccgemfdaaoighkel' = @('Floating for YouTube', 'REVISAR', 'aplicación antigua, sin versiones nuevas desde 2018')
        'ghbmnnjooekpmoecnnnilnnbdlolhkhi' = @('Google Docs Offline', 'SIN ALERTAS', 'de Google: abre tus documentos sin conexión')
        'lmjegmlicamnimmfhcmpkclmigmmcbeh' = @('Menú de aplicaciones de Drive', 'SIN ALERTAS', 'de Google: abre archivos de Drive en tus programas')
        'nmmhkkegccagdldgiimedpiccmgmieda' = @('Chrome Web Store Payments', 'SIN ALERTAS', 'componente de Google Chrome')
        'jmjflgjpcpepeafmmgdpfkogkghcpiha' = @('Edge relevant text changes', 'SIN ALERTAS', 'componente de Microsoft Edge')
        'njnmbehoahcemjhhgcdfjoeancdajghp' = @('Winter Horizon', 'SIN ALERTAS', 'tema visual para Microsoft Edge')
    }
    $x = $fichas[$Id]
    if ($x) { [pscustomobject]@{ Nombre = $x[0]; Nivel = $x[1]; Razon = $x[2] } }
}

function Get-NivelPermisos {
    # Para las extensiones que se pudieron leer: evalúa lo que piden, no lo que hacen.
    param([string[]]$Permisos, [bool]$Amplia, [bool]$Tema)
    if ($Tema) { return [pscustomobject]@{ Nivel = 'SIN ALERTAS'; Razon = 'tema visual' } }
    $delicados = [ordered]@{
        cookies = 'leer cookies de sesión'; debugger = 'controlar el navegador'; management = 'administrar otras extensiones'
        proxy = 'desviar tu navegación'; nativeMessaging = 'comunicarse con programas del equipo'; history = 'leer el historial'
        clipboardRead = 'leer lo que copias'; webRequest = 'ver el tráfico de las páginas'
    }
    $graves = @('cookies', 'debugger', 'management', 'proxy')
    $claves = @($delicados.Keys | Where-Object { $Permisos -ccontains $_ })
    $razones = @(); if ($Amplia) { $razones += 'puede leer todas las páginas que visitas' }
    $razones += @($claves | ForEach-Object { "puede $($delicados[$_])" })
    if ($razones.Count -eq 0) { return [pscustomobject]@{ Nivel = 'SIN ALERTAS'; Razon = 'no pide acceso a todas las páginas ni permisos delicados' } }
    $nivel = 'REVISAR'
    if ($Amplia -and @($claves | Where-Object { $graves -contains $_ }).Count -gt 0) { $nivel = 'PRECAUCIÓN' }
    return [pscustomobject]@{ Nivel = $nivel; Razon = ($razones -join '; ') }
}

function Get-Extensiones {
    # Lee el nombre y los permisos de cada extensión, en todos los perfiles. No lee historial, claves ni páginas.
    # Si no puede leer una, la informa igual (Leida = $false): omitirla haría creer que no existe.
    param([object[]]$Perfiles = @(Get-PerfilesNavegador))
    $amplio = '^(<all_urls>|(\*|https?)://\*/)'
    foreach ($p in $Perfiles) {
        if ($p.Tipo -eq 'Firefox') {
            foreach ($x in @((Read-Json (Join-Path $p.Ruta 'extensions.json')).addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' })) {
                $todas = [bool](@($x.userPermissions.origins) -match $amplio)
                $n = Get-NivelPermisos @($x.userPermissions.permissions) $todas $false
                [pscustomobject]@{ Navegador = $p.Navegador; Perfil = $p.Perfil; Nombre = "$($x.defaultLocale.name)"; Amplia = $todas; Leida = $true; Registrada = $true; Motivo = ''; Nivel = $n.Nivel; Razon = $n.Razon }
            }
            continue
        }
        $texto = $null; $configLeida = $false
        foreach ($id in @(Get-ChildItem -LiteralPath (Join-Path $p.Ruta 'Extensions') -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-p]{32}$' })) {
            $m = $null; $motivo = 'sin archivos'
            $ficha = Get-FichaExtension $id.Name
            foreach ($version in @(Get-ChildItem -LiteralPath $id.FullName -Directory -Force -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
                $lectura = Read-Manifiesto (Join-Path $version.FullName 'manifest.json')
                $m = $lectura.Datos
                if ($m) { break }
                if ($lectura.Motivo -ne 'sin archivos') { $motivo = $lectura.Motivo }
            }
            if (-not $m) {
                if (-not $configLeida) { $texto = Get-TextoPerfil $p.Ruta; $configLeida = $true }
                $registrada = $null
                if ($null -ne $texto) { $registrada = $texto -match ('"' + $id.Name + '"\s*:\s*\{') }
                $nombre = $id.Name
                $nivel = 'SIN DATOS'; $razon = 'no se pudo leer y no está en la lista de extensiones conocidas'
                if ($ficha) { $nombre = "$($ficha.Nombre) ($($id.Name))"; $nivel = $ficha.Nivel; $razon = $ficha.Razon }
                [pscustomobject]@{ Navegador = $p.Navegador; Perfil = $p.Perfil; Nombre = $nombre; Amplia = $false; Leida = $false; Registrada = $registrada; Motivo = $motivo; Nivel = $nivel; Razon = $razon }
                continue
            }
            $nombre = Get-NombreExtension $m $version.FullName
            if (-not $nombre) { $nombre = "sin nombre ($($id.Name))" }
            $permisos = @($m.permissions) + @($m.host_permissions) + @($m.content_scripts | ForEach-Object { $_.matches })
            $todas = [bool]($permisos -match $amplio)
            $n = $ficha
            if (-not $n) { $n = Get-NivelPermisos @($permisos | ForEach-Object { "$_" }) $todas ([bool]$m.theme) }
            [pscustomobject]@{ Navegador = $p.Navegador; Perfil = $p.Perfil; Nombre = $nombre; Amplia = $todas; Leida = $true; Registrada = $true; Motivo = ''; Nivel = $n.Nivel; Razon = $n.Razon }
        }
    }
}

function Test-NavegadorInstalado {
    # Si Windows no informa ningún navegador, no se puede afirmar que uno falte.
    param([string]$Navegador, [string[]]$Instalados)
    if (@($Instalados).Count -eq 0) { return $true }
    $corto = $Navegador -replace '^(Google|Microsoft|Mozilla) ', ''
    return @($Instalados | Where-Object { $_ -like "*$corto*" }).Count -gt 0
}

function Show-Navegadores {
    Write-Titulo 'Navegadores, perfiles y extensiones'
    $instalados = @(Get-NavegadoresRegistrados | Sort-Object -Unique)
    $texto = 'no informados'; if ($instalados.Count -gt 0) { $texto = $instalados -join ', ' }
    Write-Linea "Instalados: $texto | predeterminado: $(Get-NavegadorPredeterminado)"
    $perfiles = @(Get-PerfilesNavegador)
    $extensiones = @(Get-Extensiones $perfiles)
    $script:ExtensionesPrecaucion = @($extensiones | Where-Object { $_.Nivel -eq 'PRECAUCIÓN' -and (Test-NavegadorInstalado $_.Navegador $instalados) })
    # Los restos de navegadores desinstalados se muestran aparte y no se cuentan como activos.
    $activas = @($extensiones | Where-Object { Test-NavegadorInstalado $_.Navegador $instalados })
    $sinLeer = @($activas | Where-Object { -not $_.Leida })
    Write-Linea "Perfiles: $($perfiles.Count) | extensiones leídas: $($activas.Count - $sinLeer.Count) | sin leer: $($sinLeer.Count)"
    foreach ($p in $perfiles) {
        $suyas = @($extensiones | Where-Object { $_.Navegador -eq $p.Navegador -and $_.Perfil -eq $p.Perfil } | Sort-Object @{ Expression = { @('PRECAUCIÓN', 'REVISAR', 'SIN DATOS', 'SIN ALERTAS').IndexOf($_.Nivel) } }, Nombre -Unique)
        $uso = 'sin fecha'; if ($p.Uso) { $uso = '{0:dd-MM-yyyy}' -f $p.Uso }
        $noLeidas = @($suyas | Where-Object { -not $_.Leida }).Count
        $detalle = "extensiones: $($suyas.Count - $noLeidas)"; if ($noLeidas -gt 0) { $detalle += " | sin leer: $noLeidas" }
        Write-Linea "$($p.Navegador) | perfil: $($p.Perfil) | último uso: $uso | $detalle"
        # El nombre visible puede ser el de una persona: se muestra en pantalla, pero no se guarda.
        if ($p.Etiqueta) { Write-Host "    Nombre en el navegador: $($p.Etiqueta)" }
        if ($p.Uso -and $p.Uso -lt (Get-Date).AddDays(-180)) { Write-Linea '    Sin uso hace más de 6 meses. Antes de eliminarlo, revisa si guarda favoritos o contraseñas.' 'Yellow' }
        if (-not (Test-NavegadorInstalado $p.Navegador $instalados)) {
            Write-Linea '    Windows no lo muestra como instalado: puede ser un resto de un navegador desinstalado.'
            if ($suyas.Count -gt 0) { Write-Linea "    Extensiones guardadas ahí, que no se cuentan como activas: $(@($suyas | ForEach-Object { $_.Nombre -replace ' \([a-p]{32}\)$', '' }) -join ', ')." }
            continue
        }
        foreach ($x in @($suyas | Where-Object { $_.Nivel -ne 'SIN ALERTAS' })) {
            $color = 'Yellow'; if ($x.Nivel -eq 'PRECAUCIÓN') { $color = 'Red' }
            Write-Linea "    [$($x.Nivel)] $($x.Nombre -replace ' \([a-p]{32}\)$', ''): $($x.Razon)." $color
            if (-not $x.Leida -and ($x.Motivo -ne 'acceso bloqueado' -or $x.Registrada)) {
                $estado = 'puede estar activa: confírmala en el navegador'
                if ($x.Registrada) { $estado = 'figura en la configuración: confírmala en el navegador' }
                elseif ($x.Motivo -eq 'sin archivos' -and $x.Registrada -eq $false) { $estado = 'no figura en la configuración: puede ser un resto' }
                Write-Linea "        Lectura: $($x.Motivo) | $estado"
            }
        }
        $bien = @($suyas | Where-Object { $_.Nivel -eq 'SIN ALERTAS' } | ForEach-Object { $_.Nombre -replace ' \([a-p]{32}\)$', '' })
        if ($bien.Count -gt 0) { Write-Linea "    [SIN ALERTAS] $($bien -join ', ')" }
    }
    foreach ($n in $instalados) {
        $corto = $n -replace '^(Google|Microsoft|Mozilla) ', '' -replace ' (Stable|Browser|Internet Browser)$', ''
        if (@($perfiles | Where-Object { $_.Navegador -like "*$corto*" -or $n -like "*$($_.Navegador)*" }).Count -eq 0) { Write-Linea "$n | no se encontraron perfiles en esta cuenta de Windows, o esta herramienta no sabe leerlos." }
    }
    if ($sinLeer.Count -gt 0) {
        Write-Linea 'Hay extensiones que no se pudieron leer. No las borres por aparecer aquí: confírmalas en el menú Extensiones de cada perfil.' 'Yellow'
        if (@($sinLeer | Where-Object { $_.Motivo -eq 'acceso bloqueado' }).Count -gt 0) {
            Write-Linea "Acceso bloqueado en $(@($sinLeer | Where-Object { $_.Motivo -eq 'acceso bloqueado' }).Count) extensiones: Windows negó la lectura. Puede ser el antivirus protegiendo los navegadores. No desactives esa protección para completar esta lista."
        }
    }
    if ($activas.Count -gt 0) {
        Write-Linea 'Qué significa cada nivel:'
        foreach ($g in @(
                @('PRECAUCIÓN', 'mucho acceso o antecedentes publicados. Quítala si no la necesitas.'),
                @('REVISAR', 'tiene acceso importante o conviene confirmar que la usas. Consérvala solo si la reconoces.'),
                @('SIN DATOS', 'no se pudo evaluar. Busca su nombre en el menú Extensiones; si no la reconoces, quítala.'),
                @('SIN ALERTAS', 'no se encontraron señales de riesgo. Puedes conservarla.'))) {
            Write-Linea "  $($g[0]) ($(@($activas | Where-Object { $_.Nivel -eq $g[0] }).Count)): $($g[1])"
        }
        Write-Linea 'Es una orientación según sus permisos y antecedentes: no prueba que una extensión sea maliciosa ni garantiza que sea segura. Puede cambiar con una actualización.'
        Write-Linea 'Cada perfil tiene sus propias extensiones. Para quitar una, abre ese navegador, cambia al perfil indicado y entra al menú Extensiones.'
    }
    Write-Linea 'Solo se revisa la cuenta de Windows actual. No se lee el historial, los favoritos ni las contraseñas.'
}

function Get-HostsModificado {
    # Líneas activas del archivo hosts, sin las habituales de localhost y Docker.
    param([string]$Ruta = "$env:SystemRoot\System32\drivers\etc\hosts")
    @(Get-Content -LiteralPath $Ruta -ErrorAction SilentlyContinue | ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ -and $_ -notmatch '^(127\.0\.0\.1|::1)\s+localhost$|docker\.internal$' })
}

function Get-Proxy {
    $v = Get-ValoresRegistro 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    if ([int]$v['ProxyEnable'] -eq 1 -and $v['ProxyServer']) { "$($v['ProxyServer'])" }
    if ($v['AutoConfigURL']) { "automático: $($v['AutoConfigURL'])" }
}

function Get-NombreDns {
    param([string]$Ip, [string]$Router)
    if ($Ip -eq $Router) { return 'router' }
    if ($Ip -match '^(1\.1\.1\.|1\.0\.0\.)') { return 'Cloudflare' }
    if ($Ip -in '8.8.8.8', '8.8.4.4') { return 'Google' }
    if ($Ip -in '9.9.9.9', '149.112.112.112') { return 'Quad9' }
    if ($Ip -in '208.67.222.222', '208.67.220.220') { return 'OpenDNS' }
    if (Test-IpLocal $Ip) { return 'equipo de tu red' }
    return 'confirma que sea de tu proveedor'
}

function Get-Dns {
    $red = Get-RedActiva
    if (-not $red) { return }
    foreach ($ip in @((Get-DnsClientServerAddress -InterfaceIndex $red.Indice -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses)) {
        if ($ip) { "$ip ($(Get-NombreDns $ip $red.Router))" }
    }
}

function Test-EscritorioRemoto {
    $v = Get-ValoresRegistro 'HKLM' 'SYSTEM\CurrentControlSet\Control\Terminal Server'
    return ($null -ne $v['fDenyTSConnections'] -and [int]$v['fDenyTSConnections'] -eq 0)
}

function Get-Administradores {
    # El grupo se busca por su identificador, que no depende del idioma.
    try { return @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | ForEach-Object { "$($_.Name)" }) } catch { return @() }
}

function Find-ProblemasOcultos {
    $dudosas = @($script:ExtensionesPrecaucion | Where-Object { $_ })
    if ($dudosas.Count -gt 0) {
        New-Problema 'Software' "Extensiones del navegador con precaución: $(@($dudosas | ForEach-Object { "$($_.Nombre -replace ' \([a-p]{32}\)$', '') en $($_.Navegador), perfil $($_.Perfil)" }) -join '; ')" `
            'Si no las necesitas, quítalas desde el menú Extensiones de ese perfil. El porqué está en "Navegadores, perfiles y extensiones".' 'Si una vuelve a aparecer sola, analiza el equipo con el antivirus y revisa la sincronización del navegador.'
    }
    foreach ($x in @(@(Get-TareasAjenas) + @(Get-ServiciosAjenos) | Where-Object { $_.Dudoso })) {
        New-Problema 'Software' "Se ejecuta solo desde un lugar poco habitual: $($x.Nombre) | $($x.Ruta)" `
            'Averigua a qué programa pertenece y analiza ese archivo con el antivirus. No lo borres a mano.' 'Si nadie lo reconoce o el antivirus lo detecta, pide ayuda a un técnico y no ingreses claves en este equipo.'
    }
    $hosts = @(Get-HostsModificado)
    if ($hosts.Count -gt 0) {
        New-Problema 'Software' "El archivo hosts tiene $($hosts.Count) líneas agregadas" `
            'Puede ser normal: bloqueadores y programas de desarrollo lo usan. Revisa las líneas que muestra el informe.' 'Si apuntan a un banco, un correo o una red social, no ingreses claves y analiza el equipo.'
    }
    $proxy = @(Get-Proxy)
    if ($proxy.Count -gt 0) {
        New-Problema 'Software' "La navegación pasa por un proxy: $($proxy -join ', ')" `
            'Si es de tu trabajo o de una VPN, está bien. Si no lo reconoces, desactívalo en Configuración > Red e Internet > Proxy.' 'Si se vuelve a activar solo, analiza el equipo con el antivirus.'
    }
    if (Test-EscritorioRemoto) {
        New-Problema 'Software' 'El escritorio remoto está activado' `
            'Si no lo usas, desactívalo en Configuración > Sistema > Escritorio remoto.' 'Si lo necesitas, usa una clave larga y no lo expongas a internet desde el router.'
    }
}

function Show-Ocultos {
    Write-Titulo 'Programas ocultos y cambios sospechosos'
    Write-Linea 'Aparecer en esta lista no significa que sea malicioso. Revisa lo que no reconozcas.'
    foreach ($grupo in @(@('Tareas programadas', @(Get-TareasAjenas)), @('Servicios que inician solos', @(Get-ServiciosAjenos)))) {
        $lista = @($grupo[1])
        Write-Linea "$($grupo[0]) que no son de Windows: $($lista.Count)"
        foreach ($x in @($lista | Sort-Object @{ e = { -not $_.Dudoso } }, Nombre | Select-Object -First 25)) {
            $marca = ''; $color = 'Gray'; if ($x.Dudoso) { $marca = 'REVISAR: '; $color = 'Yellow' }
            Write-Linea "  $marca$($x.Nombre) | $(Get-Firma $x.Ruta) | $($x.Ruta)" $color
        }
        if ($lista.Count -gt 25) { Write-Linea "  ...y $($lista.Count - 25) más." }
    }
    $hosts = @(Get-HostsModificado)
    if ($hosts.Count -eq 0) { Write-Linea 'Archivo hosts: sin cambios.' } else { Write-Linea "Archivo hosts: $($hosts.Count) líneas agregadas." 'Yellow'; foreach ($h in @($hosts | Select-Object -First 10)) { Write-Linea "  $h" } }
    $proxy = @(Get-Proxy); $texto = 'no hay'; if ($proxy.Count -gt 0) { $texto = $proxy -join ', ' }
    Write-Linea "Proxy: $texto"
    $dns = @(Get-Dns); $texto = 'no informado'; if ($dns.Count -gt 0) { $texto = $dns -join ', ' }
    Write-Linea "DNS: $texto"
    $remoto = 'desactivado'; if (Test-EscritorioRemoto) { $remoto = 'activado' }
    Write-Linea "Escritorio remoto: $remoto"
    $admins = @(Get-Administradores)
    Write-Linea "Cuentas con permisos de administrador: $($admins.Count)"
    # Los nombres se muestran en pantalla, pero no se guardan en el informe.
    foreach ($a in $admins) { Write-Host "  $a" }
}

# --------------------------------------------------------- Preparación para IA

function Get-NivelIaLocal {
    # Guía orientativa para modelos comprimidos (4 bits). La velocidad real depende del modelo.
    param([double]$Ram, [double]$Vram)
    $v = [math]::Round($Vram / 1GB); $m = [math]::Round($Ram / 1GB)
    if ($v -ge 24) { return 'modelos grandes, de unos 30B, en la tarjeta de video' }
    if ($v -ge 16) { return 'modelos de hasta unos 20B, en la tarjeta de video' }
    if ($v -ge 12) { return 'modelos de hasta unos 14B, en la tarjeta de video' }
    if ($v -ge 8) { return 'modelos de 7B a 8B, en la tarjeta de video' }
    if ($v -ge 4 -and $m -ge 16) { return 'modelos pequeños, de 3B a 4B, en la tarjeta de video' }
    if ($m -ge 32) { return 'modelos de 7B a 14B con el procesador: funcionan, pero lentos' }
    if ($m -ge 16) { return 'modelos de 3B a 8B con el procesador: funcionan, pero lentos' }
    return 'no recomendable con esta memoria. Usa IA en la nube'
}

function Get-MejorasIa {
    # En orden: primero lo que sirve para todas las IA y al final lo que solo ayuda a la IA local.
    param([double]$Ram, [double]$RamLibre, [double]$Vram, [double]$Libre, [double]$Disco, [bool]$Portatil, [bool]$Vencido)
    $m = [math]::Round($Ram / 1GB)
    if ($Vencido) { 'Windows: pasa a una versión con soporte. Los navegadores y las apps de IA pueden dejar de actualizarse en un sistema antiguo.' }
    if ($m -gt 0 -and $m -lt 16) { "RAM: es la mejora principal. $(Get-ConsejoMemoria (Get-MemoriaFisica))" }
    elseif ($m -ge 16 -and $m -lt 32) { 'RAM: alcanza para IA en la nube. Sube a 32 GB solo si usarás IA local o muchos programas a la vez.' }
    elseif ($m -ge 32) { 'RAM: es suficiente. No hace falta comprar más para IA en la nube.' }
    if ($RamLibre -lt 4GB -and $m -ge 8) { "RAM disponible: quedan $(Format-Tamano $RamLibre). Cierra pestañas y programas antes de trabajar con IA." }
    if ($Disco -gt 0 -and $Libre / $Disco -lt 0.2) { "Espacio: quedan $(Format-Tamano $Libre). Libera el disco de Windows antes de descargar modelos: cada uno suele ocupar varios GB." }
    if ($Vram -lt 8GB) {
        if ($Portatil) { 'Tarjeta de video: en un notebook no conviene cambiarla. Para IA local rápida, planifica otro equipo; para IA en la nube no hace falta.' }
        else { 'Tarjeta de video: solo si quieres IA local rápida. Busca una con 12 GB o más, y confirma antes la fuente de poder, el espacio en la caja y el conector. Para IA en la nube no hace falta.' }
    }
}

function Show-Ia {
    Write-Titulo 'Preparación para IA'
    $os = Get-CimInstance Win32_OperatingSystem
    $ram = [double](Get-MemoriaFisica).Total; if ($ram -le 0) { $ram = [double]$os.TotalVisibleMemorySize * 1KB }
    $libre = [double]$os.FreePhysicalMemory * 1KB
    $gb = [math]::Round($ram / 1GB)
    $build = [int]$os.BuildNumber
    $vencido = [bool](Get-SoporteWindows $os).Vencido
    $dedicados = @(Get-Video | Where-Object { -not $_.Integrado } | Sort-Object Bytes -Descending)
    $vram = [double]0; if ($dedicados.Count -gt 0) { $vram = $dedicados[0].Bytes }

    Write-Linea 'IA en la nube: el modelo corre en internet y tu equipo solo muestra la respuesta.'
    $nube = 'cómoda'; if ($gb -lt 16) { $nube = 'básica: cierra lo que no uses' }; if ($gb -lt 8) { $nube = 'puede ser lenta o inestable' }
    Write-Linea "  ChatGPT, Gemini, Claude, DeepSeek, Copilot, Grok y Perplexity en el navegador: $nube."
    $codigo = 'compatible'; if ($build -lt 17763) { $codigo = 'necesita Windows 10 versión 1809 o posterior' } elseif ($gb -lt 4) { $codigo = 'necesita 4 GB de RAM' }
    Write-Linea "  Claude Code: $codigo."

    Write-Linea 'IA local: el modelo corre dentro del equipo, sin enviar tus textos a internet.'
    $ollama = 'compatible'; if ($build -lt 19045) { $ollama = 'necesita Windows 10 versión 22H2 o posterior' }
    Write-Linea "  Ollama: $ollama."
    $nvidia = @($dedicados | Where-Object { $_.Nombre -match 'NVIDIA' } | Select-Object -First 1)
    if ($nvidia.Count -gt 0 -and $nvidia[0].Version -match '^\d{3}\.\d{2}$' -and [version]$nvidia[0].Version -lt [version]'551.61') {
        Write-Linea "  Para que Ollama use la tarjeta NVIDIA, actualiza su driver a la versión 551.61 o posterior (tienes $($nvidia[0].Version))." 'Yellow'
    }
    $lm = 'compatible'; if ($gb -lt 16) { $lm = 'recomienda 16 GB de RAM' }
    if ((Get-Avx2) -ne $true) { $lm += ' | confirma que el procesador tenga AVX2: es obligatorio' }
    Write-Linea "  LM Studio: $lm."
    Write-Linea "  Capacidad estimada: $(Get-NivelIaLocal $ram $vram)."

    Write-Linea 'Qué conviene mejorar para usar IA, en orden:'
    $disco = New-Object IO.DriveInfo $env:SystemDrive
    foreach ($x in @(Get-MejorasIa $ram $libre $vram $disco.AvailableFreeSpace $disco.TotalSize (Test-Portatil) $vencido)) { Write-Linea "  - $x" }
    Write-Linea 'No escribas claves, datos bancarios ni documentos privados en una IA sin revisar antes su política de privacidad.'
}

# ------------------------------------------------------------ Revisión física

function Get-RevisionFisica {
    # Lo que un programa no puede confirmar. Marca como prioridad lo que coincide con señales del equipo.
    param([bool]$Portatil, $Apagados, [bool]$ErroresHardware, [int]$Frenos, [bool]$PocosDatosDisco)
    $corte = $Apagados.SinCausa -ge 3
    $alApagar = $Apagados.AlApagar -ge 3
    $calor = $Frenos -gt 0 -or $ErroresHardware -or $corte
    $punto = { param($Prioridad, $Texto, $Quien) [pscustomobject]@{ Prioridad = [bool]$Prioridad; Texto = $Texto; Quien = $Quien } }
    if ($Portatil) {
        & $punto $corte 'Cargador y batería: prueba con otro cargador compatible. Si la batería está hinchada, apaga el equipo y no lo uses.' 'tú / técnico'
        & $punto $calor 'Ventilación: que salga aire por las rejillas y no haya ruidos raros. La limpieza interna y la pasta térmica requieren abrirlo.' 'tú / técnico'
        & $punto $false 'Bisagras, carcasa y conector de carga: que no estén sueltos ni quebrados.' 'tú'
    }
    else {
        & $punto ($corte -or $alApagar) 'Fuente de poder: marca, potencia y antigüedad. Que un técnico mida los voltajes o pruebe otra fuente.' 'técnico'
        & $punto ($corte -or $alApagar) 'Enchufe, zapatilla y cable: prueba otro enchufe directo. No cortes la corriente hasta que se apaguen las luces.' 'tú'
        & $punto $calor 'Polvo, ventiladores y pasta térmica: que todos los ventiladores giren y el disipador esté firme.' 'tú / técnico'
        & $punto $ErroresHardware 'Placa madre: busca condensadores hinchados, manchas o partes quemadas.' 'técnico'
        & $punto ($ErroresHardware -or $corte) 'Módulos de RAM, tarjeta de video y cables internos: que estén bien encajados.' 'técnico'
    }
    & $punto $calor 'Temperatura del procesador: mírala en la BIOS o con HWiNFO, en reposo y trabajando. Compárala con el máximo que publica el fabricante.' 'tú / técnico'
    & $punto $PocosDatosDisco 'Disco: ruidos, golpes o desconexiones. Un disco mecánico que hace clic debe respaldarse de inmediato.' 'tú'
    & $punto $false 'Pantalla, teclado, mouse, cámara, micrófono, parlantes y puertos USB: prueba cada uno.' 'tú'
}

function Show-RevisionFisica {
    Write-Titulo 'Revisión física recomendada'
    Write-Linea 'Ningún programa puede confirmar esto. Marca cada punto cuando lo revises.'
    $malos = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { "$($_.HealthStatus)" -and "$($_.HealthStatus)" -ne 'Healthy' }).Count -gt 0
    $errores = @(Get-EventosRecientes 'System' 'Microsoft-Windows-WHEA-Logger' 18).Count -gt 0
    $frenos = @(Get-EventosRecientes 'System' 'Microsoft-Windows-Kernel-Processor-Power' 37).Count
    foreach ($x in @(Get-RevisionFisica (Test-Portatil) (Get-Apagados) $errores $frenos $malos | Sort-Object @{ e = { -not $_.Prioridad } } )) {
        $marca = ''; $color = 'Gray'; if ($x.Prioridad) { $marca = 'PRIORIDAD: '; $color = 'Yellow' }
        Write-Linea "  [ ] $marca$($x.Texto) (Quién: $($x.Quien))" $color
    }
    Write-Linea 'Antes de abrir el equipo: respalda, apaga, desenchufa y descarga la electricidad estática tocando un metal conectado a tierra.'
    Write-Linea 'Nunca abras la fuente de poder: puede dar una descarga incluso desenchufada. Si el equipo tiene garantía, consulta antes.'
}

# ------------------------------------------------- Plan para dejarlo más rápido

function Show-Plan {
    # Resume, en orden, lo que más ayuda en este equipo.
    param($Medicion)
    Write-Titulo 'Plan para dejarlo más rápido'
    $pasos = @()
    $recuperable = [double](Get-Hibernacion) + [double](@(Get-TemporalesAntiguos) | Measure-Object Length -Sum).Sum
    $porcentaje = 100; if ($Medicion.Disco) { $porcentaje = 100 * $Medicion.Libre / $Medicion.Disco }
    if ($porcentaje -lt 20) {
        $pasos += 'Espacio: deja al menos 20 % libre en el disco de Windows. Tienes {0:N0} %. Hacen falta unos {1}.' -f $porcentaje, (Format-Tamano (0.2 * $Medicion.Disco - $Medicion.Libre))
    }
    if ($recuperable -gt 1GB) { $pasos += "Limpieza: hibernación y temporales suman $(Format-Tamano $recuperable). Se ofrecen por separado más abajo." }
    $sobran = @(Get-ProgramasInicio | Where-Object { $_.Activo -and @('Opcional', 'Nube') -contains $_.Tipo })
    if ($sobran.Count -gt 0) { $pasos += "Inicio y RAM: programas opcionales que se abren con Windows: $($sobran.Count) ($(($sobran | ForEach-Object { Get-NombreInicio $_.Nombre }) -join ', ')). Puedes desactivarlos uno por uno." }
    $pesadas = @(Get-AppsPesadas | Where-Object { $_.Bytes -gt 1GB })
    if ($pesadas.Count -gt 0) { $pasos += "RAM ahora: $(($pesadas | ForEach-Object { "$($_.Nombre) usa $(Format-Tamano $_.Bytes)" }) -join ', '). Cierra lo que no estés usando." }
    if (@(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { "$($_.MediaType)" -eq 'HDD' }).Count -gt 0) { $pasos += 'Disco: si Windows está en un disco mecánico, pasarlo a un SSD es la mejora más notoria.' }
    if ($pasos.Count -eq 0) { Write-Linea 'No se detectó nada importante que lo esté frenando.' 'Green' }
    $n = 0; foreach ($x in $pasos) { $n++; Write-Linea "  $n. $x" }
    Write-Linea 'Tener memoria ocupada no siempre es malo: Windows la usa para abrir más rápido los programas. Importa cuando queda poca disponible.'
}

# ------------------------------------------------------------------ Cambios

function New-PuntoRestauracion {
    $antes = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | ForEach-Object { $_.SequenceNumber })
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
    Checkpoint-Computer -Description 'Antes de SafePC-CheckUP' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
    $nuevo = @(Get-ComputerRestorePoint | Where-Object { $antes -notcontains $_.SequenceNumber })
    if ($nuevo.Count -eq 0) {
        $reciente = Get-PuntoReciente
        if ($reciente) { return ('Aviso: Windows permite un punto automático cada 24 horas y ya tienes uno del {0:dd-MM-yyyy HH:mm}, que sirve para volver atrás.' -f $reciente.Fecha) }
        throw 'Windows no creó un punto nuevo. Suele permitir solo uno automático cada 24 horas. Antes de reparar podrás crearlo a mano.'
    }
    $script:PuntoNuevo = $true
    return "punto número $($nuevo[-1].SequenceNumber)."
}

function ConvertFrom-FechaWmi { param([string]$Texto) return [Management.ManagementDateTimeConverter]::ToDateTime($Texto) }

function Get-PuntoReciente {
    # Punto de restauración más nuevo de las últimas 24 horas. Requiere administrador.
    $limite = (Get-Date).AddHours(-24)
    foreach ($p in @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber -Descending)) {
        try { $fecha = ConvertFrom-FechaWmi $p.CreationTime } catch { continue }
        if ($fecha -ge $limite) { return [pscustomobject]@{ Numero = $p.SequenceNumber; Fecha = $fecha; Nombre = $p.Description } }
        return
    }
}

function Open-ProteccionSistema {
    # Lleva a la pantalla de Windows, espera a la persona y comprueba que exista un punto nuevo.
    $antes = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | ForEach-Object { $_.SequenceNumber })
    Start-Process SystemPropertiesProtection.exe -ErrorAction Stop
    Write-Host ''
    Write-Host '1. Elige el disco de Windows (normalmente C:).'
    Write-Host '2. Si la protección dice "Desactivado", pulsa Configurar, elige Activar y Aceptar.'
    Write-Host '3. Pulsa Crear, escribe un nombre y espera el mensaje de confirmación.'
    [void](Read-Host 'Cuando Windows confirme que lo creó, vuelve aquí y presiona Enter')
    $nuevo = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object { $antes -notcontains $_.SequenceNumber })
    if ($nuevo.Count -eq 0) { throw 'No se detectó un punto de restauración nuevo.' }
    $script:PuntoNuevo = $true
    return "punto número $($nuevo[-1].SequenceNumber) creado."
}

function Request-PuntoRestauracion {
    # Se llama antes de cada reparación de Windows.
    param([bool]$EsAdmin)
    Write-Linea ''
    Write-Linea 'ANTES DE REPARAR WINDOWS: ten un punto de restauración.' 'Cyan'
    Write-Linea 'Por qué: la reparación reemplaza archivos del sistema. Si después Windows, un driver o un programa falla,'
    Write-Linea 'el punto permite volver al estado anterior. No respalda tus documentos: cópialos aparte.'
    if ($EsAdmin) {
        $punto = Get-PuntoReciente
        if ($punto) {
            Write-Linea ("Ya tienes uno de las últimas 24 horas: '{0}' (número {1}, {2:dd-MM-yyyy HH:mm})." -f `
                $punto.Nombre, $punto.Numero, $punto.Fecha) 'Green'
            Write-Linea 'Volver a ese punto también deshace drivers y programas instalados después. Lo ideal es crear uno nuevo ahora.'
        }
    }
    Invoke-Cambio -EsAdmin $EsAdmin -NecesitaAdmin $true -Titulo 'Crear un punto de restauración antes de reparar' `
        -QueHace 'Abre la pantalla Protección del sistema, te indica los pasos y espera a que termines.' `
        -Riesgo 'Bajo. Ocupa algo de espacio en el disco.' `
        -Deshacer 'Puedes borrar los puntos en esa misma pantalla, con Configurar.' `
        -Accion { Open-ProteccionSistema }
    if ($EsAdmin -and -not $script:ModoSoloRevisar -and -not (Get-PuntoReciente)) {
        Write-Linea 'Aviso: no hay un punto de restauración reciente. Es mejor omitir la reparación hasta crearlo.' 'Red'
    }
}

function Get-AvisoSinPunto {
    # Texto para cada reparación cuando no se creó un punto nuevo en esta sesión. Vacío si se creó.
    param([bool]$EsAdmin)
    if ($script:PuntoNuevo -or -not $EsAdmin) { return '' }
    $punto = Get-PuntoReciente
    if ($punto) {
        return ("ATENCIÓN: no se creó un punto nuevo. Solo tienes el de {0:dd-MM-yyyy HH:mm}; volver a él deshace los drivers y programas instalados después." -f $punto.Fecha)
    }
    return 'ALTO: no hay un punto de restauración reciente. Si algo falla, no podrás volver atrás. Recomendado: presiona Enter para omitir.'
}

# ------------------------------------------------- Resultado de las reparaciones

function Get-LineasCbs {
    # Lee del registro de Windows las líneas útiles escritas desde una hora. Solo lectura.
    param([datetime]$Desde, [string]$Carpeta = (Join-Path $env:windir 'Logs\CBS'))
    $marca = $Desde.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    $archivos = @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.log' -File -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -like 'CbsPersist*' -and $_.LastWriteTime -ge $Desde) -or $_.Name -eq 'CBS.log' } | Sort-Object LastWriteTime)
    foreach ($archivo in $archivos) {
        $flujo = $null; $lector = $null
        try {
            # Windows puede tener el archivo abierto: se comparte la lectura y la escritura.
            $flujo = [IO.File]::Open($archivo.FullName, 'Open', 'Read', 'ReadWrite, Delete')
            $lector = New-Object IO.StreamReader($flujo)
            while ($null -ne ($linea = $lector.ReadLine())) {
                if (($linea.Contains('[SR]') -or $linea.Contains(' Corruption:')) -and [string]::CompareOrdinal($linea, $marca) -ge 0) { $linea }
            }
        }
        catch { continue }
        finally { if ($lector) { $lector.Dispose() } elseif ($flujo) { $flujo.Dispose() } }
    }
}

function Get-ResultadoSfc {
    param([string[]]$Lineas, [int]$Codigo)
    $sinReparar = @($Lineas -match '\[SR\] Cannot repair' -replace '^.*\[SR\] ', '' | Sort-Object -Unique).Count
    $reparados = @($Lineas -match '\[SR\] Repairing (corrupted )?file' -replace '^.*\[SR\] ', '' | Sort-Object -Unique).Count
    if ($sinReparar -gt 0) { throw "sfc encontró daños y no pudo reparar todo. Avisos sin reparar: $sinReparar. Archivos reparados: $reparados." }
    if (@($Lineas -match '\[SR\] Repair complete').Count -eq 0) {
        return "sfc terminó (código $Codigo), pero no se pudo leer su resultado. Lee su mensaje en pantalla."
    }
    if ($reparados -gt 0) { return "sfc encontró daños y reparó $reparados archivos. Reinicia el equipo." }
    if (@($Lineas -match '\[SR\] Repairing [1-9]\d* components').Count -gt 0) { return 'sfc encontró daños y los reparó. Reinicia el equipo.' }
    return 'sfc no encontró archivos de Windows dañados.'
}

function Get-ResultadoDism {
    # Resume cuántos daños encontró y reparó DISM. Vacío si el registro no lo dice.
    param([string[]]$Lineas)
    $total = @($Lineas -match 'Total Detected Corruption:\s*\d+')
    $hechos = @($Lineas -match 'Total Repaired Corruption:\s*\d+')
    if ($total.Count -eq 0 -or $hechos.Count -eq 0) { return '' }
    $t = [int]($total[-1] -replace '^.*:\s*', ''); $h = [int]($hechos[-1] -replace '^.*:\s*', '')
    if ($t -eq 0) { return 'DISM no encontró daños.' }
    return "DISM reparó $h de $t daños. Quedan $($t - $h)."
}

function Repair-Imagen {
    $inicio = Get-Date
    $p = Start-Process -FilePath dism.exe -ArgumentList @('/Online', '/Cleanup-Image', '/RestoreHealth') -NoNewWindow -Wait -PassThru
    $resumen = Get-ResultadoDism @(Get-LineasCbs $inicio)
    if (@(0, 3010) -contains $p.ExitCode) { return $resumen }
    $codigo = '0x{0:X8}' -f $p.ExitCode
    $consejo = 'Instala las actualizaciones de Windows, reinicia y repite.'
    if (@('0x800F0915', '0x800F081F') -contains $codigo) { $consejo = "Windows no encontró copias sanas para completar la reparación. $consejo" }
    throw ("$resumen DISM terminó con el código $codigo. $consejo").Trim()
}

function Repair-Archivos {
    $inicio = Get-Date
    $p = Start-Process sfc.exe -ArgumentList '/scannow' -NoNewWindow -Wait -PassThru
    return (Get-ResultadoSfc @(Get-LineasCbs $inicio) $p.ExitCode)
}

function Test-SistemaArchivos {
    # Repair-Volume -Scan equivale a chkdsk /scan y su respuesta no depende del idioma.
    $resultado = "$(Repair-Volume -DriveLetter $env:SystemDrive[0] -Scan -ErrorAction Stop)"
    if ($resultado -eq 'NoErrorsFound') { return 'no se encontraron errores en el sistema de archivos.' }
    return "Windows respondió: $resultado. Respalda tus archivos y pide ayuda antes de ejecutar una reparación."
}

function Get-TemporalesAntiguos {
    if (-not $env:LOCALAPPDATA) { return }
    $raiz = Join-Path $env:LOCALAPPDATA 'Temp'
    if (-not (Test-Path -LiteralPath $raiz)) { return }
    $limite = (Get-Date).AddDays(-7)
    Get-ArchivosSeguro $raiz | Where-Object { $_.LastWriteTime -lt $limite -and $_.CreationTime -lt $limite }
}

function Remove-Temporales {
    param([object[]]$Archivos)
    $borrados = 0; $bytes = 0; $fallidos = 0
    foreach ($a in $Archivos) {
        $tamano = $a.Length
        try { Remove-Item -LiteralPath $a.FullName -Force -ErrorAction Stop; $borrados++; $bytes += $tamano }
        catch { $fallidos++ }
    }
    return "$borrados archivos eliminados ($(Format-Tamano $bytes)); $fallidos en uso o protegidos."
}

function Get-AppsPesadas {
    # Solo programas con ventana, de esta sesión, que en total usen más de 300 MB.
    $protegidos = @('explorer', 'powershell', 'pwsh', 'cmd', 'conhost', 'WindowsTerminal', 'claude', 'Code',
        'ApplicationFrameHost', 'SystemSettings', 'Taskmgr', 'TextInputHost', 'ShellExperienceHost')
    $sesion = (Get-Process -Id $PID).SessionId
    Get-Process | Where-Object { $_.SessionId -eq $sesion -and $protegidos -notcontains $_.ProcessName } |
        Group-Object ProcessName | ForEach-Object {
            $bytes = ($_.Group | Measure-Object WorkingSet64 -Sum).Sum
            $ventanas = @($_.Group | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
            if ($ventanas.Count -gt 0 -and $bytes -gt 300MB) {
                [pscustomobject]@{ Nombre = $_.Name; Bytes = $bytes; Ventanas = $ventanas }
            }
        } | Sort-Object Bytes -Descending | Select-Object -First 5
}

function Close-App {
    # Pide cerrar la ventana, igual que la X. Nunca fuerza el cierre.
    param([Parameter(Mandatory)]$App)
    foreach ($v in $App.Ventanas) { [void]$v.CloseMainWindow() }
    foreach ($v in $App.Ventanas) { [void]$v.WaitForExit(5000) }
    $abiertas = @($App.Ventanas | Where-Object { -not $_.HasExited }).Count
    if ($abiertas -gt 0) { return 'se pidió cerrar, pero sigue abierto. Revisa si espera que guardes algo.' }
    return 'programa cerrado.'
}

function Get-Papelera {
    $papelera = (New-Object -ComObject Shell.Application).Namespace(10)
    if (-not $papelera) { return }
    $elementos = $papelera.Items()
    for ($i = 0; $i -lt $elementos.Count; $i++) { $elementos.Item($i) }
}

function Get-SidUsuario { try { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch { return '' } }

function Get-UnidadesFijas { return @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and "$($_.DriveType)" -eq 'Fixed' } | ForEach-Object { $_.Name }) }

function Get-PapeleraAtascada {
    # Cada elemento de la Papelera tiene dos archivos: $R (contenido) y $I (datos). Sin $I, Windows no lo muestra ni lo borra.
    $sid = Get-SidUsuario
    if ($sid -notmatch '^S-1-') { return }
    foreach ($unidad in @(Get-UnidadesFijas)) {
        $carpeta = Join-Path (Join-Path $unidad '$Recycle.Bin') $sid
        foreach ($x in @(Get-ChildItem -LiteralPath $carpeta -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -clike '$R*' })) {
            if (Test-Path -LiteralPath (Join-Path $carpeta ('$I' + $x.Name.Substring(2)))) { continue }
            $bytes = [double]$x.Length; $producto = ''
            if ($x.PSIsContainer) { $bytes = [double](Get-ChildItem -LiteralPath $x.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
            else { $producto = "$($x.VersionInfo.ProductName)".Trim() }
            [pscustomobject]@{ Ruta = $x.FullName; Nombre = $x.Name; Unidad = $unidad; Bytes = $bytes; Producto = $producto }
        }
    }
}

function Remove-PapeleraAtascada {
    param([object[]]$Elementos)
    foreach ($x in $Elementos) {
        # Seguro adicional: solo borra dentro de la Papelera de esta cuenta.
        if ($x.Ruta -notmatch '[\\/]\$Recycle\.Bin[\\/]S-1-[\d-]+[\\/]\$R[^\\/]+$') { throw 'Ruta inesperada. No se borró nada más.' }
        Remove-Item -LiteralPath $x.Ruta -Recurse -Force -ErrorAction Stop
    }
    return "$($Elementos.Count) eliminados ($(Format-Tamano ($Elementos | Measure-Object Bytes -Sum).Sum))."
}

function Clear-Papelera {
    # Clear-RecycleBin puede avisar un error aunque haya vaciado la Papelera. Se comprueba el resultado.
    $aviso = ''
    try { Clear-RecycleBin -Force -ErrorAction Stop } catch { $aviso = $_.Exception.Message }
    $quedan = @(Get-Papelera).Count
    if ($quedan -gt 0) { throw "Quedan $quedan elementos en la Papelera. $aviso" }
    $atascados = @(Get-PapeleraAtascada)
    if ($atascados.Count -gt 0) { return "Aviso: quedaron $($atascados.Count) archivos atascados ($(Format-Tamano ($atascados | Measure-Object Bytes -Sum).Sum)). Se ofrecen a continuación." }
    return 'Papelera vacía.'
}

function Get-Hibernacion {
    # Tamaño de hiberfil.sys. Cero si la hibernación está desactivada.
    # Se lista la carpeta porque Windows mantiene el archivo bloqueado y no deja abrirlo por su nombre.
    try { return [double](New-Object IO.DirectoryInfo "$env:SystemDrive\").GetFiles('hiberfil.sys')[0].Length } catch { return [double]0 }
}

function Start-Cambios {
    param([bool]$EsAdmin)
    Write-Titulo 'Cambios posibles'
    Write-Linea 'Cada cambio se explica y se pregunta por separado. Enter siempre significa no.'
    $comun = @{ EsAdmin = $EsAdmin }

    Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Crear un punto de restauración (recomendado)' `
        -QueHace 'Activa la protección del sistema en el disco de Windows y guarda un punto para volver atrás.' `
        -Riesgo 'Bajo. Ocupa algo de espacio y no respalda tus documentos.' `
        -Deshacer 'Desactiva la protección en Propiedades del sistema > Protección del sistema.' `
        -Accion { New-PuntoRestauracion }

    $temporales = @(Get-TemporalesAntiguos)
    $suma = [double]($temporales | Measure-Object Length -Sum).Sum
    if ($suma -lt 1MB) { Write-Linea 'Temporales antiguos: menos de 1 MB. No vale la pena borrarlos.' }
    else {
        Invoke-Cambio @comun -Titulo 'Borrar archivos temporales antiguos' `
            -QueHace "Elimina $($temporales.Count) archivos ($(Format-Tamano $suma)) de tu carpeta temporal, con más de 7 días." `
            -Riesgo 'Bajo. Si guardaste algo importante en esa carpeta, lo perderás.' `
            -Deshacer 'No se puede: no pasan por la Papelera.' `
            -Accion { Remove-Temporales $temporales }
    }

    foreach ($p in @(Get-ProgramasInicio | Where-Object { $_.Activo -and @('Opcional', 'Nube') -contains $_.Tipo } | Select-Object -First 10)) {
        $programa = $p
        $riesgoInicio = 'Bajo. No desinstala nada: puedes abrirlo cuando lo necesites. Un navegador puede volver a activarlo desde sus propios ajustes.'
        if ($p.Tipo -eq 'Nube') { $riesgoInicio = 'Medio. No sincronizará tus archivos hasta que lo abras. No lo desactives si dependes de él como respaldo.' }
        Invoke-Cambio @comun -NecesitaAdmin ($p.Raiz -eq 'HKLM') -Titulo "No abrir $(Get-NombreInicio $p.Nombre) al iniciar Windows" `
            -QueHace 'Lo desactiva en el inicio, igual que el Administrador de tareas. Ayuda a arrancar antes y a usar menos memoria.' `
            -Riesgo $riesgoInicio -Deshacer 'Administrador de tareas > Inicio > Habilitar.' `
            -Accion { Disable-ProgramaInicio $programa }
    }

    foreach ($app in @(Get-AppsPesadas)) {
        Invoke-Cambio @comun -Titulo "Cerrar $($app.Nombre) para liberar memoria" `
            -QueHace "Pide cerrar su ventana principal, como al pulsar la X. Usa cerca de $(Format-Tamano $app.Bytes) (aproximado)." `
            -Riesgo 'Medio. Guarda tu trabajo antes de autorizar.' `
            -Deshacer 'Vuelve a abrir el programa.' `
            -Accion { Close-App $app }
    }

    $papelera = @(Get-Papelera)
    if ($papelera.Count -gt 0) {
        Write-Linea ''
        Write-Linea "Elementos en la Papelera: $($papelera.Count). En pantalla se muestran hasta 10."
        # Los nombres se muestran en pantalla, pero no se guardan en el informe.
        $papelera | Select-Object -First 10 | ForEach-Object { Write-Host "    $($_.Name)" }
        Invoke-Cambio @comun -Titulo 'Vaciar la Papelera' `
            -QueHace 'Elimina todo el contenido de la Papelera, en todas las unidades.' `
            -Riesgo 'Medio. Ábrela y revísala antes de autorizar.' `
            -Deshacer 'No se puede.' `
            -Accion { Clear-Papelera }
    }

    $atascados = @(Get-PapeleraAtascada)
    if ($atascados.Count -gt 0) {
        Write-Linea ''
        Write-Linea 'La Papelera tiene archivos atascados: ocupan espacio, pero Windows no los muestra.'
        foreach ($x in $atascados) {
            $que = 'contenido desconocido'; if ($x.Producto) { $que = $x.Producto }
            Write-Linea "  $(Format-Tamano $x.Bytes) | unidad $($x.Unidad) | $($x.Nombre) | $que"
        }
        Invoke-Cambio @comun -Titulo 'Borrar los archivos atascados de la Papelera' `
            -QueHace "Elimina $($atascados.Count) archivos o carpetas que ya habías enviado a la Papelera." `
            -Riesgo 'Medio. Windows perdió su nombre original: si alguno te parece importante, no lo autorices.' `
            -Deshacer 'No se puede.' -Accion { Remove-PapeleraAtascada $atascados }
    }

    $hiberfil = Get-Hibernacion
    if ($hiberfil -gt 0) {
        $riesgoHib = 'Bajo en un equipo de escritorio. Pierdes la hibernación y el inicio rápido, y el arranque puede tardar algo más.'
        if (Test-Portatil) { $riesgoHib = 'Medio. Pierdes la hibernación y el inicio rápido. Si se agota la batería con el equipo suspendido, pierdes lo no guardado.' }
        Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Desactivar la hibernación' `
            -QueHace "Elimina hiberfil.sys y libera cerca de $(Format-Tamano $hiberfil). También desactiva el inicio rápido." `
            -Riesgo $riesgoHib `
            -Deshacer 'Ejecuta como administrador: powercfg /hibernate on' `
            -Accion { Invoke-Programa 'powercfg.exe' @('/hibernate', 'off') }
    }

    if (Test-DefenderActivo) {
        Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Buscar malware con Microsoft Defender' `
            -QueHace 'Ejecuta un análisis rápido. Tarda varios minutos.' `
            -Riesgo 'Bajo. Defender puede poner en cuarentena lo que considere peligroso.' `
            -Deshacer 'Restaura el archivo en Seguridad de Windows > Historial de protección.' `
            -Accion {
                Start-MpScan -ScanType QuickScan -ErrorAction Stop
                $activas = @(Get-Amenazas | Where-Object { $_.IsActive }).Count
                "análisis terminado. Amenazas activas: $activas."
            }
    }
    else {
        $otros = @(Get-Antivirus | Where-Object { $_ -notmatch 'Defender' })
        Write-Linea ''
        if ($otros.Count -gt 0) {
            $nombre = $otros -join ', '
            Write-Linea "Microsoft Defender no está activo. Antivirus registrado: $nombre."
            $explica = "Abre Seguridad de Windows. Desde ahí puedes abrir $nombre e iniciar tú el análisis."
        }
        else {
            Write-Linea 'Microsoft Defender no está activo y no se encontró otro antivirus. El equipo podría estar sin protección.' 'Red'
            $explica = 'Abre Seguridad de Windows para que revises y actives la protección.'
        }
        Invoke-Cambio @comun -Titulo 'Buscar malware con el antivirus instalado' -QueHace $explica `
            -Riesgo 'Bajo. El antivirus puede poner en cuarentena lo que considere peligroso.' `
            -Deshacer 'Cierra la ventana. La cuarentena se revisa en el mismo antivirus.' -SoloAbrePagina $true `
            -Accion { Start-Process 'windowsdefender://threat/' -ErrorAction Stop }
    }

    Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Limpiar componentes antiguos de Windows' `
        -QueHace 'Ejecuta DISM /Online /Cleanup-Image /StartComponentCleanup. Puede tardar y no siempre libera espacio.' `
        -Riesgo 'Bajo. No interrumpas el proceso.' `
        -Deshacer 'No se puede: quita versiones reemplazadas por actualizaciones.' `
        -Accion {
            Invoke-Programa 'dism.exe' @('/Online', '/Cleanup-Image', '/StartComponentCleanup') @(0, 3010)
        }

    Request-PuntoRestauracion $EsAdmin
    $aviso = Get-AvisoSinPunto $EsAdmin
    $riesgo = 'Bajo. No interrumpas el proceso.'
    $nota = ''
    if ($aviso) { $riesgo = $aviso; $nota = '(Sin un punto de restauración nuevo.)' }
    if ($EsAdmin -and (Get-EstadoImagen) -eq 'Repairable') {
        Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Reparar la imagen de Windows' `
            -QueHace 'Ejecuta DISM /RestoreHealth, que descarga de Windows Update los archivos dañados. Puede tardar.' `
            -Riesgo "$riesgo Necesita internet." -Nota $nota `
            -Deshacer 'Vuelve al punto de restauración: busca "Restaurar sistema" en Inicio (rstrui.exe).' `
            -Accion { Repair-Imagen }
    }

    Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Comprobar y reparar archivos de Windows' `
        -QueHace 'Ejecuta sfc /scannow, que reemplaza los archivos de sistema dañados. Tarda varios minutos.' `
        -Riesgo $riesgo -Nota $nota `
        -Deshacer 'Vuelve al punto de restauración: busca "Restaurar sistema" en Inicio (rstrui.exe).' `
        -Accion { Repair-Archivos }

    Invoke-Cambio @comun -NecesitaAdmin $true -Titulo 'Buscar errores en el disco de Windows' `
        -QueHace 'Revisa el sistema de archivos con Windows abierto, como chkdsk /scan. Solo busca daños: no los repara.' `
        -Riesgo 'Bajo. Puede tardar varios minutos y el equipo irá más lento.' -Deshacer 'No aplica: solo busca daños.' `
        -Accion { Test-SistemaArchivos }

    $pruebaMemoria = @(Get-EventosRecientes 'System' 'Microsoft-Windows-MemoryDiagnostics-Results' 1201)
    if ($pruebaMemoria.Count -gt 0) { Write-Linea ''; Write-Linea 'Prueba de memoria: Windows ya hizo una en los últimos 30 días y no encontró errores.' }
    elseif ((Get-Apagados).Total -ge 3 -or @(Get-EventosRecientes 'System' 'Microsoft-Windows-WHEA-Logger' 18).Count -gt 0) {
        Invoke-Cambio @comun -Titulo 'Probar la memoria RAM' `
            -QueHace 'Abre Diagnóstico de memoria de Windows. Elige "Comprobar en el próximo inicio" para no perder tu trabajo.' `
            -Riesgo 'Medio. La prueba reinicia el equipo y puede tardar más de 30 minutos. Guarda todo antes.' `
            -Deshacer 'Cierra la ventana sin elegir una opción.' -SoloAbrePagina $true -Accion { Start-Process 'mdsched.exe' }
    }

    if (Test-MemoriaAmpliable (Get-MemoriaFisica)) {
        $equipo = Get-NombreEquipo
        $consulta = [uri]::EscapeDataString("$equipo RAM maximum memory slots type speed")
        Invoke-Cambio @comun -Titulo 'Buscar memoria compatible en internet' `
            -QueHace "Abre memory-up.com (tienda) y una búsqueda en Google con el modelo '$equipo'. No compra nada." `
            -Riesgo 'Bajo. El modelo del equipo se envía al buscador. Compara con el manual oficial antes de comprar.' `
            -Deshacer 'Cierra las páginas.' -SoloAbrePagina $true `
            -Accion {
                # explorer.exe abre el navegador sin permisos de administrador.
                Start-Process explorer.exe -ArgumentList '"https://memory-up.com/"'
                Start-Process explorer.exe -ArgumentList "`"https://www.google.com/search?q=$consulta`""
            }
    }

    $red = Get-RedActiva
    if ($red -and -not $red.Virtual) {
        if ($red.Categoria -eq 'Public') {
            Write-Linea ''
            Write-Linea 'La red está marcada como pública: no se ofrece buscar otros equipos.'
        }
        else {
            Invoke-Cambio @comun -Titulo 'Ver los equipos conectados a tu red' `
                -QueHace 'Envía un aviso (ping) a cada dirección de tu red local y muestra cuáles responden. No entra en ningún equipo.' `
                -Riesgo 'Bajo. Hazlo solo en tu propia red o con permiso de quien la administra.' `
                -Deshacer 'No cambia nada.' -Accion { Find-EquiposRed $red }
        }
        $router = "http://$($red.Router)/"
        Invoke-Cambio @comun -Titulo 'Abrir la página del router' `
            -QueHace "Abre $router en el navegador. Ahí puedes ver cada equipo, su consumo si el router lo muestra, limitarlo o cambiar la clave del WiFi." `
            -Riesgo 'Medio. Anota los valores antes de cambiarlos. Esta herramienta no conoce ni pide la clave del router.' `
            -Deshacer 'Cierra la página.' -SoloAbrePagina $true -Accion { Start-Process explorer.exe -ArgumentList "`"$router`"" }
        Invoke-Cambio @comun -Titulo 'Medir la velocidad de internet' `
            -QueHace 'Abre fast.com, un medidor de Netflix. Compara el resultado con lo que contrataste.' `
            -Riesgo 'Bajo. Descarga datos durante la prueba: evítalo si tu plan tiene un límite.' `
            -Deshacer 'Cierra la página.' -SoloAbrePagina $true -Accion { Start-Process explorer.exe -ArgumentList '"https://fast.com/"' }
    }

    $paginas = @(
        @('Revisar y desinstalar programas', 'ms-settings:appsfeatures', 'Desinstala solo lo que reconozcas y no uses.'),
        @('Elegir qué programas inician con Windows', 'ms-settings:startupapps', 'Deja activos el antivirus y el audio.'),
        @('Revisar volumen y salida de sonido', 'ms-settings:sound', 'Comprueba que la salida sean los parlantes.'),
        @('Configurar un respaldo', 'ms-settings:backup', 'Decide qué carpetas incluir y confirma que tengas espacio.'),
        @('Revisar el modo de energía', 'ms-settings:powersleep', 'Máximo rendimiento gasta más batería.'),
        @('Ver qué programas usan más internet', 'ms-settings:datausage', 'Muestra el consumo de este equipo, no el de los demás.'),
        @('Evitar que Windows comparta actualizaciones por internet', 'ms-settings:delivery-optimization', 'Desactiva las descargas de otros equipos si quieres reservar el ancho de banda.')
    )
    $novedades = Get-Actualizaciones
    if ((Get-SoporteWindows (Get-CimInstance Win32_OperatingSystem)).Vencido -or $novedades.Pendientes -gt 0 -or $novedades.Fallidas -gt 0) {
        $paginas += , @('Ver las actualizaciones de Windows', 'ms-settings:windowsupdate', 'Respalda tus archivos y corrige las fallas de hardware antes de instalar una versión nueva.')
    }
    foreach ($pagina in $paginas) {
        $destino = $pagina[1]
        Invoke-Cambio @comun -Titulo $pagina[0] `
            -QueHace 'Solo abre la página de Configuración. Los ajustes los haces tú.' `
            -Riesgo $pagina[2] -Deshacer 'Cierra la ventana.' -SoloAbrePagina $true `
            -Accion { Start-Process $destino }
    }
}

# ---------------------------------------------------------------- Informes

function Save-Informe {
    param([string]$Archivo)
    New-Item -ItemType Directory -Path $script:CarpetaInformes -Force | Out-Null
    $ruta = Join-Path $script:CarpetaInformes $Archivo
    $script:Informe | Out-File -LiteralPath $ruta -Encoding utf8
    Write-Host "`
Informe guardado en: $ruta" -ForegroundColor Cyan
    $script:RutaInforme = $ruta
}

function Open-CarpetaInformes {
    # Muestra el informe en el Explorador. No cambia nada.
    if (-not $script:RutaInforme -or -not (Test-ConsolaInteractiva)) { return }
    try { Start-Process explorer.exe -ArgumentList "/select,`"$($script:RutaInforme)`"" }
    catch { Write-Host 'No se pudo abrir la carpeta. Usa la ruta indicada arriba.' }
}

function Get-Medicion {
    param([bool]$EsAdmin, [datetime]$ArranqueDesde = [datetime]::MinValue)
    $disco = New-Object IO.DriveInfo $env:SystemDrive
    $os = Get-CimInstance Win32_OperatingSystem
    $programas = @(Get-ProgramasInstalados)
    $libre = [double](Get-EspacioLibre)
    $porcentaje = 100 * $libre / $disco.TotalSize
    $dispositivos = @(Get-DispositivosConError)
    $actualizaciones = Get-Actualizaciones
    $arranque = $null
    if ($EsAdmin) { $arranque = Get-Arranques 1 $ArranqueDesde | Select-Object -First 1 }
    return [pscustomobject]@{
        Fecha = (Get-Date).ToString('o')
        ComoAdmin = $EsAdmin
        Libre = $libre
        Disco = [double]$disco.TotalSize
        MemoriaInstalada = (Get-MemoriaFisica).Total
        MemoriaLibre = [double]$os.FreePhysicalMemory * 1KB
        Programas = $programas
        ProgramasRevisar = @(Get-ProgramasRevisar $programas).Count
        Dispositivos = $dispositivos.Count
        Amenazas = @(Get-Amenazas | Where-Object { $_.IsActive }).Count
        Bateria = Get-SaludBateria
        InicioActivos = @(Get-ProgramasInicio | Where-Object { $_.Activo }).Count
        Latencia = (Measure-Latencia '1.1.1.1').Promedio
        Arranque = $arranque
        Actualizaciones = $actualizaciones
        Problemas = @(@(Find-ProblemasHardware $dispositivos) + @(Find-ProblemasSoftware $EsAdmin $programas $porcentaje) + @(Find-ProblemasProteccion $programas $actualizaciones) + @(Find-ProblemasOcultos))
    }
}

function Save-Sesion {
    param($Sesion)
    $ruta = Join-Path $script:CarpetaInformes 'sesion.json'
    $Sesion | ConvertTo-Json -Depth 5 | Out-File -LiteralPath $ruta -Encoding utf8
}

function Read-Sesion {
    $ruta = Join-Path $script:CarpetaInformes 'sesion.json'
    if (-not (Test-Path -LiteralPath $ruta)) { return }
    return (Get-Content -LiteralPath $ruta -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-UltimoEncendido { return (Get-CimInstance Win32_OperatingSystem).LastBootUpTime }

function Write-GrupoCambios {
    param([string]$Titulo, [object[]]$Lista)
    Write-Linea "${Titulo}: $($Lista.Count)"
    foreach ($c in $Lista) { Write-Linea "  - $($c.Cambio): $($c.Resultado)" }
}

function Get-Comparacion {
    # Compara dos números. Devuelve el cambio porcentual y si es mejor o peor.
    param($Inicial, $Final, [bool]$MenosEsMejor, [double]$Margen = 1, [double]$Minimo = 0)
    if ($null -eq $Inicial -or $null -eq $Final) { return [pscustomobject]@{ Porcentaje = '-'; Resultado = 'Sin medición' } }
    $diferencia = [double]$Final - [double]$Inicial
    if ([double]$Inicial -eq 0) {
        $porcentaje = '-'
        if ($diferencia -eq 0) { $porcentaje = '{0:0.0} %' -f 0 }
        $relativo = $diferencia
    }
    else {
        $relativo = 100 * $diferencia / [double]$Inicial
        $porcentaje = '{0:+0.0;-0.0;0.0} %' -f $relativo
    }
    $resultado = 'Igual'
    if ($diferencia -ne 0) { $resultado = 'Similar' }
    if ([math]::Abs($relativo) -ge $Margen -and [math]::Abs($diferencia) -ge $Minimo) {
        $resultado = 'Empeoró'
        if (($diferencia -lt 0) -eq $MenosEsMejor) { $resultado = 'Mejoró' }
    }
    return [pscustomobject]@{ Porcentaje = $porcentaje; Resultado = $resultado }
}

function Write-Fila {
    param([string]$Nombre, $Inicial, $Final, [bool]$MenosEsMejor, [string]$Unidad, [double]$Margen = 1, [double]$Minimo = 0)
    $formato = {
        param($v)
        if ($null -eq $v) { return '-' }
        if ($Unidad -eq 'bytes') { return (Format-Tamano $v) }
        return "$v$Unidad"
    }
    $c = Get-Comparacion $Inicial $Final $MenosEsMejor $Margen $Minimo
    $color = 'Gray'
    if ($c.Resultado -eq 'Mejoró') { $color = 'Green' }
    if ($c.Resultado -eq 'Empeoró') { $color = 'Yellow' }
    Write-Linea ('{0,-28}{1,11}{2,11}{3,12}  {4}' -f $Nombre, (& $formato $Inicial), (& $formato $Final),
        $c.Porcentaje, $c.Resultado) $color
    return $c.Resultado
}

function Show-InformeFinal {
    param($Sesion, [bool]$EsAdmin)
    $inicial = $Sesion.Inicial
    $encendido = Get-UltimoEncendido
    $reiniciado = $encendido -gt [datetime]$Sesion.Fin
    $desde = [datetime]::MinValue
    if ($reiniciado) { $desde = $encendido }
    $final = Get-Medicion $EsAdmin $desde
    if (-not $reiniciado) { $final.Arranque = $null }

    Write-Linea "SafePC-CheckUP $script:Version | Informe final completo" 'Cyan'
    Write-Linea ('Medición inicial: {0:dd-MM-yyyy HH:mm}' -f [datetime]$inicial.Fecha)
    Write-Linea ('Medición final:   {0:dd-MM-yyyy HH:mm}' -f [datetime]$final.Fecha)
    if ("$($Sesion.Version)" -ne $script:Version) { Write-Linea 'El informe inicial se hizo con otra versión de SafePC-CheckUP.' 'Yellow' }
    Show-Equipo
    Show-MemoriaInstalada

    Write-Titulo 'Antes y después'
    Write-Linea ('{0,-28}{1,11}{2,11}{3,12}  {4}' -f 'Medición', 'Inicial', 'Final', 'Cambio', 'Resultado')
    $escritorio = @($null, $null); $total = @($null, $null)
    if ($inicial.Arranque) { $escritorio[0] = $inicial.Arranque.Escritorio; $total[0] = $inicial.Arranque.Total }
    if ($final.Arranque) { $escritorio[1] = $final.Arranque.Escritorio; $total[1] = $final.Arranque.Total }
    $resultados = @(
        (Write-Fila 'Espacio libre en disco' $inicial.Libre $final.Libre $false 'bytes'),
        (Write-Fila 'Memoria instalada' $inicial.MemoriaInstalada $final.MemoriaInstalada $false 'bytes'),
        (Write-Fila 'Memoria disponible' $inicial.MemoriaLibre $final.MemoriaLibre $false 'bytes' 20),
        (Write-Fila 'Arranque: escritorio' $escritorio[0] $escritorio[1] $true ' s' 10),
        (Write-Fila 'Arranque: total' $total[0] $total[1] $true ' s' 10),
        (Write-Fila 'Programas al iniciar' $inicial.InicioActivos $final.InicioActivos $true ''),
        (Write-Fila 'Respuesta de internet' $inicial.Latencia $final.Latencia $true ' ms' 20 20),
        (Write-Fila 'Actualizaciones pendientes' $inicial.Actualizaciones.Pendientes $final.Actualizaciones.Pendientes $true ''),
        (Write-Fila 'Programas por revisar' $inicial.ProgramasRevisar $final.ProgramasRevisar $true ''),
        (Write-Fila 'Dispositivos con error' $inicial.Dispositivos $final.Dispositivos $true ''),
        (Write-Fila 'Amenazas activas (Defender)' $inicial.Amenazas $final.Amenazas $true '')
    )
    $cuenta = { param($r) @($resultados | Where-Object { $_ -eq $r }).Count }
    Write-Linea ("Mejoraron: $(& $cuenta 'Mejoró') | Iguales: $(& $cuenta 'Igual') | Similares: $(& $cuenta 'Similar') | " +
        "Empeoraron: $(& $cuenta 'Empeoró') | Sin medición: $(& $cuenta 'Sin medición')")
    if ($inicial.Disco) {
        Write-Linea ('El espacio libre pasó de {0:N1} % a {1:N1} % del disco.' -f `
            (100 * $inicial.Libre / $inicial.Disco), (100 * $final.Libre / $final.Disco))
    }
    if ($null -ne $final.Bateria) { Write-Linea "Batería: conserva $($final.Bateria) % de su capacidad original." }
    Write-Linea 'La memoria, el arranque e internet varían en cada uso. Por eso, un cambio pequeño se marca como similar.'
    Write-Linea 'La memoria disponible depende de lo que tengas abierto en ese momento: por sí sola no indica una falla.'
    if (-not $reiniciado) { Write-Linea 'Arranque final pendiente: reinicia, espera 5 minutos y abre Informe-Final.bat.' 'Yellow' }
    elseif (-not $EsAdmin) { Write-Linea 'Arranque final sin medir: abre Informe-Final.bat como administrador.' 'Yellow' }
    elseif (-not $final.Arranque) { Write-Linea 'Windows aún no registra el arranque. Espera unos minutos y repite.' 'Yellow' }

    Write-Titulo 'Cambios autorizados y omitidos'
    $cambios = @($Sesion.Cambios)
    Write-GrupoCambios 'Hechos' @($cambios | Where-Object { $_.Resultado -like 'Hecho*' })
    Write-GrupoCambios 'Páginas abiertas' @($cambios | Where-Object { $_.Resultado -like 'Página*' })
    Write-GrupoCambios 'Avisos' @($cambios | Where-Object { $_.Resultado -like 'Aviso*' })
    Write-GrupoCambios 'Con error' @($cambios | Where-Object { $_.Resultado -like 'Error*' })
    Write-GrupoCambios 'Omitidos' @($cambios | Where-Object { $_.Resultado -like 'Omitido*' })

    Write-Titulo 'Programas'
    $quitados = @($inicial.Programas | Where-Object { $final.Programas -notcontains $_ })
    $nuevos = @($final.Programas | Where-Object { @($inicial.Programas) -notcontains $_ })
    Write-Linea "Instalados: $(@($inicial.Programas).Count) al inicio, $($final.Programas.Count) al final."
    Write-Linea "Ya no aparecen: $($quitados.Count)"
    foreach ($q in $quitados) { Write-Linea "  - $q" }
    if ($nuevos.Count -gt 0) { Write-Linea "Nuevos o actualizados: $($nuevos -join ', ')" }

    Write-Titulo 'Problemas pendientes y soluciones'
    if (-not $final.ComoAdmin) { Write-Linea 'Sin permisos de administrador, algunas fallas pueden no aparecer.' 'Yellow' }
    if ($final.Problemas.Count -eq 0) { Write-Linea 'No se detectaron problemas pendientes.' 'Green' }
    else { Write-Problemas $final.Problemas }
    if ($inicial.ComoAdmin -eq $final.ComoAdmin) {
        # Se comparan sin números: un porcentaje o conteo distinto sigue siendo el mismo problema.
        $quedan = @($final.Problemas | ForEach-Object { $_.Problema -replace '\d+', '' })
        $resueltos = @($inicial.Problemas | Where-Object { $_ -and $quedan -notcontains ($_.Problema -replace '\d+', '') })
        if ($resueltos.Count -gt 0) {
            Write-Linea "Ya no se detectan: $($resueltos.Count)" 'Green'
            foreach ($x in $resueltos) { Write-Linea "  - $($x.Problema)" }
        }
    }
    foreach ($paso in @({ Show-Actualizacion $EsAdmin $final.Problemas }, { Show-Ia }, { Show-RevisionFisica })) {
        try { & $paso } catch { Write-Linea "No se pudo completar esta revisión: $($_.Exception.Message)" 'Yellow' }
    }
    Write-Linea ''
    Write-Linea 'Esta herramienta detecta señales de falla. Confirma con un técnico antes de comprar una pieza.'

    # El informe inicial completo va al final del archivo, sin repetirlo en pantalla.
    $rutaInicial = Join-Path $script:CarpetaInformes "$($Sesion.Id)-1-inicial.txt"
    if (Test-Path -LiteralPath $rutaInicial) {
        $script:Informe.Add('')
        $script:Informe.Add('=' * 70)
        $script:Informe.Add('ANEXO: INFORME INICIAL COMPLETO')
        $script:Informe.Add('=' * 70)
        foreach ($linea in @(Get-Content -LiteralPath $rutaInicial -Encoding UTF8)) { $script:Informe.Add($linea) }
    }
}

# ---------------------------------------------------------------- Principal

function Start-ComoAdministrador {
    # Devuelve $true si se abrió otra ventana con permisos de administrador.
    Write-Host "`
Sin permisos de administrador, no se mide el arranque y algunos cambios se omiten."
    Write-Host 'Puedes abrir SafePC-CheckUP otra vez como administrador. Windows te pedirá confirmarlo.'
    if (-not (Confirm-Cambio)) { return $false }
    $argumentos = "-NoProfile -ExecutionPolicy Bypass -NoExit -File `"$PSCommandPath`""
    if ($SinArchivosGrandes) { $argumentos += ' -SinArchivosGrandes' }
    if ($InformeFinal) { $argumentos += ' -InformeFinal' }
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argumentos -ErrorAction Stop; return $true }
    catch { Write-Host 'No se abrió como administrador. Se continúa sin esos permisos.'; return $false }
}

function Start-SafePCCheckUp {
    if ($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSEdition -eq 'Core') {
        Write-Host 'Abre SafePC-CheckUP con Iniciar.bat: necesita Windows PowerShell 5.1.' -ForegroundColor Red
        return
    }
    $motivo = Get-Incompatibilidad (Get-CimInstance Win32_OperatingSystem)
    if ($motivo) {
        Write-Host "Este Windows no es compatible con SafePC-CheckUP $script:Version. $motivo" -ForegroundColor Red
        Write-Host 'No se revisó ni se cambió nada.'
        return
    }
    $esAdmin = Test-Admin
    if (-not $esAdmin -and -not $script:ModoSoloRevisar -and (Start-ComoAdministrador)) { return }

    if ($InformeFinal) {
        $sesion = Read-Sesion
        if (-not $sesion) { Write-Host 'Todavía no hay una sesión para comparar. Usa primero Iniciar.bat.'; return }
        Show-InformeFinal $sesion $esAdmin
        Save-Informe "$($sesion.Id)-2-final.txt"
        Open-CarpetaInformes
        return
    }

    $id = 'informe-{0:yyyyMMdd-HHmmss}' -f (Get-Date)
    Write-Linea "SafePC-CheckUP $script:Version | Informe inicial" 'Cyan'
    Write-Linea "Fecha: $(Get-Date -Format 'dd-MM-yyyy HH:mm')"
    if ($script:ModoSoloRevisar) { Write-Linea 'Modo solo revisar: no se cambiará nada.' 'Green' }
    $inicial = Get-Medicion $esAdmin

    $pasos = @({ Show-Equipo }, { Show-Discos $esAdmin }, { Show-MemoriaInstalada }, { Show-Memoria }, { Show-Inicio $esAdmin },
        { Show-Seguridad $inicial.Programas }, { Show-Navegadores }, { Show-Ocultos }, { Show-Red }, { Show-Componentes }, { Show-Drivers },
        { Show-Proteccion $inicial.Programas $inicial.Actualizaciones }, { Show-Problemas $inicial.Problemas },
        { Show-Actualizacion $esAdmin $inicial.Problemas }, { Show-Ia })
    if (-not $SinArchivosGrandes) { $pasos += { Show-ArchivosGrandes } }
    $pasos += { Show-RevisionFisica }
    $pasos += { Show-Plan $inicial }
    foreach ($paso in $pasos) {
        try { & $paso } catch { Write-Linea "No se pudo completar esta revisión: $($_.Exception.Message)" 'Yellow' }
    }

    if ($script:ModoSoloRevisar) {
        Start-Cambios $esAdmin
        Save-Informe "$id-1-inicial.txt"
        Open-CarpetaInformes
        return
    }

    # El informe inicial se guarda antes de preguntar por el primer cambio.
    Save-Informe "$id-1-inicial.txt"
    $script:Informe.Clear()
    try { Start-Cambios $esAdmin }
    finally {
        $sesion = [pscustomobject]@{
            Version = $script:Version; Id = $id; Fin = (Get-Date).ToString('o'); Inicial = $inicial; Cambios = @($script:Cambios.ToArray())
        }
        Save-Sesion $sesion
        $script:Informe.Clear()
        Show-InformeFinal $sesion $esAdmin
        Save-Informe "$id-2-final.txt"
        Write-Host 'Los informes no se envían a ninguna parte. Revísalos antes de compartirlos.'
        Open-CarpetaInformes
    }
}

# Al cargarlo con punto (. .\SafePC-CheckUP.ps1) solo define las funciones, para las pruebas.
if ($MyInvocation.InvocationName -ne '.') { Start-SafePCCheckUp }
