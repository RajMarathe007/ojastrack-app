# Builds the sync server as one static binary, then copies it into a tiny
# image that holds nothing else: no shell, no package manager, no compiler.
#
#   docker build -t ojastrack-sync .
#   docker run -p 8080:8080 -e DATABASE_URL=... -e JWT_SECRET=... ojastrack-sync

ARG GO_VERSION=1.27

# ---- Build stage ----
FROM golang:${GO_VERSION}-alpine AS build
WORKDIR /src

# Download the modules first. This layer stays cached until go.mod or
# go.sum change, so a code change does not download everything again.
COPY go.mod go.sum ./
RUN go mod download

COPY . .
# CGO_ENABLED=0 builds pure Go, so the binary needs no C library at run time.
# -trimpath leaves local folder names out; -s -w leave debug symbols out.
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

# ---- Runtime stage ----
# distroless/static has CA certificates (for the TLS connection to Neon) and
# time zone data, and comes with an unprivileged user named nonroot.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/server /server

# The image is meant for deployment, so it starts in production mode, which
# requires DATABASE_URL and JWT_SECRET. The server listens on $PORT: Render
# sets it (10000), and without it the server uses 8080.
ENV APP_ENV=production
# The free instance has 512 MB. Go's garbage collector normally lets the
# heap grow to twice what is in use before it runs; with a memory limit it
# works harder as the heap nears 400 MB, well before the instance's limit,
# where the platform would stop the server.
ENV GOMEMLIMIT=400MiB
EXPOSE 8080
USER nonroot:nonroot
ENTRYPOINT ["/server"]
