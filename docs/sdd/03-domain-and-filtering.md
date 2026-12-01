# SDD 03 — Modelo de Dominio, Criterios de Búsqueda y Reglas de Rechazo

## 1. Entidades Principales (`EmpleoCore`)

### 1.1 `JobOffer`
Representa una oferta de empleo normalizada procedente de cualquier portal o importación manual:
- Identificación: `id` (`UUID`), `portal` (`PortalSource`), `externalId`, `url` (`URL`).
- Contenido: `title`, `company`, `location`, `latitude`, `longitude`, `workMode` (`onsite`, `hybrid`, `remote`, `unknown`), `salaryMinEUR`, `salaryMaxEUR`, `salaryPeriod` (`annual`, `monthly`, `hourly`), `requiredLanguages: [LanguageRequirement]`, `benefits: [String]`, `description`, `requirements: [String]`, `publishedAt`, `fetchedAt`.
- Gestión del usuario y del motor:
  - `status: OfferStatus` (`new`, `seen`, `saved`, `applied`, `rejected`).
  - `isViewed: Bool`, `isApplied: Bool`, `appliedAt: Date?`.
  - `rejectionReasons: [String]` (motivos por los que la oferta fue rechazada automática o manualmente).
  - `viabilityScore: Double?` (0–100), `aiViabilitySummary: String?`.

### 1.2 `CandidateProfile`
Perfil completo editable desde la GUI y utilizado tanto en el filtrado como en la generación de CVs y cartas:
- `fullName`, `headline`, `email`, `phone`, `location`, `contactSchedule` (horario preferido de contacto, ej. `"L–V 18:00–20:30"`), `summary`.
- Enlaces: `personalWebsite`, `portfolioURL`, `linkedInURL`, `gitHubURL`.
- Trayectoria: `experiences: [WorkExperience]`, `education: [EducationItem]`, `skills: [SkillItem]`, `languages: [LanguageRequirement]`, `projects: [PortfolioProject]`.

### 1.2.1 `ApplicationDraft` (Aplicación Asistida)
Representa un borrador de candidatura preparado antes del envío confirmado por el usuario:
- `id`, `offerId`, `offerTitle`, `company`, `channel` (`ApplicationChannel`), `recipientEmail`, `subject`, `body` (incluye carta + `contactSchedule`), `attachmentPDFPath`, `infoJobsOfferId`, `riskAssessment`, `status` (`pendingApproval`, `sent`, `cancelled`), `createdAt`, `sentAt`.

### 1.3 `SearchCriteria` (Criterios Positivos + Reglas de Rechazo)
Combina **lo que el candidato busca** con **reglas explícitas de rechazo automático**:

#### A. Criterios Positivos
- `targetRoles: [String]`: Puestos o cargos deseados (ej. `"Senior iOS Developer"`, `"Backend Swift"`).
- `requiredKeywords: [String]` y `preferredKeywords: [String]`.
- `minSalaryEUR: Int?`, `maxSalaryEUR: Int?`, `includeUnknownSalary: Bool`.
- `allowedWorkModes: Set<WorkMode>` (`onsite`, `hybrid`, `remote`).
- `locationQuery: String?`, `radiusKm: Double` (por defecto `30 km`).
- `candidateLanguages: [LanguageRequirement]`: Idiomas dominados por el candidato con su nivel CEFR (`A1`..`C2`).
- `desiredBenefits: [String]` (ej. `"seguro médico"`, `"cheque restaurante"`, `"horario flexible"`, `"formación"`).

#### B. Reglas de Rechazo (`RejectionCriteria`)
Permite **rechazar automáticamente** cualquier oferta que cumpla alguno de los siguientes criterios negativos, marcándola con `status = .rejected` y almacenando todos los `rejectionReasons`:
1. **Empresas baneadas (`bannedCompanies`)**: Coincidencia insensible a mayúsculas, acentos y sufijos societarios (`S.L.`, `S.A.`, `SLU`, etc.).
2. **Cargos / Puestos rechazados (`excludedRoles`)**: Coincidencia en el título de la oferta (ej. `"Becario"`, `"Junior"`, `"Comercial"`, `"Consultor SAP"`).
3. **Idiomas rechazados (`excludedLanguages: [LanguageExclusion]`)**:
   - Cada regla indica `language` (ej. `"Alemán"`, `"Francés"`, `"Catalán"`, `"Inglés"`) y `rejectAtOrAboveLevel: LanguageLevel?`.
   - Si `rejectAtOrAboveLevel` es `nil`, se rechaza cualquier oferta que requiera ese idioma en cualquier nivel.
   - Si tiene nivel (ej. `C2` para Inglés), rechaza ofertas que pidan `Inglés >= C2` mientras permite `Inglés B2` o `C1`.
   - Además, cuando una oferta exige un idioma en un nivel superior al que declara el candidato (si `rejectIfLanguageExceedsCandidate == true`), también puede rechazarse automáticamente.
4. **Palabras clave rechazadas (`excludedKeywords`)**: Coincidencia en título, descripción o requisitos (ej. `"guardias 24x7"`, `"COBOL"`, `"sin remunerar"`).
5. **Modalidades rechazadas (`excludedWorkModes: Set<WorkMode>`)**: Ej. rechazar `onsite` (100% presencial).
6. **Ubicaciones rechazadas (`excludedLocations: [String]`)** o distancia superior a `maxAllowedDistanceKm` para ofertas no remotas.
7. **Salario por debajo de umbral de rechazo (`rejectBelowSalaryEUR: Int?`)** y `rejectIfSalaryMissing: Bool`.

## 2. Motor de Evaluación (`OfferFilterEngine`)

1. **Fase 1 — Comprobación de rechazo (prioritaria)**:
   - Evalúa `bannedCompanies` y todas las reglas de `RejectionCriteria`.
   - Si se dispara al menos una regla, `FilterMatchResult.isRejected = true`, `matches = false`, `score = 0` y se rellenan todos los `rejectionReasons`.
   - **Garantía de ahorro de tokens**: el daemon y el orquestador IA **nunca envían ofertas rechazadas a ningún LLM**, garantizando `0` tokens consumidos en ofertas descartadas.
2. **Fase 2 — Puntuación y encaje positivo**:
   - Evalúa puesto/keywords, modalidad, distancia geográfica en España mediante `SpainGeoDatabase` (tabla de 50+ ciudades/provincias españolas y fórmula Haversine), rango salarial en EUR (normalizando salario mensual/horario a anual si procede), idiomas CEFR y beneficios.
   - Calcula un `matchScore` determinista de `0` a `100` junto con `positiveReasons` y `warnings`.
3. **Acción manual**: El usuario también puede rechazar manualmente cualquier oferta desde la GUI (`markRejected`) o restaurar una oferta rechazada (`restoreRejected`).
