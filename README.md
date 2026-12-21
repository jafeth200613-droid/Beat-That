# Beat That

Aplicación Flutter para leer con la cámara cartas en inglés o francés y mostrar
su texto en español. El OCR de ML Kit y las cartas de ejemplo se procesan
localmente; la comprobación opcional de actualizaciones usa GitHub Releases y
solo necesita internet para consultar o descargar una actualización.

## Ejecutar

```bash
flutter pub get
flutter run
```

## APK para Android

```bash
flutter build apk --release
```

El APK se genera en `build/app/outputs/flutter-apk/app-release.apk`. Para
actualizar desde GitHub, publica un release con una etiqueta semántica (por
ejemplo, `v1.0.0`) y adjunta el APK firmado con el mismo certificado y el mismo
identificador de aplicación que las instalaciones existentes.
