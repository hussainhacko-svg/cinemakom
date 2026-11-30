#!/usr/bin/env python3
"""A virtual mouse through /dev/uinput, for checking the app's mouse handling
on a real compositor (docs/DESKTOP.md §8.4): real button, motion and wheel
events through libinput, the compositor and GTK. No packages needed; the
user needs write access to /dev/uinput. `at:` and `shot:` need Hyprland
(hyprctl) and grim, as on the Omarchy laptop.

Usage: tool/virtual_mouse.py STEP...   where each STEP is one of
  at:X,Y         put the cursor at X,Y (Hyprland's hl.dsp.cursor.move)
  click:BUTTON   left | right | side (back) | extra (forward)
  down / up      the left button
  move:DX,DY     relative motion (libinput may accelerate it)
  wheel:N        N notches down (negative: up)
  wait:SECONDS
  shot:PATH      a screenshot with grim
"""
import fcntl, os, struct, subprocess, sys, time

UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_RELBIT = 0x40045564, 0x40045565, 0x40045566
UI_DEV_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x405C5503, 0x5501, 0x5502
EV_SYN, EV_KEY, EV_REL = 0, 1, 2
REL_X, REL_Y, REL_WHEEL = 0, 1, 8
BUTTONS = {'left': 0x110, 'right': 0x111, 'side': 0x113, 'extra': 0x114}

fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_REL)
for code in BUTTONS.values():
    fcntl.ioctl(fd, UI_SET_KEYBIT, code)
for code in (REL_X, REL_Y, REL_WHEEL):
    fcntl.ioctl(fd, UI_SET_RELBIT, code)
setup = struct.pack('HHHH80sI', 3, 0x1234, 0x5678, 1, b'k3-check-mouse', 0)
fcntl.ioctl(fd, UI_DEV_SETUP, setup)
fcntl.ioctl(fd, UI_DEV_CREATE)
time.sleep(1.5)  # The compositor picks the device up.


def emit(kind, code, value):
    os.write(fd, struct.pack('llHHi', 0, 0, kind, code, value))


def sync():
    emit(EV_SYN, 0, 0)


def button(name, down):
    emit(EV_KEY, BUTTONS[name], 1 if down else 0)
    sync()


try:
    for step in sys.argv[1:]:
        op, _, arg = step.partition(':')
        if op == 'at':
            x, y = arg.split(',')
            subprocess.run(['hyprctl', 'dispatch',
                            f'hl.dsp.cursor.move({{x={x}, y={y}}})'],
                           check=True, capture_output=True)
            # A nudge, so the app sees the pointer arrive.
            emit(EV_REL, REL_X, 1); sync(); time.sleep(0.05)
            emit(EV_REL, REL_X, -1); sync()
        elif op == 'click':
            button(arg, True); time.sleep(0.06); button(arg, False)
        elif op == 'down':
            button('left', True)
        elif op == 'up':
            button('left', False)
        elif op == 'move':
            dx, dy = (int(v) for v in arg.split(','))
            steps = max(1, max(abs(dx), abs(dy)) // 10)
            for i in range(steps):
                emit(EV_REL, REL_X, dx // steps); emit(EV_REL, REL_Y, dy // steps)
                sync(); time.sleep(0.016)
        elif op == 'wheel':
            n = int(arg)
            for _ in range(abs(n)):
                emit(EV_REL, REL_WHEEL, -1 if n > 0 else 1); sync(); time.sleep(0.05)
        elif op == 'wait':
            time.sleep(float(arg))
        elif op == 'shot':
            subprocess.run(['grim', arg], check=True)
        else:
            sys.exit(f'unknown step {step}')
        time.sleep(0.3)
finally:
    fcntl.ioctl(fd, UI_DEV_DESTROY)
    os.close(fd)
