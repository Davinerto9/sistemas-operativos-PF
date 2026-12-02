# Funciones auxiliares que main.ps1 carga antes del menu; no modifican archivos.

# Format-Bytes recibe bytes y devuelve texto con unidades de 1024; Read-MenuOption recibe Prompt y Max,
# lee un entero entre 0 y Max y lo devuelve.
# [int]::TryParse valida texto numerico y no se localizo en los materiales entregados.
function Format-Bytes {

    param(
        [double]$Bytes
    )

    $units = @("bytes", "KB", "MB", "GB", "TB")
    $index = 0

    while ($Bytes -ge 1024 -and $index -lt ($units.Count - 1)) {
        $Bytes = $Bytes / 1024
        $index++
    }

    return "{0:N2} {1}" -f $Bytes, $units[$index]
}

# Repite la lectura hasta recibir un entero dentro del intervalo inclusivo 0..Max.
function Read-MenuOption {

    param(
        [string]$Prompt,
        [int]$Max
    )

    while ($true) {
        $answer = Read-Host $Prompt
        $number = 0

        if ([int]::TryParse($answer, [ref]$number) -and $number -ge 0 -and $number -le $Max) {
            return $number
        }

        Write-Host "Opcion no valida. Ingrese un numero entre 0 y $Max." -ForegroundColor Red
    }
}
