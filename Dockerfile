# syntax=docker/dockerfile:1

# Kdenlive im Browser: MLT und Kdenlive werden aus dem Quellcode gebaut
# (Stufe "build") und in ein Selkies-Basisimage kopiert, das den Bildschirm
# samt Ton in den Browser streamt.

ARG KDENLIVE_REPO=https://invent.kde.org/multimedia/kdenlive.git
ARG KDENLIVE_REF=v26.12.0
ARG MLT_REPO=https://github.com/mltframework/mlt.git
ARG MLT_REF=v7.42.0

FROM ubuntu:26.04 AS build
ARG DEBIAN_FRONTEND=noninteractive

# Build-Abhängigkeiten kommen aus den Ubuntu-Quellpaketen von Kdenlive und MLT,
# ergänzt um das, was MLT 7.42 zusätzlich braucht (LV2, libplacebo).
# Ubuntus eigenes MLT (7.36) ist zu alt und wird wieder entfernt.
RUN sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources \
 && apt-get update \
 && apt-get build-dep -y --no-install-recommends kdenlive mlt \
 && apt-get install -y --no-install-recommends \
      ca-certificates ccache git ninja-build \
      liblilv-dev libplacebo-dev \
 && apt-get purge -y 'libmlt*' melt \
 && rm -rf /var/lib/apt/lists/*

ENV CCACHE_DIR=/ccache

# RNNoise gibt es in Ubuntu nicht als Paket, das Modul bleibt deshalb aus.
ARG MLT_REPO
ARG MLT_REF
RUN git init -q /src/mlt && cd /src/mlt \
 && git fetch -q --depth 1 "$MLT_REPO" "$MLT_REF" && git checkout -q FETCH_HEAD \
 && git submodule update -q --init --recursive --depth 1
RUN --mount=type=cache,target=/ccache \
    cmake -S /src/mlt -B /build/mlt -G Ninja \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
      -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
      -DCLANG_FORMAT=OFF -DMOD_GLAXNIMATE_QT6=ON -DMOD_OPENCV=ON -DMOD_RNNOISE=OFF \
 && cmake --build /build/mlt \
 && cmake --install /build/mlt \
 && DESTDIR=/out cmake --install /build/mlt

ARG KDENLIVE_REPO
ARG KDENLIVE_REF
RUN git init -q /src/kdenlive && cd /src/kdenlive \
 && git fetch -q --depth 1 "$KDENLIVE_REPO" "$KDENLIVE_REF" && git checkout -q FETCH_HEAD
RUN --mount=type=cache,target=/ccache \
    cmake -S /src/kdenlive -B /build/kdenlive -G Ninja \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
      -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
      -DBUILD_TESTING=OFF -DRELEASE_BUILD=ON \
 && cmake --build /build/kdenlive \
 && DESTDIR=/out cmake --install /build/kdenlive

# Welche Ubuntu-Pakete brauchen die gebauten Programme zur Laufzeit?
COPY scripts/list-runtime-packages.sh /usr/local/bin/
RUN mkdir /out-meta && list-runtime-packages.sh /out > /out-meta/runtime-packages.txt


FROM lsiobase/selkies:ubunturesolute
ARG DEBIAN_FRONTEND=noninteractive

# Bibliotheken laut Build-Stufe, dazu was nicht gelinkt, sondern zur Laufzeit
# geladen wird: QML-Module, Plugins, Symbole, Effekte und Hilfsprogramme.
COPY --from=build /out-meta/runtime-packages.txt /tmp/runtime-packages.txt
RUN apt-get update \
 && xargs -a /tmp/runtime-packages.txt apt-get install -y --no-install-recommends \
      breeze \
      ffmpeg \
      frei0r-plugins \
      kded6 \
      kf6-breeze-icon-theme \
      kimageformat6-plugins \
      kio6 \
      libkf6iconthemes-bin \
      libkf6purpose-bin \
      libpulse0 \
      mediainfo \
      qml6-module-org-kde-desktop \
      qml6-module-org-kde-ki18n \
      qml6-module-org-kde-newstuff \
      qml6-module-org-kde-purpose \
      qml6-module-qtmultimedia \
      qml6-module-qtqml \
      qml6-module-qtqml-models \
      qml6-module-qtquick \
      qml6-module-qtquick-controls \
      qml6-module-qtquick-layouts \
      qml6-module-qtquick-shapes \
      qml6-module-qtquick-window \
      qt6-image-formats-plugins \
      qt6-qpa-plugins \
      qt6-svg-plugins \
      qt6-translations-l10n \
      swh-plugins \
 && rm -rf /var/lib/apt/lists/* /tmp/runtime-packages.txt

COPY --from=build /out/ /
COPY root/ /
# Neue Bibliotheken und Kdenlives Dateitypen (.kdenlive, Titel) bekannt machen.
RUN ldconfig && update-mime-database /usr/share/mime

# SELKIES_APP_LOGS: Ausgaben von Kdenlive erscheinen in "docker logs".
ENV TITLE=Kdenlive \
    SELKIES_APP_LOGS=true
VOLUME /media
EXPOSE 3000 3001
