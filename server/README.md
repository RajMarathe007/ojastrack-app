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
most 2 MB. The app sends at most 200 rows or about 1.5 MB per request, so
its largest body fits with room to spare, and so does a single row of 1 MB.
A page of pulled changes also stops at about 2 MB, with `more: true`; a page
always holds at least one row, however big. The app's usual page of 500
rows is far smaller, so this only splits pages of unusually large rows.

The server counts each record's size in bytes, for the page limit and for
the storage limit below, as what it costs rather than only its data: the
data, its table and id twice (the database stores them once in the row and
again in the primary key's index), and 200 bytes for the rest (the other
columns and the index entries). The characters U+2028 and U+2029 count six
bytes each, not three, because the server's JSON encoder sends them as
`\u2028` and `\u2029`. A row of `{}` with a short id counts about 220
bytes.

Each account may keep at most 100 MB (`MAX_ACCOUNT_BYTES` changes it),
counted that way and including deleted rows, which keep their data. A push
that would make the account bigger than that is refused with 413
`quota_exceeded`, and none of it is stored. A push that does not make the
account bigger always passes, so edits still sync on an account that is
over the limit after the limit was lowered.

One account syncs one request at a time: a second sync of the same account
while one is running gets 429 `sync_in_progress` with `Retry-After: 1`.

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

### Export

```jsonc
// GET /v1/export
{"exported_at": 1766455200,
 "records": [{"table": "water_logs", "id": "row key", "updated_at": 1766455200,
              "deleted": false, "data": {"...": "the full row"}}]}
```

Every record of the account, deleted rows included, oldest write first. The
server sends the records as it reads them, a few MB at a time, so a large
account is never in its memory all at once. If a phone syncs while the
export runs, a row it changes may come twice; the later copy is the newer.
If the export breaks off halfway (a database error, or its deadline: a
minute plus the time to send the account's storage limit at 256 KB a
second, under 8 minutes for 100 MB), the body ends without its closing
brackets, so it cannot be taken for a whole export.

Neither the sync answer nor the export escapes `<`, `>` and `&` as
`\u003c` and the like: that is only needed for JSON pasted into web pages,
and every JSON reader gets the same text either way. U+2028 and U+2029 are
still sent as `\u2028` and `\u2029`, which Go's encoder always does; they
read back as the same characters.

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
| 413 | `body_too_large` | the body is over 2 MB (64 KB for the auth endpoints) |
| 413 | `quota_exceeded` | sync: the push would take the account past its storage limit |
| 429 | `rate_limited` | too many requests; the `Retry-After` header says how many seconds to wait |
| 429 | `sync_in_progress` | sync: another sync of the same account is still running |
| 429 | `export_in_progress` | export: another export of the same account is still running |
| 429 | `server_busy` | the server is busy with other syncs, exports or sign-ins |
| 404 | `not_found` | no such endpoint |
| 405 | `method_not_allowed` | the endpoint exists but not with this method |
| 500 | `internal_error` | a bug or a database problem; the details are in the server log |

A refused sync request changes nothing, not even its valid changes. Every
429 carries a `Retry-After` header in seconds, which the app reads as "wait
this long, then try again".

Rate limits: the auth endpoints together allow 10 requests a minute per IP
address (per /64 network for IPv6), `/v1/sync` 120 a minute per account,
and `/v1/export` 3 a minute per account. All are token buckets: a burst up
to the limit, then one request every 6 seconds (auth), every half second
(sync) or every 20 seconds (export).

Load limits, so that no one, signed in or not, can tie up the free
instance's half a gigabyte and tenth of a CPU:

- **Syncs:** one at a time per account, and at most 8 syncs in flight
  from everyone, each counted from reading its body until its answer is
  written; a ninth gets 429 `server_busy` at once. Of those, at most 6 run
  their database transaction at the same time, out of the 10 database
  connections, so sign-ins and `/v1/me` always find one. A sync that finds
  the 6 taken waits up to 5 seconds for one, then gets 429 `server_busy`.
- **Password hashing:** at most 2 bcrypt hashes at once, for register and
  login together (see [What "free" means here](#what-free-means-here)). A
  sign-in that waits more than 10 seconds for one gets 429 `server_busy`.
- **Exports:** one at a time per account and two at once from everyone;
  more get 429 `export_in_progress` or `server_busy`.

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
| `MAX_ACCOUNT_BYTES` | `104857600` (100 MB) | the most one account may keep, in bytes, counted per record as described under [Sync](#sync); at least 4194304 (4 MB) |
| `TRUSTED_PLATFORM` | empty | `cloudflare` when every request comes through Cloudflare, as on Render: the caller's address is then read from `CF-Connecting-IP` |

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
7. Once, after this first deploy, check that the server sees the phone's
   real address: open the service's **Logs** on Render and find the line
   for the sign-up (`"path":"/v1/auth/register"`). Its `ip` field should be
   the phone's public address, which a page such as "what is my IP" opened
   on the phone shows (turn Wi-Fi off first if you want the mobile one).
   If it is some other address that every request shares, the sign-in rate
   limit is shared too: check that `TRUSTED_PLATFORM` is `cloudflare` in
   the service's **Environment**, and see the rate limit note under
   [Security notes](#security-notes).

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
  so about 2.5 seconds there: register and login take a few seconds. Only
  two hashes run at once, so that a burst of sign-ins, or of junk logins
  from many addresses, cannot take all of the CPU: the rest wait their
  turn, up to 10 seconds, and then get 429 `server_busy`. Syncing does no
  hashing and stays quick.
- **Little memory.** The free instance has 512 MB. A sync holds at most a
  2 MB body and a 2 MB page of answer, some 10 to 15 MB of memory at its
  peak, and only 8 run at once; an export holds one page of a few MB, and
  only 2 run at once. That keeps the server's own use well under 200 MB.
  The image also sets `GOMEMLIMIT=400MiB`: Go's garbage collector normally
  lets the heap grow to twice what is in use before it runs, and with the
  limit it works harder as the heap nears 400 MB instead.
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
  Cost 12 stays even though it makes sign-in slow on the free instance: a
  lower cost would make every stored hash cheaper to crack for as long as
  it exists, while the slowness costs a few seconds once per phone. The
  limit of two hashes at once keeps that slowness from becoming a way to
  stall the server.
- **No lockout per account.** Wrong passwords for one email are not counted
  towards locking it: anyone could then lock the owner out by guessing
  badly on purpose. Guessing is slowed by the per-address rate limit and
  the bcrypt cost instead.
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
  header could be invented to dodge the limit, so it is ignored. On Render
  that is not enough: Cloudflare stands in front of Render's proxy and adds
  its own edge server's address to the header after the caller's, so the
  last untrusted address, the one the server would take, is Cloudflare's.
  With `TRUSTED_PLATFORM=cloudflare` (set in `render.yaml`) the server takes
  the address from `CF-Connecting-IP` instead, which Cloudflare sets to the
  caller's address, replacing any value the caller sent. Leave it unset
  anywhere that is not behind Cloudflare: there the header could be made
  up. IPv6 callers are limited per /64 network, since one customer usually
  gets a whole /64 and could otherwise use a new address for every request.
- **Body limits** cap memory per request: 2 MB for sync, 64 KB for auth,
  and a pulled page stops at about 2 MB. A sync body is decoded one change
  at a time and refused at the 501st, so even 2 MB of `{}` elements costs
  little.
- **Storage limit:** 100 MB per account by default (`MAX_ACCOUNT_BYTES`),
  so that a single account cannot fill the free database, and its export
  stays small enough to send. Each record counts what it costs, not only
  its data, so rows of `{}` with long ids cannot slip under the limit:
  100 MB is at most about half a million records. Several accounts can
  still fill Neon's free 0.5 GB together; registration is limited only per
  address, so watch the database size if the server's address is public.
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
`http.MaxBytesReader` and the JSON decoder's error types. `inflight.go`
holds two small tools against overload: `keyedLocks`, a lock per user
that refuses instead of waiting (`oneAtATime` uses it so one account syncs
one request at a time), and `atMost`, a **buffered channel used as a
counting semaphore**, where a `select` with a `default` case turns "no
place left" into a refusal. `export` writes its answer a record at a time
instead of building it whole, and uses `http.ResponseController` to move
the connection's deadlines.

**`internal/auth`.** No HTTP in here: plain values in, plain values and
errors out. Passwords use `bcrypt`; access tokens use `golang-jwt` with a
claims struct that **embeds** `jwt.RegisteredClaims`; refresh tokens use
`crypto/rand` and `crypto/sha256`. `Refresh` is the most interesting
function: it locks the token's row in a **transaction**, and when it
detects reuse it must commit the revocation, so it records the outcome in a
variable, returns nil to commit, and reports the error after the
transaction. The clock is a `func() time.Time` field, so tests can expire
tokens by moving a fake clock instead of waiting. Every bcrypt call takes
a place in `hashSlots`, a channel semaphore, waiting in a `select` that
also watches the request's `ctx.Done()` and a timer.

**`internal/syncer`.** The heart of the server. `Sync` locks the user's row
first (`SELECT ... FOR UPDATE` on Postgres) so that two devices syncing at
once take turns: sequence numbers are then handed out, and committed, in
order, and a device can never see seq 12 while seq 11 is still uncommitted
and miss it. `push` decides last-write-wins in Go, checks the account's
storage limit, and writes all winners in one upsert. `pull` first reads
only the sizes of the next rows, then loads as many as fit in 2 MB.
`json.RawMessage` keeps each row's JSON as opaque bytes. `PulledChange`
embeds `Change`, and the JSON encoder flattens embedded fields, which adds
`seq` to the same object. `Changes` is a slice type with its own
`UnmarshalJSON`: it walks the array with a `json.Decoder`, one element at a
time, and stops at the first one past the limit. `Export` takes a
**callback**, `func(Change) error`, and calls it for each record as it reads
the account page by page, so the handler can write each one out at once.

**`internal/store`.** GORM models are structs with tags for the database
(`gorm:"primaryKey"`, `uniqueIndex`, `constraint:OnDelete:CASCADE`). `Open`
picks Postgres or SQLite; both drivers satisfy the `gorm.Dialector`
interface. `Tx` runs a function inside a **transaction** and rolls back if
it returns an error. `check` is a small example of **error wrapping**: it
turns GORM's errors into this package's sentinel errors (`ErrNotFound`,
`ErrDuplicate`) and wraps the rest with `fmt.Errorf("%s: %w", op, err)`, so
a log line says which operation failed and `errors.Is` still sees the
cause. `Store` is a concrete type, not an interface: the tests run against
real SQLite files, so there is nothing to mock. Each record stores the
size of its data in bytes, because SQL's `length()` counts characters, and
a row of Devanagari text has three bytes per character.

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
  `body_too_large`, `quota_exceeded`, `sync_in_progress`,
  `export_in_progress`, `server_busy`, `not_found`, `method_not_allowed`
  and `internal_error` come from this server, all listed above.
- **Two sync rules go beyond the contract's text.** `updated_at` must be
  ten-digit Unix seconds, and a `cursor` beyond the newest `seq` is answered
  with the newest `seq`. Both only change requests that would otherwise
  lose edits without any error: a row stamped in milliseconds would beat
  every later edit, and a cursor that is too high would skip new writes.
- **The records table's primary key is `(user_id, tbl, row_id)`.** It is the
  unique key the plan asked for, without an extra id column. The unique
  index on `(user_id, seq)` serves the pull and guarantees no two writes
  share a number.
- **GET /v1/export streams its answer** page by page, each page a short
  query of its own, rather than reading everything in one transaction or
  through one long-lived database cursor. Either of those would hold a
  database connection for as long as a slow phone takes to download the
  export. The price is that the export is not a snapshot of one moment: a
  row changed during it may appear twice, the newer copy last.
- **The sync and export locks live in the server's memory.** That works
  because the server runs as one instance; a second instance would need
  them in the database instead.
- **A sync keeps its place among the 8 in flight until its answer is
  written**, because that is when its memory is freed. A phone on a slow
  connection therefore holds a place for as long as its download takes,
  up to the server's 90-second write timeout. Eight accounts that do this
  on purpose can make other syncs wait (they get 429 `server_busy` and try
  again), but they cannot make the server run out of memory, which would
  stop it for everyone.
- **Pooled Postgres connections** use the simple query protocol, because
  Neon's pooler (PgBouncer in transaction mode) can break the prepared
  statements that pgx caches by default.
- **SQLite runs with one connection.** SQLite allows one writer at a time;
  with one connection, transactions queue in Go instead of failing with
  "database is locked", and the user-row lock needs no `FOR UPDATE`.
- **`.gitattributes` keeps LF line endings** in this folder, because
  `gofmt` reports files with Windows line endings as unformatted.
