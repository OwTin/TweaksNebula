# TweaksNebula

> **Optimización y ajustes de Windows en un panel nativo escrito en Rust.**

**TweaksNebula** empaqueta tu panel de optimización en una aplicación nativa y ligera con **Rust** (`tao` + `wry` sobre **WebView2**), sin abrir ventanas de consola ni pestañas del navegador.

## Características
- **Aplicación nativa en Rust** con ventana propia e icono cósmico HD incrustado.
- **Panel visual completo** con optimizaciones de rendimiento, energía, HAGS/Game Mode, telemetría, latencia, mouse y saturación de color.
- **Instalador Setup en español** (`TweaksNebula-Setup.exe`) con acceso directo en el Escritorio y menú Inicio.

## ¿Quién soy?
Soy un desarrollador de programas un poco nuevo en este mundo, pero me defiendo bien y **con poco hago mucho** — creando herramientas rápidas, ligeras y con identidad propia.

## Compilación en Windows
```powershell
cargo build --release
```
El binario optimizado se genera en `target\release\tweaks-nebula.exe`.
