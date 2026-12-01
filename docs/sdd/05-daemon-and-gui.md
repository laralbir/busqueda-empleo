# SDD 05 — Daemon, Planificación, GUI macOS y Actualizaciones GitHub

## 1. Daemon (`empleo-daemon` y `EmpleoDaemonCore`)

### 1.1 Estados del Daemon
- `stopped`: Proceso detenido.
- `running`: Activo esperando la siguiente ejecución programada.
- `paused`: Proceso vivo y escuchando por IPC, pero el planificador no lanza pasadas automáticas hasta reanudar.
- `runningPass`: Ejecutando una pasada de recolección, filtrado/rechazo y análisis IA.
- `error`: Fallo recuperable reportado en la última ejecución.

### 1.2 Planificación Configurable (`DaemonScheduleMode`)
- **Modo intervalo (`interval`)**: Ejecutar cada *N* minutos (ej. cada `60` o `240` minutos).
- **Modo horario fijo (`fixedTimes`)**: Lista de horas `HH:mm` (ej. `09:00`, `14:00`, `19:00`) y conjunto de días de la semana activos (`L..D`).
- `ScheduleCalculator` determina de forma determinista el próximo `Date` de ejecución.

### 1.3 Flujo de cada Pasada
1. Cargar criterios, reglas de rechazo, empresas baneadas, perfil, modelos y presupuestos desde `EmpleoRepository`.
2. Consultar portales habilitados mediante `PortalAggregator` y deduplicar ofertas.
3. Evaluar cada oferta nueva con `OfferFilterEngine`:
   - Si cumple alguna regla de `RejectionCriteria` o empresa baneada -> guardar como `.rejected` con `rejectionReasons` (**0 llamadas LLM**).
   - Si encaja positivamente -> guardar como `.new` y, si supera el umbral mínimo y está activado el análisis automático, analizar con `AIOrchestrator`.
   - Si es viable y está activada la auto-generación -> generar CV ATS + carta + evaluación de riesgo de auto-aplicación.
4. Persistir resultados y emitir logs estructurados.

### 1.4 Ejecución Independiente, Control desde GUI y `LaunchAgent`
- **Independencia total del ciclo de vida de la GUI**: El daemon `empleo-daemon` ignora `SIGHUP` y se lanza desacoplado de la aplicación gráfica (sesión independiente vía `nohup` o `launchctl` con `~/Library/LaunchAgents/com.laralbir.busqueda-empleo.daemon.plist`). **Cerrar la GUI (`Cmd+Q`) nunca detiene el daemon**, y al volver a abrir `EmpleoRadar.app` la interfaz lee `daemon-runtime.json` y se reconecta automáticamente vía IPC local.
- La GUI puede **Iniciar**, **Pausar**, **Reanudar**, **Parar**, **Reiniciar** y **Ejecutar pasada ahora** en cualquier momento.
- **Notificaciones nativas macOS**: Si `notifyOnHighViability` está activo, el daemon notifica al usuario cuando una nueva oferta supera `highViabilityNotificationThreshold` (mediante `UNUserNotificationCenter` en contexto `.app` o `osascript display notification` en modo headless).

## 2. Interfaz Gráfica Nativa macOS (`EmpleoRadarApp`)

Construida íntegramente en **SwiftUI** con soporte de **MenuBarExtra** e icono nativo `AppIcon.icns`:
1. **Ofertas**: Listado maestro-detalle con filtros (`Todas`, `Nuevas`, `Vistas`, `Guardadas`, `Aplicadas`, `Rechazadas`), búsqueda de texto, badges de modalidad/salario/viabilidad/rechazo, botones para marcar vista, marcar aplicada, rechazar/restaurar, banear empresa, analizar con IA, generar CV/carta, evaluar auto-aplicación e importar oferta manual.
2. **CVs y Cartas**: Visor por oferta, pestañas (CV / Carta / Keywords ATS / Riesgo Auto-Apply), exportación a PDF ATS / Markdown / HTML y panel de **Aplicación Asistida** (borradores en cola de confirmación, envío `mailto:` y envío OAuth2 InfoJobs).
3. **Perfil**: Editor completo de datos personales, **horario de contacto**, resumen, **web personal**, **portfolio**, GitHub, LinkedIn, experiencia, habilidades, formación, idiomas CEFR, proyectos e **importación directa desde un CV existente (PDF/MD/TXT)**.
4. **Criterios y Portales**:
   - Criterios positivos (sueldo EUR, idiomas CEFR, puesto, ubicación en España + slider de radio en km, presencial/remoto/híbrido, beneficios).
   - **Reglas de rechazo** (cargos rechazados, idiomas rechazados + nivel, palabras clave rechazadas, modalidades rechazadas, ubicaciones rechazadas, salario mínimo de rechazo, rechazar sin salario).
   - **Empresas baneadas**.
   - Activación, paginación y credenciales (Keychain, incluido OAuth2 de InfoJobs) de portales de España (con fallback HTML y extracción de beneficios).
5. **Modelos IA**: Alta/edición/eliminación ilimitada de modelos, autodetección de Ollama local, configuración de orquestador (`costAwareAuto` / `llmDelegated`), límites diarios/mensuales de tokens y USD para modelos no locales, y panel de consumo.
6. **Daemon**: Controles Iniciar / Pausar / Reanudar / Parar / Reiniciar / Pasada ahora, indicador de ejecución independiente en segundo plano, editor de planificación, configuración de notificaciones macOS, switch de arranque automático (`LaunchAgent`) y visor de logs en vivo.
7. **Actualizaciones**: Comprobación frente a `https://api.github.com/repos/laralbir/busqueda-empleo/releases/latest`, notas de versión, descarga, verificación SHA-256 contra `checksums.txt` e instalación guiada/automática del bundle `.app`.

## 3. Empaquetado y Actualizaciones vía GitHub Releases
- Cada release publica `EmpleoRadar-v<SEMVER>-macos-arm64.zip` y `checksums.txt`.
- `GitHubReleaseUpdater` compara versiones SemVer, descarga el ZIP en un directorio temporal seguro, verifica su hash SHA-256 con `CryptoKit`, extrae el `.app` y reemplaza la aplicación instalada de forma atómica relanzándola cuando procede.
