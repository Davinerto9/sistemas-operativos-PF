# Busca hasta diez archivos mayores bajo la ruta indicada y muestra nombre, bytes y ruta completa.

# main.ps1 lee la ruta y llama Get-LargestFiles -Path. No crea resultados en disco; informa en consola
# y registra eventos mediante Write-Log.
# No sigue puntos de reanalisis (junctions, enlaces simbolicos y mount points)
# para evitar salir del filesystem seleccionado o recorrer ciclos.
function Get-LargestFiles {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $scanErrors = @()

    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
            Write-Host "`nLa ruta especificada no existe o no es valida." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Busqueda de archivos cancelada: ruta inexistente '$Path'."
            return
        }

        $resolvedPath = (Get-Item -LiteralPath $Path -Force -ErrorAction Stop).FullName
        Write-Host "`nBuscando archivos en '$resolvedPath'..." -ForegroundColor Yellow

        # Se incluyen archivos ocultos; errores del recorrido se acumulan y los puntos de reanalisis se omiten.
        $files = @(Get-ChildItem -LiteralPath $resolvedPath `
            -File `
            -Recurse `
            -Force `
            -Attributes !ReparsePoint `
            -ErrorAction SilentlyContinue `
            -ErrorVariable +scanErrors)

        # Si alguna carpeta no se pudo recorrer, los archivos hallados no garantizan el top diez completo.
        if ($scanErrors.Count -gt 0) {
            Write-Host "`nNo se puede determinar el top diez completo: hubo errores durante el recorrido." -ForegroundColor Red
            foreach ($scanError in ($scanErrors | Select-Object -First 5)) {
                Write-Host " - $($scanError.TargetObject): $($scanError.Exception.Message)" -ForegroundColor Yellow
            }
            Write-Log -Level "WARN" -Message "Busqueda incompleta en '$resolvedPath': $($scanErrors.Count) errores; no se presenta un top diez parcial."
            return
        }

        if ($files.Count -eq 0) {
            Write-Host "`nNo se encontraron archivos accesibles en la ruta especificada." -ForegroundColor Yellow
            Write-Log -Message "Busqueda en '$resolvedPath': 0 archivos accesibles; $($scanErrors.Count) errores."
            return
        }

        $largestFiles = @($files |
            Sort-Object -Property Length -Descending |
            Select-Object -First 10)

        $fileList = $largestFiles | Select-Object `
            @{Name = "Nombre"; Expression = { $_.Name }},
            @{Name = "Tamano (bytes)"; Expression = { $_.Length }},
            @{Name = "Trayectoria completa"; Expression = { $_.FullName }}

        Write-Host "`n========== DIEZ ARCHIVOS MAS GRANDES ==========" -ForegroundColor Cyan
        $fileList | Format-Table -AutoSize -Wrap
        Write-Host "`nArchivos accesibles encontrados: $($files.Count)" -ForegroundColor Green
        Write-Host "Archivos mostrados: $($largestFiles.Count)" -ForegroundColor Green

        Write-Log -Message "Busqueda en '$resolvedPath': $($files.Count) archivos accesibles; se mostraron $($largestFiles.Count); $($scanErrors.Count) errores."
    }
    catch {
        Write-Host "`nError al buscar archivos: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error buscando archivos en '$Path': $($_.Exception.Message)"
    }
}
