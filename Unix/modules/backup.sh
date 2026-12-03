#!/usr/bin/env bash
# Opcion 5: copia un directorio a una memoria USB montada y genera catalogo.csv con el nombre,
# la fecha de ultima modificacion, el tamano y la ruta de cada archivo respaldado.
# Estructura en la USB: Backups/<directorio>_<aaaammdd_hhmmss>/{archivos/, catalogo.csv}

# Escapa un campo para CSV delimitado por punto y coma.
csv_escape() {
    local value="$1"
    value=${value//\"/\"\"}
    printf '"%s"' "$value"
}

# Devuelve dispositivos montados que parecen corresponder a unidades USB.
# Se acepta TRAN=usb o RM=1 para cubrir dispositivos que no exponen TRAN en la particion.
get_mounted_usb_devices() {
    local device removable type mountpoint parent_tran device_list line

    # Modo lista (-l) y no raw (-r): en raw lsblk escapa los espacios como \x20 y el
    # punto de montaje dejaria de coincidir con la ruta real.
    device_list=$(lsblk -nlpo NAME,RM,TYPE,MOUNTPOINT 2>/dev/null) || return 1
    while IFS= read -r line; do
        # MOUNTPOINT es la ultima columna: read la recibe completa, con sus espacios.
        read -r device removable type mountpoint <<< "$line"
        [[ -z "$device" || -z "$mountpoint" ]] && continue
        [[ "$type" != "part" && "$type" != "disk" ]] && continue

        parent_tran=$(lsblk -s -nr -o TRAN "$device" 2>/dev/null | grep -m1 -v '^$' || true)
        if [[ "$parent_tran" == "usb" || "$removable" == "1" ]]; then
            printf '%s\t%s\n' "$device" "$mountpoint"
        fi
    done <<< "$device_list"
}

run_backup() {
    local source_dir usb_list selection usb_mount usb_device
    local source_name timestamp backup_root backup_base files_dir catalog suffix=1
    local source_bytes available_bytes copied_count source_usage available_output
    local relative_path base_name modified size file catalog_count=0
    local source_real mount_real file_list catalog_tmp destination_list
    local -a copied_files=()

    # Comprueba dependencias antes de pedir datos o crear archivos en la unidad externa.
    if ! command_exists lsblk || ! command_exists df || ! command_exists du || ! command_exists cp || ! command_exists find || ! command_exists realpath; then
        print_error "Faltan comandos requeridos: lsblk, df, du, cp, find o realpath."
        log_msg ERROR "Dependencias ausentes para backup"
        return 1
    fi

    # Se valida primero el origen para no continuar con una ruta vacia o ilegible.
    print_title "COPIA DE SEGURIDAD A USB"
    read -r -p "Directorio que desea respaldar: " source_dir
    if [[ -z "$source_dir" ]]; then
        print_error "Debe especificar un directorio origen."
        log_msg WARN "Backup cancelado: directorio origen vacio"
        return 1
    fi
    source_dir=${source_dir%/}
    [[ -z "$source_dir" ]] && source_dir="/"

    if [[ ! -d "$source_dir" || ! -r "$source_dir" ]]; then
        print_error "El directorio no existe o no tiene permisos de lectura: $source_dir"
        log_msg WARN "Backup cancelado: directorio origen invalido '$source_dir'"
        return 1
    fi

    # Solo se ofrecen particiones/discos montados que lsblk identifica como USB o extraibles.
    usb_list=$(get_mounted_usb_devices) || {
        print_error "No fue posible consultar los dispositivos con lsblk."
        log_msg ERROR "Fallo la deteccion de unidades USB"
        return 1
    }

    if [[ -z "$usb_list" ]]; then
        print_warning "No se encontraron unidades USB. Conecte y monte una memoria USB e intente nuevamente."
        log_msg WARN "Backup cancelado: no hay unidades USB montadas"
        return 1
    fi

    print_title "UNIDADES USB DETECTADAS"
    local -a usb_devices=() usb_mounts=()
    local index=0 usb_free
    while IFS=$'\t' read -r usb_device usb_mount; do
        [[ -z "$usb_device" || -z "$usb_mount" ]] && continue
        index=$((index + 1))
        usb_devices+=("$usb_device")
        usb_mounts+=("$usb_mount")
        usb_free=$(df -B1 --output=avail -- "$usb_mount" 2>/dev/null | tail -n 1 | tr -d ' ')
        printf "%d. %s (%s)  Libre: %s bytes\n" "$index" "$usb_mount" "$usb_device" "${usb_free:-?}"
    done <<< "$usb_list"

    # El numero elegido indexa en paralelo las listas de dispositivos y puntos de montaje.
    read -r -p $'\nSeleccione la unidad USB de destino (0 para cancelar): ' selection
    if [[ "$selection" == "0" ]]; then
        print_warning "Backup cancelado por el usuario."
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

    source_real=$(realpath -e -- "$source_dir" 2>/dev/null) || {
        print_error "No fue posible resolver la ruta real del directorio origen."
        log_msg ERROR "No se pudo resolver el origen '$source_dir'"
        return 1
    }
    mount_real=$(realpath -e -- "$usb_mount" 2>/dev/null) || {
        print_error "No fue posible resolver el punto de montaje de la USB."
        log_msg ERROR "No se pudo resolver el montaje '$usb_mount'"
        return 1
    }

    # Evita copiar un directorio dentro de si mismo o hacia un destino contenido en el origen.
    if [[ "$source_real" == "$mount_real" || "$source_real" == "$mount_real/"* || "$mount_real" == "$source_real/"* ]]; then
        print_error "El origen y la USB se solapan. Seleccione un origen y destino independientes."
        log_msg ERROR "Backup rechazado por solapamiento: origen='$source_real', USB='$mount_real'"
        return 1
    fi

    # Trabaja con rutas canonicas para que los enlaces simbolicos a directorios
    # no produzcan diferencias entre cp, find y el catalogo.
    source_dir="$source_real"
    usb_mount="$mount_real"

    # El espacio se calcula en bytes antes de crear el destino; la comprobacion puede quedar obsoleta
    # si otros procesos escriben en la USB durante la copia. Se comprueba el estado de cada consulta.
    source_usage=$(du -sb -- "$source_dir" 2>/dev/null) || {
        print_error "No fue posible calcular el espacio requerido por el directorio origen."
        log_msg ERROR "Fallo du al calcular espacio de '$source_dir'"
        return 1
    }
    source_bytes=${source_usage%%$'\t'*}
    available_output=$(df -B1 --output=avail -- "$usb_mount" 2>/dev/null) || {
        print_error "No fue posible consultar el espacio libre de la USB."
        log_msg ERROR "Fallo df al consultar espacio de '$usb_mount'"
        return 1
    }
    available_bytes=$(printf '%s\n' "$available_output" | tail -n 1 | tr -d ' ')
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
    [[ -z "$source_name" || "$source_name" == "/" ]] && source_name="raiz"
    timestamp=$(date '+%Y%m%d_%H%M%S')
    backup_base="$usb_mount/Backups/${source_name}_${timestamp}"
    backup_root="$backup_base"

    # mkdir exclusivo reserva un destino sin sobrescribir; si ya existe el nombre por segundo,
    # se agrega un sufijo para permitir backups consecutivos y conservar los anteriores.
    if ! mkdir -p -- "$usb_mount/Backups"; then
        print_error "No fue posible crear la carpeta Backups en la USB."
        log_msg ERROR "No se pudo crear '$usb_mount/Backups'"
        return 1
    fi
    while ! mkdir -- "$backup_root" 2>/dev/null; do
        if [[ ! -e "$backup_root" ]]; then
            print_error "No fue posible crear un directorio de destino en la USB."
            log_msg ERROR "No se pudo reservar destino de backup '$backup_root'"
            return 1
        fi
        backup_root="${backup_base}_${suffix}"
        suffix=$((suffix + 1))
    done

    files_dir="$backup_root/archivos"
    catalog="$backup_root/catalogo.csv"

    if ! mkdir -- "$files_dir"; then
        print_error "No fue posible crear el directorio de backup en la USB."
        log_msg ERROR "No se pudo crear destino de backup '$files_dir'"
        return 1
    fi

    # Copia el contenido, incluidos archivos ocultos, conservando la fecha de modificacion.
    # No se usa cp -a: intenta preservar dueno y permisos, que FAT32/exFAT (formato habitual
    # de las memorias USB) no soportan, y cp terminaria con error aunque los datos se copien.
    if ! cp -r --preserve=timestamps -- "$source_dir"/. "$files_dir"/; then
        print_error "La copia fallo o quedo incompleta. Se conserva el directorio para diagnostico: $backup_root"
        log_msg ERROR "Copia incompleta desde '$source_dir' hacia '$files_dir'"
        return 1
    fi

    # Materializa primero la lista para detectar errores de find y poder
    # construir el catalogo de forma atomica.
    file_list=$(mktemp) || {
        print_error "No fue posible crear un archivo temporal para el catalogo."
        log_msg ERROR "No se pudo crear lista temporal del backup '$backup_root'"
        return 1
    }
    if ! find "$source_dir" -type f -print0 > "$file_list" 2>/dev/null; then
        rm -f -- "$file_list"
        print_error "No fue posible recorrer completamente el directorio origen."
        log_msg ERROR "Fallo al enumerar archivos de '$source_dir' para el catalogo"
        return 1
    fi

    catalog_tmp="$catalog.tmp"
    if ! printf 'Nombre;Ultima modificacion;Tamano (bytes);Ruta en el backup\n' > "$catalog_tmp"; then
        rm -f -- "$file_list"
        print_error "No fue posible crear el catalogo CSV."
        log_msg ERROR "No se pudo crear catalogo temporal '$catalog_tmp'"
        return 1
    fi

    # Se conserva nombre, fecha y ruta relativa originales; los campos de texto
    # se escapan conforme a CSV delimitado por punto y coma.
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
        } >> "$catalog_tmp" || {
            rm -f -- "$file_list" "$catalog_tmp"
            print_error "No fue posible completar el catalogo CSV."
            log_msg ERROR "Error escribiendo catalogo '$catalog_tmp'"
            return 1
        }
        catalog_count=$((catalog_count + 1))
    done < "$file_list"
    rm -f -- "$file_list"

    if ! mv -- "$catalog_tmp" "$catalog"; then
        rm -f -- "$catalog_tmp"
        print_error "No fue posible finalizar el catalogo CSV."
        log_msg ERROR "No se pudo publicar catalogo '$catalog'"
        return 1
    fi

    destination_list=$(mktemp) || {
        print_error "No fue posible crear un archivo temporal para validar la copia."
        log_msg ERROR "No se pudo crear lista temporal de destino '$files_dir'"
        return 1
    }
    if ! find "$files_dir" -type f -print0 > "$destination_list" 2>/dev/null; then
        rm -f -- "$destination_list"
        print_error "No fue posible verificar los archivos copiados."
        log_msg ERROR "Fallo al enumerar archivos copiados en '$files_dir'"
        return 1
    fi
    mapfile -d '' -t copied_files < "$destination_list"
    rm -f -- "$destination_list"
    copied_count=${#copied_files[@]}

    if [[ "$copied_count" != "$catalog_count" ]]; then
        print_error "El backup no supera la validacion: copiados=$copied_count, catalogados=$catalog_count. Revise el destino."
        log_msg ERROR "Backup no validado: copiados=$copied_count catalogados=$catalog_count en '$backup_root'"
        return 1
    fi

    print_title "RESULTADO DEL BACKUP"
    printf "Origen:            %s\n" "$source_dir"
    printf "Destino:           %s (%s)\n" "$backup_root" "$usb_device"
    printf "Archivos copiados: %s de %s\n" "$copied_count" "$catalog_count"
    printf "Catalogo:          %s\n" "$catalog"
    print_success "Backup realizado correctamente."

    log_msg INFO "Backup completado y validado desde '$source_dir' hacia '$backup_root'; archivos=$copied_count"
}
