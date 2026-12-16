# Cisco Networking & Lab Portfolio

Repositorio de laboratorios, topologías y configuraciones de red desarrolladas con **Cisco Modeling Labs (CML)** y **Cisco Packet Tracer**.

## Contenido del repositorio

- [`docs/`](docs/) — Guías técnicas y notas de preparación del entorno:
  - [`setup-cml-kvm.md`](docs/setup-cml-kvm.md) — Preparación de KVM/libvirt para Cisco Modeling Labs (CML).
  - [`setup-packet-tracer-kali.md`](docs/setup-packet-tracer-kali.md) — Instalación y hallazgos de Cisco Packet Tracer 9.0.1 en Kali Rolling.
- [`labs/`](labs/) — Laboratorios organizados de forma modular (topología, direccionamiento, configuraciones y verificación).

## Índice de laboratorios

| # | Laboratorio | Plataforma | Tecnologías principales | Estado |
|---|-------------|------------|-------------------------|--------|
| — | *(Próximamente)* | CML / Packet Tracer | Switching, Routing, Seguridad, Automatización | En preparación |

> Usa [`labs/_template/README.md`](labs/_template/README.md) como base para documentar cada nuevo laboratorio.

## Estándares del portafolio

- **Topologías CML:** Exportadas en formato `.yaml` para facilitar la revisión de cambios en Git.
- **Configuraciones:** Guardadas en texto plano (`configs/*.cfg` o `.txt`) junto con capturas del diagrama y pruebas de verificación.
- **Seguridad:** Todas las configuraciones utilizan credenciales exclusivas de laboratorio y direccionamiento privado / de documentación (RFC 1918 / RFC 5737).
