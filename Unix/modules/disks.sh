#!/usr/bin/env bash
# Muestra filesystems reportados por df con tipo, tamano, espacio libre y punto de montaje.
# main.sh llama get_system_disks. No recibe parametros ni modifica archivos; genera tabla en consola.
# df entrega cantidades en bytes; awk separa registros/campos y reconstruye el campo de montaje.
# Se excluyen tmpfs, devtmpfs, squashfs y efivarfs; la exclusion es una decision actual del modulo.

get_system_disks() {

    local output

    # -B1 pide bytes; -x omite los tipos listados y --output fija el orden de columnas.
    if ! output=$(df -B1 --output=source,fstype,size,avail,target \
        -x tmpfs -x devtmpfs -x squashfs -x efivarfs 2>/dev/null); then
        print_error "No fue posible consultar discos y filesystems con df."
        log_msg ERROR "Fallo la consulta df en la opcion de discos"
        return 1
    fi

    if [[ -z "$output" ]]; then
        print_warning "No se encontraron discos o filesystems."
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
            total++
        }
        END {
            printf "\nTotal de filesystems encontrados: %d\n", total
        }'
}
