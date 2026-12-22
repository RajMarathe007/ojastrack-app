# OjasTrack sync server

The phone keeps all of OjasTrack's data in SQLite. This server keeps a copy
of it, so the data survives a lost phone and can move to a new one. It is a
small Go service: [Gin](https://gin-gonic.com) for HTTP,
[GORM](https://gorm.io) for the database, Postgres in production (Neon's
free tier) and SQLite for local runs and tests. It deploys for free on Render.

## What it does, and what it does not

It does:

- Keep accounts: an email and a password, with short-lived access tokens and
  long-lived refresh tokens that rotate on every use.
- Sync: each device pushes the rows it changed and pulls the rows other
  devices changed, through one endpoint. For each row the version with the
  newest `updated_at` wins (last write wins). Deletes are soft deletes, so
  they sync like any other change.
- Export every row of an account, and delete an account with all its data.

It does not:

- Receive photos. They stay on the phone.
- Know the app's tables or columns. Rows are stored as the JSON the app
  sends, so the app can change its schema without touching the server.
- Merge rows field by field. The whole row with the newest `updated_at`
  wins; an older edit of another field in the same row is lost.
- Verify emails or reset passwords. The data still lives on the phone, so a
  forgotten password means a new account and one sync.
- Push anything to phones. The app asks when it wants to sync.
- Terminate HTTPS itself. Render does that in front of it.

## API, version 1

JSON in and out. Every time is Unix seconds. Endpoints marked "Bearer" need
the header `Authorization: Bearer <access token>`; without a valid one they
answer 401 `unauthorized`.

| Method | Path | Auth | Answer |
|---|---|---|---|
| GET | `/healthz` | | 200 `{"status": "ok", "time": 1766455200}` |
| POST | `/v1/auth/register` | | 201 Session |
| POST | `/v1/auth/login` | | 200 Session |
| POST | `/v1/auth/refresh` | | 200 Session with a new refresh token |
| POST | `/v1/auth/logout` | | 204, also for an unknown token |
| GET | `/v1/me` | Bearer | 200 the account, its record count and last sync |
| DELETE | `/v1/me` | Bearer | 204: the account, its tokens and its records are deleted |
| GET | `/v1/export` | Bearer | 200 every record of the account |
| POST | `/v1/sync` | Bearer | 200 push and pull in one call |

### Accounts

```jsonc
// POST /v1/auth/register and /v1/auth/login
{"email": "a@b.co", "password": "8 to 72 bytes", "device_name": "Galaxy S24 Ultra"}

// POST /v1/auth/refresh and /v1/auth/logout
{"refresh_token": "..."}

// Session: the answer to register, login and refresh
{"user": {"id": "uuid", "email": "a@b.co", "created_at": 1766455200},
 "access_token": "...", "refresh_token": "...", "expires_in": 900}

// GET /v1/me
{"id": "uuid", "email": "a@b.co", "created_at": 1766455200,
 "records": 1234, "last_sync_at": 1766455200}   // last_sync_at is null before the first sync
```

Emails are trimmed and lower-cased. The access token is a JWT signed with
HS256 that lasts 15 minutes. The refresh token is 32 random bytes in
base64url that lasts 60 days and is replaced on every refresh. Presenting a
refresh token that was already replaced ends that sign-in on every device
that shares it: 401 `token_reused`, and the app must sign in again.

### Sync

```jsonc
// POST /v1/sync
{"device_id": "uuid of this install",
 "cursor": 0,          // the cursor from the last answer; 0 the first time
 "limit": 500,         // changes to pull: 0 only pushes, at most 1000, 500 when left out
 "changes": [          // at most 500; may be empty
   {"table": "water_logs", "id": "row key", "updated_at": 1766455200,
    "deleted": false, "data": {"...": "the full row"}}
 ]}

// Answer
{"accepted": 12,       // changes written
 "ignored": 3,         // changes whose updated_at was not newer than the stored row
 "changes": [{"table": "...", "id": "...", "updated_at": 1766455200,
              "deleted": false, "data": {}, "seq": 1234}],
 "cursor": 1234,       // send this next time
 "more": false}        // true: call again, without changes, to get the rest
```

In one transaction the server first stores each change whose row is new or
whose `updated_at` is newer than the stored one, giving each write the next
number of the account's sequence (`seq`). Then it returns the rows with
`seq` greater than `cursor`, oldest first, leaving out rows this same
`device_id` wrote last (it already has them). The cursor still moves past
those. A `cursor` beyond the newest `seq` (after the database was restored
from a backup, say) is answered with the newest `seq`, so the device still
gets the writes that follow.

Limits: `table` matches `^[a-z][a-z0-9_]{0,63}$`, `id` is 1 to 128
characters, `updated_at` is Unix seconds from 1 to 9,999,999,999 (ten
digits; a 13-digit value is milliseconds and is refused), `data` is a JSON
object of at most 1 MB (1,048,576 bytes) in UTF-8, and the whole body is at
most 8 MB. A page of pulled changes also stops at about 8 MB of row data,
with `more: true`.

`device_id` must be unique per install. The server skips the rows a device
wrote itself, so a phone restored with another phone's `device_id` would not
get those rows back.

What the app must do for every device to end up with the same rows:

- **Stamp edits so they always move forward:** `updated_at = max(now,
  previous updated_at of the row + 1)`, in seconds. Without the `+ 1`, a
  second edit in the same second ties with the first and is ignored.
- **Apply a pulled change unless the local row is newer.** On a tie the
  server's copy wins: the server ignored the local one, so keeping it would
  leave this phone different from every other for good. Store the pulled
  row as it is, keeping its `updated_at`, and do not queue it to be pushed
  back.
- **Mark a pushed change as synced only if the row has not changed again
  since it was sent**, or an edit made during the request is never pushed.
- **Keep `device_id` and the cursor with the local database**, and keep the
  cursor per account: a new account, or a phone whose database starts
  empty, starts again from cursor 0 (with a new `device_id` for an empty
  database). On an account's first sync, push every local row.

### Errors

Every error has the same shape, with the HTTP status:

```json
{"error": {"code": "snake_case_code", "message": "A human readable sentence."}}
```

| Status | Code | When |
|---|---|---|
| 400 | `invalid_json` | the body is not one JSON object, or a field has the wrong type |
| 400 | `invalid_email` | register: not a plain address like `a@b.co` |
| 400 | `weak_password` | register: shorter than 8 or longer than 72 bytes |
| 409 | `email_taken` | register: the email already has an account |
| 401 | `invalid_credentials` | login: wrong email or password (the same answer for both) |
| 401 | `invalid_token` | refresh: unknown, expired or revoked refresh token |
| 401 | `token_reused` | refresh: the token was already exchanged; the sign-in is ended |
| 401 | `unauthorized` | missing, expired or invalid access token, or a deleted account |
| 400 | `invalid_device_id` | sync: `device_id` is not a UUID |
| 400 | `invalid_cursor` | sync: `cursor` is negative |
| 400 | `invalid_limit` | sync: `limit` is below 0 or above 1000 |
| 400 | `too_many_changes` | sync: more than 500 changes |
| 400 | `invalid_change` | sync: a change breaks a limit; the message names it, as in `changes[3]: ...` |
| 413 | `body_too_large` | the body is over 8 MB (64 KB for the auth endpoints) |
| 429 | `rate_limited` | too many requests; the `Retry-After` header says how many seconds to wait |
| 404 | `not_found` | no such endpoint |
| 405 | `method_not_allowed` | the endpoint exists but not with this method |
| 500 | `internal_error` | a bug or a database problem; the details are in the server log |

A refused sync request changes nothing, not even its valid changes.

Rate limits: the auth endpoints together allow 10 requests a minute per IP
address, and `/v1/sync` 120 a minute per account. Both are token buckets: a
burst up to the limit, then one request every 6 seconds (auth) or every half
second (sync).

## Run it on your computer

You need Go 1.25 or newer. From this folder:

```sh
go run ./cmd/server          # serves http://localhost:8080, data in ./ojastrack.db
go test ./...                # every test, against SQLite in temporary folders
gofmt -l . && go vet ./...   # formatting and static checks: both print nothing
```

Try it:

```sh
curl localhost:8080/healthz
curl -X POST localhost:8080/v1/auth/register -H 'Content-Type: application/json' \
  -d '{"email": "me@example.com", "password": "correct horse battery", "device_name": "Laptop"}'
```

Windows may ask whether the server may use the network; allow private
networks if you want to reach it from a phone on the same Wi-Fi. Android
apps refuse plain `http://` addresses unless set up to allow them, so the
deployed `https://` address is the easier way to try the app.

Settings come from environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8080` | the port to listen on (Render sets it) |
| `APP_ENV` | `development` | `development` or `production`; production logs JSON and requires the next two |
| `DATABASE_URL` | empty | a `postgres://` or `postgresql://` URL selects Postgres; empty selects SQLite |
| `SQLITE_PATH` | `./ojastrack.db` | the SQLite file used without `DATABASE_URL` |
| `JWT_SECRET` | random per start | the key that signs access tokens, at least 32 bytes |
| `CORS_ORIGINS` | `*` | comma-separated browser origins allowed to call the API |

Without `JWT_SECRET` in development, the server makes up a random secret at
each start and warns about it: access tokens stop working at every restart,
and the app has to refresh them. Refresh tokens live in the database and
keep working.

## Deploy it for free

Two free services: Neon for the database and Render for the server. You need
a GitHub account with this repository on it.

### 1. The database, on Neon

1. Sign up at [neon.tech](https://neon.tech) on the free plan and create a
   project. Choose the region closest to you and remember it.
2. On the project's dashboard, press **Connect**, turn on **Connection
   pooling**, and copy the connection string. It looks like
   `postgresql://user:password@ep-something-pooler.region.aws.neon.tech/neondb?sslmode=require&channel_binding=require`.

That is all: the server creates its tables when it first starts.

### 2. The server, on Render

1. Open `server/render.yaml` and set `region` to the Render region nearest
   your Neon region (`oregon`, `ohio`, `virginia`, `frankfurt` or
   `singapore`). Commit and push.
2. Sign up at [render.com](https://render.com) and choose **New >
   Blueprint**. Connect your GitHub account and pick this repository.
3. Choose the **master** branch and set **Blueprint Path** to
   `server/render.yaml`.
4. Render shows the `ojastrack-sync` web service and asks for
   `DATABASE_URL`: paste Neon's pooled connection string. It generates
   `JWT_SECRET` by itself.
5. Press **Deploy Blueprint**. The first build takes a few minutes. When the
   service is live, its address is at the top of its page, such as
   `https://ojastrack-sync.onrender.com` (Render adds a few letters if the
   name is taken). Open `/healthz` on it to check.
6. In the app, open the **Cloud sync** screen, paste that address, and
   create your account.

Every push to `master` that changes something in `server/` deploys again.
Changes elsewhere in the repository do not.

### What "free" means here

- **Cold starts.** A free Render service sleeps after 15 minutes without
  requests. The next request wakes it, and that request can take up to a
  minute. The app syncs in the background, so this mostly shows as a slow
  first sync after a quiet spell.
- **Hours.** Render gives 750 free instance hours a month: enough for one
  service, even awake all month.
- **Slow sign-in.** The free instance has a tenth of a CPU, and a password
  hash (bcrypt, cost 12) takes about a quarter of a second of a full CPU,
  so register and login take a couple of seconds. Syncing does no hashing
  and stays quick.
- **The database sleeps too.** Neon's free compute suspends after 5 minutes
  idle and wakes on the next query, adding a moment to the first request.
  The health check never touches the database, so Render's checks do not
  keep it awake.
- **No disk.** Render's free disk is wiped on every restart and sleep,
  which is why the data lives on Neon. In production the server refuses to
  start without `DATABASE_URL` rather than quietly use a SQLite file there.
- Render's own free Postgres expires 30 days after it is created, which is
  why the database is on Neon instead.

## Security notes

- **HTTPS** is handled by Render; the app must use the `https://` address.
- **Passwords** are hashed with bcrypt at cost 12 and must be 8 to 72 bytes
  (bcrypt ignores anything past 72, so longer ones are refused, not cut).
- **Login** gives the same answer for a wrong password and an unknown email,
  and takes about as long: an unknown email is still checked against a
  dummy hash. Registering does reveal that an email has an account (409
  `email_taken`), as the contract requires.
- **Access tokens** are HS256 JWTs with the claims `sub`, `typ` (`access`),
  `iat` and `exp`. Tokens naming any other algorithm, including `none`, are
  refused. Checking one needs no database, so after logout an access token
  already issued keeps working for up to 15 minutes. After the account is
  deleted it is refused, because every endpoint that uses it looks the
  account up.
- **Refresh tokens** are 32 random bytes. The database stores only their
  SHA-256, so a copy of the database holds no usable token. Each refresh
  replaces the token, and a replaced token that comes back ends the whole
  sign-in (its family), because it means two parties hold it. The flip
  side: if the app refreshes and the answer is lost on the way, its retry
  looks the same as a copied token, and the app must sign in again.
- **`JWT_SECRET`** is generated by Render and never leaves it. Changing it
  invalidates every access token; apps then refresh and carry on.
- **Rate limits** slow down password guessing. The per-IP limit takes the
  address from `X-Forwarded-For` only when the request comes from a private
  network, which is how Render's proxy connects; from anywhere else the
  header could be invented to dodge the limit, so it is ignored.
- **Body limits** cap memory per request: 8 MB for sync, 64 KB for auth,
  and a pulled page stops at about 8 MB of row data.
- **Logs** have one line per request: method, path, status, time taken, IP
  address and user id. No tokens, passwords, emails or bodies. GORM's own
  SQL logging is off, so query values never reach the log.
- **Rows** are stored as the app sent them. This server does not encrypt
  them, so whoever runs the server or the database can read them.

## Code tour

For someone learning Go, in the order a request travels.

```
server/
  cmd/server/main.go     start, serve, shut down
  internal/config/       settings from environment variables
  internal/httpapi/      routes, handlers, middleware, the error helper
  internal/auth/         passwords, access tokens, refresh tokens
  internal/syncer/       the push and pull of POST /v1/sync, and export
  internal/store/        GORM models and every query
  Dockerfile, render.yaml, .dockerignore, .gitattributes, .gitignore
```

Packages under `internal/` can only be imported from inside this module:
Go enforces it, so they can change freely.

**`cmd/server/main.go`.** `main` only calls `run` and sets the exit code;
`run` returns errors, so deferred cleanups such as closing the database
always happen. `signal.NotifyContext` turns Ctrl+C and Render's SIGTERM into
a cancelled `context.Context`. The server runs in a goroutine and reports
back on a channel, and a `select` waits for whichever comes first: a serving
error or the signal. `srv.Shutdown` then lets requests in flight finish.
`newLogger` returns a `slog.JSONHandler` or a `slog.TextHandler`; both
satisfy the `slog.Handler` **interface**, so the rest of the code never asks
which one it got.

**`internal/config`.** `Load` takes `getenv func(string) string` instead of
calling `os.Getenv` itself: passing a function makes it testable without
touching the real environment. Every setting is checked at startup, so a
mistake stops the server at once with a clear message.

**`internal/httpapi`.** `New` builds the Gin router. **Middleware** are
functions that run around the handler: each does some work, calls
`c.Next()` to run the rest of the chain, and may do more afterwards
(`logRequests` measures the time that way), or calls `c.Abort` to stop
(`requireUser` and `rateLimit` refuse requests that way). `recoverPanics`
uses `defer` and `recover` to turn a panic into a 500 instead of a crash.
`withTimeout` puts a deadline on the request's **context**, and because
every database call receives that context, a slow query is cancelled when
time runs out. Several middleware are **closures**: `rateLimit(limiter,
keyOf)` returns a function that remembers its limiter. `keyedLimiter` shows
a map guarded by a `sync.Mutex`, cleaned as it goes instead of by a
background goroutine. Every error goes through `fail`, the single error
helper: `toAPIError` maps errors to responses with `errors.Is` (for
sentinel errors like `auth.ErrEmailTaken`) and `errors.As` (for error types
like `*syncer.ValidationError`). Anything unknown becomes a 500 whose real
cause goes to the log, never to the client. `decodeJSON` shows
`http.MaxBytesReader` and the JSON decoder's error types.

**`internal/auth`.** No HTTP in here: plain values in, plain values and
errors out. Passwords use `bcrypt`; access tokens use `golang-jwt` with a
claims struct that **embeds** `jwt.RegisteredClaims`; refresh tokens use
`crypto/rand` and `crypto/sha256`. `Refresh` is the most interesting
function: it locks the token's row in a **transaction**, and when it
detects reuse it must commit the revocation, so it records the outcome in a
variable, returns nil to commit, and reports the error after the
transaction. The clock is a `func() time.Time` field, so tests can expire
tokens by moving a fake clock instead of waiting.

**`internal/syncer`.** The heart of the server. `Sync` locks the user's row
first (`SELECT ... FOR UPDATE` on Postgres) so that two devices syncing at
once take turns: sequence numbers are then handed out, and committed, in
order, and a device can never see seq 12 while seq 11 is still uncommitted
and miss it. `push` decides last-write-wins in Go and writes all winners in
one upsert. `pull` first reads only the sizes of the next rows, then loads
as many as fit in 8 MB. `json.RawMessage` keeps each row's JSON as opaque
bytes. `PulledChange` embeds `Change`, and the JSON encoder flattens
embedded fields, which adds `seq` to the same object.

**`internal/store`.** GORM models are structs with tags for the database
(`gorm:"primaryKey"`, `uniqueIndex`, `constraint:OnDelete:CASCADE`). `Open`
picks Postgres or SQLite; both drivers satisfy the `gorm.Dialector`
interface. `Tx` runs a function inside a **transaction** and rolls back if
it returns an error. `check` is a small example of **error wrapping**: it
turns GORM's errors into this package's sentinel errors (`ErrNotFound`,
`ErrDuplicate`) and wraps the rest with `fmt.Errorf("%s: %w", op, err)`, so
a log line says which operation failed and `errors.Is` still sees the
cause. `Store` is a concrete type, not an interface: the tests run against
real SQLite files, so there is nothing to mock.

**Tests.** Most are **table-driven**: a slice of cases and one loop with
`t.Run`, so adding a case is one line. The handler tests in
`internal/httpapi` drive the real router through `httptest`, each with a
fresh SQLite file in `t.TempDir()`, closed by `t.Cleanup`. A generic
`decode[T]` helper reads responses. `e2e_test.go` simulates two phones that
edit and delete the same rows offline and checks that both, the server and
a third new phone all end up identical. `syncer_test.go` syncs from four
goroutines at once (`sync.WaitGroup.Go`) and checks that every write got
its own seq with no gaps.

## Choices worth knowing

- **The authentication middleware lives in `httpapi`, not `auth`.** The plan
  put it in `auth`. Keeping it next to the error helper means every error
  response comes from one place, and `auth` stays free of HTTP and Gin, so
  its logic is plain Go that is easy to test and to reuse.
- **Error codes beyond the contract.** The contract names the auth errors;
  the sync validation codes (`invalid_device_id`, `invalid_cursor`,
  `invalid_limit`, `too_many_changes`, `invalid_change`) and `invalid_json`,
  `body_too_large`, `not_found`, `method_not_allowed` and `internal_error`
  come from this server, all listed above.
- **Two sync rules go beyond the contract's text.** `updated_at` must be
  ten-digit Unix seconds, and a `cursor` beyond the newest `seq` is answered
  with the newest `seq`. Both only change requests that would otherwise
  lose edits without any error: a row stamped in milliseconds would beat
  every later edit, and a cursor that is too high would skip new writes.
- **The records table's primary key is `(user_id, tbl, row_id)`.** It is the
  unique key the plan asked for, without an extra id column. The unique
  index on `(user_id, seq)` serves the pull and guarantees no two writes
  share a number.
- **GET /v1/export** builds its answer in memory. That is fine for one
  person's data (tens of thousands of small rows); streaming it would be
  the next step if it ever grew much larger.
- **Pooled Postgres connections** use the simple query protocol, because
  Neon's pooler (PgBouncer in transaction mode) can break the prepared
  statements that pgx caches by default.
- **SQLite runs with one connection.** SQLite allows one writer at a time;
  with one connection, transactions queue in Go instead of failing with
  "database is locked", and the user-row lock needs no `FOR UPDATE`.
- **`.gitattributes` keeps LF line endings** in this folder, because
  `gofmt` reports files with Windows line endings as unformatted.
