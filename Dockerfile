FROM debian:trixie-slim

# The packaged apksigner CLI also runs with the headless JRE.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        adb ca-certificates curl file libapksig-java openjdk-21-jre-headless unzip \
    && (cd /tmp && apt-get download apksigner \
        && dpkg-deb --extract apksigner_*.deb / && rm apksigner_*.deb) \
    && rm -rf /var/lib/apt/lists/*

RUN curl --fail --silent --show-error --location --retry 3 \
        https://github.com/skylot/jadx/releases/download/v1.5.7/jadx-1.5.7.zip \
        --output /tmp/jadx.zip \
    && curl --fail --silent --show-error --location --retry 3 \
        https://github.com/iBotPeaches/Apktool/releases/download/v3.0.3/apktool_3.0.3.jar \
        --output /tmp/apktool.jar \
    && printf '%s\n' \
        '1755e4242ade71a077438723689f404079592ec7764a3a0572f98fef94ebcbf3  /tmp/jadx.zip' \
        'dbf930b076c6b9be08d57c449cacefc3bdd6b71ebd59b3066fc0e1f5b14f9423  /tmp/apktool.jar' \
        | sha256sum --check \
    && unzip -q /tmp/jadx.zip -d /opt/jadx \
    && rm /tmp/jadx.zip \
    && install -m 0644 /tmp/apktool.jar /opt/apktool.jar \
    && rm /tmp/apktool.jar \
    && ln -s /opt/jadx/bin/jadx /usr/local/bin/jadx \
    && printf '%s\n' '#!/bin/sh' 'exec java -Duser.home="$HOME" -jar /opt/apktool.jar "$@"' \
        > /usr/local/bin/apktool \
    && chmod 0755 /usr/local/bin/apktool

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3-venv \
    && rm -rf /var/lib/apt/lists/* \
    && python3 -m venv /opt/apk-mcp \
    && /opt/apk-mcp/bin/pip install --no-cache-dir mcp==2.3.0

COPY scripts/apk_mcp.py /opt/apk-lab/apk_mcp.py

ENV HOME=/tmp
WORKDIR /reports
CMD ["/opt/apk-mcp/bin/python", "/opt/apk-lab/apk_mcp.py"]
