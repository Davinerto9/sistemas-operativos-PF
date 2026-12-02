# Write-Log agrega eventos de las funciones llamadoras a Powershell/logs/datacenter.log.
# Recibe mensaje y nivel; crea la carpeta si falta y agrega fecha/hora, nivel y texto.
# Si el registro mismo falla, el catch evita interrumpir la operacion principal.
# Add-Content, New-Item y Get-Date no se localizaron explicitamente en las clases entregadas.
$script:LogFile = Join-Path (Split-Path $PSScriptRoot -Parent) "logs\datacenter.log"

function Write-Log {

    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [ValidateSet("INFO", "WARN", "ERROR")]
        [string]$Level = "INFO"
    )

    try {
        $logDir = Split-Path $script:LogFile -Parent

        if (-not (Test-Path -LiteralPath $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }

        # Cada llamada agrega una linea nueva al registro.
        $line = "{0} [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    }
    catch {
        # Si el log falla no se interrumpe la ejecucion del programa
    }
}
