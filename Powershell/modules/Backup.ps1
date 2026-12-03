# Opcion 5: copia un directorio a una memoria USB y genera catalogo.csv con el nombre,
# la fecha de ultima modificacion, el tamano y la ruta de cada archivo respaldado.
# Estructura en la USB: Backups\<directorio>_<aaaammdd_hhmmss>\{archivos\, catalogo.csv}

# Devuelve los volumenes con letra que Windows marca como extraibles o que estan en un disco USB.
function Get-UsbDrives {
    $usbLetters = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -eq "USB" } |
        Get-Partition -ErrorAction SilentlyContinue | ForEach-Object { "$($_.DriveLetter)" })

    return @(Get-Volume -ErrorAction SilentlyContinue | Where-Object {
            "$($_.DriveLetter)" -match '^[A-Za-z]$' -and $_.Size -gt 0 -and
            ($_.DriveType -eq "Removable" -or $usbLetters -contains "$($_.DriveLetter)")
        } | Sort-Object -Property DriveLetter)
}

function Invoke-Backup {
    try {
        Write-Host "`n========== COPIA DE SEGURIDAD A USB ==========" -ForegroundColor Cyan
        $sourceInput = (Read-Host "Directorio que desea respaldar").Trim().Trim('"')
        if ([string]::IsNullOrWhiteSpace($sourceInput)) {
            Write-Host "`nDebe especificar un directorio origen." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado: directorio origen vacio."
            return
        }
        # "D:" sin barra apunta al directorio actual de esa unidad; se interpreta como la raiz.
        if ($sourceInput -match '^[A-Za-z]:$') {
            $sourceInput = "$sourceInput\"
        }
        if (-not (Test-Path -LiteralPath $sourceInput -PathType Container)) {
            Write-Host "`nEl directorio no existe o no tiene permisos de lectura: $sourceInput" -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado: directorio origen invalido '$sourceInput'."
            return
        }
        $source = (Get-Item -LiteralPath $sourceInput -Force -ErrorAction Stop).FullName
        $sourcePrefix = $source.TrimEnd('\') + '\'

        $usbDrives = @(Get-UsbDrives)
        if ($usbDrives.Count -eq 0) {
            Write-Host "`nNo se encontraron unidades USB. Conecte una memoria USB e intente nuevamente." -ForegroundColor Yellow
            Write-Log -Level "WARN" -Message "Backup cancelado: no se detectaron unidades USB."
            return
        }

        Write-Host "`n========== UNIDADES USB DETECTADAS ==========" -ForegroundColor Cyan
        for ($i = 0; $i -lt $usbDrives.Count; $i++) {
            $drive = $usbDrives[$i]
            $label = if ($drive.FileSystemLabel) { $drive.FileSystemLabel } else { "Sin etiqueta" }
            Write-Host ("{0}. {1}:\ ({2})  Libre: {3} bytes" -f ($i + 1), $drive.DriveLetter, $label, $drive.SizeRemaining)
        }

        $choice = Read-MenuOption -Prompt "`nSeleccione la unidad USB de destino (0 para cancelar)" -Max $usbDrives.Count
        if ($choice -eq 0) {
            Write-Host "`nBackup cancelado por el usuario." -ForegroundColor Yellow
            Write-Log -Message "Backup cancelado por el usuario."
            return
        }
        $usb = $usbDrives[$choice - 1]
        $usbRoot = "$($usb.DriveLetter):\"

        # Un origen dentro de la propia USB terminaria copiandose a si mismo.
        if ($sourcePrefix.StartsWith($usbRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-Host "`nEl origen y el destino no pueden estar contenidos uno dentro del otro." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado: origen y destino solapados ('$source' y '$usbRoot')."
            return
        }

        # Un solo recorrido del origen sirve para medir, copiar y catalogar. Se omiten junctions y
        # enlaces simbolicos (ReparsePoint) para no salir del directorio ni recorrer ciclos.
        # Las carpetas sin permiso de lectura (por ejemplo "System Volume Information" en la raiz
        # de un disco) se omiten y se cuentan para informarlas al final.
        $scanErrors = @()
        $items = @(Get-ChildItem -LiteralPath $source -Recurse -Force -Attributes !ReparsePoint `
                -ErrorAction SilentlyContinue -ErrorVariable +scanErrors)
        $skipped = $scanErrors.Count
        $directories = @($items | Where-Object { $_.PSIsContainer })
        $files = @($items | Where-Object { -not $_.PSIsContainer })

        $totalSize = [uint64](($files | Measure-Object -Property Length -Sum).Sum)
        $freeSpace = [uint64](Get-Volume -DriveLetter $usb.DriveLetter -ErrorAction Stop).SizeRemaining
        if ($totalSize -gt $freeSpace) {
            Write-Host "`nEspacio insuficiente. Requerido: $totalSize bytes; disponible: $freeSpace bytes." -ForegroundColor Red
            Write-Log -Level "WARN" -Message "Backup cancelado por espacio insuficiente en '$usbRoot'."
            return
        }

        $folderName = Split-Path $source -Leaf
        if (-not $folderName -or $folderName -match '[:\\]') { $folderName = "raiz" }
        $backupBase = Join-Path $usbRoot ("Backups\{0}_{1}" -f $folderName, (Get-Date -Format "yyyyMMdd_HHmmss"))
        $backupDir = $backupBase
        # Si ya hay un backup de ese mismo segundo, se agrega un sufijo para no sobrescribirlo.
        $n = 1
        while (Test-Path -LiteralPath $backupDir) {
            $backupDir = "{0}_{1}" -f $backupBase, $n
            $n++
        }
        $dataDir = Join-Path $backupDir "archivos"
        $catalogPath = Join-Path $backupDir "catalogo.csv"
        New-Item -ItemType Directory -Path $dataDir -Force -ErrorAction Stop | Out-Null

        # Se crean primero las carpetas (asi se conservan tambien las vacias) y luego se copian
        # los archivos. Copy-Item conserva la fecha de modificacion. Un archivo sin permiso de
        # lectura se omite y se cuenta; cualquier otro error (USB llena o retirada) detiene el backup.
        Write-Host "`nCopiando archivos..." -ForegroundColor Yellow
        foreach ($directory in $directories) {
            $target = Join-Path $dataDir $directory.FullName.Substring($sourcePrefix.Length)
            New-Item -ItemType Directory -Path $target -Force -ErrorAction Stop | Out-Null
        }
        $copied = New-Object System.Collections.Generic.List[object]
        foreach ($file in $files) {
            $target = Join-Path $dataDir $file.FullName.Substring($sourcePrefix.Length)
            try {
                Copy-Item -LiteralPath $file.FullName -Destination $target -Force -ErrorAction Stop
                $copied.Add($file)
            }
            catch {
                if ($_.CategoryInfo.Category -ne "PermissionDenied" -and
                    $_.Exception -isnot [System.UnauthorizedAccessException]) { throw }
                $skipped++
            }
        }

        # El catalogo incluye solo los archivos que quedaron copiados.
        $header = '"Nombre";"Ultima modificacion";"Tamano (bytes)";"Ruta en el backup"'
        if ($copied.Count -eq 0) {
            Set-Content -LiteralPath $catalogPath -Value $header -Encoding UTF8 -ErrorAction Stop
        }
        else {
            $copied | Sort-Object -Property FullName | Select-Object `
                @{Name = "Nombre"; Expression = { $_.Name } },
                @{Name = "Ultima modificacion"; Expression = { $_.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss") } },
                @{Name = "Tamano (bytes)"; Expression = { $_.Length } },
                @{Name = "Ruta en el backup"; Expression = { $_.FullName.Substring($sourcePrefix.Length) } } |
                Export-Csv -LiteralPath $catalogPath -NoTypeInformation -Encoding UTF8 -Delimiter ";" -ErrorAction Stop
        }

        Write-Host "`n========== RESULTADO DEL BACKUP ==========" -ForegroundColor Cyan
        Write-Host "Origen:            $source"
        Write-Host "Destino:           $backupDir"
        Write-Host "Archivos copiados: $($copied.Count)"
        Write-Host "Catalogo:          $catalogPath"
        if ($skipped -gt 0) {
            Write-Host "`nBackup realizado con advertencias: se omitieron $skipped rutas sin permiso de lectura." -ForegroundColor Yellow
            Write-Log -Level "WARN" -Message "Backup de '$source' a '$backupDir': $($copied.Count) archivos; $skipped rutas omitidas sin permiso."
        }
        else {
            Write-Host "`nBackup realizado correctamente." -ForegroundColor Green
            Write-Log -Message "Backup de '$source' a '$backupDir': $($copied.Count) archivos, $totalSize bytes."
        }
    }
    catch {
        Write-Host "`nError al realizar el backup: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error en backup: $($_.Exception.Message)"
    }
}
