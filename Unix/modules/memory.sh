#!/usr/bin/env bash
# Opcion 4: muestra la memoria RAM libre y el espacio de swap en uso, en bytes y porcentaje.

get_system_memory() {
    local memory_data mem_free mem_percent swap_used swap_percent swap_total

    # free -b entrega las cantidades en bytes (paquete procps/procps-ng).
    if ! memory_data=$(free -b 2>/dev/null); then
        print_error "No fue posible ejecutar 'free'. Verifique que el paquete procps este instalado."
        log_msg ERROR "Fallo la ejecucion de free -b"
        return 1
    fi

    # Linea Mem: $2=total, $4=libre. Linea Swap: $2=total, $3=usada. Sin swap, todo es cero.
    read -r mem_free mem_percent swap_used swap_percent swap_total < <(
        awk '
            /^Mem:/  { mt = $2; mf = $4 }
            /^Swap:/ { st = $2; su = $3 }
            END {
                if (mt == "") exit 1
                printf "%.0f %.2f %.0f %.2f %.0f\n", mf, (mt > 0 ? mf * 100 / mt : 0), su, (st > 0 ? su * 100 / st : 0), st
            }' <<< "$memory_data"
    ) || {
        print_error "No fue posible interpretar la salida del comando free."
        log_msg ERROR "Formato inesperado en salida de free -b"
        return 1
    }

    print_title "MEMORIA RAM Y SWAP"
    printf "%-28s %20s %14s\n" "Recurso" "Cantidad (bytes)" "Porcentaje"
    printf "%-28s %20s %14s\n" "--------" "----------------" "----------"
    printf "%-28s %20s %13s%%\n" "Memoria RAM libre" "$mem_free" "$mem_percent"
    printf "%-28s %20s %13s%%\n" "SWAP utilizada" "$swap_used" "$swap_percent"

    if (( swap_total == 0 )); then
        print_warning "El sistema no tiene espacio SWAP configurado."
    fi

    log_msg INFO "Consulta de memoria: RAM libre=${mem_free}B (${mem_percent}%), SWAP usada=${swap_used}B (${swap_percent}%)"
}
