# Changelog

Todos los cambios notables de **EmpleoRadar** se documentan en este archivo siguiendo [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/).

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
