#!/usr/bin/env bash
# Opcion 5: copia un directorio a una memoria USB montada y genera catalogo.csv con el nombre,
# la fecha de ultima modificacion, el tamano y la ruta de cada archivo respaldado.
# Estructura en la USB: Backups/<directorio>_<aaaammdd_hhmmss>/{archivos/, catalogo.csv}

# Imprime "dispositivo<TAB>punto de montaje" por cada particion montada que sea USB o extraible.
get_usb_mounts() {
    local device removable type mountpoint tran

    # -l (lista) y no -r (raw): en raw los espacios del punto de montaje salen como \x20.
    # MOUNTPOINT es la ultima columna, asi que read la recibe completa, con sus espacios.
    lsblk -nlpo NAME,RM,TYPE,MOUNTPOINT 2>/dev/null |
        while read -r device removable type mountpoint; do
            [[ -n "$mountpoint" && ( "$type" == "part" || "$type" == "disk" ) ]] || continue
            # La particion no informa el bus; -s recorre hasta el disco padre, que si lo hace.
            tran=$(lsblk -s -nr -o TRAN "$device" 2>/dev/null | grep -m1 -v '^$')
            if [[ "$removable" == "1" || "$tran" == "usb" ]]; then
                printf '%s\t%s\n' "$device" "$mountpoint"
            fi
        done
}

# Espacio libre en bytes del filesystem que contiene la ruta indicada.
get_free_bytes() {
    df -B1 --output=avail -- "$1" 2>/dev/null | tail -n 1 | tr -d ' '
}

run_backup() {
    local source_dir selection usb_device usb_mount source_bytes free_bytes
    local folder backup_base backup_root files_dir catalog i n=1 count=0
    local name modified size relative copy_errors skipped=0
    local -a usbs=()

    print_title "COPIA DE SEGURIDAD A USB"
    read -r -p "Directorio que desea respaldar: " source_dir
    if [[ -z "$source_dir" ]]; then
        print_error "Debe especificar un directorio origen."
        log_msg WARN "Backup cancelado: directorio origen vacio"
        return 1
    fi
    if [[ ! -d "$source_dir" || ! -r "$source_dir" ]]; then
        print_error "El directorio no existe o no tiene permisos de lectura: $source_dir"
        log_msg WARN "Backup cancelado: directorio origen invalido '$source_dir'"
        return 1
    fi
    # Ruta absoluta y sin enlaces simbolicos, para que cp, find y el catalogo coincidan.
    source_dir=$(realpath -- "$source_dir")

    mapfile -t usbs < <(get_usb_mounts)
    if (( ${#usbs[@]} == 0 )); then
        print_warning "No se encontraron unidades USB. Conecte y monte una memoria USB e intente nuevamente."
        log_msg WARN "Backup cancelado: no se detectaron unidades USB"
        return 1
    fi

    print_title "UNIDADES USB DETECTADAS"
    for i in "${!usbs[@]}"; do
        usb_device=${usbs[i]%%$'\t'*}
        usb_mount=${usbs[i]#*$'\t'}
        printf "%d. %s (%s)  Libre: %s bytes\n" $((i + 1)) "$usb_mount" "$usb_device" "$(get_free_bytes "$usb_mount")"
    done

    read -r -p $'\nSeleccione la unidad USB de destino (0 para cancelar): ' selection
    if [[ "$selection" == "0" ]]; then
        print_warning "Backup cancelado por el usuario."
        log_msg INFO "Backup cancelado por el usuario"
        return 0
    fi
    if [[ ! "$selection" =~ ^[0-9]+$ ]] || (( selection < 1 || selection > ${#usbs[@]} )); then
        print_error "Seleccion no valida."
        log_msg WARN "Seleccion de USB invalida: '$selection'"
        return 1
    fi
    usb_device=${usbs[selection - 1]%%$'\t'*}
    usb_mount=${usbs[selection - 1]#*$'\t'}

    if [[ ! -w "$usb_mount" ]]; then
        print_error "La unidad seleccionada no tiene permisos de escritura: $usb_mount"
        log_msg ERROR "USB sin permisos de escritura: '$usb_mount' ($usb_device)"
        return 1
    fi

    # Si una ruta contiene a la otra, la copia se incluiria a si misma.
    if [[ "$usb_mount/" == "${source_dir%/}/"* || "$source_dir/" == "${usb_mount%/}/"* ]]; then
        print_error "El origen y el destino no pueden estar contenidos uno dentro del otro."
        log_msg WARN "Backup cancelado: origen y destino solapados ('$source_dir' y '$usb_mount')"
        return 1
    fi

    source_bytes=$(du -sb -- "$source_dir" 2>/dev/null | cut -f1)
    free_bytes=$(get_free_bytes "$usb_mount")
    if [[ ! "$source_bytes" =~ ^[0-9]+$ || ! "$free_bytes" =~ ^[0-9]+$ ]]; then
        print_error "No fue posible calcular el espacio requerido o disponible."
        log_msg ERROR "Fallo al calcular espacio para backup de '$source_dir' en '$usb_mount'"
        return 1
    fi
    if (( free_bytes < source_bytes )); then
        print_error "Espacio insuficiente. Requerido: $source_bytes bytes; disponible: $free_bytes bytes."
        log_msg WARN "Backup cancelado por espacio insuficiente en '$usb_mount'"
        return 1
    fi

    folder=$(basename -- "$source_dir")
    [[ "$folder" == "/" ]] && folder="raiz"
    backup_base="$usb_mount/Backups/${folder}_$(date '+%Y%m%d_%H%M%S')"
    backup_root=$backup_base
    # Si ya hay un backup de ese mismo segundo, se agrega un sufijo para no sobrescribirlo.
    while [[ -e "$backup_root" ]]; do
        backup_root="${backup_base}_$n"
        n=$((n + 1))
    done
    files_dir="$backup_root/archivos"
    catalog="$backup_root/catalogo.csv"

    if ! mkdir -p -- "$files_dir"; then
        print_error "No fue posible crear el directorio de backup en la USB."
        log_msg ERROR "No se pudo crear '$files_dir'"
        return 1
    fi

    # Copia todo el contenido (incluidos ocultos) conservando la fecha de modificacion.
    # No se usa cp -a: intenta preservar dueno y permisos, que FAT32/exFAT (formato habitual
    # de las memorias USB) no soportan, y cp terminaria con error aunque los datos se copien.
    # Si los unicos errores son de permisos, esas rutas se omiten y se informan al final;
    # cualquier otro error (USB llena o retirada) cancela el backup.
    echo -e "\n${YELLOW}Copiando archivos...${RESET}"
    if ! copy_errors=$(LC_ALL=C cp -r --preserve=timestamps -- "$source_dir"/. "$files_dir"/ 2>&1); then
        skipped=$(grep -c . <<< "$copy_errors")
        if (( skipped == 0 || skipped != $(grep -c 'Permission denied' <<< "$copy_errors") )); then
            print_error "La copia fallo o quedo incompleta. Revise el destino: $backup_root"
            [[ -n "$copy_errors" ]] && head -n 3 <<< "$copy_errors"
            log_msg ERROR "Copia incompleta de '$source_dir' a '$backup_root'"
            return 1
        fi
    fi

    # find entrega nombre, fecha, tamano y ruta relativa de cada archivo en una sola pasada,
    # separados por NUL para soportar cualquier caracter en los nombres.
    # En el CSV los campos de texto van entre comillas y las comillas internas se duplican.
    # Solo se catalogan los archivos que quedaron copiados.
    {
        printf 'Nombre;Ultima modificacion;Tamano (bytes);Ruta en el backup\n'
        while IFS= read -r -d '' name && IFS= read -r -d '' modified &&
            IFS= read -r -d '' size && IFS= read -r -d '' relative; do
            [[ -f "$files_dir/$relative" ]] || continue
            printf '"%s";"%s";%s;"%s"\n' "${name//\"/\"\"}" "${modified%.*}" "$size" "${relative//\"/\"\"}"
            count=$((count + 1))
        done < <(find "$source_dir" -type f -printf '%f\0%TY-%Tm-%Td %TH:%TM:%TS\0%s\0%P\0' 2>/dev/null)
    } > "$catalog" || {
        print_error "No fue posible escribir el catalogo: $catalog"
        log_msg ERROR "No se pudo escribir el catalogo '$catalog'"
        return 1
    }

    print_title "RESULTADO DEL BACKUP"
    printf "Origen:            %s\n" "$source_dir"
    printf "Destino:           %s (%s)\n" "$backup_root" "$usb_device"
    printf "Archivos copiados: %s\n" "$count"
    printf "Catalogo:          %s\n" "$catalog"
    if (( skipped > 0 )); then
        print_warning "Backup realizado con advertencias: se omitieron $skipped rutas sin permiso de lectura."
        log_msg WARN "Backup de '$source_dir' a '$backup_root': $count archivos; $skipped rutas omitidas sin permiso"
    else
        print_success "Backup realizado correctamente."
        log_msg INFO "Backup de '$source_dir' a '$backup_root': $count archivos, $source_bytes bytes"
    fi
}
