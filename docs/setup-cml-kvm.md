# Preparación del entorno KVM/libvirt para Cisco Modeling Labs (CML)

Guía base para habilitar KVM, libvirt y virtualización anidada en Linux (Debian/Ubuntu/Kali) antes de desplegar Cisco Modeling Labs.

## 1. Instalar dependencias de KVM y UEFI

```bash
sudo apt update && sudo apt install -y \
  qemu-kvm libvirt-daemon-system libvirt-clients \
  bridge-utils virtinst ovmf unzip
```

> En distribuciones modernas basadas en Debian, `qemu-kvm` selecciona automáticamente `qemu-system-x86`.

## 2. Verificar y habilitar virtualización anidada (Nested Virtualization)

Para ejecutar nodos virtuales dentro de la VM de CML, el hipervisor anfitrión debe tener habilitada la virtualización anidada.

### Procesadores AMD (`kvm_amd`)

Verificar el estado actual (debe devolver `1` o `Y`):

```bash
cat /sys/module/kvm_amd/parameters/nested
```

Si devuelve `0` o `N`, habilitarla de forma persistente:

```bash
echo "options kvm_amd nested=1" | sudo tee /etc/modprobe.d/kvm.conf
sudo modprobe -r kvm_amd && sudo modprobe kvm_amd
```

### Procesadores Intel (`kvm_intel`)

*(Alternativa equivalente para hosts Intel)*:

```bash
cat /sys/module/kvm_intel/parameters/nested
echo "options kvm_intel nested=1" | sudo tee /etc/modprobe.d/kvm-intel.conf
sudo modprobe -r kvm_intel && sudo modprobe kvm_intel
```

## 3. Permisos de usuario y despliegue de CML

Verifica que tu usuario pertenezca a los grupos `libvirt` y `kvm` (`groups`); si acabas de agregarlos (`sudo usermod -aG libvirt,kvm "$USER"`), reinicia la sesión antes de operar con `virsh`.

Para el despliegue paso a paso y hallazgos de **CML 2.11.0**, consulta [`setup-cml-2.11-kvm.md`](setup-cml-2.11-kvm.md).
