# KDE's compositor for tool/linux_crash_test.py --desktop kde.
FROM fedora:latest
RUN dnf -y -q install --setopt=install_weak_deps=False \
      kwin spectacle dbus-daemon python3 nodejs24 nodejs24-bin gtk3 \
      mesa-dri-drivers mesa-libEGL mesa-libGLES pipewire-libs pulseaudio-libs \
      alsa-lib gnutls dejavu-sans-fonts procps-ng \
      gcc wayland-devel plasma-wayland-protocols-devel \
    && dnf clean all
COPY kde_keys.c /tmp/
RUN xml="$(find /usr/share -name fake-input.xml | head -1)" \
    && wayland-scanner client-header "$xml" /tmp/fake-input.h \
    && wayland-scanner private-code "$xml" /tmp/fake-input.c \
    && gcc -O1 -Wall -o /usr/local/bin/kde-keys -I/tmp /tmp/kde_keys.c \
         /tmp/fake-input.c -lwayland-client
# It asks for realtime scheduling, which a container refuses with the program.
RUN setcap -r "$(command -v kwin_wayland)"
