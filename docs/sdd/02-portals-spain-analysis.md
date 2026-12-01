# SDD 02 — Análisis de Portales de Empleo en España

## 1. Objetivo
Evaluar los principales portales de empleo utilizados en España para determinar qué plataformas ofrecen **API pública oficial**, cuáles permiten **extracción web respetuosa sin login (JSON-LD / HTML público)** y cuáles imponen **restricciones anti-bot** que requieren estrategias alternativas seguras.

## 2. Matriz Comparativa de Portales en España

| Portal | Enfoque en España | API Pública Oficial | Estrategia en EmpleoRadar | Autenticación / Requisitos |
|---|---|---|---|---|
| **InfoJobs** | Líder generalista y tech en España | **Sí** (`api.infojobs.net/api/9/offer`) | **Nivel 1 — API REST oficial** | `Client ID` + `Client Secret` (Basic Auth en búsqueda; OAuth2 para candidatura) |
| **Adzuna España** | Agregador masivo ES (`es`) | **Sí** (`api.adzuna.com/v1/api/jobs/es/search`) | **Nivel 1 — API REST oficial** | `app_id` + `app_key` gratuitos |
| **Jooble España** | Agregador ES (`es.jooble.org`) | **Sí** (`POST https://es.jooble.org/api/{key}`) | **Nivel 1 — API REST oficial** | API Key gratuita para `es.jooble.org` |
| **Remotive** | Remoto internacional (filtro ES/EU/Worldwide) | **Sí** (`remotive.com/api/remote-jobs`) | **Nivel 1 — API abierta sin clave** | Sin credenciales (funciona de inmediato) |
| **Arbeitnow** | Tech Europa / Remoto / España | **Sí** (`arbeitnow.com/api/job-board-api`) | **Nivel 1 — API abierta sin clave** | Sin credenciales (funciona de inmediato) |
| **Tecnoempleo** | Portal tech líder en España | No pública | **Nivel 2 — Extractor HTML / JSON-LD `JobPosting`** | Pública sin login; rate limit >= 2s |
| **Manfred** | Boutique tech España | No pública | **Nivel 2 — Extractor HTML / JSON-LD** | Pública sin login; rate limit >= 2s |
| **Infoempleo** | Generalista España | No pública | **Nivel 2 — Extractor HTML / JSON-LD** | Pública sin login; rate limit >= 2s |
| **Servidores MCP (`PortalSource.mcp`)** | Indeed MCP, Adzuna MCP, JobSpy MCP, InfoJobs/Tecnoempleo MCP | **Protocolo estándar MCP (JSON-RPC 2.0)** | **Nivel 1B — Cliente MCP (`streamableHTTP` / `stdio`)** | Endpoint remoto (Bearer opcional en Keychain) o binario local |
| **LinkedIn / Indeed ES / Glassdoor** | Redes y metabuscadores | Restringida a partners B2B | **Nivel 3 — Importación manual + agregación vía Adzuna/Jooble/MCP oficial** | Sin scraping ni evasión anti-bot |

## 3. Detalles de Implementación por Nivel

### Nivel 1: APIs Públicas Oficiales y Abiertas
1. **InfoJobs (`InfoJobsConnector`)**:
   - Endpoint: `GET https://api.infojobs.net/api/9/offer`
   - Parámetros soportados: `q`, `province`, `teleworking` (`solo-teletrabajo`, `teletrabajo-posible`, `trabajo-solo-presencial`), `salaryMin`, `maxResults`, `page`.
   - Cabeceras: `Authorization: Basic base64(clientId:clientSecret)` y `Accept: application/json`.
2. **Adzuna España (`AdzunaConnector`)**:
   - Endpoint: `GET https://api.adzuna.com/v1/api/jobs/es/search/1`
   - Parámetros: `app_id`, `app_key`, `what`, `where`, `salary_min`, `results_per_page`, `content-type=application/json`.
   - Proporciona `latitude`/`longitude` útiles para el filtro por radio geográfico en España.
3. **Jooble España (`JoobleConnector`)**:
   - Endpoint: `POST https://es.jooble.org/api/{apiKey}`
   - Cuerpo JSON: `{"keywords": "...", "location": "...", "salary": ...}`.
4. **Remotive y Arbeitnow (`RemotiveConnector`, `ArbeitnowConnector`)**:
   - Activos por defecto sin necesidad de configurar credenciales.
   - Filtran localmente ofertas cuyo `candidate_required_location` o `location` incluya España, Europa, EMEA o Worldwide.

### Nivel 2: Extracción Respetuosa (Tecnoempleo, Manfred, Infoempleo)
- Consulta únicamente listados públicos sin autenticación.
- Prioriza bloques estándar `<script type="application/ld+json">` con esquema `schema.org/JobPosting`, que son datos estructurados publicados explícitamente para indexadores, con fallback a selectores HTML estables.
- Aplica pausas configurables (`>= 2 segundos` entre peticiones en producción, `0 ms` en tests unitarios con fixtures mockeados) y `User-Agent` transparente identificando a EmpleoRadar.
- Si un portal responde HTTP `403`/`429` o muestra un reto anti-bot, el conector registra el evento y aborta la petición sin reintentar ni intentar evadir la protección.

### Nivel 3: Portales con Protección Anti-Bot (LinkedIn, Indeed España, Glassdoor)
- Estos portales prohíben explícitamente la extracción automatizada no autorizada y emplean sistemas anti-bot / CAPTCHA.
- **EmpleoRadar prohíbe cualquier evasión de CAPTCHA o anti-bot**.
- Alternativas implementadas:
  1. Muchas vacantes de empresas españolas en Indeed o LinkedIn aparecen indexadas legalmente a través de **Adzuna** y **Jooble**.
  2. El módulo `ManualOfferImporter` permite al usuario pegar en la GUI el texto de la oferta o su bloque JSON-LD/HTML para guardarla, filtrarla y generar CV/carta con el mismo flujo.

## 4. Servidores MCP de Portales de Empleo (`MCPPortalConnector`)
EmpleoRadar implementa un cliente nativo **Model Context Protocol (JSON-RPC 2.0)** compatible con:
- **Transporte `streamableHTTP`**: Servidores MCP remotos (por ejemplo **Indeed MCP**, gateways **Apify MCP** para InfoJobs/Tecnoempleo o servidores corporativos HTTPS) con Bearer token opcional en Keychain.
- **Transporte `stdio`**: Servidores MCP locales ejecutados bajo demanda (por ejemplo `adzuna-mcp`, `jobspy-mcp`, servidores Python/Node locales).
- **Flujo estándar**: `initialize` -> `tools/list` (autodescubrimiento de herramientas desde la GUI) -> `tools/call` enviando los criterios de búsqueda (`query`, `location`, `country`, `salary_min`) y normalizando la salida JSON/texto a `[JobOffer]` con extracción automática de salarios, modalidad y beneficios.

## 5. Deduplicación, Paginación y Tolerancia a Fallos
- `PortalSettings.maxPages` permite recorrer múltiples páginas en conectores paginados (InfoJobs, Adzuna, Jooble, Tecnoempleo).
- `PortalAggregator` ejecuta todos los conectores habilitados (incluyendo servidores MCP) en paralelo usando `TaskGroup`.
- El fallo de un portal o servidor MCP devuelve un informe de error aislado sin abortar el resto.
- `OfferDeduplicator` deduplica primero por `(portal, externalId)` y luego por `(empresa, título)` conservando la oferta más rica.
