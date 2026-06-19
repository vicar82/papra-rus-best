# syntax = docker/dockerfile:1
# Custom Papra image with:
# - DPI fix for PDF OCR (300 dpi metadata + 4x page render scale)
# - Russian language support
# - tessdata_best rus.traineddata model

ARG NODE_VERSION=26.1.0
FROM node:${NODE_VERSION}-slim AS base

ARG PNPM_VERSION=11.1.1
RUN npm install -g pnpm@${PNPM_VERSION}

WORKDIR /app

ENV NODE_ENV="production"

# -----------------
# Build stage: clone Papra, apply patch, build production bundle
# -----------------
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      build-essential \
      node-gyp \
      pkg-config \
      python-is-python3 \
      git \
      ca-certificates && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /src

# You can pin to a specific Papra release by changing PAPRA_VERSION
ARG PAPRA_VERSION=main
RUN git clone --depth 1 --branch ${PAPRA_VERSION} https://github.com/papra-hq/papra.git .

# Apply the DPI fix patch
COPY patches/dpi-fix.patch ./patches/dpi-fix.patch
RUN git apply ./patches/dpi-fix.patch

# Install dependencies and build the server
RUN pnpm install --frozen-lockfile --ignore-scripts
RUN pnpm --filter "@papra/app-server..." run build
RUN pnpm --filter @papra/app-server --prod --legacy deploy /app/production

# -----------------
# Final stage: production image with Tesseract and tessdata_best
# -----------------
FROM base

ENV NODE_ENV="production"
ENV PORT=1221

# Install Tesseract OCR with Russian language support + CA certs for wget
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      tesseract-ocr \
      tesseract-ocr-rus \
      wget \
      ca-certificates && \
    rm -rf /var/lib/apt/lists/* && \
    update-ca-certificates

# Replace the default rus.traineddata (fast) with the best-quality model.
# First try to locate the existing file installed by tesseract-ocr-rus.
RUN set -e && \
    RUS_TRAINEDDATA=$(find /usr/share -name rus.traineddata -type f 2>/dev/null | head -n1) && \
    if [ -z "$RUS_TRAINEDDATA" ]; then \
      TESSDATA_DIR=$(find /usr/share -type d -name tessdata 2>/dev/null | head -n1) && \
      if [ -z "$TESSDATA_DIR" ]; then \
        TESSDATA_DIR="/usr/share/tesseract-ocr/5/tessdata"; \
      fi && \
      mkdir -p "$TESSDATA_DIR" && \
      RUS_TRAINEDDATA="$TESSDATA_DIR/rus.traineddata"; \
    fi && \
    echo "Using TESSDATA path: $RUS_TRAINEDDATA" && \
    rm -f "$RUS_TRAINEDDATA" && \
    wget -q -O "$RUS_TRAINEDDATA" \
      https://github.com/tesseract-ocr/tessdata_best/raw/main/rus.traineddata && \
    chmod 644 "$RUS_TRAINEDDATA" && \
    ls -lh "$RUS_TRAINEDDATA" && \
    tesseract --list-langs | grep -E 'rus|List of available'

# Copy the patched production bundle
COPY --from=build /app/production /app
COPY --from=build /src/pnpm-workspace.yaml ./

EXPOSE 1221

CMD [ "pnpm", "--silent", "start:with-migrations" ]
