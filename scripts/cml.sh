#!/usr/bin/env bash
# Script de arranque y gestión rápida para la VM de Cisco Modeling Labs (CML) en KVM/libvirt.

set -euo pipefail

LIBVIRT_URI="${LIBVIRT_URI:-qemu:///system}"
CML_VM_NAME="${CML_VM_NAME:-cml2}"
CML_NET_NAME="${CML_NET_NAME:-default}"
IP_WAIT_SECONDS="${IP_WAIT_SECONDS:-60}"

virsh_cmd() {
  LC_ALL=C virsh --connect "$LIBVIRT_URI" "$@"
}

usage() {
  cat <<'EOF'
Uso: cml.sh [COMANDO] [OPCIONES]

Comandos:
  start [--vnc]   Asegura la red, inicia la VM de CML y muestra URLs y acceso VNC (por defecto)
  vnc             Inicia la VM si está apagada y abre vncviewer automáticamente
  status          Muestra el estado actual de la VM, IP asignada, URLs y puerto VNC
  stop            Envía apagado ordenado (ACPI shutdown) a la VM de CML
  help            Muestra esta ayuda

Variables de entorno opcionales:
  CML_VM_NAME     Nombre del dominio en libvirt (por defecto: cml2)
  CML_NET_NAME    Nombre de la red en libvirt (por defecto: default)
  LIBVIRT_URI     URI de conexión libvirt (por defecto: qemu:///system)
EOF
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Error: falta el comando requerido '$1'." >&2
    exit 1
  fi
}

ensure_vm_exists() {
  if ! virsh_cmd dominfo "$CML_VM_NAME" >/dev/null 2>&1; then
    echo "Error: no existe la VM '$CML_VM_NAME' en '$LIBVIRT_URI'." >&2
    exit 1
  fi
}

ensure_network_active() {
  local active
  active=$(virsh_cmd net-info "$CML_NET_NAME" 2>/dev/null | awk -F: '/^Active:/ {gsub(/^[[:space:]]+/, "", $2); print $2}')
  if [[ "$active" != "yes" ]]; then
    echo "Iniciando red libvirt '$CML_NET_NAME'..."
    virsh_cmd net-start "$CML_NET_NAME" >/dev/null
  fi
}

get_vm_state() {
  virsh_cmd domstate "$CML_VM_NAME" | tr -d '\r' | sed '/^$/d'
}

get_vm_macs() {
  virsh_cmd domiflist "$CML_VM_NAME" | awk 'NR > 2 && $5 ~ /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/ {print tolower($5)}'
}

get_vm_ip() {
  local macs lease_ip
  macs=$(get_vm_macs || true)

  if [[ -n "$macs" ]]; then
    lease_ip=$(
      virsh_cmd net-dhcp-leases "$CML_NET_NAME" 2>/dev/null \
        | awk -v macs="$macs" '
          NR > 2 && NF >= 5 {
            mac = tolower($3)
            if (index(macs, mac) > 0 && $4 == "ipv4") {
              ip = $5
              sub(/\/.*/, "", ip)
              print $1 " " $2 "\t" ip
            }
          }
        ' \
        | sort -k1,2 \
        | tail -n1 \
        | awk -F'\t' '{print $2}'
    )
    if [[ -n "$lease_ip" ]]; then
      echo "$lease_ip"
      return 0
    fi
  fi

  virsh_cmd domifaddr "$CML_VM_NAME" 2>/dev/null \
    | awk '$3 == "ipv4" {ip = $4; sub(/\/.*/, "", ip); last = ip} END {if (last != "") print last}'
}

wait_for_ip() {
  local ip=""
  local elapsed=0
  while (( elapsed < IP_WAIT_SECONDS )); do
    ip=$(get_vm_ip || true)
    if [[ -n "$ip" ]]; then
      echo "$ip"
      return 0
    fi
    sleep 2
    elapsed=$((elapsed + 2))
  done
  return 1
}

get_vnc_display() {
  virsh_cmd vncdisplay "$CML_VM_NAME" 2>/dev/null | tr -d '\r' | sed '/^$/d'
}

print_info() {
  local state ip vnc_display
  state=$(get_vm_state)
  ip=$(get_vm_ip || true)
  vnc_display=$(get_vnc_display || true)

  echo "VM:         $CML_VM_NAME ($state)"
  if [[ -n "$ip" ]]; then
    echo "IP:         $ip"
    echo "CML UI:     https://$ip/"
    echo "Cockpit:    https://$ip:9090/"
    echo "SSH (CML):  ssh -p 1122 <usuario>@$ip"
  else
    echo "IP:         (pendiente de asignación DHCP)"
  fi

  if [[ -n "$vnc_display" ]]; then
    echo "VNC:        vncviewer $vnc_display"
  else
    echo "VNC:        (no disponible mientras la VM esté apagada)"
  fi
}

open_vnc() {
  local vnc_display
  require_cmd vncviewer
  vnc_display=$(get_vnc_display || true)
  if [[ -z "$vnc_display" ]]; then
    echo "Error: no se detectó display VNC activo para '$CML_VM_NAME'." >&2
    exit 1
  fi
  echo "Abriendo consola VNC en $vnc_display..."
  nohup vncviewer "$vnc_display" >/dev/null 2>&1 &
}

start_vm() {
  local launch_vnc="${1:-false}"
  local state

  ensure_network_active
  state=$(get_vm_state)

  case "$state" in
    running)
      echo "La VM '$CML_VM_NAME' ya está en ejecución."
      ;;
    paused)
      echo "Reanudando VM '$CML_VM_NAME'..."
      virsh_cmd resume "$CML_VM_NAME" >/dev/null
      ;;
    "shut off"|*)
      echo "Iniciando VM '$CML_VM_NAME'..."
      virsh_cmd start "$CML_VM_NAME" >/dev/null
      ;;
  esac

  echo "Esperando dirección IP de CML (máx. ${IP_WAIT_SECONDS}s)..."
  wait_for_ip >/dev/null || true
  print_info

  if [[ "$launch_vnc" == "true" ]]; then
    open_vnc
  fi
}

stop_vm() {
  local state
  state=$(get_vm_state)
  if [[ "$state" == "shut off" ]]; then
    echo "La VM '$CML_VM_NAME' ya está apagada."
    return 0
  fi
  echo "Enviando apagado ordenado a '$CML_VM_NAME'..."
  virsh_cmd shutdown "$CML_VM_NAME" >/dev/null
}

main() {
  require_cmd virsh
  local cmd="${1:-start}"
  local launch_vnc="false"

  case "$cmd" in
    -h|--help|help)
      usage
      exit 0
      ;;
    --vnc|-v)
      cmd="start"
      launch_vnc="true"
      ;;
    start)
      shift || true
      if [[ "${1:-}" == "--vnc" || "${1:-}" == "-v" ]]; then
        launch_vnc="true"
      elif [[ -n "${1:-}" ]]; then
        echo "Opción desconocida para start: $1" >&2
        usage
        exit 1
      fi
      ;;
    vnc)
      cmd="start"
      launch_vnc="true"
      ;;
    status|stop)
      ;;
    *)
      echo "Comando desconocido: $cmd" >&2
      usage
      exit 1
      ;;
  esac

  ensure_vm_exists

  case "$cmd" in
    start)
      start_vm "$launch_vnc"
      ;;
    status)
      print_info
      ;;
    stop)
      stop_vm
      ;;
  esac
}

main "$@"
