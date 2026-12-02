# Copia un directorio a una unidad USB elegida y genera un catalogo CSV.

# main.ps1 llama Invoke-Backup. Lee unidades y rutas; crea carpetas, copias y catalogo.csv en la USB,
# e informa en consola y log.
# los cmdlets concretos de almacenamiento de Windows no aparecen en los materiales revisados.
function Get-UsbDrives {
    # Combina discos con bus USB, volumenes extraibles y una consulta CIM alternativa; devuelve letras ordenadas.
    $drivesByLetter = @{}

    # Detectar discos conectados mediante bus USB (incluye discos externos fijos).
    $usbDisks = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -eq "USB" })
    foreach ($disk in $usbDisks) {
        $partitions = @(Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue |
            Where-Object { "$($_.DriveLetter)" -match "^[A-Za-z]$" })
        foreach ($partition in $partitions) {
            $volume = Get-Volume -DriveLetter $partition.DriveLetter -ErrorAction SilentlyContinue
            if ($volume -and $volume.Size -gt 0) {
                $drivesByLetter[([string]$volume.DriveLetter).ToUpperInvariant()] = $volume
            }
        }
    }

    # Detectar tambien unidades que Windows identifica como extraibles.
    $removableVolumes = @(Get-Volume -ErrorAction SilentlyContinue |
        Where-Object { $_.DriveType -eq "Removable" -and $_.DriveLetter -and $_.Size -gt 0 })
    foreach ($volume in $removableVolumes) {
        $drivesByLetter[([string]$volume.DriveLetter).ToUpperInvariant()] = $volume
    }

    # Alternativa para equipos donde los cmdlets Storage no detectan unidades.
    if ($drivesByLetter.Count -eq 0) {
        $logicalDisks = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType = 2" -ErrorAction SilentlyContinue)
        foreach ($logicalDisk in $logicalDisks) {
            if ($logicalDisk.DeviceID -match '^([A-Za-z]):$' -and [double]$logicalDisk.Size -gt 0) {
                $letter = $Matches[1].ToUpperInvariant()
                $drivesByLetter[$letter] = [PSCustomObject]@{
                    DriveLetter = $letter
                    FileSystemLabel = $logicalDisk.VolumeName
                    Size = [uint64]$logicalDisk.Size
                    SizeRemaining = [uint64]$logicalDisk.FreeSpace
                }
            }
        }
    }

    return @($drivesByLetter.Values | Sort-Object -Property DriveLetter)
}

function Invoke-Backup {
    try {
        # Detecta y muestra destinos; sin USB montada se registra el motivo y termina.
        $usbDrives = @(Get-UsbDrives)
        if ($usbDrives.Count -eq 0) {
            Write-Host "`nNo se detecto ninguna memoria USB o disco externo conectado." -ForegroundColor Yellow
            Write-Log -Level "WARN" -Message "Backup cancelado: no se detectaron unidades USB."
            return
        }

        Write-Host "`n========== UNIDADES USB DETECTADAS ==========" -ForegroundColor Cyan
        for ($i = 0; $i -lt $usbDrives.Count; $i++) {
            $drive = $usbDrives[$i]
            $label = if ($drive.FileSystemLabel) { $drive.FileSystemLabel } else { "Sin etiqueta" }
            Write-Host ("{0}. {1}: [{2}]  Libre: {3} bytes ({4})" -f ($i + 1), $drive.DriveLetter, $label, $drive.SizeRemaining, (Format-Bytes $drive.SizeRemaining))
        }

        $choice = Read-MenuOption -Prompt "`nSeleccione la unidad USB de destino (0 para cancelar)" -Max $usbDrives.Count
        if ($choice -eq 0) {
            Write-Host "`nBackup cancelado." -ForegroundColor Yellow
            Write-Log -Message "Backup cancelado por el usuario."
            return
        }

        $usb = $usbDrives[$choice - 1]
        $usbRoot = "{0}:\" -f $usb.DriveLetter
        if (-not (Test-Path -LiteralPath $usbRoot -PathType Container)) {
            throw "La unidad USB seleccionada dejo de estar disponible."
        }

        # Se valida la carpeta y luego se normalizan origen y destino para compararlos.
        $sourceInput = (Read-Host "`nIngrese la ruta del directorio a respaldar").Trim().Trim('"')
        if ([string]::IsNullOrWhiteSpace($sourceInput) -or
            -not (Test-Path -LiteralPath $sourceInput -PathType Container)) {
            Write-Host "`nLa ruta especificada no existe o no es un directorio." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado: origen invalido '$sourceInput'."
            return
        }

        $source = (Get-Item -LiteralPath $sourceInput -Force -ErrorAction Stop).FullName
        $usbRootFull = [System.IO.Path]::GetFullPath($usbRoot)
        $sourceFull = [System.IO.Path]::GetFullPath($source)
        $sourcePrefix = $sourceFull.TrimEnd('\') + '\'
        $usbPrefix = $usbRootFull.TrimEnd('\') + '\'

        # Evita recursividad o incluir la propia copia cuando las rutas se contienen mutuamente.
        if ($sourceFull.TrimEnd('\').Equals($usbRootFull.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase) -or
            $sourceFull.StartsWith($usbPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
            $usbRootFull.StartsWith($sourcePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-Host "`nEl origen y el destino no pueden estar contenidos uno dentro del otro." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado: origen y destino solapados ('$sourceFull' y '$usbRootFull')."
            return
        }

        # Se inventarian archivos y directorios antes de copiar; errores de lectura cancelan el backup,
        # pues no seria posible garantizar que el inventario este completo.
        Write-Host "`nInspeccionando el directorio de origen..." -ForegroundColor Yellow
        $scanErrors = @()
        $directories = @(Get-ChildItem -LiteralPath $sourceFull -Directory -Recurse -Force `
            -Attributes !ReparsePoint -ErrorAction SilentlyContinue -ErrorVariable +scanErrors)
        $files = @(Get-ChildItem -LiteralPath $sourceFull -File -Recurse -Force `
            -Attributes !ReparsePoint -ErrorAction SilentlyContinue -ErrorVariable +scanErrors)

        if ($scanErrors.Count -gt 0) {
            Write-Host "No se puede garantizar un backup completo: hubo errores al leer el origen." -ForegroundColor Red
            foreach ($scanError in ($scanErrors | Select-Object -First 5)) {
                Write-Host " - $($scanError.Exception.Message)" -ForegroundColor Yellow
            }
            Write-Log -Level "ERROR" -Message "Backup cancelado: $($scanErrors.Count) errores al inspeccionar '$sourceFull'."
            return
        }

        $totalSize = [long](($files | Measure-Object -Property Length -Sum).Sum)
        Write-Host "Directorios encontrados: $($directories.Count)"
        Write-Host "Archivos encontrados:    $($files.Count)"
        Write-Host "Tamano total:            $totalSize bytes ($(Format-Bytes $totalSize))"

        # Reconsulta espacio antes de copiar y compara bytes necesarios con bytes libres.
        $currentVolume = Get-Volume -DriveLetter $usb.DriveLetter -ErrorAction SilentlyContinue
        if (-not $currentVolume) { throw "No fue posible consultar el espacio de la unidad USB." }
        $freeSpace = [long]$currentVolume.SizeRemaining
        if ($totalSize -gt $freeSpace) {
            Write-Host "`nNo hay espacio suficiente en la memoria USB." -ForegroundColor Red
            Write-Host "Espacio libre: $freeSpace bytes - Se requieren: $totalSize bytes" -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado por espacio insuficiente en '$usbRootFull'."
            return
        }

        # Cada ejecucion crea una carpeta fechada con archivos/ y catalogo.csv. Si ya existe el nombre
        # de ese segundo, se incrementa el sufijo y se reserva la nueva carpeta sin -Force.
        $folderName = Split-Path $sourceFull -Leaf
        if (-not $folderName) { $folderName = "Directorio_raiz" }
        $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $backupsRoot = Join-Path $usbRootFull "Backups"
        $backupBaseName = "{0}_{1}" -f $folderName, $timestamp
        $backupDir = Join-Path $backupsRoot $backupBaseName
        New-Item -ItemType Directory -Path $backupsRoot -Force -ErrorAction Stop | Out-Null

        $backupSuffix = 0
        while ($true) {
            try {
                New-Item -ItemType Directory -Path $backupDir -ErrorAction Stop | Out-Null
                break
            }
            catch {
                if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) { throw }
                $backupSuffix++
                $backupDir = Join-Path $backupsRoot ("{0}_{1}" -f $backupBaseName, $backupSuffix)
            }
        }

        $dataDir = Join-Path $backupDir "archivos"
        New-Item -ItemType Directory -Path $dataDir -ErrorAction Stop | Out-Null

        # Se preservan tambien subdirectorios vacios.
        foreach ($directory in $directories) {
            $relativeDirectory = $directory.FullName.Substring($sourcePrefix.Length)
            $targetDirectory = Join-Path $dataDir $relativeDirectory
            New-Item -ItemType Directory -Path $targetDirectory -Force -ErrorAction Stop | Out-Null
        }

        # Compara la longitud de cada copia; guarda fallos para informar el resultado final.
        $copiedFiles = @()
        $copyFailures = @()
        foreach ($file in $files) {
            try {
                $relativePath = $file.FullName.Substring($sourcePrefix.Length)
                $targetPath = Join-Path $dataDir $relativePath
                $targetParent = Split-Path -Parent $targetPath
                if (-not (Test-Path -LiteralPath $targetParent -PathType Container)) {
                    New-Item -ItemType Directory -Path $targetParent -Force -ErrorAction Stop | Out-Null
                }

                Copy-Item -LiteralPath $file.FullName -Destination $targetPath -Force -ErrorAction Stop
                $copiedItem = Get-Item -LiteralPath $targetPath -ErrorAction Stop
                if ($copiedItem.Length -ne $file.Length) {
                    throw "El tamano del archivo copiado no coincide con el original."
                }
                $copiedFiles += $file
            }
            catch {
                $copyFailures += [PSCustomObject]@{ File = $file.FullName; Error = $_.Exception.Message }
            }
        }

        # El catalogo incluye solo archivos copiados cuya longitud coincide con el origen.
        $catalogPath = Join-Path $backupDir "catalogo.csv"
        $catalogRows = @($copiedFiles | Sort-Object -Property FullName | Select-Object `
            @{Name = "Nombre"; Expression = { $_.Name }},
            @{Name = "Ultima modificacion"; Expression = { $_.LastWriteTime.ToString("dd/MM/yyyy HH:mm:ss") }},
            @{Name = "Tamano (bytes)"; Expression = { $_.Length }},
            @{Name = "Ruta en el backup"; Expression = { $_.FullName.Substring($sourcePrefix.Length) }})

        if ($catalogRows.Count -gt 0) {
            $catalogRows | Export-Csv -LiteralPath $catalogPath -NoTypeInformation -Encoding UTF8 -Delimiter ";" -ErrorAction Stop
        }
        else {
            '"Nombre";"Ultima modificacion";"Tamano (bytes)";"Ruta en el backup"' |
                Set-Content -LiteralPath $catalogPath -Encoding UTF8 -ErrorAction Stop
        }

        # El resultado es completo solo si todos los archivos inventariados fueron verificados.
        $isComplete = ($copyFailures.Count -eq 0 -and $copiedFiles.Count -eq $files.Count)
        Write-Host "`n========== RESULTADO DEL BACKUP ==========" -ForegroundColor Cyan
        Write-Host "Origen:            $sourceFull"
        Write-Host "Destino:           $backupDir"
        Write-Host "Archivos copiados: $($copiedFiles.Count) de $($files.Count)"
        Write-Host "Catalogo:          $catalogPath"

        if ($isComplete) {
            Write-Host "`nBackup realizado correctamente." -ForegroundColor Green
            Write-Log -Message "Backup completo de '$sourceFull' a '$backupDir': $($copiedFiles.Count) archivos, $totalSize bytes."
        }
        else {
            Write-Host "`nBACKUP INCOMPLETO: algunos archivos no se copiaron o verificaron." -ForegroundColor Red
            foreach ($failure in ($copyFailures | Select-Object -First 5)) {
                Write-Host " - $($failure.File): $($failure.Error)" -ForegroundColor Yellow
            }
            Write-Log -Level "ERROR" -Message "Backup incompleto de '$sourceFull' a '$backupDir': $($copiedFiles.Count) de $($files.Count) archivos."
        }
    }
    catch {
        Write-Host "`nError al realizar el backup: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error en backup: $($_.Exception.Message)"
    }
}
