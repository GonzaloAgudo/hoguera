# Hoguera

Consola de Firebase para Android, gratis y sin límites. Es una alternativa propia a Firelog.

## Qué hace

- **Proyectos** de una o varias cuentas de Google, con buscador y favoritos.
- **Firestore**: explorar, crear, editar y borrar documentos. Filtros guiados (campos y valores detectados), búsqueda en todos los campos y filtro tocando un campo.
- **Personas**: buscar por correo, nombre o UID con autocompletado. Relaciona correo → UID → fichas → todos sus datos (por ejemplo, sus calificaciones).
- **Authentication**: buscar, desactivar y borrar usuarios, y restablecer contraseñas.
- **Cloud Functions**: estado, errores de las últimas 24 h y logs.
- **Storage**: explorar, subir y borrar archivos, con vista previa.
- **Hosting**: despliegues, canales y restaurar versiones anteriores.
- **Realtime Database**, **Remote Config** (editar, publicar y versiones), **App Check** y **Extensions**.
- **Alertas** en segundo plano: usuarios nuevos, picos de registros, errores en funciones y su recuperación, y resumen semanal.

## Cómo funciona el inicio de sesión

Usa `google_sign_in` 7 con el permiso `cloud-platform` (y `firebase.database`). Los clientes OAuth están en el proyecto de Firebase `hoguera-consola-gav`:

- **Cliente Android**: paquete `com.gonzalo.hoguera` y SHA-1 del keystore de depuración de este ordenador.
- **Cliente web**: lo usa Credential Manager para elegir cuenta (`kWebClientId` en `lib/services/auth.dart`).

Si compilas con otro keystore, añade su SHA-1 en Firebase → Configuración del proyecto → app Android.

## Compilar e instalar

```bash
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```
