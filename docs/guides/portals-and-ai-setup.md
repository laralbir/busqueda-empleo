# Configuración de Portales de España y Modelos de IA

## 1. Portales de Empleo en España

### Listos sin configuración
- **Remotive** y **Arbeitnow**: APIs abiertas sin clave, filtradas automáticamente para España / Europa / Remoto.
- **Tecnoempleo**, **Manfred** e **Infoempleo**: extracción pública respetuosa vía JSON-LD/HTML sin credenciales.

### Portales con API Oficial (Recomendado)
1. **InfoJobs**:
   - Registra una app en [InfoJobs Developers](https://developer.infojobs.net/).
   - Copia tu `Client ID` y `Client Secret` en **Criterios y Portales -> InfoJobs**.
2. **Adzuna España**:
   - Solicita credenciales gratuitas en [Adzuna Developer](https://developer.adzuna.com/).
   - Introduce `App ID` y `App Key` en **Criterios y Portales -> Adzuna**.
3. **Jooble España**:
   - Solicita clave para `es.jooble.org` en [Jooble API](https://jooble.org/api/about).
   - Introduce tu `API Key` en **Criterios y Portales -> Jooble**.

> Todas las credenciales se almacenan exclusivamente en el **Llavero de macOS (Keychain)**, nunca en texto plano.

### Servidores MCP de Portales de Empleo (Opcional)
Si utilizas servidores **Model Context Protocol (MCP)** como `adzuna-mcp`, **Indeed MCP**, **JobSpy MCP** o actores MCP para portales españoles:
1. En **Criterios y Portales -> Servidores MCP de Portales**, añade un servidor indicando si usa transporte **HTTP (Streamable HTTP)** o **Local (`stdio`)**.
2. Pulsa **Descubrir Herramientas** (`tools/list`) y selecciona la herramienta de búsqueda de ofertas.
3. Si el servidor HTTP requiere token, introdúcelo en el campo seguro (guardado en Keychain).

## 2. Modelos de IA y Orquestación

### Opción Local Gratuita con Ollama (Recomendada para Apple Silicon 16 GB)
| Uso en EmpleoRadar | Modelo recomendado | Tamaño aprox. | Ventaja principal |
|---|---|---|---|
| **Triaje rápido y Orquestador** | `qwen3:8b` | ~5 GB | Rápido, JSON fiable, deja memoria libre |
| **Redacción de CV ATS y Cartas en español** | `gemma3:12b` | ~7–8 GB | Español natural y persuasivo |
| **Análisis de vacantes técnicas** | `qwen2.5-coder:14b` | ~9 GB | Excelente leyendo stacks técnicos |
| **Modo ultraligero 24/7** | `qwen3:4b` | ~2.5 GB | Mínimo impacto en RAM |

1. Asegúrate de tener Ollama corriendo (`ollama serve`) y descarga los modelos que necesites:
   ```bash
   ollama pull qwen3:8b
   ollama pull gemma3:12b
   ```
2. En **Modelos IA**, pulsa **Detectar modelos Ollama** para registrar automáticamente tus modelos locales con coste `0 USD`.

### Modelos en la Nube (Claude, Antigravity / Gemini, OpenAI-compatible)
- Puedes añadir tantos modelos como quieras indicando su identificador de modelo, endpoint, capacidades (`triage`, `deepAnalysis`, `cvGeneration`, `coverLetter`, `orchestrator`), precio por 1M tokens y clave API (almacenada en Keychain).
- Configura el **Presupuesto diario y mensual** en tokens y USD: cuando se alcance el límite de modelos no locales, el orquestador conmutará automáticamente al mejor modelo local disponible.
