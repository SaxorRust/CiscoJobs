# Instalación y hallazgos de Cisco Packet Tracer 9.0.1 en Kali Linux Rolling

Notas técnicas, hallazgos del empaquetado oficial y procedimiento reproducible para instalar **Cisco Packet Tracer 9.0.1** en **Kali GNU/Linux Rolling (2026.4)** sin romper el gestor de paquetes `apt`/`dpkg`.

## 1. Contexto y problema detectado

- **Sistema operativo:** `Kali GNU/Linux Rolling` (`2026.4`, `amd64`).
- **Instalador evaluado:** `PacketTracer/CiscoPacketTracer_901_Ubuntu_64bit.deb` (`Package: PacketTracer`, `Version: 9.0.1`, `Architecture: amd64`).
- **Bloqueo al simular instalación con `apt-get install -s`:**

```text
packettracer : Depende: libfuse2 pero no es instalable
               Depende: libpcre2-dev pero no va a instalarse
```

- **Causa raíz:** En `kali-rolling` el paquete `libpcre2-dev` (`10.49-1`) sí está disponible, pero `libfuse2` (y `libfuse2t64`) ya no existen en los repositorios de Kali; el sistema únicamente incluye `libfuse3-4` / `fuse3` (`3.18.3-1`).

## 2. Hallazgos del análisis interno del `.deb`

Al inspeccionar los scripts de control y el contenido del paquete `.deb` (`dpkg-deb -e` y `dpkg-deb -c`):

1. **Envoltorio AppImage:** El `.deb` únicamente instala un binario AppImage (`./opt/pt/packettracer.AppImage`, tipo AppImageKit que requiere `libfuse.so.2` para montarse con FUSE2).
2. **Scripts `preinst` y `postinst`:** Los bloques clásicos de `debconf` (EULA en `preinst`) e iconos/variables en `/etc/profile` (`postinst`) están deshabilitados mediante `if false ; then ... fi`. En `postinst` únicamente se crea el enlace `/usr/local/bin/packettracer -> /opt/pt/packettracer.AppImage` y se ejecuta `/usr/local/bin/packettracer --pt-activate`.
3. **Soporte nativo sin FUSE2 (`AppRun`):** Al extraer el AppImage (`--appimage-extract`), el script interno `AppRun` contempla explícitamente la ejecución directa desde el árbol desempaquetado (`launch_pt "$@"`) cuando no se ejecuta encapsulado como AppImage.
4. **Resolución de bibliotecas compartidas:** Al verificar el binario principal (`opt/pt/bin/PacketTracer`) con `ldd` usando `LD_LIBRARY_PATH` apuntando a `opt/pt/bin` y `usr/lib` internos del paquete, todas las dependencias dinámicas se resuelven correctamente en Kali 2026.4 sin bibliotecas faltantes.
5. **Integración de escritorio (`pt-manage.sh`):** La activación de accesos directos `.desktop`, iconos y asociaciones MIME (`.pkt`, `.pka`, `.pkz`, `.pksz` y esquema `pttp://`) la realiza `pt-manage.sh activate` escribiendo bajo `~/.local/share/` y `~/.local/.packettracer/`, previa aceptación de la EULA mediante `tui-eula.sh`.

## 3. Procedimiento de instalación aplicado

En lugar de forzar `dpkg --force-depends` (lo que dejaría a `apt` en estado inconsistente) o mezclar paquetes `libfuse2` externos, se optó por instalar `libpcre2-dev` desde Kali y desplegar el contenido desempaquetado en `/opt/pt`:

### Paso 1: Instalar dependencia disponible

```bash
sudo apt update && sudo apt install -y libpcre2-dev
```

### Paso 2: Extraer el `.deb` y desempaquetar el AppImage en `/opt/pt`

```bash
mkdir -p /tmp/pt_unpack
dpkg-deb --fsys-tarfile PacketTracer/CiscoPacketTracer_901_Ubuntu_64bit.deb | tar -x -C /tmp/pt_unpack
(cd /tmp/pt_unpack && ./opt/pt/packettracer.AppImage --appimage-extract)
sudo rm -rf /opt/pt
sudo mv /tmp/pt_unpack/squashfs-root /opt/pt
sudo chown -R root:root /opt/pt
rm -rf /tmp/pt_unpack
```

### Paso 3: Crear el lanzador en `/usr/local/bin/packettracer`

```bash
sudo tee /usr/local/bin/packettracer >/dev/null <<'EOF'
#!/usr/bin/env bash
export PT9HOME="/opt/pt"
exec /opt/pt/AppRun "$@"
EOF
sudo chmod 0755 /usr/local/bin/packettracer
```

### Paso 4: Activar accesos directos y asociaciones MIME

```bash
sudo env \
  DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" \
  APPIMAGE="/usr/local/bin/packettracer" \
  /opt/pt/pt-manage.sh activate
sudo rm -f /usr/local/bin/packettracer-log.txt
```

> Durante la activación se muestra la EULA de Cisco en `less`: presionar `q` para salir del visor y elegir la opción `2` (`Accept EULA`).

## 4. Observaciones y mantenimiento

- **Integridad de `apt`/`dpkg`:** Al no registrar el `.deb` con dependencias incumplidas, `apt upgrade` continúa funcionando con normalidad.
- **Tiempo de arranque:** Desempaquetar una sola vez en `/opt/pt` evita la descompresión repetitiva en `/tmp` en cada inicio (a diferencia de usar `APPIMAGE_EXTRACT_AND_RUN=1`).
- **Bitácora lateral de `pt-manage.sh`:** Cuando se invoca `pt-manage.sh` con `APPIMAGE=/usr/local/bin/packettracer`, intenta escribir un log en `${APPIMAGE}-log.txt`; por ello se elimina `/usr/local/bin/packettracer-log.txt` tras activar las asociaciones.
- **Tema de iconos en entornos sin D-Bus:** Preservar `DBUS_SESSION_BUS_ADDRESS` al usar `sudo` permite que `gsettings get org.gnome.desktop.interface icon-theme` resuelva el tema activo del usuario en lugar de generar un enlace roto en `~/.local/share/icons/index.theme`.
- **Verificación:** Confirmado el arranque de la interfaz gráfica mediante `packettracer` sin errores de bibliotecas ni permisos.
- **Desinstalación manual (si se requiere en el futuro):**

```bash
sudo env APPIMAGE="/usr/local/bin/packettracer" /opt/pt/pt-manage.sh deactivate
sudo rm -rf /opt/pt /usr/local/bin/packettracer /usr/local/bin/packettracer-log.txt
```
