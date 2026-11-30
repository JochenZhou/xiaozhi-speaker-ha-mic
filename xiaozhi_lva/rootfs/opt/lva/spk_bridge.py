#!/usr/bin/env python3
"""Relay PCM from a PulseAudio pipe-sink to the speaker's playback port.

Data is forwarded unchanged: 48 kHz / stereo / S16_LE, which is what the
speaker's device accepts natively.

The speaker keeps one long-lived `aplay` per TCP connection.  If the stream
goes quiet the ALSA buffer runs dry (XRUN); the next playback then has to
refill the 600 ms buffer before DMA restarts, which the listener hears as a
click, a gap and a short stall.  So we never stop sending: with nothing to play
we stream silence, keeping `aplay` RUNNING so real audio joins a live stream.
"""
import fcntl
import os
import select
import socket
import sys
import time

SPEAKER = os.environ.get("SPEAKER_HOST", "192.168.101.254")
SND_PORT = int(os.environ.get("SPEAKER_SND_PORT", "9001"))
PIPE = os.environ.get("SND_PIPE", "/run/lva/spk.pipe")
BLOCK = int(os.environ.get("SND_BLOCK_BYTES", "8192"))
# 48 kHz * 2 ch * 2 bytes: what the speaker consumes per second.
BYTES_PER_SECOND = int(os.environ.get("SND_BYTES_PER_SECOND", "192000"))
# Grow the kernel FIFO buffer so PulseAudio's bursty writes never block.
PIPE_BYTES = int(os.environ.get("SND_PIPE_BYTES", str(256 * 1024)))
RETRY_SECONDS = 2.0
REPORT_SECONDS = 10.0


def log(msg):
    sys.stderr.write("spk_bridge: %s\n" % msg)
    sys.stderr.flush()


def connect():
    sock = socket.create_connection((SPEAKER, SND_PORT), timeout=5)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    sock.settimeout(30)
    return sock


def main():
    while not os.path.exists(PIPE):
        time.sleep(0.2)

    # Non-blocking, so "nothing to play" is distinguishable from "waiting".
    fd = os.open(PIPE, os.O_RDONLY | os.O_NONBLOCK)
    try:
        fcntl.fcntl(fd, fcntl.F_SETPIPE_SZ, PIPE_BYTES)
        log("pipe buffer set to %d bytes" % PIPE_BYTES)
    except OSError as exc:
        log("pipe resize failed: %s" % exc)
    silence = bytes(BLOCK)
    sock = None
    streaming_silence = False
    warned = False
    pace_at = time.monotonic()
    report_at = pace_at
    pipe_bytes = 0
    log("pipe opened")

    while True:
        if sock is None:
            try:
                sock = connect()
                log("connected to %s:%d" % (SPEAKER, SND_PORT))
                streaming_silence = False
                warned = False
            except OSError as exc:
                if not warned:
                    log("speaker unavailable: %s (retrying)" % exc)
                    warned = True
                time.sleep(RETRY_SECONDS)
                continue

        ready, _, _ = select.select([fd], [], [], 0.02)
        data = b""
        if ready:
            try:
                data = os.read(fd, BLOCK)
            except BlockingIOError:
                data = b""

        if not data:
            data = silence
            if not streaming_silence:
                log("idle, keeping the stream alive with silence")
                streaming_silence = True
        elif streaming_silence:
            log("audio resume")
            streaming_silence = False
        else:
            pipe_bytes += len(data)

        if streaming_silence:
            pipe_bytes = 0
            report_at = time.monotonic()

        try:
            sock.sendall(data)
        except OSError as exc:
            log("send failed: %s" % exc)
            try:
                sock.close()
            except OSError:
                pass
            sock = None
            time.sleep(0.5)
            pace_at = time.monotonic()
            continue

        # Pace to the speaker's consumption rate. Without this the socket
        # buffer accumulates seconds of silence and TTS comes out late.
        pace_at += len(data) / BYTES_PER_SECOND
        now = time.monotonic()
        if pace_at > now:
            time.sleep(pace_at - now)
        else:
            pace_at = now

        if pipe_bytes and now - report_at >= REPORT_SECONDS:
            log("real audio %.0f B/s (needed %d)" % (pipe_bytes / (now - report_at), BYTES_PER_SECOND))
            pipe_bytes = 0
            report_at = now


if __name__ == "__main__":
    main()
