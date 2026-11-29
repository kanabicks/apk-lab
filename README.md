# APK Lab

Лаборатория для статического анализа APK и ручной диагностики приложений на macOS. Один контейнер содержит Java 21, JADX, Apktool, apksigner и клиент ADB. Android Emulator работает на Mac.

## Подготовка Mac

1. Установи и запусти OrbStack с активным контекстом `orbstack`. [OrbStack](https://docs.orbstack.dev/quick-start)
2. В Android Studio установи **Android Emulator** и **Android SDK Platform-Tools** через SDK Manager. Для SDK в нестандартной папке задай `ANDROID_HOME`. [Установка SDK](https://developer.android.com/studio/intro/update#sdk-manager)
3. В Device Manager создай AVD `Android-Bounty-Lab` с образом Android 14 (API 34) для архитектуры Mac. На Apple Silicon выбери ARM64. Чтобы использовать уже созданный профиль с другим именем, запусти `LAB_AVD=имя_профиля ./lab up`. [Настройка AVD](https://developer.android.com/studio/run/managing-avds)

## Запуск

Клонируй репозиторий и запусти лабораторию из его каталога.

```sh
git clone https://github.com/kanabicks/apk-lab.git
cd apk-lab
./lab up
```

Скрипт использует запущенный AVD или запускает его, ждёт загрузки Android, собирает образ и проверяет ADB из контейнера. При первом запуске потребуется интернет для сборки образа. При повторном запуске Docker использует кэш сборки.

Положи APK в `apk/` до или после запуска. В контейнере эта папка доступна как `/apk` только для чтения. Записывай результаты в `/reports`, они сразу будут видны на Mac в `reports/`. Чтобы использовать существующие папки, укажи абсолютные пути через `LAB_APK_DIR` и `LAB_REPORT_DIR` в локальном `.env` или перед запуском. APK, результаты и `.env` исключены из Git и контекста сборки.

## Анализ и ручная диагностика

Открой оболочку контейнера.

```sh
docker compose exec lab bash
```

Команды для анализа `app.apk`.

```sh
apksigner verify --verbose --print-certs /apk/app.apk
jadx -d /reports/app-jadx /apk/app.apk
apktool d -o /reports/app-apktool /apk/app.apk
```

Из той же оболочки можно проверить подключение и установить свою тестовую сборку в выбранный AVD.

```sh
adb get-state
adb install /apk/app.apk
```

## Остановка и неполадки

- `docker compose down` останавливает контейнер. AVD можно закрыть отдельно через окно эмулятора или Device Manager.
- При долгом старте увеличь ожидание через `LAB_BOOT_TIMEOUT=480 ./lab up`. Журнал AVD, запущенного скриптом, лежит в `.lab/`.
- Если контейнер не видит ADB, проверь контекст командой `docker context show`, затем выполни `./lab up` снова. OrbStack связывает контейнер с работающим на Mac ADB через `host.docker.internal`. [Сеть OrbStack](https://docs.orbstack.dev/docker/network#connecting-to-servers-on-mac)
