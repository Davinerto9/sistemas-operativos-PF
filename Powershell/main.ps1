# Data Center Manager (PowerShell). Punto de entrada: carga utilidades y modulos y muestra el menu
# principal hasta que el usuario elige 0. Se ejecuta con .\main.ps1 desde cualquier carpeta.

# $PSScriptRoot ancla las rutas de carga al script, no al directorio actual de la consola.
. "$PSScriptRoot/utils/Helpers.ps1"
. "$PSScriptRoot/utils/Logger.ps1"
. "$PSScriptRoot/utils/Menu.ps1"

. "$PSScriptRoot/modules/Users.ps1"
. "$PSScriptRoot/modules/Disks.ps1"
. "$PSScriptRoot/modules/LargeFiles.ps1"
. "$PSScriptRoot/modules/Memory.ps1"
. "$PSScriptRoot/modules/Backup.ps1"

Write-Log -Message "Inicio de Data Center Manager"

do {

    Show-MainMenu

    $option = Read-Host "`nSeleccione una opcion"

    switch ($option) {

        "1" {
            Clear-Host
            Get-SystemUsers
        }

        "2" {
            Clear-Host
            Get-SystemDisks
        }

        "3" {
            Clear-Host
            $path = Read-Host "Ingrese la ruta del disco o filesystem (Ejemplo: C:\)"
            Get-LargestFiles -Path $path
        }

        "4" {
            Clear-Host
            Get-SystemMemory
        }

        "5" {
            Clear-Host
            Invoke-Backup
        }

        "0" {
            Write-Host "`nCerrando Data Center Manager..." -ForegroundColor Green
            Write-Log -Message "Cierre de Data Center Manager"
        }

        default {
            Write-Host "`nOpcion no valida." -ForegroundColor Red
        }
    }

    # La pausa deja leer la salida antes de que el menu limpie la pantalla.
    if ($option -ne "0") {
        Read-Host "`nPresione ENTER para continuar" | Out-Null
    }

} while ($option -ne "0")
