# Punto de entrada interactivo. Se ejecuta desde consola con .\main.ps1 y no recibe parametros.

# Carga las funciones de modules/ y utils/ antes del menu; main.ps1 coordina las llamadas.
# No crea archivos por si mismo. Usa scripts, variables, Read-Host, switch, ciclos y condicionales.
# Las rutas basadas en $PSScriptRoot permiten iniciar el programa desde otra carpeta.
. "$PSScriptRoot/modules/Users.ps1"
. "$PSScriptRoot/modules/Disks.ps1"
. "$PSScriptRoot/modules/LargeFiles.ps1"
. "$PSScriptRoot/modules/Memory.ps1"
. "$PSScriptRoot/modules/Backup.ps1"
. "$PSScriptRoot/utils/Menu.ps1"
. "$PSScriptRoot/utils/Logger.ps1"
. "$PSScriptRoot/utils/Helpers.ps1"

# El ciclo muestra de nuevo el menu despues de cada operacion hasta elegir salir.
do {

    Show-MainMenu

    $option = Read-Host "`nSeleccione una opcion"

    # Cada caso delega la tarea al modulo correspondiente; la opcion 3 tambien lee una ruta.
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
        }

        default {
            Write-Host "`nOpcion no valida." -ForegroundColor Red
        }
    }

    # La pausa deja leer la salida antes de que Clear-Host limpie la pantalla siguiente.
    if ($option -ne "0") {
        Read-Host "`nPresione ENTER para continuar"
    }

} while ($option -ne "0")
