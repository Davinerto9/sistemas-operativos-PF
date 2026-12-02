# Consulta cuentas locales y muestra estado y ultimo inicio de sesion registrado.

# main.ps1 llama Get-SystemUsers. No recibe parametros ni modifica archivos; imprime una tabla.
# Get-LocalUser consulta cuentas locales.
function Get-SystemUsers {

    try {
        # La consulta falla hacia el catch si Get-LocalUser no esta disponible o no puede ejecutarse.
        $users = Get-LocalUser -ErrorAction Stop

        if (-not $users) {
            Write-Host "`nNo se encontraron usuarios en el sistema." -ForegroundColor Yellow
            return
        }

        # LastLogon vacio se muestra como nunca; el resto se presenta con fecha y hora.
        $userList = $users | Select-Object `
            @{Name = "Usuario"; Expression = { $_.Name } },
            @{Name = "Estado"; Expression = {
                if ($_.Enabled) { "Habilitado" } else { "Deshabilitado" }
            }},
            @{Name = "Ultimo Login"; Expression = {
                if ($_.LastLogon) {
                    $_.LastLogon.ToString("dd/MM/yyyy HH:mm:ss")
                }
                else {
                    "Nunca ha iniciado sesion"
                }
            }}

        # La tabla se escribe en consola y no se devuelve como resultado del pipeline.
        Write-Host "`n========== USUARIOS DEL SISTEMA ==========" -ForegroundColor Cyan

        $userList | Format-Table -AutoSize

        Write-Host "Total de usuarios: $($users.Count)" -ForegroundColor Green
    }
    catch {
        Write-Host "`nError al consultar los usuarios: $($_.Exception.Message)" -ForegroundColor Red
    }
}
