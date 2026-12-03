#!/usr/bin/env bash
# Opcion 3: muestra los diez archivos mas grandes del filesystem de la ruta indicada,
# con su tamano en bytes y su ruta completa. Las carpetas sin permiso de lectura se
# omiten y se informa cuantas fueron, en lugar de cancelar la busqueda.

get_largest_files() {
    local path="$1"
    local err_file record size file skipped count
    local -a records=()

    if [[ -z "$path" ]]; then
        print_error "Debe especificar la ruta del filesystem o directorio."
        log_msg WARN "Busqueda de archivos grandes cancelada: ruta vacia"
        return 1
    fi

    if [[ ! -d "$path" ]]; then
        print_error "La ruta no existe o no es un directorio: $path"
        log_msg WARN "Ruta invalida para busqueda de archivos grandes: '$path'"
        return 1
    fi

    # Ruta absoluta para que cada resultado muestre la trayectoria completa.
    path=$(cd -- "$path" && pwd -P) || {
        print_error "No fue posible acceder a la ruta: $path"
        log_msg ERROR "No se pudo resolver la ruta '$path'"
        return 1
    }

    err_file=$(mktemp) || {
        print_error "No fue posible crear un archivo temporal."
        log_msg ERROR "No se pudo crear archivo temporal en busqueda de archivos grandes"
        return 1
    }

    echo -e "\n${YELLOW}Buscando archivos en '$path'...${RESET}"

    # -xdev: no sale del filesystem indicado. Registros separados por NUL para
    # soportar nombres con espacios o saltos de linea. Los errores van a err_file.
    # Se lee con while/read en lugar de "mapfile -d", que solo existe desde Bash 4.4.
    while IFS= read -r -d '' record; do
        records+=("$record")
    done < <(
        find "$path" -xdev -type f -printf '%s\t%p\0' 2>"$err_file" |
            sort -z -t $'\t' -k1,1nr |
            head -z -n 10
    )
    skipped=$(grep -c . "$err_file")
    rm -f -- "$err_file"
    count=${#records[@]}

    if (( count == 0 )); then
        print_warning "No se encontraron archivos accesibles en: $path"
        log_msg INFO "Busqueda de archivos grandes en '$path': sin resultados; rutas omitidas=$skipped"
        return 0
    fi

    print_title "DIEZ ARCHIVOS MAS GRANDES"
    printf "%-4s %20s  %s\n" "#" "Tamano (bytes)" "Archivo (ruta completa)"
    printf "%-4s %20s  %s\n" "-" "--------------" "-----------------------"

    local i=0
    for record in "${records[@]}"; do
        size=${record%%$'\t'*}
        file=${record#*$'\t'}
        i=$((i + 1))
        printf "%-4d %20s  %s\n" "$i" "$size" "$file"
    done

    printf "\nArchivos mostrados: %d\n" "$count"
    if (( skipped > 0 )); then
        print_warning "Se omitieron $skipped rutas sin permiso de lectura; el resultado considera solo lo accesible."
    fi

    log_msg INFO "Busqueda de archivos grandes en '$path': mostrados=$count; rutas omitidas=$skipped"
    return 0
}
