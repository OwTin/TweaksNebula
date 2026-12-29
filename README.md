# TweaksNebula

**TweaksNebula** es una herramienta de optimización para Windows diseñada en **Rust** para mantener el programa lo más ligero posible y reducir al mínimo el consumo de recursos.

## ¿Qué hace el programa?
Ajusta la configuración del sistema y el registro de Windows para mejorar el rendimiento general del PC:

- **Energía y CPU:** activa planes de alto rendimiento para evitar caídas de frecuencia.
- **Juegos y GPU (HAGS / Game Mode):** prioriza el uso de gráficos y desactiva funciones pesadas como Game DVR.
- **Latencia y respuesta:** ajusta la prioridad de procesos en primer plano y desactiva el estrangulamiento energético (*Power Throttling*).
- **Privacidad y segundo plano:** reduce telemetría innecesaria, aplicaciones en segundo plano y efectos de transparencia.
- **Periféricos y pantalla:** optimiza la aceleración del mouse, teclas especiales y permite ajustar la saturación de color.
- **Aplicación ligera en Rust:** evita programas pesados y permite usar todas las optimizaciones desde un solo panel nativo.

## Instalación
Descarga y ejecuta `TweaksNebula-Setup.exe` (incluye acceso directo en el Escritorio y en el menú Inicio).

## ¿Quién soy?
Soy un desarrollador de programas un poco nuevo en este mundo, pero me defiendo bien y **con poco hago mucho** — creando herramientas rápidas, ligeras y con identidad propia.

## Compilación en Windows
```powershell
cargo build --release
```
