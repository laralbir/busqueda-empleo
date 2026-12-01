# Documentación de EmpleoRadar

Bienvenido a la documentación oficial de **EmpleoRadar**, la aplicación nativa para macOS (GUI SwiftUI + Daemon en segundo plano) orientada a automatizar la búsqueda de empleo en España, filtrar y rechazar ofertas según tus criterios, analizar viabilidad mediante múltiples modelos de IA (locales con Ollama o en la nube como Claude y Antigravity/Gemini) con control estricto de tokens, y generar CV ATS-friendly y cartas de presentación a medida.

---

## Índice de Especificaciones (SDD)

El proyecto sigue **Specification-Driven Development (SDD)** y **Test-Driven Development (TDD)**. Cada módulo cuenta con su especificación antes de ser implementado:

1. [01 — Arquitectura del Sistema](sdd/01-architecture.md): Estructura modular SwiftPM (Swift 6, macOS 14+), persistencia SQLite WAL, almacenamiento de credenciales en Keychain, comunicación IPC local y seguridad.
2. [02 — Análisis de Portales de Empleo en España](sdd/02-portals-spain-analysis.md): Estudio técnico y legal de InfoJobs, Adzuna, Jooble, Tecnoempleo, Manfred, Infoempleo, Remotive, Arbeitnow, y estrategia segura para LinkedIn/Indeed/Glassdoor.
3. [03 — Modelo de Dominio, Criterios y Reglas de Rechazo](sdd/03-domain-and-filtering.md): Entidades, filtrado positivo (salario, idiomas CEFR, puesto, ubicación con radio en España, modalidad, beneficios), **reglas de rechazo automático** (cargos, idiomas, palabras clave, modalidades, ubicaciones, salario insuficiente, empresas baneadas) y estados de oferta.
4. [04 — Orquestación Multi-LLM, Presupuesto de Tokens, CV ATS y Auto-Aplicación](sdd/04-ai-orchestration-and-cv.md): Registro ilimitado de modelos (Ollama, Claude, Antigravity/Gemini, OpenAI-compatible), orquestador consciente de tokens, generación de CV/Carta y exportación PDF CoreText, y análisis de riesgo para auto-aplicación.
5. [05 — Daemon, Planificación, GUI macOS y Actualizaciones GitHub](sdd/05-daemon-and-gui.md): Ciclo de vida del daemon (`Start/Pause/Resume/Stop/Restart`), planificación por intervalo o horas fijas, LaunchAgent, IPC HTTP/Bearer local, vistas SwiftUI + MenuBarExtra, y actualización desde GitHub Releases.

---

## Guías de Usuario y Desarrollo

- [Guía de Instalación y Actualizaciones](guides/installation-and-updates.md)
- [Configuración de Portales de España y Modelos IA / Ollama](guides/portals-and-ai-setup.md)
- [Flujo de Trabajo: SDD, TDD, Git Flow y Conventional Commits](guides/git-flow-and-contributing.md)
