# Changelog

Todos los cambios notables de **EmpleoRadar** se documentan en este archivo siguiendo [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/).

## [0.5.1] - 2026-12-01

### Fixed
- **Timeouts por proveedor para modelos IA**: Eliminado el límite fijo de 25 segundos compartido en `URLSessionHTTPClient` (`HTTPRequest.timeoutInterval` configurable y `URLSession` con 300s máximo). Ahora Ollama local dispone de **180 s** (`/api/chat`), Gemini/Claude/OpenAI de **120 s**, embeddings de **60 s** y portales de **30 s**.

## [0.5.0] - 2026-12-01

### Added
- **Desplegable de Modelos Disponibles en Vivo (`ModelCatalogService`)**: Nuevo selector desplegable en la hoja **Añadir / Editar Modelo** con carga en tiempo real desde Google Gemini (`/v1beta/models`), Ollama (`/api/tags`), Antigravity CLI (`agy models`), Claude API (`/v1/models`) y OpenAI-compatible (`/v1/models`), manteniendo edición libre de IDs personalizados y presets curados.

### Fixed
- **Migración Automática al Arrancar (`repairLegacyModelsIfNeeded`)**: Actualiza automáticamente registros guardados en SQLite que aún conservaban `"gemini-2.5-pro"` hacia `"gemini-3.1-pro-preview"` y repara modelos `"bge-m3*"` heredados a capacidades exclusivas de embeddings.
- **Reintento Automático ante HTTP 404 en Gemini API**: `AntigravityGeminiClient` detecta mensajes de modelo deprecado de Google y reintenta automáticamente contra el modelo de reemplazo sugerido en la respuesta.

## [0.4.0] - 2026-12-01

### Added
- **Copia de Seguridad Completa (`BackupService` + `EmpleoBackupArchive`)**: Exportación (`Exportar Backup…` con `NSSavePanel` / `Backup Rápido` en `exports/`) y restauración (`Restaurar Backup…`) en formato JSON para perfil/CV, horario de contacto, criterios, reglas de rechazo, empresas baneadas, portales, servidores MCP, modelos IA, roles, daemon y, opcionalmente, ofertas, CVs adaptados y guías de entrevista (manteniendo las API Keys protegidas en Keychain sin exportarlas en texto plano).

### Fixed
- **Antigravity / Gemini API (HTTP 404 `gemini-2.5-pro`)**: Actualizado el modelo por defecto de `.antigravityGemini` a `gemini-3.1-pro-preview`, normalización automática del prefijo `models/` en `AntigravityGeminiClient` y ampliación del diagnóstico de error HTTP a 450 caracteres.
- **Ollama `bge-m3:latest` heredado (`HTTP 400 does not support chat`)**: `ModelHealthTester`, `AIOrchestrator`, `OllamaPresetBuilder` y `discoverOllamaModels` ahora reconocen y reparan automáticamente cualquier modelo de embeddings para probarlo vía `/api/embed` y excluirlo de `/api/chat`.
- **Parser HTML fallback (`Disponible en Google Play`)**: Descartados enlaces boilerplate de tiendas de apps, redes sociales y páginas legales/footer en `ParsingHelpers.extractHTMLFallbackOffers`.
- **Workflows CI/Release (`ci.yml`, `release.yml`)**: Reducidos los jobs redundantes en `macos-15` para evitar timeouts y correos masivos por saturación temporal de runners.

## [0.3.0] - 2026-12-01

### Added
- **Orquestación Multi-Rol IA y Variables de Entorno**: Soporte explícito para `EXTRACTION_MODEL`, `WRITING_MODEL`, `INTERVIEW_MODEL` y `EMBEDDING_MODEL` en `OrchestratorConfig`, con botón **Preset `qwen3:8b` + `bge-m3`** en `AIModelsView` optimizado para Apple Silicon 16 GB.
- **Embeddings Semánticos Reales y Similitud Coseno**: Nuevo `EmbeddingService` sobre Ollama `POST /api/embed` (con fallback `/api/embeddings`) y OpenAI `/v1/embeddings`, calculando `semanticScore` (`0–100%`) en `DaemonEngine` y GUI sin gastar tokens en ofertas rechazadas.
- **Proveedores CLI Locales sin API Key**: Nuevo `LocalCLIClient` con soporte para **Antigravity CLI (`agy`)** y **Claude CLI (`claude`)** ejecutados en modo no interactivo usando tu sesión local autenticada (`requiresAPIKey = false`), con autodescubrimiento (`Detectar CLIs`).
- **Edición Completa y Testeador de Modelos IA (`ModelHealthTester`)**: Hoja de edición de modelos existentes (alias, proveedor, endpoint/binario, capacidades, prioridad, costes y clave API en Keychain) y botón **Probar** / **Probar Todos** con latencia en ms y diagnóstico de embeddings/generación.
- **Preparador de Entrevistas (`InterviewPrepGenerator`)**: Generación de guía estructurada en español (preguntas técnicas, STAR, preguntas a la empresa, brechas y negociación salarial) desde `OffersView` y nueva pestaña **Entrevista** en `MaterialsView`.
- **Registro Unificado de Acciones y Errores (`ActivityLogView`)**: Tabla `activity_logs` en SQLite + `activity.log` compartida entre GUI y Daemon, con filtros por nivel (`Info`, `Aviso`, `Error`), categoría, búsqueda, limpieza y exportación `.log`.

### Fixed
- **Resolución y visualización clara de la Ciudad / Ubicación del puesto**: Nuevo `JobOffer.displayLocation` y `ParsingHelpers.resolveLocation(...)` que limpian placeholders como `"Remote job"`, soportan `jobLocation` en array JSON-LD, extraen ciudades/países europeos y muestran **`Ciudad / Ubicación:`** (+ distancia en km) de forma destacada en `OffersView`.
- **Filtrado exacto y detección multilingüe en portales**: Corregido falso positivo de `"Meuse"` al buscar palabra `"eu"` en `RemotiveConnector.isRelevantToSpain` y añadida detección de idiomas en alemán/francés/italiano/portugués (`Deutsch`, `Englisch`, `French`).

## [0.2.0] - 2026-12-01

### Added
- **Horario de contacto (`contactSchedule`)**: Configurable en el perfil (con presets rápidos en `ProfileView`), incluido en los encabezados del CV ATS (Markdown, HTML y PDF CoreText), en el cierre de las cartas de presentación y en los borradores de aplicación asistida.
- **Importador de CV existente (`ProfileCVImporter`)**: Importación directa desde archivos `.pdf` (`PDFKit`), `.md` y `.txt` hacia `CandidateProfile` vía `AIOrchestrator` con fallback heurístico offline.
- **Soporte nativo MCP para Portales de Empleo (`MCPClient`, `MCPPortalConnector`)**: Cliente JSON-RPC 2.0 compatible con servidores MCP `streamableHTTP` y `stdio` locales (`initialize`, `tools/list`, `tools/call`) con autodescubrimiento y credenciales en Keychain.
- **Calibración de Portales de España**: Extracción automática de beneficios en español y correo directo (`emailDirect`), fallback HTML sin JSON-LD en Tecnoempleo, Manfred e Infoempleo, y paginación configurable (`maxPages`) en InfoJobs, Adzuna y Tecnoempleo.
- **Daemon 100% independiente de la GUI**: `empleo-daemon` ignora `SIGHUP` y se ejecuta en sesión desacoplada (`nohup` / `LaunchAgent`), manteniéndose activo aunque se cierre la app GUI (`Cmd+Q`) y reconectándose automáticamente al volver a abrirla.
- **Notificaciones nativas macOS**: Alertas automáticas cuando el daemon detecta ofertas no rechazadas por encima del umbral configurable de viabilidad.
- **Aplicación Asistida Segura (`AssistedApplicationService`)**: Cola de confirmación con preparación automática de PDF ATS + borrador `mailto:` y envío confirmado vía API oficial InfoJobs OAuth2.
- **Icono nativo macOS (`AppIcon.icns`)**: Nuevo icono diseñado para EmpleoRadar integrado en `scripts/package-app.sh` vía `scripts/build-icns.swift` + `iconutil`.
- **Guía de modelos Ollama** en [docs/guides/portals-and-ai-setup.md](docs/guides/portals-and-ai-setup.md) y `concurrency` en CI.

## [0.1.0] - 2026-12-01

### Added
- **Documentación y SDD en `/docs`**: Especificaciones de arquitectura, análisis de portales de España, modelo de dominio con reglas de rechazo, orquestación multi-LLM y diseño de daemon/GUI (`docs/sdd/01..05` y `docs/guides/*`).
- **Motor de Dominio y Reglas de Rechazo (`EmpleoCore`)**:
  - Criterios positivos: rango de sueldo EUR (con normalización mensual/horaria), idiomas CEFR (`A1`–`C2`), puestos y keywords, ubicación en España con distancia Haversine por radio en km, presencial/remoto/híbrido y beneficios.
  - **Reglas de rechazo automático** (`RejectionCriteria`): exclusión de cargos/puestos, idiomas (cualquier nivel o desde nivel CEFR), palabras clave, modalidades, ubicaciones, salario insuficiente o ausente, y empresas baneadas (`BannedCompany`), marcando la oferta con `rejectionReasons` y garantizando 0 tokens consumidos.
  - Evaluador de riesgo para auto-aplicación (`AutoApplyRiskAnalyzer`).
- **Persistencia y Seguridad (`EmpleoStorage`)**: SQLite3 en modo WAL y credenciales en macOS Keychain (`Security.framework`).
- **Portales de Empleo de España (`EmpleoPortals`)**: InfoJobs, Adzuna España, Jooble España, Remotive, Arbeitnow, Tecnoempleo, Manfred, Infoempleo, más importación manual y agregador deduplicador.
- **Motor Multi-LLM y Generación ATS (`EmpleoAI`)**: Clientes para Ollama local (con autodescubrimiento `/api/tags`), Claude (Anthropic), Antigravity/Gemini y OpenAI-compatible; orquestador consciente de presupuesto de tokens/USD con fallback local; generación de CV ATS + carta de presentación en Markdown, HTML y PDF CoreText.
- **Daemon y Actualizaciones (`EmpleoDaemonCore`, `empleo-daemon`)**: Planificador configurable por intervalo u horas fijas, IPC local HTTP/Bearer (`127.0.0.1`), `LaunchAgent`, y actualizador contra GitHub Releases con verificación SHA-256.
- **Aplicación Nativa macOS (`EmpleoRadarApp`)**: GUI SwiftUI con 7 secciones y `MenuBarExtra` para controlar el daemon (`Iniciar`, `Pausar`, `Reanudar`, `Parar`, `Reiniciar`, `Pasada ahora`).
