# Lecteur Karaokit SEUL : app web construite + serveur (bibliothèque standard).
# La fabrication des karaokés (Demucs, WhisperX, torch, modèles) reste sur le PC :
# rien de tout cela n'est dans l'image. Les karaokés viennent du volume /app/data.

# 1) App web (React/Vite) -> web/dist
FROM node:22-alpine AS web
WORKDIR /web
COPY web/package.json web/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY web/ ./
# Vite recopie public/library dans dist : inutile, le serveur sert /library/ depuis le volume.
RUN npm run build && rm -rf dist/library

# 2) Environnement Python du lecteur : groupe « serveur » uniquement (aucun paquet lourd)
FROM python:3.12-slim AS deps
COPY --from=ghcr.io/astral-sh/uv:0.9 /uv /usr/local/bin/uv
ENV UV_PYTHON_DOWNLOADS=never UV_LINK_MODE=copy UV_COMPILE_BYTECODE=1
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --only-group serveur

# 3) Image finale : ni uv, ni node, ni torch
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PATH=/app/.venv/bin:$PATH \
    KARAOKIT_LIBRARY=/app/data
RUN useradd --uid 1000 --create-home --shell /usr/sbin/nologin karaokit \
 && mkdir -p /app/data && chown 1000:1000 /app/data
WORKDIR /app
COPY --from=deps /app/.venv /app/.venv
COPY karaoke/ karaoke/
COPY --from=web /web/dist web/dist
USER 1000
EXPOSE 8015
# SIGINT : le serveur s'arrête proprement (sinon PID 1 ignore SIGTERM et Docker attend 10 s).
STOPSIGNAL SIGINT
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8015/api/health', timeout=4)"]
CMD ["python", "-m", "karaoke", "serve", "--port", "8015"]
