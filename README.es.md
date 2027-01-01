<p align="center">
  <img src="android/app/src/main/res/drawable-nodpi/ic_launcher_art.png" width="112" alt="Icono de HolyBeans">
</p>
<h1 align="center">HolyBeans</h1>
<p align="center">Tu café, desde el primer grano hasta el último sorbo.</p>
<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.caffeinateddev.holybeans">Disponible en Google Play</a> ·
  <a href="https://holybeans.jacortes.me/es/docs/">Guía de uso</a> ·
  <a href="https://holybeans.jacortes.me/es/home/">Web</a> ·
  <a href="README.md">English</a>
</p>
<p align="center">
  <a href="https://github.com/Mancuerna/holybeans-public/actions/workflows/ci.yml"><img src="https://github.com/Mancuerna/holybeans-public/actions/workflows/ci.yml/badge.svg" alt="Estado de CI"></a>
  <img src="https://img.shields.io/badge/platform-Android-3DDC84" alt="Plataforma: Android">
  <img src="https://img.shields.io/badge/built_with-Flutter-02569B" alt="Desarrollado con Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-blue" alt="Licencia: GPL-3.0-only"></a>
</p>

HolyBeans es un diario para quienes disfrutan preparando, probando y aprendiendo
sobre café. Reúne tus granos, recetas, equipo y notas de cata para volver a esas
tazas que te gustaron y prepararlas de nuevo.

El diario vive en tu dispositivo. No necesitas una cuenta para usarlo. Las copias
en Google Drive y las conexiones con dispositivos son opcionales.

## De los granos a la taza

- **Perfiles de extracción:** crea curvas de flujo en taza, presión o ambas desde Equipo o desde un tiro guardado. Edítalas por puntos, guarda favoritos y úsalas en el asistente con un reloj común. Gira el móvil o pulsa el botón de ampliar para seguir la guía en horizontal. Al detener el cronómetro, pulsa «Volver al tiro» para revisar y guardar la preparación. Puedes compartirlas como JSON. La biblioteca y la referencia usada en cada tiro se incluyen en el backup.
- **Tus cafés:** tostadores, orígenes, fechas de tueste, existencias y porciones congeladas.
  Pulsa **Disponible** en Inicio para estimar cuánto te durará el café.
  Elige 7 o 30 días completos, incluye el congelado si quieres y desliza
  el dedo por la gráfica para consultar cuánto quedaría en una fecha.
  La media incluye los días sin preparaciones desde tu primer registro.
- **Tus recetas:** espresso y filtro con dosis, bebida, molienda, temperatura, tiempo,
  valoraciones y notas. Repite una preparación o compara tus experimentos.
  Filtra el historial por método o accesorios registrados por separado, o
  combínalos para encontrar preparaciones con todos los accesorios elegidos.
  Guarda el peso del portafiltro con su cesta y resta la tara para rellenar la
  dosis de espresso, a mano o desde una báscula conectada.
- **Durante la preparación:** temporizadores, planes de vertido, curvas y conexión
  opcional con básculas y sensores de presión. En espresso y filtro, amplía la
  gráfica de la báscula para ver el tiempo, el peso y el caudal en horizontal.
  En Ajustes → Preparación y diario → Gráfica a pantalla completa puedes elegir
  si la amplías a mano, al girar el móvil o al iniciar la extracción. Con el
  giro automático de Android activado, el modo por giro vuelve al formulario
  al poner el móvil en vertical.
  Con reparto de agua, se resalta el siguiente bloom o vertido y se indica
  cuánta agua falta. Si el peso se mantiene estable tres segundos al alcanzar
  el objetivo, se estima el tiempo de drenaje desde el inicio de esa pausa.
  Puedes volver al formulario sin interrumpir la grabación.
- **Cata y cafeterías:** notas personales, visitas a cafeterías y estadísticas de tus hábitos.
- **Tu equipo:** molinos, cafeteras, herramientas y recetas de agua. Comparte fichas
  de cafés y preparaciones o imprime etiquetas con impresoras compatibles.
  En Equipo → Métodos → ⋮ → Mantenimiento puedes programar avisos por días o
  preparaciones para cada método de espresso y registrar las tareas realizadas.
- **Tus datos contigo:** importa una exportación de BeanConqueror o una copia JSON de Beanstats
  desde Ajustes → Importar y exportar. Guarda y restaura copias de HolyBeans con fotos.

Incluye español e inglés y temas claro y oscuro. La
[guía](https://holybeans.jacortes.me/es/docs/) explica los recorridos y sus límites.

## Instalación

Descarga la app Android desde [Google Play](https://play.google.com/store/apps/details?id=com.caffeinateddev.holybeans).
Los archivos `.aab` de las releases sirven para publicar, no para instalarlos
directamente. Se requiere Android 8.0 (API 26) o posterior. iOS no tiene soporte y el
repositorio no incluye un proyecto para esa plataforma.

La compatibilidad Bluetooth y de impresoras depende del modelo y firmware;
algunas integraciones son experimentales. Consulta [dispositivos](docs/DEVICES.md).

Android permite conexiones HTTP con máquinas Meticulous y Gaggimate en la red
local. La búsqueda opcional de cafés en Loffee Labs usa HTTPS y tu clave de API;
consulta los [datos y credenciales de la integración](docs/DEVICES.md#loffee-labs-coffee-catalog).

Si la Meticulous pide autorización, pulsa **Solicitar acceso** y acepta la
solicitud de HolyBeans en la cafetera. Los firmwares antiguos siguen funcionando
sin [emparejamiento](docs/DEVICES.md#meticulous-pairing).

En el menú de **Añadir grano**, elige **Importar desde enlace** y pega la ficha del tostador en español o inglés. Si hay varias bolsas, elige el tamaño y revisa los datos antes de guardar. La app lee la página por HTTPS y procesa los datos en el dispositivo.

## Privacidad y copias

El diario funciona sin conexión. Puedes exportarlo con sus fotos y guardar copias
opcionales en tu Google Drive. **Las copias de Drive son independientes: no fusionan
ni sincronizan automáticamente los diarios de varios dispositivos.**

Las migraciones desde el esquema 19 conservan los diarios existentes y se mantiene
la lectura de copias desde la versión 5. Consulta la
[política de privacidad](https://holybeans.jacortes.me/es/).

## Compilar desde el código fuente

Necesitas Flutter **3.47.5**, Dart **3.13.4**, JDK **21** y el SDK de Android.
Después de clonar el repositorio:

```sh
git clone https://github.com/Mancuerna/holybeans-public.git
cd holybeans-public
flutter doctor
flutter pub get
python3 -m tool.generate_release_notes
flutter gen-l10n
flutter run
```

Para generar una APK de desarrollo:

```sh
flutter build apk --debug
```

Las compilaciones release necesitan las cuatro variables de entorno:
`HOLYBEANS_KEYSTORE`, `HOLYBEANS_KEYSTORE_PASSWORD`, `HOLYBEANS_KEY_ALIAS` y
`HOLYBEANS_KEY_PASSWORD`. Si falta alguna o está vacía, la compilación falla.
Para probar localmente el modo release con la clave debug de Android, actívalo
explícitamente:

```sh
ORG_GRADLE_PROJECT_allowDebugSigning=true flutter build apk --release
```

Si invocas Gradle directamente, usa `-PallowDebugSigning=true`. Esta excepción
sirve solo para pruebas locales; publicar requiere la clave de subida. Las
credenciales de firma completas tienen prioridad sobre la excepción.

Una firma local no permite sustituir una instalación de Play con una firma distinta.
Guarda una copia del diario antes de cambiar la forma de instalar la app.

## Desarrollo

```sh
flutter analyze --no-pub
flutter test --no-pub test/schema_verifier_test.dart
# Suite completa de Flutter (el benchmark se ejecuta por separado):
flutter test --no-pub
# Tests de publicación y CI; no necesitan credenciales ni red:
python3 -m unittest discover -s tool/tests
```

El código generado de la base de datos está incluido. Tras cambiar declaraciones
Drift y las instantáneas del esquema, regenera el código y actualiza las pruebas
de migración:

```sh
dart run build_runner build --delete-conflicting-outputs
dart run drift_dev schema steps drift_schemas lib/data/database/schema_steps.g.dart
dart run drift_dev schema generate drift_schemas test/generated_migrations
```

CI repite esta generación y rechaza diferencias con los archivos versionados.
Las traducciones están en `lib/l10n/`.

Consulta [CONTRIBUTING.md](CONTRIBUTING.md) para arquitectura, pruebas de integración
Android y límites de uso del hardware. Los casos
que requieren una copia real externa se omiten explícitamente si no está disponible.
CI no sube diarios personales. La [auditoría de rendimiento](docs/PERFORMANCE.md)
recoge mediciones en dispositivo, optimizaciones y escenarios de estrés reproducibles.

## Releases

Release Please acumula cambios en una PR. Al integrarla se prepara la release;
**el envío a Play se ejecuta manualmente** sobre el AAB ya validado.
[Funcionamiento y configuración](docs/RELEASING.md).

## Colaborar

Puedes contribuir con informes de errores, traducciones y PR con cambios concretos.
Incluye los pasos para reproducir el problema, la versión de la app y el modelo de
dispositivo cuando sea relevante. Usa datos ficticios en los ejemplos y elimina
los datos personales de los logs. No adjuntes diarios personales, credenciales ni
fotos privadas en incidencias.

## Licencia y créditos

[GPL-3.0-only](LICENSE), con los avisos de fuentes y recursos conservados en
[assets/licenses](assets/licenses/) y [assets/fonts/OFL.txt](assets/fonts/OFL.txt).
[BeanConqueror](https://github.com/graphefruit/Beanconqueror) y
[BeanStats](https://beanstats.com/) inspiraron parte de los flujos. HolyBeans es
un proyecto independiente, con interfaz y textos propios.
[Fuentes y créditos](docs/SOURCES.md).
