# Opcion 3: muestra los diez archivos mas grandes bajo la ruta indicada, con su tamano en bytes
# y su ruta completa. Las carpetas sin permiso de lectura se omiten y se informa cuantas fueron,
# en lugar de cancelar la busqueda. No sigue junctions ni enlaces simbolicos (evita ciclos).
function Get-LargestFiles {
    param(
        [string]$Path
    )

    $Path = "$Path".Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($Path)) {
        Write-Host "`nDebe especificar la ruta del filesystem o directorio." -ForegroundColor Red
        Write-Log -Level "WARN" -Message "Busqueda de archivos grandes cancelada: ruta vacia."
        return
    }

    # "C:" sin barra apunta al directorio actual de esa unidad; se interpreta como la raiz.
    if ($Path -match '^[A-Za-z]:$') {
        $Path = "$Path\"
    }

    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
            Write-Host "`nLa ruta no existe o no es un directorio: $Path" -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Ruta invalida para busqueda de archivos grandes: '$Path'."
            return
        }

        $resolvedPath = (Get-Item -LiteralPath $Path -Force -ErrorAction Stop).FullName
        Write-Host "`nBuscando archivos en '$resolvedPath'..." -ForegroundColor Yellow

        # Los errores de acceso se acumulan en $scanErrors y la busqueda continua.
        $scanErrors = @()
        $largestFiles = @(Get-ChildItem -LiteralPath $resolvedPath -File -Recurse -Force `
                -Attributes !ReparsePoint -ErrorAction SilentlyContinue -ErrorVariable +scanErrors |
            Sort-Object -Property Length -Descending |
            Select-Object -First 10)

        if ($largestFiles.Count -eq 0) {
            Write-Host "`nNo se encontraron archivos accesibles en: $resolvedPath" -ForegroundColor Yellow
        }
        else {
            $rows = for ($i = 0; $i -lt $largestFiles.Count; $i++) {
                [PSCustomObject]@{
                    "#"                       = $i + 1
                    "Tamano (bytes)"          = $largestFiles[$i].Length
                    "Archivo (ruta completa)" = $largestFiles[$i].FullName
                }
            }

            Write-Host "`n========== DIEZ ARCHIVOS MAS GRANDES ==========" -ForegroundColor Cyan
            $rows | Format-Table -AutoSize -Wrap | Out-Host
            Write-Host "Archivos mostrados: $($largestFiles.Count)"
        }

        if ($scanErrors.Count -gt 0) {
            Write-Host "`nSe omitieron $($scanErrors.Count) rutas sin permiso de lectura; el resultado considera solo lo accesible." -ForegroundColor Yellow
        }

        Write-Log -Message "Busqueda de archivos grandes en '$resolvedPath': mostrados=$($largestFiles.Count); rutas omitidas=$($scanErrors.Count)."
    }
    catch {
        Write-Host "`nError al buscar archivos: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error buscando archivos en '$Path': $($_.Exception.Message)"
    }
}
