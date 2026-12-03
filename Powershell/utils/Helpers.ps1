# Funciones auxiliares de consola.

# Repite la lectura hasta recibir un entero dentro del intervalo 0..Max.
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
