# Hyprland for tool/linux_crash_test.py --desktop hyprland. It needs a screen
# or another compositor under it: KWin, as sway's xdg_wm_base is too old.
FROM archlinux:latest
RUN pacman -Syu --noconfirm --needed \
      hyprland kwin wtype grim dbus python nodejs gtk3 mesa libpipewire \
      libpulse alsa-lib gnutls ttf-dejavu procps-ng \
    && pacman -Scc --noconfirm
# They ask for realtime scheduling, which a container refuses with the program.
RUN for p in kwin_wayland Hyprland; do setcap -r "$(command -v $p)" || true; done
