#!/usr/bin/env python3
"""Relay PCM from a PulseAudio pipe-sink to the speaker's playback port.

Data is forwarded unchanged: 48 kHz / stereo / S16_LE, which is what the
speaker's dmix device accepts natively.
"""
import os
import socket
import sys
import time

SPEAKER = os.environ.get("SPEAKER_HOST", "192.168.101.254")
SND_PORT = int(os.environ.get("SPEAKER_SND_PORT", "9001"))
PIPE = os.environ.get("SND_PIPE", "/run/lva/spk.pipe")


def log(msg):
    sys.stderr.write("spk_bridge: %s\n" % msg)
    sys.stderr.flush()


def open_fifo():
    while True:
        try:
            return os.open(PIPE, os.O_RDONLY)
        except OSError as exc:
            log("open %s failed: %s" % (PIPE, exc))
            time.sleep(1)


def main():
    while True:
        fd = open_fifo()
        sock = None
        log("pipe opened")
        while True:
            try:
                data = os.read(fd, 8192)
            except OSError as exc:
                log("read error: %s" % exc)
                break
            if not data:
                log("pipe closed")
                break

            if sock is None:
                try:
                    sock = socket.create_connection((SPEAKER, SND_PORT), timeout=3)
                    sock.settimeout(3)
                    log("connected to %s:%d" % (SPEAKER, SND_PORT))
                except OSError as exc:
                    if not getattr(main, "_warned", False):
                        log("speaker unavailable: %s (dropping audio)" % exc)
                        main._warned = True
                    sock = None
                    continue

            try:
                sock.sendall(data)
            except OSError as exc:
                log("send failed: %s" % exc)
                try:
                    sock.close()
                except OSError:
                    pass
                sock = None
        try:
            os.close(fd)
        except OSError:
            pass
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
        time.sleep(0.5)


if __name__ == "__main__":
    main()
