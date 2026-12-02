#!/usr/bin/env bash
# Consulta RAM libre y swap usada y presenta bytes y porcentajes.
# main.sh llama get_system_memory. No recibe parametros ni crea archivos; consulta free y muestra tabla.
# AWK selecciona campos/lineas y calcula porcentajes.

get_system_memory() {
    local memory_data mem_total mem_free swap_total swap_used
    local mem_percent swap_percent

    if ! command_exists free; then
        print_error "No se encontro el comando 'free'. Instale el paquete procps/procps-ng."
        log_msg ERROR "No se puede consultar memoria: comando free ausente"
        return 1
    fi

    # free -b entrega cantidades en bytes; un fallo del comando detiene el calculo.
    memory_data=$(free -b 2>/dev/null) || {
        print_error "No fue posible obtener la informacion de memoria."
        log_msg ERROR "Fallo la ejecucion de free -b"
        return 1
    }

    # free -b: Mem total=$2, free=$4; Swap total=$2, used=$3.
    # AWK lee las lineas Mem y Swap y devuelve cuatro valores en un orden conocido para read.
    read -r mem_total mem_free swap_total swap_used < <(
        awk '
            /^Mem:/  { mem_total=$2; mem_free=$4 }
            /^Swap:/ { swap_total=$2; swap_used=$3 }
            END {
                if (mem_total == "") exit 1
                if (swap_total == "") { swap_total=0; swap_used=0 }
                printf "%.0f %.0f %.0f %.0f\n", mem_total, mem_free, swap_total, swap_used
            }
        ' <<< "$memory_data"
    ) || {
        print_error "No fue posible interpretar la salida del comando free."
        log_msg ERROR "Formato inesperado en salida de free -b"
        return 1
    }

    # Un total cero evita division por cero; en ese caso el porcentaje mostrado es cero.
    if (( mem_total > 0 )); then
        mem_percent=$(awk -v free="$mem_free" -v total="$mem_total" 'BEGIN { printf "%.2f", free * 100 / total }')
    else
        mem_percent="0.00"
    fi

    if (( swap_total > 0 )); then
        swap_percent=$(awk -v used="$swap_used" -v total="$swap_total" 'BEGIN { printf "%.2f", used * 100 / total }')
    else
        swap_percent="0.00"
    fi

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
