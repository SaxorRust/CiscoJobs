# Instalación y hallazgos de Cisco Modeling Labs (CML) 2.11.0 en KVM/libvirt

Guía técnica reproducible y hallazgos del despliegue de **Cisco Modeling Labs (CML) 2.11.0-4** sobre **KVM/QEMU + libvirt** en Linux (Debian/Ubuntu/Kali) utilizando las imágenes oficiales en formato `.iso`.

> **Prerrequisitos del host:** Completar primero la preparación de KVM, `virtinst`, `ovmf` y virtualización anidada descrita en [`setup-cml-kvm.md`](setup-cml-kvm.md).

---

## 1. Artefactos de entrada y estructura de paquetes

Los archivos oficiales se distribuyen en dos archivos `.zip`:

- `cml2_f_2.11.0-4_amd64-4-iso.zip`: contiene el instalador de CML (`cml2_2.11.0-4_amd64-4.iso`, basado en Ubuntu 24.04 Noble Server), certificado X.509, firma `.signature`, script de verificación `cisco_x509_verify_release.py3` y `.README`.
- `refplat-20261113-free-iso.zip`: contiene la imagen de plataformas de referencia (`refplat-20261113-free.iso`) junto con su certificado, firma y script de verificación.

### Imágenes de nodos incluidas en `refplat-20261113-free.iso`

Al inspeccionar el árbol `/node-definitions` y `/virl-base-images` de la ISO con `xorriso`:

| Categoría | Definiciones incluidas |
|-----------|------------------------|
| **Routing / Switching / Seguridad Cisco** | `iosv`, `iosvl2`, `asav`, `iol-xe`, `iol-xe-serial-4eth`, `ioll2-xe` |
| **Hosts y utilidades Linux** | `alpine`, `desktop` (Alpine Desktop), `server` (TCL), `ubuntu` (24.04) |
| **Wireless** | `wireless-ap`, `wireless-client` |

---

## 2. Hallazgos técnicos relevantes del despliegue

Durante el análisis interno de la ISO (`xorriso` sobre `/nocloud/`) y la puesta en marcha sobre `libvirt`, se identificaron los siguientes puntos críticos:

1. **UEFI sin Secure Boot obligatorio:**
   - El script `/nocloud/installer/early-commands.sh` comprueba la existencia de `/sys/firmware/efi` y advierte explícitamente que **Legacy BIOS no está soportado** y debe usarse **UEFI sin Secure Boot**.
   - En hosts con `ovmf`, se debe seleccionar explícitamente `OVMF_CODE_4M.fd` y `OVMF_VARS_4M.fd` (evitando variantes `*.secboot.fd`).

2. **Autodetección de disco y particionado (`autodetect_disks.sh` y `user-data`):**
   - El instalador busca bloques `/dev/[hsv]d*` o `/dev/nvme*` (compatible con `bus=virtio`, que expone `/dev/vda`).
   - Si existe un único disco candidato, espera automáticamente **1 minuto** antes de particionar con GPT + partición EFI (`512 MiB`) + LVM (`vg00` con `lv_root` y `lv_var`).
   - Se recomienda un disco `qcow2` (*thin-provisioned*) de al menos `80 GiB` para alojar cómodamente el sistema base, imágenes `refplat` y laboratorios.

3. **Instalación desatendida en dos fases:**
   - **Fase 1 (Subiquity / `nocloud`):** Instala Ubuntu 24.04 mínimo con kernel GA; luego `late-commands.sh` instala dependencias desde el repositorio local de la ISO, reemplaza el kernel por la rama HWE, purga el kernel GA, copia `cml2*.deb` a `/root/`, elimina el usuario temporal `ubuntu` y habilita los servicios de primer arranque. Al finalizar, el huésped se reinicia automáticamente.
   - **Fase 2 (Primer arranque):** `cml_install.service` (`cml_install_wrapper.sh`) instala el paquete `cml2*.deb` y crea `/etc/.virl2_unconfigured`. Después, `cml_firstrun_post.service` lanza `virl2-initial-setup.py` de forma interactiva sobre **`/dev/tty1`** (consola gráfica/VNC).

4. **Permisos de lectura de `libvirt-qemu` sobre `$HOME`:**
   - Si el directorio personal del usuario tiene permisos `0700`, el usuario del hipervisor (`libvirt-qemu`) no puede atravesarlo para leer ISOs almacenadas dentro del workspace del usuario.
   - **Solución limpia:** Sin relajar permisos en `$HOME` ni mover archivos manualmente como `root`, los usuarios pertenecientes al grupo `libvirt` pueden crear volúmenes en el pool `default` (`/var/lib/libvirt/images`) y subir las ISOs mediante `virsh vol-create-as` y `virsh vol-upload`.

5. **Red `default` y pool `default` inactivos tras instalar `libvirt`:**
   - En instalaciones recién configuradas de `libvirt-daemon-system`, la red NAT `default` (`virbr0`) puede estar inactiva y sin autoinicio, y el pool `default` puede no estar definido. Conviene activarlos y habilitar `autostart` antes de crear la VM.

6. **Doble CD-ROM desde la creación de la VM:**
   - Al pasar la ISO de CML con `--cdrom` y la ISO `refplat` como segundo CD-ROM SATA de solo lectura (`--disk ...,device=cdrom,bus=sata,readonly=on`), `virt-install` expulsa automáticamente el instalador de CML al completar la Fase 1 y arranca la Fase 2 con `refplat` ya montado para el asistente inicial.

7. **Dispositivo TPM en perfiles `ubuntu24.04`:**
   - En `virt-install` (`osinfo ubuntu24.04`), se añade por defecto un TPM emulado (`swtpm`). Si no se requiere o se busca minimizar dependencias en tiempo de ejecución, puede deshabilitarse explícitamente con `--tpm none`.

8. **Consola VNC ligera:**
   - No es imprescindible instalar `virt-manager` o `virt-viewer`; basta configurar `--graphics vnc,listen=127.0.0.1` y conectarse con `vncviewer` al puerto reportado por `virsh vncdisplay`.

---

## 3. Procedimiento paso a paso

### Paso 1: Verificar firmas (opcional) y extraer los archivos `.zip`

Extraer cada archivo `.zip` en un subdirectorio independiente para evitar que los certificados o scripts con el mismo nombre se sobrescriban entre sí:

```bash
mkdir -p CMLcontDesc/cml2 CMLcontDesc/refplat
unzip -n CMLcontDesc/cml2_f_2.11.0-4_amd64-4-iso.zip -d CMLcontDesc/cml2
unzip -n CMLcontDesc/refplat-20261113-free-iso.zip -d CMLcontDesc/refplat
```

Opcionalmente, validar la cadena de certificados y firma digital de Cisco antes de desplegar:

```bash
(cd CMLcontDesc/cml2 && chmod +x cisco_x509_verify_release.py3 && \
  ./cisco_x509_verify_release.py3 -e CML-IMG-REL-CCO_RELEASE.pem \
  -i cml2_2.11.0-4_amd64-4.iso -s cml2_2.11.0-4_amd64-4.iso.signature \
  -v dgst -sha512 --failExpiredCerts)
```

### Paso 2: Preparar red NAT y pool de almacenamiento en `libvirt`

Asegurar que el usuario pertenece a los grupos `libvirt` y `kvm`, y activar la red y el pool `default`:

```bash
virsh --connect qemu:///system net-start default
virsh --connect qemu:///system net-autostart default

virsh --connect qemu:///system pool-define-as --name default --type dir --target /var/lib/libvirt/images
virsh --connect qemu:///system pool-start default
virsh --connect qemu:///system pool-autostart default
```

### Paso 3: Subir ambas ISOs al pool `default`

Obtener el tamaño exacto en bytes de cada `.iso`, crear los volúmenes y cargar su contenido en `/var/lib/libvirt/images` sin requerir `sudo`:

```bash
stat -c "%s %n" CMLcontDesc/cml2/cml2_2.11.0-4_amd64-4.iso CMLcontDesc/refplat/refplat-20261113-free.iso

# Reemplazar <BYTES_CML> y <BYTES_REFPLAT> con los valores exactos obtenidos arriba
virsh --connect qemu:///system vol-create-as default cml2_2.11.0-4_amd64-4.iso <BYTES_CML> --format raw
virsh --connect qemu:///system vol-upload --pool default cml2_2.11.0-4_amd64-4.iso CMLcontDesc/cml2/cml2_2.11.0-4_amd64-4.iso

virsh --connect qemu:///system vol-create-as default refplat-20261113-free.iso <BYTES_REFPLAT> --format raw
virsh --connect qemu:///system vol-upload --pool default refplat-20261113-free.iso CMLcontDesc/refplat/refplat-20261113-free.iso
```

### Paso 4: Crear e iniciar la instalación de la VM (`virt-install`)

Ajustar `--memory` y `--vcpus` según la capacidad del host (ejemplo: 16 GiB RAM y 8 vCPUs):

```bash
virt-install \
  --connect qemu:///system \
  --name cml2 \
  --memory 16384 \
  --vcpus 8 \
  --cpu host-passthrough \
  --osinfo ubuntu24.04 \
  --boot loader=/usr/share/OVMF/OVMF_CODE_4M.fd,loader.readonly=yes,loader.type=pflash,nvram.template=/usr/share/OVMF/OVMF_VARS_4M.fd \
  --disk pool=default,size=80,format=qcow2,bus=virtio \
  --disk path=/var/lib/libvirt/images/refplat-20261113-free.iso,device=cdrom,bus=sata,readonly=on \
  --cdrom /var/lib/libvirt/images/cml2_2.11.0-4_amd64-4.iso \
  --network network=default,model=virtio \
  --graphics vnc,listen=127.0.0.1 \
  --video qxl \
  --tpm none \
  --noautoconsole \
  --wait 30
```

> El parámetro `--wait 30` mantiene `virt-install` esperando hasta que termine la Fase 1 (aprox. 5–10 minutos); cuando el instalador apaga/reinicia el huésped, `virt-install` actualiza la definición para arrancar desde disco duro y vuelve a iniciar la VM automáticamente.

### Paso 5: Completar el asistente inicial por VNC

1. Consultar el display VNC y la IP asignada por DHCP:

```bash
virsh --connect qemu:///system vncdisplay cml2
virsh --connect qemu:///system domifaddr cml2
```

2. Conectar a la consola (`127.0.0.1:0` corresponde al puerto `5900`):

```bash
vncviewer 127.0.0.1:0
```

3. Esperar ~1–2 minutos a que `cml_install.service` finalice la instalación del paquete `cml2` y muestre la pantalla interactiva `virl2-initial-setup.py`:
   - Aceptar el acuerdo de licencia (EULA) y confirmar el rol de controlador autónomo.
   - Configurar contraseñas locales para los usuarios `sysadmin` (administración del sistema / Cockpit) y `admin` (interfaz web de CML).
   - **Servicios opcionales recomendados** (modificables posteriormente desde Cockpit):
     - **`OpenSSH` (`SSH service on port 1122`):** Recomendado activarlo para acceder por SSH a las consolas de los nodos del laboratorio y automatizar flujos sin depender del navegador.
     - **`MCPServer` (`MCP server for LLMs`):** Recomendado activarlo si se desea integrar el controlador de CML con clientes/agentes MCP (como Antigravity).
     - **`PATty` (`Lab node port forwarding`):** Útil para reenviar puertos TCP de los nodos virtuales hacia la IP de la VM de CML (facilita la conexión directa desde el host con Ansible, Netmiko o clientes SSH sin configurar un *External Connector* en cada laboratorio).
     - **`AuthRateLimiter`:** Mantenerlo activado por defecto para proteger los inicios de sesión contra fuerza bruta (configurable mediante `ratelimitctl` o Cockpit).
   - **Dimensionamiento de almacenamiento LVM (`lv_root` y `lv_var`):**
     - `lv_root` (`/`): Aloja el sistema operativo base Ubuntu y paquetes (`10 GiB` por defecto; subirlo a `12 GiB` ofrece mayor margen para actualizaciones futuras).
     - `lv_var` (`/var`): Almacena las imágenes `refplat`, los discos *overlay* de los laboratorios, registros y datos del controlador. Asignar aquí el resto del espacio disponible (`~65–67.5 GiB` en un disco de `80 GiB`).
     - La reducción posterior de volúmenes (*shrinking*) no está soportada; al usar `qcow2` *thin-provisioned*, asignar todo el tamaño virtual ahora no ocupa espacio físico adicional en el host hasta que se escriban datos.
   - Mantener DHCP o asignar una IP estática en la subred de `virbr0`.
   - Confirmar la copia de las imágenes `refplat` desde el segundo CD-ROM adjunto.

---

## 4. Verificación y limpieza posterior a la instalación

Una vez finalizado el asistente:

1. **Verificar IP final y acceso a interfaces web:**
   - Al concluir `virl2-initial-setup.py`, la consola `tty1` muestra el banner de CML con las URLs finales (en configuraciones DHCP, la concesión puede renovarse respecto a la IP inicial previa al asistente; validar en `tty1` o con `virsh --connect qemu:///system domifaddr cml2`).
   - **CML UI:** `https://<IP_VM>/` (usuario `admin`).
   - **Cockpit (administración del sistema):** `https://<IP_VM>:9090/` (usuario `sysadmin`).
   - Si el host utiliza variables de proxy HTTP/HTTPS, excluir la subred local de `libvirt` (o probar con `curl -k --noproxy '*' https://<IP_VM>/` y `:9090/`) para evitar respuestas `400 Bad Request` del proxy.
   - El licenciamiento/registro de producto se gestiona directamente desde la interfaz web de CML según la edición utilizada.

2. **Expulsar la ISO de `refplat` de la VM:** al finalizar la Fase 1 y el asistente inicial, `virsh domblklist` muestra `sda` vacío (instalador expulsado automáticamente) y `sdb` aún con la ISO `refplat`:

```bash
virsh --connect qemu:///system domblklist cml2
virsh --connect qemu:///system change-media cml2 sdb --eject --config
```

3. **Liberar espacio en el pool `default` (opcional):** una vez que las imágenes `refplat` fueron copiadas dentro del disco virtual de CML, pueden eliminarse las copias de las ISOs en `/var/lib/libvirt/images` para recuperar ~7.3 GB:

```bash
virsh --connect qemu:///system vol-delete --pool default cml2_2.11.0-4_amd64-4.iso
virsh --connect qemu:///system vol-delete --pool default refplat-20261113-free.iso
```

---

## 5. Arranque rápido y acceso diario (`scripts/cml.sh`)

El repositorio incluye [`scripts/cml.sh`](../scripts/cml.sh) para iniciar la red y la VM de CML en un solo comando, esperar la concesión DHCP más reciente asociada a la interfaz de la VM y mostrar las URLs y el comando de acceso VNC:

```bash
# Arrancar CML y mostrar URLs + comando VNC
./scripts/cml.sh

# Arrancar CML y abrir la consola VNC automáticamente
./scripts/cml.sh --vnc   # o ./scripts/cml.sh vnc

# Consultar estado actual, IP, URLs y puerto VNC
./scripts/cml.sh status

# Apagado ordenado (ACPI shutdown)
./scripts/cml.sh stop
```

Para invocarlo desde cualquier directorio como `cml` (si `~/.local/bin` forma parte de `$PATH`):

```bash
mkdir -p ~/.local/bin
ln -sf "$(pwd)/scripts/cml.sh" ~/.local/bin/cml
```

