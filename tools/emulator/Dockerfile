# Samsung's TV emulator (its QEMU build, kernel and TV system image), headless.
# Every package comes from Samsung's own server at build time, checked against packages-<TV>.txt.
# Samsung's SDK terms do not allow passing the emulator on: never push this image to a registry.
# 22.04 on purpose: on 24.04 the TV takes 46 s to boot instead of 21.
FROM docker.io/library/ubuntu:22.04 AS sdk
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip
ARG TV=9.0
COPY packages-${TV}.txt /packages.txt
RUN set -e; mkdir /p; cd /p; \
    awk '{print $2}' /packages.txt | xargs curl -fsS --parallel --remote-name-all; \
    awk '{n=split($2,a,"/"); print $1 "  " a[n]}' /packages.txt | sha256sum -c -; \
    for f in *.zip; do ! unzip -Z1 "$f" | grep -q '^data/' || unzip -qo "$f" 'data/*' -d /x; rm "$f"; done; \
    printf 'TIZEN_SDK_INSTALLED_PATH=%s\nTIZEN_SDK_DATA_PATH=%s\n' \
      /home/tizen/tizen-studio /home/tizen/tizen-studio-data > /x/data/sdk.info

FROM docker.io/library/ubuntu:22.04
RUN apt-get update && apt-get install -y --no-install-recommends \
      openjdk-8-jre-headless procps socat tigervnc-standalone-server openbox xdotool imagemagick \
      libgl1-mesa-dri libgl1 libglu1-mesa libegl1 libgles2 libglib2.0-0 \
      libx11-xcb1 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-randr0 libxcb-render-util0 \
      libxcb-shape0 libxcb-sync1 libxcb-xfixes0 libxcb-xinerama0 libxcb-xkb1 libxkbcommon-x11-0 \
      libxi6 libxtst6 libxrender1 libsm6 libice6 libfontconfig1 libdbus-1-3 libasound2 libpulse0 \
      libsdl1.2debian libsdl2-2.0-0 libcurl4 libpixman-1-0 libgnutls30 libpng16-16 libjpeg8 libv4l-0 libaio1 \
    && rm -rf /var/lib/apt/lists/*
RUN useradd -m -u 1000 tizen && install -d -o tizen /home/tizen/tizen-studio-data
COPY --from=sdk --chown=tizen /x/data /home/tizen/tizen-studio
USER tizen
WORKDIR /home/tizen
ENV PATH=/home/tizen/tizen-studio/tools:/home/tizen/tizen-studio/tools/emulator/bin:$PATH TERM=xterm DISPLAY=:0
COPY tv.sh /tv.sh
CMD ["bash", "/tv.sh"]
