# Headless Connect IQ simulator for running Run No Evil tests (task 1.3).
#
# The SDK and device files are NOT baked in; scripts/build.sh run-tests mounts
# ~/.Garmin/ConnectIQ read-only at the same absolute path as on the host.
# The library list below comes from `ldd bin/simulator` / `ldd bin/shell`
# (SDK 9.3.0) inside this base image; Java runs monkeydo (monkeybrains.jar).
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      xvfb xauth \
      openjdk-17-jre-headless \
      libsecret-1-0 libusb-1.0-0 libexpat1 libglib2.0-0 \
      libx11-6 libxext6 libxkbcommon0 libxxf86vm1 libsm6 \
      libatk1.0-0 libgtk-3-0 libgdk-pixbuf-2.0-0 \
      libcairo2 libpango-1.0-0 libpangocairo-1.0-0 libpangoft2-1.0-0 \
      libfreetype6 libfontconfig1 libpng16-16 libjpeg-turbo8 \
      libwebkit2gtk-4.0-37 libsoup2.4-1 libjavascriptcoregtk-4.0-18 \
 && rm -rf /var/lib/apt/lists/*
# Screenshot tour (tools/sim-docker/tour.sh): ImageMagick `import` for
# captures, x11-utils (xwininfo) and xdotool to find the simulator window.
RUN apt-get update \
 && apt-get install -y --no-install-recommends imagemagick x11-utils xdotool \
 && rm -rf /var/lib/apt/lists/*
