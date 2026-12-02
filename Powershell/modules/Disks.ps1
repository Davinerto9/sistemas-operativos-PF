# Consulta volumenes con filesystem y tamano positivo; muestra tamano y espacio libre en bytes.

# main.ps1 llama Get-SystemDisks. No recibe parametros ni modifica archivos; imprime una tabla.
function Get-SystemDisks {
    try {
        # Se excluyen volumenes sin filesystem o sin tamano informado antes de ordenarlos y mostrarlos.
        $volumes = @(Get-Volume -ErrorAction Stop | Where-Object {
            $_.FileSystem -and $_.Size -gt 0
        } | Sort-Object -Property DriveLetter, FileSystemLabel)

        if ($volumes.Count -eq 0) {
            Write-Host "`nNo se encontraron volumenes con filesystem disponible." -ForegroundColor Yellow
            Write-Log -Message "Consulta de discos: no se encontraron volumenes con filesystem."
            return
        }

        # Se preparan etiquetas legibles y las dos cantidades solicitadas, expresadas en bytes.
        $diskList = $volumes | Select-Object `
            @{Name = "Unidad"; Expression = {
                if ($_.DriveLetter) { "$($_.DriveLetter):" } else { "Sin letra" }
            }},
            @{Name = "Etiqueta"; Expression = {
                if ($_.FileSystemLabel) { $_.FileSystemLabel } else { "Sin etiqueta" }
            }},
            @{Name = "Filesystem"; Expression = { $_.FileSystem }},
            @{Name = "Tamano (bytes)"; Expression = { [uint64]$_.Size }},
            @{Name = "Espacio libre (bytes)"; Expression = { [uint64]$_.SizeRemaining }}

        Write-Host "`n========== DISCOS Y FILESYSTEMS ==========" -ForegroundColor Cyan
        $diskList | Format-Table -AutoSize
        Write-Host "Total de volumenes encontrados: $($volumes.Count)" -ForegroundColor Green
        Write-Log -Message "Consulta de discos completada: $($volumes.Count) volumenes con filesystem."
    }
    catch {
        Write-Host "`nError al consultar los discos: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error al consultar discos: $($_.Exception.Message)"
    }
}
