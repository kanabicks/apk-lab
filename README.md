# APK Lab

Лаборатория для статического анализа APK и ручной диагностики Android-приложений на Linux и macOS. Один контейнер содержит Java 21, JADX, Apktool, apksigner и клиент ADB.

`compose.yaml` описывает запуск контейнера и подключение папок. `Dockerfile` описывает сборку образа с инструментами.

## Быстрый старт

Клонируй репозиторий и запусти контейнер из его каталога.

```sh
git clone https://github.com/kanabicks/apk-lab.git
cd apk-lab
./lab up --static
```

На Ubuntu, Debian 13 и новее, Fedora и Arch Linux скрипт определяет дистрибутив и архитектуру. Если не хватает Docker, Compose или Buildx, он покажет список пакетов и предложит установить их через системный менеджер. Если потребуется запустить локальную службу Docker или использовать `sudo` для доступа к ней, скрипт запросит отдельное подтверждение. Уже настроенный Docker используется сразу.

Для других дистрибутивов установи Docker Engine, Compose и Buildx по документации Docker. На macOS запусти OrbStack. [Docker Engine](https://docs.docker.com/engine/install/) · [Compose](https://docs.docker.com/compose/install/linux/) · [OrbStack](https://docs.orbstack.dev/quick-start)

Статический режим работает с Bash и Docker. При первом запуске потребуется интернет для сборки образа. При повторном запуске Docker использует кэш сборки.

Положи APK в `apk/` до или после запуска. В контейнере эта папка доступна как `/apk` только для чтения. Записывай результаты в `/reports`, они сразу будут видны на хосте в `reports/`. Чтобы использовать существующие папки, укажи абсолютные пути через `LAB_APK_DIR` и `LAB_REPORT_DIR` в локальном `.env` или перед запуском. APK, результаты и `.env` исключены из Git и контекста сборки.

## Статический анализ

Открой оболочку контейнера командой, которую показал `./lab up`. При обычном запуске это следующая команда.

```sh
docker compose exec lab bash
```

Команды для анализа `app.apk`.

```sh
apksigner verify --verbose --print-certs /apk/app.apk
jadx -d /reports/app-jadx /apk/app.apk
apktool d -o /reports/app-apktool /apk/app.apk
```

## Запуск с Android Emulator

1. Установи **Android Emulator** и **Android SDK Platform-Tools** через SDK Manager. Скрипт ищет SDK в `~/Android/Sdk` на Linux и в `~/Library/Android/sdk` на macOS. Для другого пути задай `ANDROID_HOME`. [Установка SDK](https://developer.android.com/studio/intro/update#sdk-manager)
2. Создай AVD `Android-Bounty-Lab` с образом Android 14 (API 34). На Linux с Intel или AMD используй образ `x86_64` и включи KVM. На Apple Silicon выбери ARM64. [Настройка AVD](https://developer.android.com/studio/run/managing-avds) · [Аппаратное ускорение](https://developer.android.com/studio/run/emulator-acceleration)
3. Выполни `./lab up`. Для существующего AVD с другим именем используй `LAB_AVD=имя_профиля ./lab up`.

Скрипт переиспользует выбранный AVD или запускает его на хосте. Образ собирается параллельно с загрузкой Android. На Linux без графической сессии AVD запускается без окна.

На Linux используй ADB на хосте. Скрипт выведет путь к `adb` и серийный номер выбранного AVD. Пример для SDK в стандартной папке и устройства `emulator-5554`.

```sh
"${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb" -s emulator-5554 get-state
"${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb" -s emulator-5554 install apk/app.apk
```

На macOS через OrbStack можно использовать ADB из оболочки контейнера. `./lab up` выбирает нужный AVD.

```sh
adb get-state
adb install /apk/app.apk
```

## Остановка и неполадки

- `docker compose down` останавливает контейнер. AVD можно закрыть через Device Manager или командой `adb -s SERIAL emu kill` на хосте, подставив серийный номер из `./lab up`.
- Если при запуске ты выбрал `sudo` для доступа к Docker, используй его и для `docker compose exec` и `docker compose down`.
- При долгом старте увеличь ожидание через `LAB_BOOT_TIMEOUT=480 ./lab up`. Журнал AVD, запущенного скриптом, лежит в `.lab/`.
- На Linux проверь KVM командой `"${ANDROID_HOME:-$HOME/Android/Sdk}/emulator/emulator" -accel-check`. [Проверка ускорения](https://developer.android.com/studio/run/emulator-acceleration)
- На macOS при ошибке подключения ADB проверь контекст `docker context show` и выполни `./lab up` снова. OrbStack связывает контейнер с работающим на Mac ADB через `host.docker.internal`. [Сеть OrbStack](https://docs.orbstack.dev/docker/network#connecting-to-servers-on-mac)
