#!/usr/bin/env bash
# Busca los diez archivos regulares mayores en el filesystem de la ruta indicada y muestra nombre, bytes y ruta.
# main.sh obtiene la ruta y llama get_largest_files. No modifica archivos de usuario; usa un temporal
# para ordenar resultados, escribe salida en consola y registra el resultado.

get_largest_files() {
    local path="$1"
    local count=0 size file record pipeline_status had_pipefail=0

    if [[ -z "$path" ]]; then
        print_error "Debe especificar la ruta del filesystem o directorio."
        log_msg WARN "Busqueda de archivos grandes cancelada: ruta vacia"
        return 1
    fi

    if [[ ! -d "$path" ]]; then
        print_error "La ruta no existe o no es un directorio: $path"
        log_msg WARN "Ruta invalida para busqueda de archivos grandes: $path"
        return 1
    fi

    # find conserva una ruta relativa si se recibe una; pwd hace que cada resultado cumpla la ruta completa.
    path=$(cd -- "$path" && pwd -P) || {
        print_error "No fue posible resolver la ruta especificada: $path"
        log_msg ERROR "No se pudo resolver la ruta '$path' para buscar archivos grandes"
        return 1
    }

    if ! command_exists find || ! command_exists sort; then
        print_error "Se requieren los comandos find y sort."
        log_msg ERROR "Dependencias ausentes para busqueda de archivos grandes"
        return 1
    fi

    # -xdev evita atravesar puntos de montaje de otros filesystems.
    # Cada registro termina en NUL para soportar nombres con espacios y saltos de linea.
    local tmp_file
    tmp_file=$(mktemp) || {
        print_error "No fue posible crear un archivo temporal para ordenar resultados."
        log_msg ERROR "No se pudo crear archivo temporal en busqueda de archivos grandes"
        return 1
    }

    # pipefail permite detectar un fallo de find aunque sort termine correctamente.
    [[ -o pipefail ]] && had_pipefail=1
    set -o pipefail
    if find "$path" -xdev -type f -printf '%s\t%p\0' 2>/dev/null |
        sort -z -t $'\t' -k1,1nr > "$tmp_file"; then
        pipeline_status=0
    else
        pipeline_status=$?
    fi
    (( had_pipefail == 1 )) || set +o pipefail

    # Si find no pudo recorrer todo el filesystem, el temporal solo contiene una parte y no sirve
    # para afirmar cuales son los diez mayores; se elimina y se informa el resultado como no concluyente.
    if (( pipeline_status != 0 )); then
        rm -f "$tmp_file"
        print_error "La busqueda tuvo errores de lectura; no se puede determinar el top diez completo."
        log_msg ERROR "Busqueda incompleta por errores de lectura en '$path'"
        return 1
    fi

    if [[ ! -s "$tmp_file" ]]; then
        rm -f "$tmp_file"
        print_warning "No se encontraron archivos en el filesystem indicado."
        log_msg INFO "Busqueda sin resultados en: $path"
        return 0
    fi

    print_title "DIEZ ARCHIVOS MAS GRANDES"
    printf "%-8s %-20s %s\n" "#" "Tamano (bytes)" "Archivo"
    printf '%-8s %-20s %s\n' "-" "--------------" "-------"

    while IFS= read -r -d '' record; do
        size=${record%%$'\t'*}
        file=${record#*$'\t'}
        [[ -z "$size" || "$file" == "$record" ]] && continue
        count=$((count + 1))
        printf "%-8d %-20s %s\n" "$count" "$size" "$file"
        (( count >= 10 )) && break
    done < "$tmp_file"

    rm -f "$tmp_file"
    printf "\nArchivos encontrados: %d\n" "$count"
    log_msg INFO "Busqueda de archivos grandes completada en '$path'; resultados: $count"
    (( pipeline_status == 0 ))
}
