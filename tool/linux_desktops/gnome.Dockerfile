# GNOME for tool/linux_crash_test.py --desktop gnome: the oldest system the
# AppImage runs on.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends \
      gnome-shell dbus dbus-user-session python3 python3-gi gir1.2-glib-2.0 \
      gsettings-desktop-schemas adwaita-icon-theme fonts-dejavu-core \
      libgl1-mesa-dri libegl1 libgles2 libgtk-3-0t64 libpipewire-0.3-0t64 \
      pipewire wireplumber libpulse0 libasound2t64 libgnutls30t64 \
      ca-certificates procps \
    && rm -rf /var/lib/apt/lists/*
COPY --from=node:24-slim /usr/local/bin/node /usr/local/bin/node
# There is no logind here, and GNOME looks for this folder to know.
RUN rm -rf /run/systemd
