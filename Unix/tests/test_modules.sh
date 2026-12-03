#!/usr/bin/env bash
# Pruebas de regresion para largefiles.sh, memory.sh y backup.sh.
# No requiere una USB fisica: find, free, lsblk, df y cp se simulan en un PATH temporal
# cuando la prueba lo necesita.

set -u

UNIX_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d)" || exit 1
export SCRIPT_DIR="$TEST_DIR"
# El nombre con espacio cubre el caso de una USB cuya etiqueta tiene espacios.
export USB_MOUNT="$TEST_DIR/mi usb"
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/source/sub dir" "$USB_MOUNT"
trap 'rm -rf "$TEST_DIR"' EXIT

source "$UNIX_ROOT/utils/helpers.sh"
source "$UNIX_ROOT/utils/logger.sh"
source "$UNIX_ROOT/modules/largefiles.sh"
source "$UNIX_ROOT/modules/memory.sh"
source "$UNIX_ROOT/modules/backup.sh"

pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# Archivos con nombres que suelen romper procesamiento por espacios o separadores.
printf '1' > "$TEST_DIR/source/a space.txt"
touch -d '2025-01-15 10:30:00' "$TEST_DIR/source/a space.txt"
printf '12345678901234567890' > "$TEST_DIR/source/sub dir/large;semi.txt"
printf '12345' > "$TEST_DIR/source/quote\"name.txt"
printf '1234567' > "$TEST_DIR/source/line\nname.txt"

get_largest_files "$TEST_DIR/source" > "$TEST_DIR/largefiles.out" || fail 'busqueda normal de archivos grandes'
grep -q 'large;semi.txt' "$TEST_DIR/largefiles.out" || fail 'nombre especial en busqueda'
pass 'busqueda de archivos grandes con nombres especiales'

if get_largest_files "$TEST_DIR/missing" >/dev/null 2>&1; then
    fail 'acepto una ruta inexistente'
fi
pass 'rechazo de ruta inexistente'

# Carpetas sin permiso: find informa errores pero los archivos accesibles se muestran igual.
cat > "$TEST_DIR/bin/find" <<'MOCK'
#!/usr/bin/env bash
printf '42\t/datos/accesible.bin\0'
echo "find: '/datos/privado': Permission denied" >&2
exit 1
MOCK
chmod +x "$TEST_DIR/bin/find"
PATH="$TEST_DIR/bin:$PATH"
get_largest_files "$TEST_DIR/source" > "$TEST_DIR/partial.out" 2>&1 || fail 'busqueda con carpetas sin permiso'
grep -q '/datos/accesible.bin' "$TEST_DIR/partial.out" || fail 'no mostro los archivos accesibles'
grep -q 'Se omitieron 1 rutas' "$TEST_DIR/partial.out" || fail 'no aviso las rutas omitidas'
rm -f "$TEST_DIR/bin/find"
pass 'resultados parciales con aviso de carpetas sin permiso'

# Simula una maquina sin SWAP.
cat > "$TEST_DIR/bin/free" <<'MOCK'
#!/usr/bin/env bash
cat <<'OUT'
               total        used        free      shared  buff/cache   available
Mem:            1000         400         600           0           0         600
Swap:              0           0           0
OUT
MOCK
chmod +x "$TEST_DIR/bin/free"
get_system_memory > "$TEST_DIR/memory.out" || fail 'consulta de memoria sin SWAP'
grep -q '600' "$TEST_DIR/memory.out" || fail 'valor de RAM libre'
grep -q 'no tiene espacio SWAP' "$TEST_DIR/memory.out" || fail 'aviso de ausencia de SWAP'
pass 'RAM libre y ausencia de SWAP'

# lsblk simulado: presenta una particion USB montada.
cat > "$TEST_DIR/bin/lsblk" <<'MOCK'
#!/usr/bin/env bash
if [[ "${MOCK_NO_USB:-0}" == "1" ]]; then exit 0; fi
if [[ "$*" == *"-o TRAN"* ]]; then
    echo usb
    exit 0
fi
if [[ "$*" == *"NAME,RM,TYPE,MOUNTPOINT"* ]]; then
    printf '/dev/mock1 1 part %s\n' "$USB_MOUNT"
    exit 0
fi
exit 0
MOCK
chmod +x "$TEST_DIR/bin/lsblk"

# Backup exitoso y catalogo con campos escapados.
printf '%s\n1\n' "$TEST_DIR/source" | run_backup > "$TEST_DIR/backup.out" || fail 'backup exitoso'
CATALOG="$(find "$USB_MOUNT" -name catalogo.csv -print -quit)"
[[ -s "$CATALOG" ]] || fail 'catalogo CSV no creado'
grep -q 'large;semi.txt' "$CATALOG" || fail 'catalogo no contiene nombre con separador'
grep -q 'quote""name.txt' "$CATALOG" || fail 'catalogo no escapa comillas'
pass 'backup y catalogo CSV en USB con espacio en el nombre'

# La copia debe conservar la fecha de ultima modificacion del original.
COPIED="$(dirname "$CATALOG")/archivos/a space.txt"
[[ "$(stat -c %Y "$COPIED")" == "$(stat -c %Y "$TEST_DIR/source/a space.txt")" ]] ||
    fail 'la copia no conserva la fecha de modificacion'
pass 'fecha de modificacion conservada en la copia'

# Un origen que sea un enlace simbolico a un directorio debe catalogarse igual.
ln -s "$TEST_DIR/source" "$TEST_DIR/source-link"
printf '%s\n1\n' "$TEST_DIR/source-link" | run_backup > "$TEST_DIR/backup-symlink.out" || fail 'backup desde enlace simbolico'
SYMLINK_CATALOG="$(find "$USB_MOUNT" -name catalogo.csv -print | tail -n 1)"
[[ -s "$SYMLINK_CATALOG" ]] || fail 'catalogo desde enlace simbolico'
grep -q 'large;semi.txt' "$SYMLINK_CATALOG" || fail 'archivos desde enlace simbolico'
pass 'backup desde enlace simbolico a directorio'

# No debe interpretar ENTER como una solicitud de respaldar /.
if printf '\n' | run_backup >/dev/null 2>&1; then
    fail 'acepto origen vacio'
fi
pass 'rechazo de origen vacio'

# Sin dispositivos USB montados, la operacion debe detenerse antes de copiar.
export MOCK_NO_USB=1
if printf '%s\n' "$TEST_DIR/source" | run_backup >/dev/null 2>&1; then
    fail 'continuo sin una USB montada'
fi
unset MOCK_NO_USB
pass 'deteccion de ausencia de USB'

# No debe copiar un directorio hacia un destino que esta dentro de el.
mkdir -p "$TEST_DIR/overlap/usb"
export USB_MOUNT="$TEST_DIR/overlap/usb"
if printf '%s\n1\n' "$TEST_DIR/overlap" | run_backup >/dev/null 2>&1; then
    fail 'acepto origen y destino solapados'
fi
pass 'rechazo de origen y destino solapados'

# Espacio insuficiente simulado.
export USB_MOUNT="$TEST_DIR/mi usb"
cat > "$TEST_DIR/bin/df" <<'MOCK'
#!/usr/bin/env bash
printf 'Avail\n1\n'
MOCK
chmod +x "$TEST_DIR/bin/df"
if printf '%s\n1\n' "$TEST_DIR/source" | run_backup >/dev/null 2>&1; then
    fail 'acepto espacio insuficiente'
fi
rm -f "$TEST_DIR/bin/df"
pass 'rechazo de espacio insuficiente'

# Rutas sin permiso de lectura: se copian las demas y el backup termina con advertencia.
cat > "$TEST_DIR/bin/cp" <<'MOCK'
#!/usr/bin/env bash
PATH=/usr/bin:/bin cp "$@"
echo "cp: cannot open '/origen/privado.txt' for reading: Permission denied" >&2
exit 1
MOCK
chmod +x "$TEST_DIR/bin/cp"
printf '%s\n1\n' "$TEST_DIR/source" | run_backup > "$TEST_DIR/denied.out" 2>&1 || fail 'cancelo el backup por rutas sin permiso'
grep -q 'se omitieron 1 rutas' "$TEST_DIR/denied.out" || fail 'no aviso las rutas omitidas en el backup'
rm -f "$TEST_DIR/bin/cp"
pass 'backup con rutas sin permiso termina con advertencia'

# cp falla por otro motivo: la funcion no debe declarar el backup como exitoso.
cat > "$TEST_DIR/bin/cp" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
chmod +x "$TEST_DIR/bin/cp"
if printf '%s\n1\n' "$TEST_DIR/source" | run_backup > "$TEST_DIR/copy-error.out" 2>&1; then
    fail 'acepto una copia fallida'
fi
rm -f "$TEST_DIR/bin/cp"
pass 'deteccion de fallo durante la copia'

printf '\nTodas las pruebas de modulos finalizaron correctamente.\n'
