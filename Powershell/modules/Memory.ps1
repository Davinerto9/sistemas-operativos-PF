# Opcion 4: muestra la memoria RAM libre y el espacio de swap en uso, en bytes y porcentaje.
# En Windows el swap corresponde al archivo de paginacion (pagefile).
function Get-SystemMemory {

    try {
        # Win32_OperatingSystem informa la memoria fisica en KB.
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $totalMemory = [uint64]$os.TotalVisibleMemorySize * 1KB
        $freeMemory = [uint64]$os.FreePhysicalMemory * 1KB
        $freePercent = if ($totalMemory -gt 0) { [math]::Round($freeMemory * 100 / $totalMemory, 2) } else { 0 }

        # Win32_PageFileUsage informa el pagefile en MB; sin pagefile las sumas son nulas (cero).
        $pageFiles = @(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop)
        $totalSwap = [uint64](($pageFiles | Measure-Object -Property AllocatedBaseSize -Sum).Sum) * 1MB
        $usedSwap = [uint64](($pageFiles | Measure-Object -Property CurrentUsage -Sum).Sum) * 1MB
        $usedPercent = if ($totalSwap -gt 0) { [math]::Round($usedSwap * 100 / $totalSwap, 2) } else { 0 }

        Write-Host "`n========== MEMORIA RAM Y SWAP ==========" -ForegroundColor Cyan
        Write-Host ("{0,-28} {1,20} {2,14}" -f "Recurso", "Cantidad (bytes)", "Porcentaje")
        Write-Host ("{0,-28} {1,20} {2,14}" -f "--------", "----------------", "----------")
        Write-Host ("{0,-28} {1,20} {2,13}%" -f "Memoria RAM libre", $freeMemory, $freePercent)
        Write-Host ("{0,-28} {1,20} {2,13}%" -f "SWAP utilizada (pagefile)", $usedSwap, $usedPercent)

        if ($totalSwap -eq 0) {
            Write-Host "`nEl sistema no tiene espacio SWAP (pagefile) configurado." -ForegroundColor Yellow
        }

        Write-Log -Message "Consulta de memoria: RAM libre=${freeMemory}B ($freePercent%), SWAP usada=${usedSwap}B ($usedPercent%)."
    }
    catch {
        Write-Host "`nError al consultar la memoria: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error al consultar memoria: $($_.Exception.Message)"
    }
}
