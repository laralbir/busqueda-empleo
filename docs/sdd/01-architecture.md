# SDD 01 — Arquitectura del Sistema

## 1. Propósito y Alcance
**EmpleoRadar** es una aplicación nativa de macOS (`macOS 14+`, Apple Silicon / Intel) escrita en **Swift 6** con Swift Package Manager (`swift-tools-version: 6.0`). Separa la interfaz gráfica (`EmpleoRadarApp`) del servicio de ejecución periódica (`empleo-daemon`) mediante una arquitectura modular desacoplada y verificable sin entorno gráfico mediante `swift test`.

## 2. Módulos SwiftPM

| Módulo | Tipo | Responsabilidad |
|---|---|---|
| `EmpleoCore` | Biblioteca | Modelos `Sendable`/`Codable`, base geográfica de España, motor de filtrado y rechazo, calculadora de planificación, evaluador de riesgo de auto-aplicación, utilidades SemVer. Sin dependencias externas. |
| `EmpleoStorage` | Biblioteca | Persistencia local SQLite3 (modo WAL), migraciones versionadas, repositorio de ofertas/perfil/criterios/modelos/materiales/consumo de tokens, y almacenamiento seguro de secretos en macOS Keychain (`Security.framework`). |
| `EmpleoPortals` | Biblioteca | Conectores asíncronos para portales de empleo en España (APIs oficiales, feeds abiertos, extractores HTML/JSON-LD respetuosos e importador manual), deduplicación y agregación concurrente. |
| `EmpleoAI` | Biblioteca | Clientes LLM (Ollama local, Claude/Anthropic, Antigravity/Gemini, OpenAI-compatible), orquestador consciente de presupuesto de tokens/coste, evaluador de viabilidad, generador de CV y carta ATS, y renderizador PDF nativo con CoreText. |
| `EmpleoDaemonCore` | Biblioteca | Motor de pasadas periódicas, planificador configurable, servidor IPC HTTP/1.1 en `127.0.0.1` con token Bearer, gestor de `LaunchAgent`, controlador de procesos y actualizador contra GitHub Releases. |
| `empleo-daemon` | Ejecutable CLI | Proceso daemon headless invocable manualmente o vía `launchd`. Soporta `--port`, `--once`, `--version`, `--help` y señales `SIGINT`/`SIGTERM`. |
| `EmpleoRadarApp` | Ejecutable GUI | Aplicación macOS SwiftUI con ventana principal (7 secciones) y `MenuBarExtra` en la barra de menús. |

## 3. Almacenamiento y Rutas en macOS

Todos los datos locales se almacenan bajo `~/Library/Application Support/EmpleoRadar/`:
- `empleoradar.sqlite`: Base de datos SQLite3 en modo `WAL` (`PRAGMA foreign_keys = ON`).
- `daemon-runtime.json`: Estado efímero del servidor IPC (`pid`, `port`, `bearerToken`, `startedAt`), escrito con permisos POSIX `0600`.
- `daemon.log`: Registro rotado de actividad del daemon.
- `exports/`: CVs en PDF ATS, Markdown y HTML generados por el usuario o el daemon.
- **macOS Keychain**: Todas las claves API (InfoJobs, Adzuna, Jooble, Claude, Antigravity/Gemini, OpenAI-compatible) se guardan en el llavero del sistema bajo el servicio `com.laralbir.busqueda-empleo`. Nunca se persisten secretos en SQLite ni en archivos de configuración planos.

## 4. Comunicación GUI ↔ Daemon (IPC Local)

El daemon levanta un servidor TCP `NWListener` (`Network.framework`) exclusivamente en `127.0.0.1` (puerto configurable o efímero). Toda petición HTTP requiere cabecera `Authorization: Bearer <token>` leída desde `daemon-runtime.json`.

Endpoints:
- `GET /status`: Estado actual (`stopped`, `running`, `paused`, `runningPass`, `error`), última pasada, próxima pasada programada, contadores de ofertas.
- `POST /pause`: Pausa el planificador sin detener el proceso.
- `POST /resume`: Reanuda el planificador.
- `POST /run-now`: Dispara una pasada inmediata de recolección, filtrado/rechazo y análisis IA.
- `POST /stop`: Detiene limpiamente el daemon.
- `GET /logs`: Devuelve las últimas entradas del log en memoria.

## 5. Seguridad, Privacidad y Concurrencia

- **Strict Concurrency (Swift 6)**: Todos los modelos de dominio son `Sendable` por valor; el acceso a SQLite, Keychain, presupuesto de tokens y motor del daemon se encapsula en `actor`s o tipos `@Sendable` sincronizados.
- **Privacidad**: El perfil completo del candidato, CV, historial y ofertas residen 100% en local. Cuando se usa **Ollama** local no sale ningún dato hacia Internet.
- **Respeto a términos de servicio**: Ningún módulo intenta evadir CAPTCHAs, protecciones anti-bot ni automatizar clics en formularios externos protegidos.
