# SDD 04 — Orquestación Multi-LLM, Presupuesto de Tokens, CV ATS y Auto-Aplicación

## 1. Registro Ilimitado de Modelos IA
El usuario puede configurar tantos modelos (`LLMModelConfig`) como desee, sin límite de proveedores ni instancias:
- **Ollama (local)**: `http://localhost:11434`, autodetección de modelos instalados vía `GET /api/tags` (ej. `qwen2.5-coder:14b`), coste por token `0.0 USD` (`isLocal = true`).
- **Claude (Anthropic)**: `https://api.anthropic.com/v1/messages`, clave en Keychain, tarifas configurables por 1M tokens de entrada/salida.
- **Antigravity / Gemini**: API compatible Gemini (`generateContent`) o endpoint configurable de Antigravity, clave en Keychain.
- **OpenAI-compatible**: Cualquier proveedor compatible con `/v1/chat/completions` (OpenAI, Groq, Mistral, LM Studio, vLLM, etc.).

Cada modelo declara sus capacidades (`triage`, `deepAnalysis`, `cvGeneration`, `coverLetter`, `orchestrator`), prioridad y precios por millón de tokens.

## 2. Modelo Orquestador y Control de Tokens (`AIOrchestrator`)

El sistema soporta dos estrategias de orquestación (`OrchestratorConfig`):
1. **`costAwareAuto` (por defecto)**:
   - Tareas ligeras (`triage`) -> prioriza modelos locales (`isLocal == true`).
   - Tareas complejas (`cvGeneration`, `coverLetter`, `deepAnalysis`) -> usa el mejor modelo habilitado para la tarea si está dentro del presupuesto diario y mensual de tokens y coste USD.
   - Si el presupuesto nube está agotado (o el usuario activa *"Solo modelos locales"*), realiza **fallback automático** al mejor modelo local disponible.
2. **`llmDelegated`**:
   - Consulta a un modelo designado como **orquestador** pasándole la tarea, la complejidad estimada y el estado actual de presupuestos por proveedor/día/mes.
   - El orquestador responde en JSON estructurado qué `modelId` usar; el motor valida que dicho modelo no exceda el presupuesto no-local antes de ejecutar la llamada (aplicando fallback a local si es necesario).

### Contabilidad (`TokenBudgetTracker`)
Cada llamada registra en `token_usage_ledger`: `modelId`, `provider`, `taskType`, `inputTokens`, `outputTokens`, `estimatedCostUSD`, `isLocal`, `timestamp`. Los contadores diarios y mensuales restringen exclusivamente el consumo no-local (`isLocal == false`).

## 3. Análisis de Viabilidad y Generación de CV / Carta ATS

1. **`OfferEvaluator`**: Analiza la oferta (solo si **no** fue rechazada por `RejectionCriteria` ni empresa baneada) frente al `CandidateProfile` y devuelve:
   - `viabilityScore` (0–100) y `isViable: Bool` (configurable por umbral mínimo).
   - `strengths`, `gaps`, `atsKeywords` y recomendación razonada.
2. **`ATSCVGenerator`**:
   - Adapta el resumen profesional, reordena y destaca logros reales de la experiencia del candidato, alinea habilidades y proyectos con las `atsKeywords` de la oferta y redacta una carta de presentación personalizada en el idioma requerido por la vacante, incorporando de forma natural el **horario de contacto (`contactSchedule`)** cuando está configurado.
   - **Regla de veracidad**: las instrucciones del prompt y la validación posterior prohíben inventar empresas, títulos o años de experiencia no presentes en `CandidateProfile`.
3. **`ProfileCVImporter`**:
   - Extrae texto de un CV existente en formato **PDF** (`PDFKit`), **Markdown** o **texto plano** y genera un `CandidateProfile` estructurado mediante `AIOrchestrator` (con fallback heurístico offline cuando no hay modelos configurados).
4. **Exportación Multi-Formato (`ATSPDFRenderer`)**:
   - **PDF ATS-friendly** generado nativamente con `CoreText` + `CGPDFContext` (A4, tipografía limpia sin tablas complejas ni columnas que rompan parsers ATS, texto 100% seleccionable e indexable, incluyendo datos y horario de contacto en cabecera).
   - **Markdown (`.md`)** y **HTML (`.html`)** listos para edición o copia directa.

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
