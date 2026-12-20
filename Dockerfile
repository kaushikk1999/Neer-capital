# One image, two processes: the web server (default command) and the worker
# (command overridden in deploy/docker-compose.yml).
FROM node:22-bookworm-slim AS base
# Prisma's query engine links against OpenSSL.
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1

FROM base AS build
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
# NEXT_PUBLIC_* values are inlined into the bundle, so they are build inputs.
ARG NEXT_PUBLIC_SITE_URL
ARG NEXT_PUBLIC_FEEDBACK_FORM_URL
ARG NEXT_PUBLIC_FEEDBACK_FORM_ENTRY
ENV NEXT_PUBLIC_SITE_URL=$NEXT_PUBLIC_SITE_URL \
    NEXT_PUBLIC_FEEDBACK_FORM_URL=$NEXT_PUBLIC_FEEDBACK_FORM_URL \
    NEXT_PUBLIC_FEEDBACK_FORM_ENTRY=$NEXT_PUBLIC_FEEDBACK_FORM_ENTRY
RUN npm run build && rm -rf .next/cache

FROM base
ARG GIT_COMMIT_SHA=dev
ENV NODE_ENV=production GIT_COMMIT_SHA=$GIT_COMMIT_SHA
# Full node_modules on purpose: the worker runs TypeScript through tsx (a dev dependency).
COPY --from=build --chown=node:node /app ./
USER node
EXPOSE 3000
CMD ["node_modules/.bin/next", "start"]
