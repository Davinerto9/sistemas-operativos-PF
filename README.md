# Data Center Manager

Herramientas de administración de sistemas diseñadas para facilitar las labores de supervisión y mantenimiento de un Data Center mediante scripts de **PowerShell** y **Bash**.

## **Integrantes:**

* Alejandro Vargas Sánchez - A00404840
* Catalina Bernal - A00399113
* David Chicué Romero - A00405613

## Descripción del proyecto

Data Center Manager es un proyecto desarrollado para la asignatura de Sistemas Operacionales de la Universidad Icesi. Su objetivo es proporcionar un conjunto de herramientas que permitan a los administradores de un Data Center consultar información del sistema operativo, supervisar los recursos disponibles y realizar copias de seguridad.

El proyecto contempla dos implementaciones independientes con el mismo menú y el mismo comportamiento:

* **PowerShell:** herramienta para sistemas Windows.
* **Bash:** herramienta para sistemas Linux.

Ambas aplicaciones disponen de un menú interactivo desde el cual el administrador puede acceder a las diferentes funcionalidades. Cada operación queda registrada en un archivo de log (`Powershell/logs/datacenter.log` o `Unix/logs/datacenter.log`).

## Funcionalidades

### 1. Usuarios del sistema

Muestra los usuarios creados en el sistema y la fecha y hora de su último inicio de sesión (*login*).

* **Bash:** `root` y las cuentas con UID mayor o igual a `UID_MIN` (de `/etc/login.defs`, normalmente 1000), excepto `nobody`. El último login se obtiene con `lastlog`, `lastlog2` o `last`.
* **PowerShell:** la cuenta Administrador (RID 500) y las cuentas creadas (RID mayor o igual a 1000). Se omiten las cuentas integradas de servicio como Invitado, DefaultAccount y WDAGUtilityAccount.

### 2. Discos y filesystems

Muestra los discos o filesystems conectados al equipo, con:

* Identificador del disco o unidad.
* Sistema de archivos.
* Tamaño total en bytes.
* Espacio libre en bytes.

En Bash se omiten los filesystems virtuales en memoria (`tmpfs`, `devtmpfs`, `squashfs`, `efivarfs`).

### 3. Diez archivos más grandes

El usuario especifica un disco o filesystem (por ejemplo `/home` o `C:\`) y se muestran los diez archivos de mayor tamaño, con su tamaño en bytes y su ruta completa.

Si hay carpetas que el usuario actual no puede leer, se omiten y se indica cuántas fueron; el resultado corresponde a los archivos accesibles. Para recorrer todo el disco conviene ejecutar la herramienta como administrador (`sudo` en Linux).

### 4. Memoria

Muestra:

* Memoria RAM libre en bytes y porcentaje.
* Espacio de swap en uso en bytes y porcentaje (en Windows, el archivo de paginación).

### 5. Copia de seguridad (backup)

Copia un directorio especificado a una memoria USB. El usuario indica primero el directorio que desea respaldar y luego escoge la memoria USB de destino entre las que estén conectadas. Antes de copiar se verifica que la USB tenga espacio suficiente y que el origen y el destino no estén contenidos uno dentro del otro. Se puede respaldar un disco completo (por ejemplo `D:` o `D:\`). Las carpetas o archivos sin permiso de lectura (como `System Volume Information` en la raíz de un disco de Windows) se omiten y se informa cuántos fueron; el catálogo incluye solo los archivos copiados.

Además de copiar los archivos, se genera un catálogo (`catalogo.csv`, separado por `;`) que contiene:

* Nombre del archivo.
* Fecha de última modificación (`aaaa-mm-dd hh:mm:ss`).
* Tamaño en bytes.
* Ruta del archivo dentro del backup.

Cada backup queda en la USB con la siguiente estructura:

```text
<USB>/Backups/<Directorio>_<aaaammdd_hhmmss>/
├── archivos/       # Copia del directorio respaldado
└── catalogo.csv    # Catálogo de archivos
```

La copia conserva la fecha de modificación de cada archivo. En Bash no se intenta conservar dueño ni permisos, porque las memorias USB suelen usar FAT32 o exFAT, que no los admiten.

## Arquitectura del proyecto

El proyecto utiliza una arquitectura modular, separando las funcionalidades en archivos independientes para facilitar su desarrollo, mantenimiento y pruebas.

### PowerShell

```text
Powershell/
├── main.ps1
├── modules/
│   ├── Users.ps1
│   ├── Disks.ps1
│   ├── LargeFiles.ps1
│   ├── Memory.ps1
│   └── Backup.ps1
└── utils/
    ├── Menu.ps1
    ├── Logger.ps1
    └── Helpers.ps1
```

| Archivo          | Descripción                                                                         |
| ---------------- | ----------------------------------------------------------------------------------- |
| `main.ps1`       | Punto de entrada de la aplicación. Carga los módulos y ejecuta el menú principal.   |
| `Users.ps1`      | Opción 1: usuarios del sistema y su último inicio de sesión (`Get-LocalUser`).      |
| `Disks.ps1`      | Opción 2: volúmenes, tamaño y espacio libre en bytes (`Get-Volume`).                |
| `LargeFiles.ps1` | Opción 3: los diez archivos más grandes de una ruta especificada.                   |
| `Memory.ps1`     | Opción 4: RAM libre y uso del archivo de paginación (`Get-CimInstance`).            |
| `Backup.ps1`     | Opción 5: copia de seguridad a USB y generación del catálogo.                       |
| `Menu.ps1`       | Muestra el menú principal.                                                          |
| `Logger.ps1`     | Registra operaciones y errores en `Powershell/logs/datacenter.log`.                 |
| `Helpers.ps1`    | Funciones auxiliares (lectura de opciones numéricas validadas).                     |

### Bash

```text
Unix/
├── main.sh
├── modules/
│   ├── users.sh
│   ├── disks.sh
│   ├── largefiles.sh
│   ├── memory.sh
│   └── backup.sh
├── utils/
│   ├── menu.sh
│   ├── logger.sh
│   └── helpers.sh
└── tests/
    └── test_modules.sh
```

| Archivo           | Descripción                                                                                     |
| ----------------- | ----------------------------------------------------------------------------------------------- |
| `main.sh`         | Punto de entrada de la aplicación. Carga los módulos y ejecuta el menú principal.               |
| `users.sh`        | Opción 1: usuarios del sistema y su último inicio de sesión (`lastlog`/`last`).                 |
| `disks.sh`        | Opción 2: filesystems montados, tamaño y espacio libre en bytes (`df -B1`).                     |
| `largefiles.sh`   | Opción 3: los diez archivos más grandes de un filesystem especificado (`find`, `sort`).         |
| `memory.sh`       | Opción 4: RAM libre y swap en uso (`free -b`).                                                  |
| `backup.sh`       | Opción 5: copia de seguridad a USB (`lsblk`, `cp`) y generación del catálogo.                   |
| `menu.sh`         | Muestra el menú principal.                                                                      |
| `logger.sh`       | Registra operaciones y errores en `Unix/logs/datacenter.log`.                                   |
| `helpers.sh`      | Funciones auxiliares (colores, títulos, pausas y detección de comandos).                        |
| `test_modules.sh` | Pruebas de regresión de las opciones 3, 4 y 5.                                                  |

## Instalación y ejecución

### PowerShell

1. Acceder al directorio del proyecto:

```powershell
cd Powershell
```

2. Si la política de ejecución de PowerShell impide ejecutar scripts, habilitarla únicamente para la sesión actual:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

3. Ejecutar la aplicación:

```powershell
.\main.ps1
```

4. Seleccionar la funcionalidad deseada desde el menú principal.

### Bash

1. Acceder al directorio del proyecto:

```bash
cd Unix
```

2. Otorgar permisos de ejecución al script principal:

```bash
chmod +x main.sh
```

3. Ejecutar la aplicación (con `sudo` si se quiere recorrer carpetas de otros usuarios en la opción 3):

```bash
./main.sh
```

4. Seleccionar la funcionalidad deseada desde el menú principal.

#### Dependencias de Bash

La implementación está orientada a GNU/Linux y utiliza herramientas habituales del sistema:

* `lsblk` (paquete `util-linux`) para detectar memorias USB montadas.
* `free` (paquete `procps` o `procps-ng`) para consultar RAM y swap.
* `find`, `sort`, `head`, `df`, `du`, `cp`, `stat`, `realpath`, `mktemp`, `awk`.

Se utilizan opciones de GNU como `find -printf`, `sort -z`, `head -z`, `df -B1` y `du -sb`; por ello, otros Unix o implementaciones BSD pueden requerir adaptaciones. La memoria USB debe estar conectada y montada antes de iniciar el backup.

#### Pruebas de regresión de Bash

Desde la raíz del repositorio, ejecutar:

```bash
bash Unix/tests/test_modules.sh
```

Las pruebas usan directorios temporales y simulan `find`, `free`, `lsblk`, `df` y `cp` cuando es necesario, por lo que no requieren una memoria USB física. Cubren nombres de archivo especiales, carpetas sin permiso de lectura, ausencia de swap, catálogo CSV, USB con espacios en el nombre, conservación de la fecha de modificación, espacio insuficiente, origen y destino solapados y fallos de copia.
