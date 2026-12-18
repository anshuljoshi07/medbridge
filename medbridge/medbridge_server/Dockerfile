# MedBridge API server image.
#
# Build from the Serverpod workspace root (the `medbridge/` folder):
#   docker build -f medbridge_server/Dockerfile .
# Render builds it the same way (see render.yaml: dockerContext ./medbridge).

# Build stage — matches the Dart SDK the lockfile was resolved with.
FROM dart:3.14.0 AS build

# A minimal workspace: the server and the pure-Dart rules package it
# depends on, with the locked dependency versions.
WORKDIR /app
COPY pubspec.lock .
COPY medbridge_server medbridge_server
COPY packages/med_core packages/med_core
RUN printf '%s\n' \
  'name: _' \
  'environment:' \
  '  sdk: ^3.12.2' \
  'workspace:' \
  '  - medbridge_server' \
  '  - packages/med_core' \
  > pubspec.yaml
RUN dart pub get

# Compile the server executable.
WORKDIR /app/medbridge_server
# Keep the name `main`: on Linux bin/main is a launcher that loads
# lib/libdartaotmain.so by its own name, so renaming it breaks startup.
RUN dart build cli --target bin/main.dart --output build

# Add a fallback for the copy of possibly missing directories.
RUN mkdir -p config web migrations

# Final stage
FROM alpine:latest
WORKDIR /app

ENV runmode=production
ENV serverid=default
ENV logging=normal
ENV role=monolith
# The seed script parses the synthetic discharge papers with this name list.
ENV MEDBRIDGE_LEXICON_PATH=/app/lexicon.tsv

COPY --from=build /runtime/ /
COPY --from=build /app/medbridge_server/build/bundle/ ./
COPY --from=build /app/medbridge_server/config/ config/
COPY --from=build /app/medbridge_server/web/ web/
COPY --from=build /app/medbridge_server/migrations/ migrations/
COPY --from=build /app/packages/med_core/assets/lexicon.tsv /app/lexicon.tsv

# Required for the endpoint log filter in Insights.
COPY --from=build /app/medbridge_server/lib/src/generated/protocol.yaml lib/src/generated/protocol.yaml

# Render routes traffic to $PORT; the API listens there (8080 locally).
EXPOSE 8080

# Hosts like Render publish the public hostname in RENDER_EXTERNAL_HOSTNAME;
# use it as the API's public host unless one was set explicitly.
ENTRYPOINT ["/bin/sh", "-c", "export SERVERPOD_API_SERVER_PORT=\"${PORT:-8080}\"; export SERVERPOD_API_SERVER_PUBLIC_HOST=\"${SERVERPOD_API_SERVER_PUBLIC_HOST:-${RENDER_EXTERNAL_HOSTNAME:-localhost}}\"; exec ./bin/main --mode=$runmode --server-id=$serverid --logging=$logging --role=$role"]
