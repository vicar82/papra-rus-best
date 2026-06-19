#!/bin/bash
set -e

# Move to the script's directory
cd "$(dirname "$0")" || exit 1

SCRIPT_DIR="$(pwd)"

echo "=============================================="
echo " Papra Rus Best — full deploy on TrueNAS"
echo "=============================================="
echo ""

# -----------------------------------------------------------------------------
# 1. Ensure .env with AUTH_SECRET exists
# -----------------------------------------------------------------------------
if [ ! -f .env ]; then
  echo "No .env file found."
  read -rsp "Enter AUTH_SECRET (press Enter to generate one): " AUTH_SECRET_INPUT
  echo ""
  if [ -z "$AUTH_SECRET_INPUT" ]; then
    if command -v openssl >/dev/null 2>&1; then
      AUTH_SECRET_INPUT=$(openssl rand -hex 48)
    else
      AUTH_SECRET_INPUT=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 96)
    fi
    echo "Generated AUTH_SECRET: $AUTH_SECRET_INPUT"
    echo "IMPORTANT: save this value securely."
  fi
  echo "AUTH_SECRET=$AUTH_SECRET_INPUT" > .env
  echo ""
else
  echo ".env already exists."
fi

# -----------------------------------------------------------------------------
# 2. GitHub credentials
# -----------------------------------------------------------------------------
read -rp "Enter your GitHub username: " GITHUB_USER
read -rp "Enter repository name [papra-rus-best]: " REPO_NAME
REPO_NAME=${REPO_NAME:-papra-rus-best}
read -rsp "Enter your GitHub Personal Access Token: " GITHUB_TOKEN
echo ""

if [ -z "$GITHUB_USER" ] || [ -z "$GITHUB_TOKEN" ]; then
  echo "Error: GitHub username and token are required."
  exit 1
fi

# -----------------------------------------------------------------------------
# 3. Application base URL
# -----------------------------------------------------------------------------
read -rp "Enter Papra base URL [http://192.168.1.57:1221]: " APP_BASE_URL
APP_BASE_URL=${APP_BASE_URL:-http://192.168.1.57:1221}

# -----------------------------------------------------------------------------
# 4. Generate fresh Dockerfile (full app image with frontend)
# -----------------------------------------------------------------------------
echo ""
echo "Generating Dockerfile..."

cat > Dockerfile <<'DOCKERFILE_EOF'
# syntax = docker/dockerfile:1
FROM node:26-slim AS base
RUN npm install -g pnpm@11.1.1

FROM base AS build
WORKDIR /app

COPY pnpm-lock.yaml ./
COPY pnpm-workspace.yaml ./
COPY apps/papra-client/package.json apps/papra-client/package.json
COPY apps/papra-server/package.json apps/papra-server/package.json
COPY packages/webhooks/package.json packages/webhooks/package.json
COPY packages/lecture/package.json packages/lecture/package.json
COPY packages/search-parser/package.json packages/search-parser/package.json

RUN pnpm install --frozen-lockfile --ignore-scripts
COPY . .

COPY patches/dpi-fix.patch ./patches/dpi-fix.patch
RUN git apply ./patches/dpi-fix.patch

RUN pnpm --filter "@papra/app-client..." run build && \
    pnpm --filter "@papra/app-server..." run build

RUN pnpm deploy --filter=@papra/app-server --legacy --prod /prod/papra-server

FROM base
ARG PAPRA_VERSION=dev
ARG GIT_COMMIT=unknown
ARG BUILD_DATE=unknown
WORKDIR /app

COPY --from=build /prod/papra-server ./
COPY --from=build /app/apps/papra-client/dist ./public
COPY pnpm-workspace.yaml ./

EXPOSE 1221

ENV PAPRA_VERSION=${PAPRA_VERSION}
ENV GIT_COMMIT=${GIT_COMMIT}
ENV BUILD_DATE=${BUILD_DATE}
ENV NODE_ENV=production
ENV SERVER_SERVE_PUBLIC_DIR=true
ENV DATABASE_URL=file:./app-data/db/db.sqlite
ENV DOCUMENT_STORAGE_FILESYSTEM_ROOT=./app-data/documents
ENV PAPRA_CONFIG_DIR=./app-data
ENV EMAILS_DRY_RUN=true
ENV CLIENT_BASE_URL=http://localhost:1221
ENV BETTER_AUTH_TELEMETRY=0

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      tesseract-ocr tesseract-ocr-rus wget ca-certificates && \
    rm -rf /var/lib/apt/lists/* && update-ca-certificates

RUN set -e && \
    RUS_TRAINEDDATA=$(find /usr/share -name rus.traineddata -type f 2>/dev/null | head -n1) && \
    if [ -z "$RUS_TRAINEDDATA" ]; then \
      TESSDATA_DIR=$(find /usr/share -type d -name tessdata 2>/dev/null | head -n1); \
      [ -z "$TESSDATA_DIR" ] && TESSDATA_DIR="/usr/share/tesseract-ocr/5/tessdata"; \
      mkdir -p "$TESSDATA_DIR"; \
      RUS_TRAINEDDATA="$TESSDATA_DIR/rus.traineddata"; \
    fi && \
    rm -f "$RUS_TRAINEDDATA" && \
    wget -q -O "$RUS_TRAINEDDATA" \
      https://github.com/tesseract-ocr/tessdata_best/raw/main/rus.traineddata && \
    chmod 644 "$RUS_TRAINEDDATA" && \
    ls -lh "$RUS_TRAINEDDATA"

RUN mkdir -p ./app-data/db ./app-data/documents ./ingestion
CMD ["pnpm", "start:with-migrations"]
DOCKERFILE_EOF

# -----------------------------------------------------------------------------
# 5. Generate docker-compose.yml
# -----------------------------------------------------------------------------
echo "Generating docker-compose.yml..."

cat > docker-compose.yml <<COMPOSE_EOF
services:
  papra:
    container_name: papra-rus-best
    image: ghcr.io/${GITHUB_USER}/${REPO_NAME}:latest
    restart: unless-stopped
    ports:
      - "1221:1221"
    environment:
      - AUTH_SECRET=\${AUTH_SECRET:?AUTH_SECRET is required}
      - APP_BASE_URL=${APP_BASE_URL}
      - DATABASE_URL=file:./app-data/db/db.sqlite
      - DOCUMENT_STORAGE_FILESYSTEM_ROOT=./app-data/documents
      - DOCUMENTS_OCR_LANGUAGES=rus
      - DOCUMENTS_CONTENT_EXTRACTION_ENABLED=true
      - SERVER_SERVE_PUBLIC_DIR=true
    volumes:
      - ${SCRIPT_DIR}/app-data:/app/app-data
COMPOSE_EOF

# -----------------------------------------------------------------------------
# 6. Git setup, commit and push
# -----------------------------------------------------------------------------
echo ""
echo "Configuring git..."

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  git init
fi

if [ -e .git ]; then
  DIR_OWNER=$(stat -c %u .)
  DIR_GROUP=$(stat -c %g .)
  if [ "$(stat -c %u .git)" != "$DIR_OWNER" ] || [ "$(stat -c %g .git)" != "$DIR_GROUP" ]; then
    echo "Fixing .git ownership..."
    chown -R "${DIR_OWNER}:${DIR_GROUP}" .git
  fi
fi

git config --global --add safe.directory "$(pwd)" 2>/dev/null || true
git config user.email "papra-rus-best@localhost"
git config user.name "Papra Rus Best"

echo "Committing changes..."
git add -A
git commit -m "Auto-update: full app Dockerfile with frontend and compose config" || echo "Nothing new to commit"

echo "Pushing to GitHub..."
git remote remove origin 2>/dev/null || true
git remote add origin "https://${GITHUB_USER}:${GITHUB_TOKEN}@github.com/${GITHUB_USER}/${REPO_NAME}.git"
git push -u origin main
git remote set-url origin "https://github.com/${GITHUB_USER}/${REPO_NAME}.git"

echo ""
echo "=============================================="
echo " Files pushed to GitHub!"
echo "=============================================="
echo ""
echo "Next steps:"
echo "1. Wait for GitHub Actions to build the image:"
echo "   https://github.com/${GITHUB_USER}/${REPO_NAME}/actions"
echo ""
echo "2. Once the build is green, redeploy the container manually:"
echo "   docker compose down"
echo "   docker compose pull"
echo "   docker compose up -d"
echo ""
echo "3. Then open Papra at: ${APP_BASE_URL}"
echo ""
