#!/usr/bin/env bash
# Realiza copias de seguridad de un directorio hacia una memoria USB y genera un catalogo CSV.

# Escapa un campo para CSV delimitado por punto y coma.
csv_escape() {
    local value="$1"
    value=${value//\"/\"\"}
    printf '"%s"' "$value"
}

# Devuelve dispositivos montados que parecen corresponder a unidades USB.
# Se acepta TRAN=usb o RM=1 para cubrir dispositivos que no exponen TRAN en la particion.
get_mounted_usb_devices() {
    local device removable type mountpoint parent_tran

    command_exists lsblk || return 1

    while IFS= read -r line; do
        # MOUNTPOINT se captura como el resto de la linea para soportar espacios.
        read -r device removable type mountpoint <<< "$line"
        [[ -z "$device" || -z "$mountpoint" ]] && continue
        [[ "$type" != "part" && "$type" != "disk" ]] && continue

        parent_tran=$(lsblk -s -nr -o TRAN "$device" 2>/dev/null | grep -m1 -v '^$' || true)
        if [[ "$parent_tran" == "usb" || "$removable" == "1" ]]; then
            printf '%s\t%s\n' "$device" "$mountpoint"
        fi
    done < <(lsblk -nrpo NAME,RM,TYPE,MOUNTPOINT 2>/dev/null)
}

run_backup() {
    local source_dir usb_list selection usb_mount usb_device
    local source_name timestamp backup_root files_dir catalog
    local source_bytes available_bytes copied_count
    local relative_path base_name modified size file catalog_count=0

    if ! command_exists lsblk || ! command_exists df || ! command_exists du || ! command_exists cp || ! command_exists find; then
        print_error "Faltan comandos requeridos: lsblk, df, du, cp o find."
        log_msg ERROR "Dependencias ausentes para backup"
        return 1
    fi

    print_title "COPIA DE SEGURIDAD A USB"
    read -r -p "Directorio que desea respaldar: " source_dir
    source_dir=${source_dir%/}
    [[ -z "$source_dir" ]] && source_dir="/"

    if [[ ! -d "$source_dir" || ! -r "$source_dir" ]]; then
        print_error "El directorio no existe o no tiene permisos de lectura: $source_dir"
        log_msg WARN "Backup cancelado: directorio origen invalido '$source_dir'"
        return 1
    fi

    usb_list=$(get_mounted_usb_devices) || {
        print_error "No fue posible consultar los dispositivos con lsblk."
        log_msg ERROR "Fallo la deteccion de unidades USB"
        return 1
    }

    if [[ -z "$usb_list" ]]; then
        print_warning "No se encontraron unidades USB montadas. Conecte y monte una memoria USB e intente nuevamente."
        log_msg WARN "Backup cancelado: no hay unidades USB montadas"
        return 1
    fi

    print_title "UNIDADES USB DISPONIBLES"
    local -a usb_devices=() usb_mounts=()
    local index=0
    while IFS=$'\t' read -r usb_device usb_mount; do
        [[ -z "$usb_device" || -z "$usb_mount" ]] && continue
        index=$((index + 1))
        usb_devices+=("$usb_device")
        usb_mounts+=("$usb_mount")
        printf "%d. %s (%s)\n" "$index" "$usb_mount" "$usb_device"
    done <<< "$usb_list"

    read -r -p "Seleccione la USB de destino (0 para cancelar): " selection
    if [[ "$selection" == "0" ]]; then
        print_warning "Operacion cancelada por el usuario."
        log_msg INFO "Backup cancelado por el usuario"
        return 0
    fi

    if [[ ! "$selection" =~ ^[0-9]+$ ]] || (( selection < 1 || selection > ${#usb_mounts[@]} )); then
        print_error "Seleccion no valida."
        log_msg WARN "Seleccion de USB invalida: '$selection'"
        return 1
    fi

    usb_device=${usb_devices[$((selection - 1))]}
    usb_mount=${usb_mounts[$((selection - 1))]}

    if [[ ! -d "$usb_mount" || ! -w "$usb_mount" ]]; then
        print_error "La unidad seleccionada no esta disponible o no tiene permisos de escritura: $usb_mount"
        log_msg ERROR "USB no disponible para escritura: '$usb_mount' ($usb_device)"
        return 1
    fi

    source_bytes=$(du -sb -- "$source_dir" 2>/dev/null | awk '{print $1}')
    available_bytes=$(df -B1 --output=avail -- "$usb_mount" 2>/dev/null | tail -n 1 | tr -d ' ')
    if [[ ! "$source_bytes" =~ ^[0-9]+$ || ! "$available_bytes" =~ ^[0-9]+$ ]]; then
        print_error "No fue posible calcular el espacio requerido o disponible."
        log_msg ERROR "Fallo al calcular espacio para backup desde '$source_dir' hacia '$usb_mount'"
        return 1
    fi

    if (( available_bytes < source_bytes )); then
        print_error "Espacio insuficiente. Requerido: ${source_bytes} bytes; disponible: ${available_bytes} bytes."
        log_msg ERROR "Espacio insuficiente en '$usb_mount': requerido=${source_bytes}B disponible=${available_bytes}B"
        return 1
    fi

    source_name=$(basename "$source_dir")
    [[ -z "$source_name" || "$source_name" == "/" ]] && source_name="root"
    timestamp=$(date '+%Y%m%d_%H%M%S')
    backup_root="$usb_mount/Backups/${source_name}_${timestamp}"
    files_dir="$backup_root/archivos"
    catalog="$backup_root/catalogo.csv"

    if ! mkdir -p -- "$files_dir"; then
        print_error "No fue posible crear el directorio de backup en la USB."
        log_msg ERROR "No se pudo crear destino de backup '$files_dir'"
        return 1
    fi

    # Copia el contenido, incluidos archivos ocultos, preservando atributos.
    if ! cp -a -- "$source_dir"/. "$files_dir"/; then
        print_error "La copia fallo o quedo incompleta. Se conserva el directorio para diagnostico: $backup_root"
        log_msg ERROR "Copia incompleta desde '$source_dir' hacia '$files_dir'"
        return 1
    fi

    printf 'Nombre;Ultima modificacion;Tamano (bytes);Ruta en el backup\n' > "$catalog" || {
        print_error "No fue posible crear el catalogo CSV."
        log_msg ERROR "No se pudo crear catalogo '$catalog'"
        return 1
    }

    # Se recorre el origen para conservar nombre, fecha y ruta relativa originales.
    local source_prefix="$source_dir"
    [[ "$source_dir" == "/" ]] && source_prefix=""
    while IFS= read -r -d '' file; do
        relative_path=${file#"$source_prefix"/}
        base_name=$(basename -- "$file")
        modified=$(date -r "$file" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || printf 'Desconocida')
        size=$(stat -c '%s' -- "$file" 2>/dev/null || printf '0')
        {
            csv_escape "$base_name"; printf ';'
            csv_escape "$modified"; printf ';'
            printf '%s;' "$size"
            csv_escape "$relative_path"; printf '\n'
        } >> "$catalog"
        catalog_count=$((catalog_count + 1))
    done < <(find "$source_dir" -type f -print0 2>/dev/null)

    copied_count=$(find "$files_dir" -type f -printf '.' 2>/dev/null | wc -c | tr -d ' ')

    print_success "Backup completado."
    printf "Dispositivo: %s\n" "$usb_device"
    printf "Destino: %s\n" "$backup_root"
    printf "Archivos copiados: %s\n" "$copied_count"
    printf "Registros en catalogo: %s\n" "$catalog_count"
    printf "Catalogo: %s\n" "$catalog"

    if [[ "$copied_count" != "$catalog_count" ]]; then
        print_warning "La cantidad de archivos copiados y catalogados no coincide. Revise permisos y errores de lectura."
        log_msg WARN "Backup con discrepancia: copiados=$copied_count catalogados=$catalog_count en '$backup_root'"
    else
        log_msg INFO "Backup completado desde '$source_dir' hacia '$backup_root'; archivos=$copied_count"
    fi
}
