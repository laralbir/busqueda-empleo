# EmpleoRadar

Aplicación nativa de **macOS** (GUI SwiftUI + Daemon configurable en segundo plano) para automatizar la búsqueda de empleo en **España**, filtrar y **rechazar** ofertas según tus criterios, calcular matching semántico con embeddings locales (**Ollama `qwen3:8b` + `bge-m3`**) o usar **CLIs locales (`agy`, `claude`)** y APIs en la nube, generar **CVs ATS-friendly (PDF/Markdown/HTML)**, cartas y guías de entrevista a medida, y auditar cada paso en un **Registro unificado de acciones y errores**.

---

## Documentación Completa

Toda la documentación técnica, especificaciones SDD y guías de uso se encuentra organizada en [`/docs`](docs/README.md):

- [Índice de Documentación](docs/README.md)
- [SDD 01 — Arquitectura del Sistema](docs/sdd/01-architecture.md)
- [SDD 02 — Análisis de Portales de Empleo en España](docs/sdd/02-portals-spain-analysis.md)
- [SDD 03 — Dominio, Criterios y Reglas de Rechazo](docs/sdd/03-domain-and-filtering.md)
- [SDD 04 — Orquestación Multi-LLM, Tokens y CV ATS](docs/sdd/04-ai-orchestration-and-cv.md)
- [SDD 05 — Daemon, Planificación, GUI macOS y Actualizaciones](docs/sdd/05-daemon-and-gui.md)
- [Guía de Instalación y Actualizaciones](docs/guides/installation-and-updates.md)
- [Configuración de Portales y Modelos IA / Ollama](docs/guides/portals-and-ai-setup.md)
- [Flujo SDD, TDD, Git Flow y Conventional Commits](docs/guides/git-flow-and-contributing.md)

---

## Inicio Rápido (Desarrollo)

```bash
git clone https://github.com/laralbir/busqueda-empleo.git
cd busqueda-empleo
./scripts/setup-git-hooks.sh
swift test
./scripts/package-app.sh 0.3.0
```

## Licencia

MIT — ver [LICENSE](LICENSE).
