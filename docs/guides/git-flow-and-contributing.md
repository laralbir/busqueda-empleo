# Flujo de Trabajo: SDD, TDD, Git Flow y Conventional Commits

## 1. Specification-Driven Development (SDD)
Toda nueva funcionalidad o cambio arquitectónico debe reflejarse primero en `docs/sdd/` antes de escribir código de producción.

## 2. Test-Driven Development (TDD)
1. Escribe pruebas unitarias deterministas y 100% offline en `Tests/<Modulo>Tests/` usando fixtures o mocks (`InMemorySecretStore`, `MockHTTPClient`, `MockLLMClient`).
2. Verifica que fallan o definen el contrato esperado.
3. Implementa el código mínimo y limpio para hacer pasar los tests.
4. Ejecuta `swift test` hasta obtener 0 fallos.

## 3. Git Flow
- `main`: Código estable y etiquetado para releases (`vX.Y.Z`).
- `develop`: Rama de integración continua.
- `feature/<nombre>`: Ramas de trabajo creadas desde `develop` y mergeadas de vuelta a `develop` mediante Pull Request.
- `release/<version>`: Rama de preparación de release desde `develop`, mergeada a `main` (donde se crea el tag `v<version>`) y posteriormente a `develop`.
- `hotfix/<nombre>`: Correcciones urgentes sobre `main`, mergeadas a `main` y `develop`.

## 4. Conventional Commits v1.0.0
El repositorio incluye `.githooks/commit-msg` (activar con `./scripts/setup-git-hooks.sh`), que exige el formato:

```text
<type>[optional (<scope>)][!]: <description>
```

Tipos permitidos: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.

## 5. Control de Versiones y Releases
- Seguimos **Versionado Semántico (SemVer)**: `MAJOR.MINOR.PATCH`.
- Al crear un tag `vX.Y.Z` en `main`, el workflow `.github/workflows/release.yml` compila el binario universal/arm64, genera `EmpleoRadar.app`, calcula `checksums.txt` y publica el Release en GitHub.
