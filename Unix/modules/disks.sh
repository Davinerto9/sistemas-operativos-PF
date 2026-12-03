#!/usr/bin/env bash
# Opcion 2: muestra los filesystems montados con su tamano y espacio libre en bytes.
# Se omiten los filesystems virtuales en memoria (tmpfs, devtmpfs, squashfs, efivarfs).

get_system_disks() {

    local output

    # -B1 pide bytes; -x omite los tipos listados y --output fija el orden de columnas.
    if ! output=$(df -B1 --output=source,fstype,size,avail,target \
        -x tmpfs -x devtmpfs -x squashfs -x efivarfs 2>/dev/null); then
        print_error "No fue posible consultar discos y filesystems con df."
        log_msg ERROR "Fallo la consulta df en la opcion de discos"
        return 1
    fi

    local total=$(( $(wc -l <<< "$output") - 1 ))
    if (( total <= 0 )); then
        print_warning "No se encontraron discos o filesystems."
        log_msg WARN "Consulta de discos: no se encontraron filesystems"
        return
    fi

    print_title "DISCOS Y FILESYSTEMS"

    # El punto de montaje puede ocupar varios campos si contiene espacios; se unen desde el campo 5.
    echo "$output" | awk '
        NR == 1 {
            printf "%-25s %-10s %20s %22s  %s\n", "Filesystem", "Tipo", "Tamano (bytes)", "Espacio libre (bytes)", "Montado en"
            printf "%-25s %-10s %20s %22s  %s\n", "----------", "----", "--------------", "---------------------", "----------"
            next
        }
        {
            # El punto de montaje puede contener espacios
            target = $5
            for (i = 6; i <= NF; i++) target = target " " $i

            printf "%-25s %-10s %20s %22s  %s\n", $1, $2, $3, $4, target
        }'

    echo -e "\n${GREEN}Total de filesystems: $total${RESET}"
    log_msg INFO "Consulta de discos completada: $total filesystems"
}
