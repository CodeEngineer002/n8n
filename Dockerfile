# =============================================================================
# n8n Academy — Custom Forked n8n
# Two-stage Docker build:
#   Stage 1 (builder): Full monorepo install + build
#   Stage 2 (runtime): pnpm deploy → minimal production image
#
# VUE_ACADEMY_EMBED_SECRET and VUE_ACADEMY_ALLOWED_ORIGINS are baked into
# the editor-ui JS bundle at build time (Vite envPrefix: ['VUE']).
# Pass them as --build-arg when building, or via Railway/Render build settings.
# =============================================================================

# ── Stage 1: Build ───────────────────────────────────────────────────────────
FROM node:22.16.0-alpine AS builder

# Native addon build tools (needed for sqlite3, isolated-vm)
RUN apk add --no-cache python3 make g++ git libc-dev

WORKDIR /build

# Enable pnpm (matches N8NLocalSetup.md version)
RUN corepack enable && corepack prepare pnpm@10.32.1 --activate

# Copy monorepo config first (layer cache: only re-run install if these change)
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml turbo.json ./
COPY scripts/ scripts/

# Copy all packages (source + package.json files)
COPY packages/ packages/

# Install all dependencies
RUN pnpm install --frozen-lockfile

# ── Build internal packages in dependency order ───────────────────────────────
# (same order as N8NLocalSetup.md step 7)
RUN pnpm --filter @n8n/vitest-config build
RUN pnpm --filter @n8n/expression-runtime build
RUN pnpm --filter n8n-workflow build
RUN pnpm --filter @n8n/rest-api-client build
RUN pnpm --filter @n8n/utils build
RUN pnpm --filter @n8n/codemirror-lang-html build

# ── Build editor-ui with Academy embed vars baked in ─────────────────────────
# These are Vite build-time vars (envPrefix: ['VUE']).
# They CANNOT be changed at runtime — rebuild the image to rotate secrets.
ARG VUE_ACADEMY_EMBED_SECRET
ARG VUE_ACADEMY_ALLOWED_ORIGINS
ENV VUE_ACADEMY_EMBED_SECRET=$VUE_ACADEMY_EMBED_SECRET
ENV VUE_ACADEMY_ALLOWED_ORIGINS=$VUE_ACADEMY_ALLOWED_ORIGINS

RUN pnpm --filter n8n-editor-ui build

# ── Build n8n CLI ─────────────────────────────────────────────────────────────
RUN pnpm --filter n8n build

# ── Create minimal production deployment ─────────────────────────────────────
# pnpm deploy resolves all workspace deps and copies only production files.
# n8n-editor-ui (workspace:*) will be included with its built dist/.
RUN pnpm --filter n8n deploy --prod /app

# =============================================================================
# Stage 2: Runtime
# =============================================================================
FROM node:22.16.0-alpine

RUN apk add --no-cache tini tzdata graphicsmagick

WORKDIR /home/node

# Copy the production-ready deployment from builder
COPY --from=builder /app /home/node/app

# Safety net: explicitly copy our custom editor-ui dist in case pnpm deploy
# placed n8n-editor-ui at a different path inside node_modules.
COPY --from=builder /build/packages/frontend/editor-ui/dist/ \
     /home/node/app/node_modules/n8n-editor-ui/dist/

WORKDIR /home/node/app

# Runtime environment
ENV NODE_ENV=production
ENV N8N_HOST=0.0.0.0
ENV N8N_PROTOCOL=https
# N8N_PORT is set at runtime by Railway/Render via their PORT env var.
# Default 5678 is used when PORT is not set (local docker run).
ENV N8N_PORT=${PORT:-5678}

# Data directory — mount a volume here for persistence
ENV N8N_USER_FOLDER=/home/node/.n8n
RUN mkdir -p /home/node/.n8n

EXPOSE 5678

# tini handles PID 1 / signal forwarding correctly
ENTRYPOINT ["tini", "--", "node", "bin/n8n"]
