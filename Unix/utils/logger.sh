#!/usr/bin/env bash
# Define log_msg, usada por main y los modulos para agregar eventos al archivo de registro.
# Crea Unix/logs/datacenter.log (o SCRIPT_DIR/logs/datacenter.log en pruebas); no muestra el contenido.
# mkdir, printf, date y redirecciones se usan para crear la carpeta y anexar una linea por evento.

# Archivo de log: Unix/logs/datacenter.log
LOG_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/logs"
LOG_FILE="$LOG_DIR/datacenter.log"

# Uso: log_msg NIVEL "mensaje"   (NIVEL: INFO, WARN o ERROR)
log_msg() {
    # El mensaje puede tener varias palabras; shift conserva todos sus argumentos como un solo texto.
    local level="$1"
    shift

    mkdir -p "$LOG_DIR" 2>/dev/null &&
        printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$*" >> "$LOG_FILE" 2>/dev/null

    # Si el log falla no se interrumpe la ejecucion del programa
    return 0
}
