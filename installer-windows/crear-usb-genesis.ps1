<#
.SYNOPSIS
  Crea un USB Genesis/Sofia booteable con persistencia (Ventoy + live-boot).

.DESCRIPTION
  Copia genesis.iso a la raiz del USB elegido, crea persistence.img con
  ../build/make-persistence.sh (WSL Debian, ext4 label "persistence") y
  escribe ventoy.json para que Ventoy monte esa imagen como backend de
  persistencia de genesis.iso.

  QUE PERSISTE (semantica elegida v1, spec seccion 2/4): SOLO /home.
  persistence.conf dentro de persistence.img dice: /home union,source=home
    - SI persisten: archivos del usuario y ajustes en /home (Documentos,
      Descargas, ~/.config, lanzadores PWA en ~/.local/share/applications...).
    - NO persisten: paquetes instalados con apt (viven en el overlay temporal
      y se pierden al apagar), contrasenas WiFi del sistema, ni la cuenta
      creada por el asistente de primer arranque: /etc/passwd, el marcador
      /etc/genesis-installed y el autologin de SDDM viven en el overlay, asi
      que en modo live el asistente (solo en la entrada "Instalar") vuelve a
      ofrecerse en cada arranque por esa entrada hasta que exista instalador
      a disco (Task 11). El home de la cuenta creada si queda en la
      persistencia.

  SEGURIDAD (por defecto no escribe nada sin confirmacion):
    - -DryRun imprime el plan completo y los chequeos de solo lectura;
      no escribe ningun archivo.
    - Exige -DriveLetter de una sola letra y verifica con Get-Disk que
      esa letra es un disco USB extraible. Si es disco de sistema/boot
      o no es USB, ABORTA antes de pedir confirmacion.
    - Sin -DryRun pide escribir BORRAR literal (sensible a mayusculas).
    - NO instala Ventoy: si falta Ventoy en el USB, aborta con las
      instrucciones (instala Ventoy una vez desde ventoy.net).

  Tamanos: -PersistenceGB por defecto 8 (persisten solo /home). Con la
  ISO (~1.4 GB) y Ventoy, un USB de 16 GB es lo recomendado.
  OJO FAT32: un archivo en FAT32 no puede superar 4 GiB. Si el USB
  destino esta en FAT32, persistence.img debe ser < 4 GB (ej. 2 o 3
  con -PersistenceGB) o el USB debe estar en exFAT/NTFS como lo deja
  Ventoy al prepararlo. La imagen se crea sobre el propio USB.
  En las pruebas de desarrollo la imagen de 2 GB vivio en el ext4 de
  WSL (/tmp) y se adjunto a QEMU desde ahi; nada de esto requiere
  mover el vhdx de WSL a un disco FAT32.

.PARAMETER DriveLetter
  Letra de la unidad USB ya preparada con Ventoy (obligatorio).

.PARAMETER IsoPath
  Ruta a genesis.iso (defecto: ..\build\genesis.iso junto a este script).

.PARAMETER PersistenceGB
  Tamanio de persistence.img en GB (defecto: 8).

.PARAMETER DryRun
  Solo imprime chequeos y plan; no escribe nada.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\crear-usb-genesis.ps1 -DriveLetter E -DryRun
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\crear-usb-genesis.ps1 -DriveLetter E
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$DriveLetter,
    [string]$IsoPath = "",
    [int]$PersistenceGB = 8,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function ConvertTo-WslPath {
    param([string]$WinPath)
    $full = [System.IO.Path]::GetFullPath($WinPath)
    $drive = $full.Substring(0, 1).ToLowerInvariant()
    $rest = $full.Substring(2).Replace('\', '/')
    return "/mnt/$drive$rest"
}

function Write-Plan {
    param([string]$Text)
    Write-Host $Text
}

# --- Validacion de parametros (sin escrituras todavia) ------------------
if ($DriveLetter -notmatch '^[A-Za-z]$') {
    throw "DriveLetter debe ser una sola letra (ej.: E). Recibido: '$DriveLetter'."
}
$letter = $DriveLetter.ToUpperInvariant()
$root = "${letter}:\"
if (-not (Test-Path -LiteralPath $root)) {
    throw "La unidad ${root} no existe. Conecta el USB y verifica la letra."
}
if ($PersistenceGB -lt 1 -or $PersistenceGB -gt 1024) {
    throw "PersistenceGB fuera de rango 1..1024 (recibido: $PersistenceGB)."
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $IsoPath) {
    $IsoPath = Join-Path (Join-Path $scriptDir "..\build") "genesis.iso"
}
$IsoPath = [System.IO.Path]::GetFullPath($IsoPath)
$buildDir = [System.IO.Path]::GetFullPath((Join-Path $scriptDir "..\build"))
$makeScriptWin = Join-Path $buildDir "make-persistence.sh"

# --- Chequeos de solo lectura --------------------------------------------
Write-Host "=== Genesis/Sofia USB creator (Ventoy) ==="
Write-Host "Letra destino : $root"
Write-Host "ISO           : $IsoPath"
Write-Host "Persistencia  : ${PersistenceGB} GB (solo /home; paquetes del sistema NO persisten)"

$isoOk = $true
if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) {
    Write-Host "FALLO: no existe la ISO en $IsoPath"
    $isoOk = $false
} else {
    $isoSize = (Get-Item -LiteralPath $IsoPath).Length
    Write-Host "ISO encontrada: $isoSize bytes"
    if ($isoSize -lt 100MB) {
        Write-Host "FALLO: la ISO parece demasiado pequena (<100 MB); abortando."
        $isoOk = $false
    }
}
if (-not $isoOk -and -not $DryRun) {
    throw "ISO no valida; abortando sin escribir nada."
}

# Disco destino: debe ser USB extraible y NO de sistema/boot.
# Nota PS 5.1: MSFT_Disk.DriveLetter suele venir vacio; la letra vive
# en la particion (Get-Partition -DriveLetter -> DiskNumber).
$disk = $null
try {
    $part = Get-Partition -DriveLetter ([char]$letter) -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($part) {
        $disk = Get-Disk -Number $part.DiskNumber -ErrorAction Stop
        Write-Host "Particion: disco $($part.DiskNumber) particion $($part.PartitionNumber) letra $letter tipo $($part.Type)"
    } else {
        $disk = Get-Disk | Where-Object { ($_.DriveLetter | ForEach-Object { [char]$_ }) -contains [char]$letter } | Select-Object -First 1
    }
} catch {
    Write-Host "FALLO al consultar Get-Disk/Get-Partition: $($_.Exception.Message)"
}
if (-not $disk) {
    if ($DryRun) {
        Write-Host "ABORTARIA: ninguna unidad/disco usa la letra $letter (Get-Disk sin resultados)."
    } else {
        throw "Ningun disco usa la letra $letter; abortando sin escribir nada."
    }
} else {
    $diskSizeGB = [math]::Round($disk.Size / 1GB, 1)
    Write-Host "Disco destino: N $($disk.Number) '$($disk.FriendlyName)' BusType=$($disk.BusType) IsBoot=$($disk.IsBoot) IsSystem=$($disk.IsSystem) Size=${diskSizeGB} GB"
    if ($disk.IsBoot -or $disk.IsSystem) {
        if ($DryRun) {
            Write-Host "ABORTARIA: la letra $letter pertenece al disco de sistema/boot. Nunca se escribe aqui."
        } else {
            throw "La letra $letter es el disco de sistema/boot; abortando sin escribir nada."
        }
    }
    $isUsb = ($disk.BusType -eq 'USB')
    if (-not $isUsb) {
        try {
            $vol = Get-Volume -DriveLetter $letter -ErrorAction Stop
            if ($vol.DriveType -eq 'Removable') { $isUsb = $true }
        } catch { }
    }
    if (-not $isUsb) {
        if ($DryRun) {
            Write-Host "ABORTARIA: la letra $letter NO es un USB extraible (BusType=$($disk.BusType))."
        } else {
            throw "La letra $letter no es un USB extraible (BusType=$($disk.BusType)); abortando sin escribir nada."
        }
    } else {
        Write-Host "OK: la letra $letter es un disco USB extraible."
    }
}

# Ventoy presente (este script NO lo instala).
$ventoyExe = Join-Path $root "ventoy\ventoy.exe"
$ventoyOk = Test-Path -LiteralPath $ventoyExe -PathType Leaf
if ($ventoyOk) {
    Write-Host "OK: Ventoy presente ($ventoyExe)."
} else {
    $ventoyHelp = "Falta Ventoy en ${root}: instala Ventoy UNA vez en este USB (descarga ventoy.net, ejecuta Ventoy2Disk.exe sobre ESTE USB) y vuelve a correr este script. Este script no instala Ventoy ni formatea."
    if ($DryRun) {
        Write-Host "AVISO (DryRun): $ventoyHelp"
    } else {
        throw $ventoyHelp
    }
}

# WSL + make-persistence.sh disponibles.
$wslOk = $null -ne (Get-Command wsl -ErrorAction SilentlyContinue)
if ($wslOk) {
    Write-Host "OK: wsl.exe disponible."
} else {
    if ($DryRun) {
        Write-Host "AVISO (DryRun): no se encontro wsl.exe; hace falta WSL Debian para crear persistence.img."
    } else {
        throw "No se encontro wsl.exe; instala WSL Debian antes de continuar (sin escribir nada)."
    }
}
if (-not (Test-Path -LiteralPath $makeScriptWin -PathType Leaf)) {
    if ($DryRun) {
        Write-Host "AVISO (DryRun): no existe $makeScriptWin (make-persistence.sh)."
    } else {
        throw "No existe $makeScriptWin; abortando sin escribir nada."
    }
}

if ($PersistenceGB -lt 4) {
    Write-Host "AVISO: persistencia de solo ${PersistenceGB} GB; se recomienda 8 GB o mas."
}

# FAT32 no admite archivos >4 GiB: una persistence.img de >=4 GB no
# puede vivir en un volumen FAT32 (Ventoy suele dejar el USB en exFAT).
try {
    $destVol = Get-Volume -DriveLetter $letter -ErrorAction Stop
    Write-Host "Volumen destino: FileSystem=$($destVol.FileSystem) FileSystemLabel=$($destVol.FileSystemLabel) DriveType=$($destVol.DriveType)"
    if ($destVol.FileSystem -like 'FAT*' -and $PersistenceGB -ge 4) {
        $fatMsg = "El volumen ${root} es $($destVol.FileSystem): un archivo no puede superar 4 GiB en FAT32. Usa -PersistenceGB 2 o 3, o prepara el USB con Ventoy en exFAT/NTFS."
        if ($DryRun) {
            Write-Host "ABORTARIA (FAT32): $fatMsg"
        } else {
            throw $fatMsg
        }
    }
} catch {
    if (-not $DryRun -and $_.Exception.Message -like '*FAT32*') { throw }
    Write-Host "AVISO: no se pudo leer el sistema de archivos del volumen destino ($($_.Exception.Message))."
}

# --- Plan de escrituras ----------------------------------------------------
$wslOut = "/mnt/$($letter.ToLowerInvariant())/persistence.img"
$wslBuildScript = ConvertTo-WslPath $makeScriptWin
$json = '{"persistence":[{"image":"/genesis.iso","backend":"/persistence.img"}]}'
Write-Host ""
Write-Host "=== Plan de escrituras ==="
Write-Host "1) Copiar ISO:    $IsoPath -> ${root}genesis.iso"
Write-Host "2) Persistencia:  wsl -d Debian -u root -- bash -lc `"bash '$wslBuildScript' '$wslOut' $PersistenceGB`""
Write-Host "   (ext4 label persistence, persistence.conf: /home union,source=home)"
if (Test-Path -LiteralPath (Join-Path $root "persistence.img")) {
    Write-Host "   AVISO: ya existe ${root}persistence.img; se sobrescribe (se pierde su contenido)."
}
Write-Host "3) Ventoy json:   escribir $json en ${root}ventoy.json"
if (Test-Path -LiteralPath (Join-Path $root "ventoy")) {
    Write-Host "   y tambien en ${root}ventoy\ventoy.json"
}
Write-Host "No se formatea el USB ni se instala Ventoy desde este script."
Write-Host "Persistencia v1 = solo /home (ver cabecera: paquetes y cuenta del asistente NO persisten en live)."

if ($DryRun) {
    Write-Host ""
    Write-Host "DryRun: no se escribio nada."
    return
}

# --- Confirmacion destructiva ----------------------------------------------
Write-Host ""
Write-Host "Destino confirmado: USB ${root} (disco $($disk.Number) '$($disk.FriendlyName)', $($disk.BusType))."
$answer = Read-Host "Escribe BORRAR para escribir genesis.iso + persistence.img en $root"
if ($answer -cne 'BORRAR') {
    throw "Cancelado: no se escribio BORRAR literal. No se escribio nada."
}

# --- Escrituras --------------------------------------------------------------
Copy-Item -LiteralPath $IsoPath -Destination (Join-Path $root "genesis.iso") -Force
Write-Host "OK: genesis.iso copiada."

$wslCmd = "bash '$wslBuildScript' '$wslOut' $PersistenceGB"
& wsl -d Debian -u root -- bash -lc $wslCmd
if ($LASTEXITCODE -ne 0) {
    throw "make-persistence.sh fallo (codigo $LASTEXITCODE) en WSL; la ISO quedo copiada pero SIN persistencia."
}
Write-Host "OK: persistence.img creado."

Set-Content -LiteralPath (Join-Path $root "ventoy.json") -Value $json -Encoding Ascii
if (Test-Path -LiteralPath (Join-Path $root "ventoy")) {
    Set-Content -LiteralPath (Join-Path $root "ventoy\ventoy.json") -Value $json -Encoding Ascii
}
Write-Host "OK: ventoy.json escrito."

Write-Host ""
Write-Host "=== Contenido de ${root} ==="
Get-ChildItem -LiteralPath $root | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Host
Write-Host "Listo. Arranca el PC desde el USB (menu de boot UEFI), elige genesis.iso en Ventoy."
Write-Host "La persistencia de /home se activa sola (label persistence + token persistence en la ISO)."
Write-Host "Recuerda: en live solo persisten /home; lo demas se reinicia limpio en cada arranque."
