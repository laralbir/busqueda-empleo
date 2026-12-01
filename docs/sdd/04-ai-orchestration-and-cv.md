# SDD 04 — Orquestación Multi-LLM, Presupuesto de Tokens, CV ATS y Auto-Aplicación

## 1. Registro Ilimitado de Modelos IA y Proveedores CLI Locales
El usuario puede configurar tantos modelos (`LLMModelConfig`) como desee, sin límite de proveedores ni instancias:
- **Ollama (local)**: `http://localhost:11434`, autodetección de modelos instalados vía `GET /api/tags` (ej. `qwen3:8b`, `bge-m3`, `qwen2.5-coder:14b`), coste por token `0.0 USD` (`isLocal = true`).
- **Antigravity CLI (`agy`) — sin API Key**: proveedor `.antigravityCLI`. Ejecuta el binario local (`~/.gemini/bin/agy`) usando la sesión autenticada de Google del usuario en modo no interactivo:
  `agy -p --output-format text --disable-slash-commands --sandbox --print-timeout 180s [--model <id>] <prompt>`. No requiere API key en Keychain (`requiresAPIKey = false`).
- **Claude CLI (`claude`) — sin API Key**: proveedor `.claudeCLI`. Ejecuta el binario local (`/opt/homebrew/bin/claude`) usando la sesión local autenticada en modo no interactivo:
  `claude -p --output-format text --no-session-persistence --tools "" --system-prompt <sys> [--model <id>] <prompt>`. No requiere API key en Keychain (`requiresAPIKey = false`).
- **Claude API (Anthropic)**: `https://api.anthropic.com/v1/messages`, clave en Keychain, tarifas configurables por 1M tokens de entrada/salida.
- **Gemini API (Google AI Studio)**: API compatible Gemini (`generateContent`), clave API obtenida en Google AI Studio guardada en Keychain.
- **OpenAI-compatible**: Cualquier proveedor compatible con `/v1/chat/completions` y `/v1/embeddings` (OpenAI, Groq, Mistral, LM Studio, vLLM, etc.).

Cada modelo declara sus capacidades (`triage`, `extraction`, `deepAnalysis`, `cvGeneration`, `coverLetter`, `interviewPrep`, `embedding`, `orchestrator`), prioridad y precios por millón de tokens.

## 2. Roles Especializados (Multi-Rol) y Enrutamiento (`AIOrchestrator`)

`OrchestratorConfig` permite asignar un modelo explícito a cada uno de los 4 roles especializados (también configurables mediante variables de entorno al aplicar el preset):

| Rol (`AIModelRole`) | Variable de entorno | Tareas `AITaskType` enrutadas | Preset Ollama recomendado (M4 16 GB) |
|---|---|---|---|
| **Extracción / Triaje** | `EXTRACTION_MODEL` | `.triage`, `.extraction`, `.deepAnalysis` (primario) | `qwen3:8b` |
| **Redacción ATS** | `WRITING_MODEL` | `.cvGeneration`, `.coverLetter`, `.deepAnalysis` (secundario) | `qwen3:8b` |
| **Preparación Entrevistas** | `INTERVIEW_MODEL` | `.interviewPrep` | `qwen3:8b` |
| **Embeddings Semánticos** | `EMBEDDING_MODEL` | `.embedding` | `bge-m3` |

### Estrategias de Orquestación y Presupuesto
1. **Selección directa por rol**: Si el rol correspondiente a `task` tiene un `modelId` explícito y habilitado en `OrchestratorConfig`, el orquestador lo selecciona directamente verificando primero que cumple `localOnlyMode` y los límites de presupuesto nube; si el modelo asignado es no-local y el presupuesto está agotado (o `localOnlyMode = true`), hace **fallback automático** al mejor modelo local elegible (`isLocal == true`).
2. **`costAwareAuto` (por defecto cuando no hay modelo fijo para el rol)**:
   - Tareas ligeras (`triage`, `extraction`) -> prioriza modelos locales (`isLocal == true`).
   - Tareas complejas (`cvGeneration`, `coverLetter`, `deepAnalysis`, `interviewPrep`) -> usa el mejor modelo habilitado para la tarea dentro del presupuesto diario y mensual de tokens y coste USD.
3. **`llmDelegated`**:
   - Consulta al modelo orquestador designado pasándole la tarea y el estado de presupuestos; valida límites antes de ejecutar.
4. **Cero tokens en ofertas rechazadas**: Las ofertas descartadas por `RejectionCriteria` o empresa baneada nunca invocan modelos generativos ni de embeddings.

### Contabilidad (`TokenBudgetTracker`)
Cada llamada (incluida `.embedding`) registra en `token_usage_ledger`: `modelId`, `provider`, `taskType`, `inputTokens`, `outputTokens`, `estimatedCostUSD`, `isLocal`, `timestamp`. Los contadores diarios y mensuales restringen exclusivamente el consumo no-local (`isLocal == false`).

### Testeador de Modelos (`ModelHealthTester`)
Permite probar de forma individual o en lote secuencial (`testAll`, evitando cargar múltiples modelos Ollama en paralelo y saturar la RAM) cualquier modelo configurado:
- **Generativos / CLIs**: envía un prompt mínimo (`Responde únicamente con la palabra OK.`) verificando conectividad, binario CLI o clave API en Keychain, latencia en milisegundos y vista previa de respuesta.
- **Embeddings**: envía un texto corto a `/api/embed` o `/v1/embeddings` verificando que el vector devuelto no esté vacío y mostrando su dimensionalidad (ej. `1024 dimensiones` para `bge-m3`).
- Si un proveedor requiere API key y no está en Keychain, devuelve un fallo inmediato sin realizar llamadas de red.

## 3. Embeddings Semánticos, Viabilidad, Entrevistas y CV / Carta ATS

1. **Matching Semántico (`EmbeddingService`)**:
   - Utiliza `POST /api/embed` de Ollama (con fallback legacy `/api/embeddings`) o `/v1/embeddings` de OpenAI-compatible para vectorizar el perfil (`CandidateProfile`) y la oferta (`JobOffer`).
   - Calcula la **similitud coseno** acotada en `[0, 1]` y la normaliza a `semanticScore` (`0–100`), persistido en SQLite (`offers.semantic_score`) cuando la oferta supera las reglas de filtro y rechazo.
2. **`OfferEvaluator`**: Analiza la oferta (solo si **no** fue rechazada por `RejectionCriteria` ni empresa baneada) frente al `CandidateProfile` y devuelve `viabilityScore` (0–100), `isViable`, `strengths`, `gaps`, `atsKeywords` y resumen.
3. **`ATSCVGenerator`**:
   - Adapta el resumen profesional, reordena y destaca logros reales de la experiencia del candidato, alinea habilidades y proyectos con las `atsKeywords` de la oferta y redacta una carta de presentación personalizada incorporando `contactSchedule` cuando está configurado.
   - **Regla de veracidad**: prohíbe inventar empresas, títulos o años de experiencia no presentes en `CandidateProfile`.
4. **`InterviewPrepGenerator`**:
   - Enrutado a `INTERVIEW_MODEL` (`.interviewPrep`), genera una guía estructurada (`InterviewPrepGuide`, persistida en `interview_preps`) con preguntas técnicas específicas del stack de la vacante, preguntas conductuales STAR, preguntas inteligentes para hacer a la empresa, consejos para mitigar brechas detectadas y pautas de negociación salarial.
5. **`ProfileCVImporter`**:
   - Extrae texto de **PDF** (`PDFKit`), **Markdown** o **texto plano** y lo parsea usando el rol `EXTRACTION_MODEL` (`.extraction`), con fallback heurístico offline cuando no hay modelos configurados.
6. **Exportación Multi-Formato (`ATSPDFRenderer`)**:
   - **PDF ATS-friendly** nativo con `CoreText` + `CGPDFContext`, más **Markdown (`.md`)** y **HTML (`.html`)**.

## 4. Análisis de Riesgo y Aplicación Asistida Segura (`AutoApplyRiskAnalyzer` + `AssistedApplicationService`)

Antes de permitir o sugerir una aplicación automática o asistida, se clasifica el riesgo en 4 niveles:

| Nivel | Criterio | Política |
|---|---|---|
| `low` | Canal oficial soportado (API oficial con OAuth o envío directo `mailto:`), viabilidad IA >= umbral, sin preguntas abiertas ni retos anti-bot, salario conocido dentro de rango. | Elegible para envío automático (si el usuario habilita explícitamente auto-apply) o envío directo confirmado. |
| `medium` | Formulario ATS estándar externo sin CAPTCHA pero con campos potencialmente ambiguos. | Preparar paquete (`ApplicationDraft` con CV PDF + carta) y requerir confirmación del usuario. |
| `high` | Falta salario, empresa prioritaria/sensible, baja coincidencia de requisitos o formulario complejo. | Bloqueado para auto-apply; solo aplicación manual asistida. |
| `prohibited` | Portal con CAPTCHA / anti-bot (ej. LinkedIn/Indeed), preguntas abiertas obligatorias, o política del usuario desactivada. | Terminantemente prohibida la automatización; nunca se intenta saltar anti-bot. |

Flujo de **Aplicación Asistida**:
- Genera el PDF ATS en `exports/` y crea un `ApplicationDraft` en cola de confirmación (`pendingApproval`) con asunto, cuerpo (incluyendo `contactSchedule`) y evaluación de riesgo.
- Si el canal es `emailDirect`, abre borrador `mailto:` y revela el PDF en Finder.
- Si el canal es `officialAPI` (InfoJobs OAuth2) y el usuario confirma explícitamente, envía la candidatura a `POST /api/4/offer/{id}/application` y marca la oferta como aplicada.
