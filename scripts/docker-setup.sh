#!/usr/bin/env bash

confirm() {
    local reply
    printf '%s [y/N] ' "$1" >&2
    IFS= read -r reply && [[ "$reply" == [Yy] || "$reply" == [Yy][Ee][Ss] ]]
}

as_root() {
    if (( EUID == 0 )); then
        "$@"
    else
        command -v sudo >/dev/null || die "Для установки системных пакетов нужен sudo или администратор."
        sudo -- "$@"
    fi
}

install_linux_docker() {
    local ID='' VERSION_ID='' PRETTY_NAME=''
    local compose_package buildx_package
    local -a engine_packages install_command packages=()

    [[ -r /etc/os-release ]] || die "Установи Docker Engine, Compose и Buildx по инструкции в README."
    # shellcheck disable=SC1091
    source /etc/os-release

    case "$ID" in
        ubuntu)
            engine_packages=(docker.io)
            compose_package=docker-compose-v2
            buildx_package=docker-buildx
            install_command=(apt-get install -y)
            ;;
        debian)
            local major="${VERSION_ID%%.*}"
            if [[ ! "$major" =~ ^[1-9][0-9]*$ ]] || (( major < 13 )); then
                die "На Debian $VERSION_ID установи Docker Engine и плагины по инструкции в README."
            fi
            engine_packages=(docker.io docker-cli)
            compose_package=docker-compose
            buildx_package=docker-buildx
            install_command=(apt-get install -y)
            ;;
        fedora)
            engine_packages=(moby-engine docker-cli)
            compose_package=docker-compose
            buildx_package=docker-buildx
            install_command=(dnf install -y)
            ;;
        arch)
            engine_packages=(docker)
            compose_package=docker-compose
            buildx_package=docker-buildx
            install_command=(pacman -S --needed --noconfirm)
            ;;
        *) die "Для ${PRETTY_NAME:-$ID} установи Docker Engine, Compose и Buildx по инструкции в README." ;;
    esac

    if ! command -v docker >/dev/null; then
        packages+=("${engine_packages[@]}")
    elif command -v apt-cache >/dev/null; then
        # Docker's APT repositories use separate names for the plugins.
        if apt-cache show docker-compose-plugin >/dev/null 2>&1; then
            compose_package=docker-compose-plugin
        fi
        if apt-cache show docker-buildx-plugin >/dev/null 2>&1; then
            buildx_package=docker-buildx-plugin
        fi
    fi
    if ! docker compose version >/dev/null 2>&1; then
        packages+=("$compose_package")
    fi
    if ! docker buildx version >/dev/null 2>&1; then
        packages+=("$buildx_package")
    fi

    printf 'На %s (%s) нужны пакеты %s\n' "${PRETTY_NAME:-$ID}" "$(uname -m)" "${packages[*]}" >&2
    confirm "Установить через ${install_command[0]}?" || die "Установка отменена. Можно установить пакеты вручную и повторить запуск."

    if [[ "${install_command[0]}" == apt-get ]]; then
        as_root apt-get update
    fi
    as_root "${install_command[@]}" "${packages[@]}"
    hash -r
}

prepare_docker() {
    docker_cli=(docker)
    docker_exec_hint='docker compose exec lab bash'

    if ! docker compose version >/dev/null 2>&1 || ! docker buildx version >/dev/null 2>&1; then
        if [[ "$host_os" != Linux ]]; then
            die "Требуются Docker, Compose и Buildx. На macOS их предоставляет OrbStack."
        fi
        install_linux_docker
        docker compose version >/dev/null 2>&1 && docker buildx version >/dev/null 2>&1 \
            || die "Docker Compose или Buildx недоступен после установки. Смотри инструкцию в README."
    fi

    if docker info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
        return
    fi

    if [[ "$host_os" != Linux || "${DOCKER_HOST:-unix:///var/run/docker.sock}" != unix:///var/run/docker.sock \
        || "$(docker context show 2>/dev/null)" != default ]]; then
        die "Docker недоступен. Проверь, что запущен Docker Engine или OrbStack, и проверь активный контекст."
    fi

    if command -v systemctl >/dev/null \
        && systemctl cat docker.service >/dev/null 2>&1 \
        && ! systemctl is-active --quiet docker.service; then
        confirm "Служба Docker остановлена. Запустить её?" || die "Запусти службу Docker и повтори команду."
        as_root systemctl start docker.service
    fi

    if docker info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
        return
    fi

    if [[ -S /var/run/docker.sock && ! -w /var/run/docker.sock ]] && command -v sudo >/dev/null; then
        confirm "Для доступа к Docker нужны права администратора. Использовать sudo для команд Docker в этом запуске?" \
            || die "Настрой доступ к Docker и повтори команду."
        docker_cli=(sudo --preserve-env=LAB_UID,LAB_GID,LAB_NETWORK_MODE,LAB_ADB_SERVER_SOCKET,LAB_ANDROID_SERIAL,LAB_APK_DIR,LAB_REPORT_DIR,COMPOSE_PROJECT_NAME,COMPOSE_PROGRESS,DOCKER_DEFAULT_PLATFORM -- docker)
        docker_exec_hint='sudo docker compose exec lab bash'
    fi

    "${docker_cli[@]}" info --format '{{.ServerVersion}}' >/dev/null \
        || die "Docker Engine недоступен. Проверь его установку и состояние службы."
}
