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

## 2. Modelos de IA, Roles Especializados y CLIs Locales

### Arquitectura Multi-Rol con Ollama (`qwen3:8b` + `bge-m3`, recomendado Apple Silicon 16 GB)
Para evitar cargar varios LLMs gigantes en memoria a la vez, EmpleoRadar permite asignar 4 roles especializados (también mediante las variables de entorno `EXTRACTION_MODEL`, `WRITING_MODEL`, `INTERVIEW_MODEL`, `EMBEDDING_MODEL`):

| Variable / Rol | Modelo Ollama por defecto | Tamaño aprox. | Función en EmpleoRadar |
|---|---|---|---|
| `EXTRACTION_MODEL` | `qwen3:8b` | ~5 GB | Parseo de CVs importados (`PDFKit`), triaje y extracción estructurada |
| `WRITING_MODEL` | `qwen3:8b` | ~5 GB | Redacción de CV ATS y carta de presentación |
| `INTERVIEW_MODEL` | `qwen3:8b` | ~5 GB | Preparación de entrevistas técnicas, STAR y negociación |
| `EMBEDDING_MODEL` | `bge-m3` | ~1.2 GB | Similitud semántica multilingüe (ES/EN) perfil ↔ oferta vía `/api/embed` |

1. Descarga ambos modelos recomendados en Ollama (~6.2 GB totales en memoria unificada):
   ```bash
   ollama pull qwen3:8b
   ollama pull bge-m3
   ```
2. En **Modelos IA**, pulsa **Preset `qwen3:8b` + `bge-m3`** para registrar ambos modelos y asignar automáticamente los 4 roles con coste `0 USD`.
3. También puedes añadir otros modelos locales especializados en Ollama (`gemma3:12b` para redacción en español, `qwen2.5-coder:14b` para perfiles muy técnicos, o `qwen3:4b` en modo ultraligero) y pulsar **Detectar Ollama Local**.
4. Usa el botón **Probar** en cada modelo (o **Probar Todos**) para comprobar al instante la conectividad, dimensionalidad de embeddings, sesión de CLI o API key y la latencia en milisegundos.

### Usar Antigravity CLI (`agy`) y Claude CLI (`claude`) SIN API Key
- **No existe una "API Key de Antigravity"**: Antigravity autentica con tu sesión local de Google en la aplicación y en el CLI `agy`.
- Si tienes **Antigravity CLI** (`~/.gemini/bin/agy`) o **Claude CLI** (`/opt/homebrew/bin/claude`) autenticados en tu Mac, ve a **Modelos IA -> Detectar CLIs (`agy` / `claude`)**: EmpleoRadar los ejecutará en modo no interactivo (`agy -p` / `claude -p`) reutilizando tu sesión local sin pedir API key.
- Puedes comprobar los modelos disponibles en `agy` ejecutando `agy models` en Terminal, o asignarlos directamente a roles como **Redacción (`WRITING_MODEL`)** o **Entrevista (`INTERVIEW_MODEL`)** manteniendo **Extracción (`EXTRACTION_MODEL`)** y **Embeddings (`EMBEDDING_MODEL`)** en Ollama local.

### APIs en la Nube con API Key (Opcional)
- **Gemini API**: si prefieres usar la API HTTP directa de Google sin el CLI `agy`, genera una Gemini API Key gratuita o de pago en [Google AI Studio](https://aistudio.google.com/apikey) y guárdala en Keychain al añadir el modelo **Gemini API (AI Studio)**.
- **Claude API** (`/v1/messages`) y **OpenAI-compatible** (`/v1/chat/completions`, `/v1/embeddings`): introduce tu clave API (guardada en Keychain), tarifas por 1M tokens y límites diarios/mensuales en **Presupuesto Nube**. Si se supera el límite, el orquestador hace fallback automático a Ollama local.
