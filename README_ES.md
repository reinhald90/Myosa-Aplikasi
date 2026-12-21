<div align="center">

# Myosa App

**Un asistente de IA que trabaja directamente en tu servidor — desde tu móvil.**

Distribución oficial del APK de Myosa App (Android). Con backend FastAPI, bucle de agente, control de archivos, terminal y canal de dispositivo.

[![Rilis terbaru](https://img.shields.io/github/v/release/reinhald90/Myosa-Rilis?label=versión&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases/latest)
[![Unduhan](https://img.shields.io/github/downloads/reinhald90/Myosa-Rilis/total?label=descargas&style=flat-square)](https://github.com/reinhald90/Myosa-Rilis/releases)
[![Platform](https://img.shields.io/badge/Android%205.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white)](#requisitos)
[![Lisensi](https://img.shields.io/badge/MIT-7C6CF0?style=flat-square)](#licencia)

[**⬇ Descargar el APK más reciente**](https://github.com/reinhald90/Myosa-Rilis/releases/latest) · [All releases](https://github.com/reinhald90/Myosa-Rilis/releases) · [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)

**Bahasa / Languages:** [Indonesia](README.md) · [English](README_ENGLISH.md) · [Español](README_ES.md) · [日本語](README_JA.md) · [中文](README_ZH.md)

</div>

---

## Capturas de pantalla

<div align="center">

  <img src="screenshots/01-chat.png" width="190" alt="Chat">
  <img src="screenshots/02-agent.png" width="190" alt="Agent">
  <img src="screenshots/03-files.png" width="190" alt="Files">
  <img src="screenshots/04-terminal.png" width="190" alt="Terminal">

  <img src="screenshots/05-vps.png" width="190" alt="VPS">
  <img src="screenshots/06-settings.png" width="190" alt="Settings">
  <img src="screenshots/07-about.png" width="190" alt="About">
  <img src="screenshots/08-phone.png" width="190" alt="Phone">

<sub>Tomadas de la compilación 1.5.1 (barra de navegación) con un servidor real.</sub>

</div>

---

## Acerca de

Myosa App es el cliente Android de **Myosa Agent** — un asistente de IA que no solo responde, sino que ejecuta: lee y escribe archivos, ejecuta comandos en el servidor, supervisa servicios y controla un dispositivo Android.

Cada acción que modifica el sistema se muestra como una solicitud de permiso. Nada ocurre sin tu consentimiento.

## Funciones

| Capacidad | Descripción |
|---|---|
| **Chat en streaming** | Respuestas en tiempo real por WebSocket, bloques de código con botón copiar |
| **Control del servidor** | Leer/escribir archivos, terminal, supervisión de servicios, registros |
| **Control del dispositivo** | Batería, almacenamiento, red, sensores, cámara, ubicación, SMS, TTS |
| **Historial de chat** | Guardado en el servidor, con búsqueda y reapertura |
| **Multimodal** | Adjunta imágenes; se envían en línea al modelo |
| **Modos de trabajo** | dev, eng, ops, cyber, data, investigación |
| **Niveles de permiso** | L0 solo lectura hasta L3 control total |
| **Barra de navegación** | Chat, Agent, Files, Terminal y Phone siempre a un toque |

## Descargar e instalar

1. Abre la página de [Releases](https://github.com/reinhald90/Myosa-Rilis/releases/latest).
2. Descarga el `myosa-agent-<versión>.apk` más reciente.
3. Abre el archivo en tu dispositivo y permite **"instalar desde esta fuente"**.
4. Inicia la aplicación e introduce la **URL del backend** y el **token** en la pestaña Server.

> Los APK están firmados con la misma clave de lanzamiento, por lo que las actualizaciones se instalan sobre versiones anteriores sin borrar datos.

## Historial de versiones

| Versión | Build | Novedades | Archivo |
|---|---|---|---|
| **1.8.1** | 13 | Tarjeta de comando estilo Claude (`⏺ Tool(args)` + `⎿`) | `myosa-agent-1.8.1.apk` |
| **1.5.1** | 9 | Barra de navegación con iconos, corrección de código en línea en markdown | `myosa-agent-1.5.1.apk` |
| 1.4.0 | 8 | Pulido de UI/UX: tokens de diseño, componentes nuevos, cabecera y compositor | `myosa-agent-1.4.0.apk` |
| 1.0.0 | 1 | Adjuntar imágenes en línea al modelo | `myosa-agent-multimodal.apk` |
| 1.0.0 | 1 | Versión inicial: chat en streaming, control del servidor y del dispositivo | `myosa-agent-v1.3.apk` |

Cada versión incluye notas de cambios, tamaño del archivo y huella `sha256`.

## Verifica tu descarga

```bash
sha256sum myosa-agent-1.5.1.apk
# 876d4557572b07386cf2fa2c7b0cce29765b0c8f6118dc32a28c313340abcf44
```

```powershell
Get-FileHash myosa-agent-1.5.1.apk -Algorithm SHA256
```

## Requisitos <a id="requisitos"></a>

- **Android 5.0 (API 21)** o superior
- Un servidor con **Myosa Backend** (FastAPI) accesible desde el dispositivo
  (HTTPS, túnel SSH o WireGuard)
- Una clave de API del proveedor de IA (compatible con OpenAI), introducida en la app

## Arquitectura

```
Android App (Flutter)
   ├── WS  /ws/chat    → chat + agent loop (streaming)
   ├── WS  /ws/phone   → device channel (native + Termux:API)
   └── REST /api/*     → files, settings, history, doctor, team
            ↓
FastAPI Backend 2.0.0 (uvloop + httptools + orjson + gzip)
            ↓
Myosa Agent engine → AI provider (OpenAI-compatible)
```

## Seguridad

- Cada acción que modifica el sistema pide aprobación explícita en la app.
- Reglas estrictas que los permisos no pueden saltarse: borrar root/home, formatear
  discos, apagar el servidor, desactivar SSH/cortafuegos, borrar cuentas y registros.
- Se requiere token de autenticación en todos los endpoints y canales WebSocket.
- Las claves de API y los tokens se guardan en el servidor, nunca dentro del APK.

## Soporte

- **Errores o sugerencias:** [Issues](https://github.com/reinhald90/Myosa-Rilis/issues)
- **Notas de la versión:** [Releases](https://github.com/reinhald90/Myosa-Rilis/releases)

## Licencia <a id="licencia"></a>

Publicado bajo **Licencia MIT**. Úsalo, modifícalo y redistribúyelo con atribución.

---

<div align="center">

**Creado y mantenido por [Azure Tech](https://github.com/reinhald90) · [@reinhald90](https://github.com/reinhald90)**

<sub>Myosa App — un asistente que realmente trabaja, no solo responde.</sub>

</div>
