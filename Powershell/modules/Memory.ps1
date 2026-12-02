# Consulta RAM libre y pagefile utilizado y muestra bytes y porcentajes.

# main.ps1 llama Get-SystemMemory. No recibe parametros ni modifica archivos; consulta CIM y escribe
# en consola.
function Get-SystemMemory {

    try {
        # Los contadores de memoria fisica vienen en KB y se convierten a bytes.
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop

        # Los valores de Win32_OperatingSystem estan en KB
        $totalMemory = [double]$os.TotalVisibleMemorySize * 1KB
        $freeMemory = [double]$os.FreePhysicalMemory * 1KB

        # Calcula la fraccion de memoria libre sobre la memoria visible total.
        $freeMemoryPercentage = if ($totalMemory -gt 0) {
            ($freeMemory / $totalMemory) * 100
        }
        else {
            0
        }

        # En Windows, este modulo usa el pagefile como representacion del espacio swap.
        $pageFiles = @(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop)

        # Los valores de Win32_PageFileUsage estan en MB
        $totalSwap = ($pageFiles | Measure-Object -Property AllocatedBaseSize -Sum).Sum
        $usedSwap = ($pageFiles | Measure-Object -Property CurrentUsage -Sum).Sum

        # Si no hay pagefile, las sumas nulas se interpretan como cero asignado y usado.
        if ($null -eq $totalSwap) {
            $totalSwap = 0
        }

        if ($null -eq $usedSwap) {
            $usedSwap = 0
        }

        # Los contadores del pagefile vienen en MB y se convierten a bytes.
        $totalSwapBytes = [double]$totalSwap * 1MB
        $usedSwapBytes = [double]$usedSwap * 1MB

        # Calcula uso del pagefile como porcentaje del espacio asignado.
        $usedSwapPercentage = if ($totalSwapBytes -gt 0) {
            ($usedSwapBytes / $totalSwapBytes) * 100
        }
        else {
            0
        }

        # Presenta cantidades y porcentajes calculados.

        Write-Host "`n========== MEMORY INFORMATION ==========" -ForegroundColor Cyan

        Write-Host "`nRAM" -ForegroundColor Yellow

        Write-Host "Memoria total:       $([math]::Round($totalMemory, 2)) bytes"
        Write-Host "Memoria libre:       $([math]::Round($freeMemory, 2)) bytes"
        Write-Host "Porcentaje libre:    $([math]::Round($freeMemoryPercentage, 2)) %"

        Write-Host "`nSWAP (PAGEFILE)" -ForegroundColor Yellow

        Write-Host "Espacio asignado:    $([math]::Round($totalSwapBytes, 2)) bytes"
        Write-Host "Espacio utilizado:   $([math]::Round($usedSwapBytes, 2)) bytes"
        Write-Host "Porcentaje utilizado: $([math]::Round($usedSwapPercentage, 2)) %"

        Write-Host "`n========================================" -ForegroundColor Cyan

    }
    catch {
        Write-Host "`nError al consultar la memoria: $($_.Exception.Message)" -ForegroundColor Red
    }
}
