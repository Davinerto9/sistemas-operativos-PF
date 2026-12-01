#!/usr/bin/env bash
# Busca los diez archivos mas grandes dentro del filesystem indicado.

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

    # Detecta errores de find (por ejemplo, permisos insuficientes) sin ocultarlos
    # detras del codigo de salida exitoso de sort.
    [[ -o pipefail ]] && had_pipefail=1
    set -o pipefail
    if find "$path" -xdev -type f -printf '%s\t%p\0' 2>/dev/null |
        sort -z -t $'\t' -k1,1nr > "$tmp_file"; then
        pipeline_status=0
    else
        pipeline_status=$?
    fi
    (( had_pipefail == 1 )) || set +o pipefail

    if (( pipeline_status != 0 )); then
        print_warning "La busqueda termino con errores de lectura; se muestran los resultados accesibles."
        log_msg WARN "La busqueda de archivos grandes encontro errores de lectura en '$path'"
    fi

    if [[ ! -s "$tmp_file" ]]; then
        rm -f "$tmp_file"
        if (( pipeline_status != 0 )); then
            print_error "No fue posible completar la busqueda por errores de acceso o lectura."
            log_msg ERROR "Busqueda de archivos grandes fallida en '$path'"
            return 1
        fi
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
