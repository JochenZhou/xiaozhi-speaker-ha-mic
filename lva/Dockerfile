FROM python:3.12-slim-bookworm

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1

RUN apt-get update && apt-get install -y --no-install-recommends \
        pulseaudio \
        libpulse0 \
        libasound2 \
        libmpv2 \
        ffmpeg \
        git \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# LVA is not published on PyPI - install from source
RUN git clone --depth 1 https://github.com/OHF-Voice/linux-voice-assistant.git /src \
    && SETUPTOOLS_SCM_PRETEND_VERSION=1.0.0 pip install --no-cache-dir /src \
    && cp -r /src/wakewords /app/wakewords \
    && cp -r /src/sounds /app/sounds \
    && rm -rf /src/.git

COPY mic_bridge.py spk_bridge.py entrypoint.sh /app/
RUN chmod +x /app/entrypoint.sh

ENTRYPOINT ["/app/entrypoint.sh"]
