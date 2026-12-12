<#
.SYNOPSIS
  Exporta tu ecosistema OpenCode (skills, agentes y definiciones MCP)
  a un pack .sofia-pack.zip para importarlo en SofIA.

  SEGURO POR DEFECTO: sin -OutZip hace DryRun (plan, no escribe nada).
  Los secretos (claves API, tokens, valores env) se REDACTAN siempre:
  el zip nunca contiene claves reales. Los plugins se listan en el
  manifiesto pero no viajan activos.

.EXAMPLE
  .\export-opencode-pack.ps1
  DryRun: muestra el plan sin escribir nada.

.EXAMPLE
  .\export-opencode-pack.ps1 -OutZip "$HOME\Documentos\sofia-ia-pack.zip"
  Escribe el pack (con secretos redactados) en la ruta indicada.

.EXAMPLE
  .\export-opencode-pack.ps1 -SrcDir "C:\ruta\a\opencode" -OutZip ".\pack.zip"
#>
[CmdletBinding()]
param(
    [string]$SrcDir = (Join-Path $HOME ".config\opencode"),
    [string]$OutZip = ""
)

$ErrorActionPreference = "Stop"

# Localizar el exportador shipped en el repo.
$repoRoot = Split-Path -Parent $PSScriptRoot
$packPy = Join-Path $repoRoot "build\config\includes.chroot\usr\share\sofia\tools\sofia_pack.py"
if (-not (Test-Path -LiteralPath $packPy)) {
    Write-Host "ABORTA: no encuentro sofia_pack.py en '$packPy'." -ForegroundColor Red
    exit 1
}

# Localizar python (py / python / python3).
$py = $null
foreach ($cand in @("py", "python", "python3")) {
    $cmd = Get-Command $cand -ErrorAction SilentlyContinue
    if ($cmd) { $py = $cmd.Source; break }
}
if (-not $py) {
    Write-Host "ABORTA: no encuentro python (py/python/python3) en PATH." -ForegroundColor Red
    exit 1
}

if (-not (Test-Path -LiteralPath $SrcDir)) {
    Write-Host "AVISO: no existe '$SrcDir'. Nada que exportar (DryRun sin cambios)." -ForegroundColor Yellow
    if ($OutZip -ne "") {
        Write-Host "ABORTA: -OutZip requiere un origen existente." -ForegroundColor Red
        exit 1
    }
    exit 0
}

if ($OutZip -eq "") {
    # DryRun por defecto: plan sin escribir el zip.
    Write-Host "DryRun (sin -OutZip no se escribe nada): plan de exportacion desde $SrcDir" -ForegroundColor Cyan
    & $py $packPy export --src $SrcDir --plan
    exit $LASTEXITCODE
}

Write-Host "Exportando pack (secretos redactados) -> $OutZip" -ForegroundColor Cyan
& $py $packPy export --src $SrcDir --out $OutZip
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "Pack listo. Importalo en SofIA desde SofIA -> Importar mi pack (muestra diff + snapshot antes de aplicar)." -ForegroundColor Green
