# Guía de Instalación y Actualizaciones

## 1. Requisitos del Sistema
- macOS 14 (Sonoma) o superior (optimizado para Apple Silicon `arm64`).
- Opcional para IA local gratuita: [Ollama](https://ollama.com/) instalado y ejecutándose en `http://localhost:11434`.
- Para compilar desde código fuente: Xcode 16+ / Swift 6.0+.

## 2. Instalación desde GitHub Releases
1. Descarga `EmpleoRadar-vX.Y.Z-macos-arm64.zip` y `checksums.txt` desde la sección [Releases](https://github.com/laralbir/busqueda-empleo/releases) del repositorio.
2. Verifica la integridad del archivo descargado:
   ```bash
   shasum -a 256 -c checksums.txt
   ```
3. Descomprime el ZIP y mueve `EmpleoRadar.app` a `/Applications/`.
4. Dado que los builds comunitarios usan firma ad-hoc sin certificado Apple Developer ID, la primera vez que abras la app desde Finder puede requerir **clic derecho -> Abrir** (o `xattr -dr com.apple.quarantine /Applications/EmpleoRadar.app`).

## 3. Compilación Local y Empaquetado
```bash
git clone https://github.com/laralbir/busqueda-empleo.git
cd busqueda-empleo
./scripts/setup-git-hooks.sh
swift test
./scripts/package-app.sh 0.1.0
```
Esto generará `dist/EmpleoRadar.app`, `dist/EmpleoRadar-v0.1.0-macos-arm64.zip` y `dist/checksums.txt`.

## 4. Actualización Automática desde la App
Dentro de **EmpleoRadar**, abre la sección **Actualizaciones**:
- Pulsa **Buscar actualizaciones** para consultar el último release en GitHub.
- Si existe una versión superior, podrás revisar sus notas y pulsar **Descargar e instalar actualización**.
- EmpleoRadar descarga el paquete, verifica el hash **SHA-256** contra `checksums.txt` y sustituye el bundle `.app` de manera segura.
