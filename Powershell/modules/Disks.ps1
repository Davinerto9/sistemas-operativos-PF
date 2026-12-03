# Opcion 2: muestra los volumenes con filesystem, con su tamano y espacio libre en bytes.
function Get-SystemDisks {
    try {
        # Se excluyen volumenes sin filesystem o sin tamano informado antes de ordenarlos y mostrarlos.
        $volumes = @(Get-Volume -ErrorAction Stop | Where-Object {
            $_.FileSystem -and $_.Size -gt 0
        } | Sort-Object -Property DriveLetter, FileSystemLabel)

        if ($volumes.Count -eq 0) {
            Write-Host "`nNo se encontraron discos o filesystems." -ForegroundColor Yellow
            Write-Log -Level "WARN" -Message "Consulta de discos: no se encontraron filesystems."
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
        $diskList | Format-Table -AutoSize | Out-Host
        Write-Host "Total de filesystems: $($volumes.Count)" -ForegroundColor Green
        Write-Log -Message "Consulta de discos completada: $($volumes.Count) filesystems."
    }
    catch {
        Write-Host "`nError al consultar los discos: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error al consultar discos: $($_.Exception.Message)"
    }
}
