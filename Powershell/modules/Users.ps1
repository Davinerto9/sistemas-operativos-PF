# Opcion 1: muestra los usuarios creados en el sistema y la fecha y hora de su ultimo login.
# Se listan el Administrador (RID 500) y las cuentas creadas (RID >= 1000); se omiten las cuentas
# integradas de servicio (Invitado, DefaultAccount, WDAGUtilityAccount), igual que la version Bash
# omite las cuentas de sistema.
function Get-SystemUsers {

    try {
        # El RID es el ultimo numero del SID; equivale al UID que usa la version Bash.
        $users = @(Get-LocalUser -ErrorAction Stop | Where-Object {
                $rid = [int]($_.SID.Value.Split('-')[-1])
                $rid -eq 500 -or $rid -ge 1000
            })

        if ($users.Count -eq 0) {
            Write-Host "`nNo se encontraron usuarios en el sistema." -ForegroundColor Yellow
            Write-Log -Level "WARN" -Message "Consulta de usuarios: no se encontraron usuarios."
            return
        }

        $userList = $users | Select-Object `
            @{Name = "Usuario"; Expression = { $_.Name } },
            @{Name = "RID"; Expression = { $_.SID.Value.Split('-')[-1] } },
            @{Name = "Ultimo login"; Expression = {
                    if ($_.LastLogon) { $_.LastLogon.ToString("dd/MM/yyyy HH:mm:ss") }
                    else { "Nunca ha iniciado sesion" }
                }
            },
            @{Name = "Estado"; Expression = {
                    if ($_.Enabled) { "Habilitado" } else { "Deshabilitado" }
                }
            }

        Write-Host "`n========== USUARIOS DEL SISTEMA ==========" -ForegroundColor Cyan
        $userList | Format-Table -AutoSize | Out-Host
        Write-Host "Total de usuarios: $($users.Count)" -ForegroundColor Green
        Write-Log -Message "Consulta de usuarios completada: $($users.Count) usuarios."
    }
    catch {
        Write-Host "`nError al consultar los usuarios: $($_.Exception.Message)" -ForegroundColor Red
        Write-Log -Level "ERROR" -Message "Error al consultar usuarios: $($_.Exception.Message)"
    }
}
