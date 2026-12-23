// Package httpapi is the HTTP side of the server: the routes, request
// decoding, error responses and middleware (logging, panic recovery, CORS,
// timeouts, authentication and rate limits).
//
// Handlers stay thin. They decode the request, call auth, syncer or store,
// and write the result; fail turns any error into the contract's error
// shape.
package httpapi

import (
	"log/slog"
	"net/http"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/auth"
	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// requestTimeout bounds the work done for one request. Generous on purpose:
// a free Neon database that was asleep can take a few seconds to wake up.
const requestTimeout = 30 * time.Second

// trustedProxies are the networks whose X-Forwarded-For header is believed.
// Render's load balancer reaches the server from a private address and adds
// the caller's address to that header; a header from anyone else could be
// made up to dodge the per-IP rate limit, so for them the connection's own
// address counts.
var trustedProxies = []string{"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "::1/128", "fc00::/7"}

// Options are what the router is built from.
type Options struct {
	Auth        *auth.Service
	Syncer      *syncer.Syncer
	Store       *store.Store
	Logger      *slog.Logger
	CORSOrigins []string         // browser origins allowed; "*" allows all
	Now         func() time.Time // nil means time.Now; tests pass a fake clock

	// BehindCloudflare says that every request reaches the server through
	// Cloudflare, as on Render. See New.
	BehindCloudflare bool
}

// handler holds what the handlers need. Its methods are the handlers.
type handler struct {
	auth   *auth.Service
	syncer *syncer.Syncer
	store  *store.Store
	now    func() time.Time
}

// New returns the server's HTTP handler with every route and middleware.
// Call gin.SetMode before it to choose Gin's mode; main uses release mode.
func New(opts Options) http.Handler {
	if opts.Now == nil {
		opts.Now = time.Now
	}
	h := &handler{auth: opts.Auth, syncer: opts.Syncer, store: opts.Store, now: opts.Now}

	r := gin.New()
	r.HandleMethodNotAllowed = true
	if err := r.SetTrustedProxies(trustedProxies); err != nil {
		panic(err) // only possible if the constant list above has a typo
	}
	if opts.BehindCloudflare {
		// Render's own proxy is not the first hop: Cloudflare is, and it
		// adds its edge server's address to X-Forwarded-For after the
		// caller's. Gin reads that header from the right and stops at the
		// first address it does not trust, so without this the "client"
		// would be the edge server, and everyone behind the same edge would
		// share one rate limit. Cloudflare also sets CF-Connecting-IP to the
		// caller's address, replacing any the caller sent, and with
		// TrustedPlatform set Gin takes the address from there. Trusting
		// Cloudflare's address ranges as proxies instead would mean keeping
		// a long list up to date by hand.
		r.TrustedPlatform = gin.PlatformCloudflare
	}
	r.Use(
		logRequests(opts.Logger), // first, so it also logs what recoverPanics answered
		recoverPanics(opts.Logger),
		cors(opts.CORSOrigins),
	)
	r.NoRoute(func(c *gin.Context) { fail(c, errNotFound) })
	r.NoMethod(func(c *gin.Context) { fail(c, errMethodNotAllowed) })

	r.GET("/healthz", h.healthz)

	v1 := r.Group("/v1")
	// Every endpoint but the export, which has a deadline of its own below.
	// A group's middleware runs for each route added to it afterwards.
	quick := v1.Group("", withTimeout(requestTimeout))

	authLimit := rateLimit(newKeyedLimiter(authRequestsPerMinute, opts.Now), clientIP)
	authRoutes := quick.Group("/auth", authLimit)
	authRoutes.POST("/register", h.register)
	authRoutes.POST("/login", h.login)
	authRoutes.POST("/refresh", h.refresh)
	authRoutes.POST("/logout", h.logout)

	signedIn := quick.Group("", h.requireUser)
	signedIn.GET("/me", h.me)
	signedIn.DELETE("/me", h.deleteMe)

	// The export reads the whole account, so each user gets a few a
	// minute, one at a time, and the server runs only a couple at once.
	// Its deadline allows for the largest account on a slow connection.
	v1.GET("/export",
		withTimeout(exportTimeout(opts.Syncer.MaxAccountBytes())),
		h.requireUser,
		rateLimit(newKeyedLimiter(exportsPerMinute, opts.Now), currentUserID),
		oneAtATime(newKeyedLocks(), currentUserID, errExportInProgress),
		atMost(maxConcurrentExports, errExportBusy),
		h.export,
	)

	syncLimit := rateLimit(newKeyedLimiter(syncRequestsPerMinute, opts.Now), currentUserID)
	// One sync per account at a time, checked before the body is read. A
	// second sync of the same account would only wait for the first one's
	// lock on the user row, holding a database connection all the while;
	// a hundred of them would hold every connection the server has.
	oneSyncPerUser := oneAtATime(newKeyedLocks(), currentUserID, errSyncInProgress)
	// And a few syncs at once from everyone, held until the answer is
	// written, so that many accounts syncing together cannot use up the
	// server's memory. It comes after the per-account lock, so a second
	// sync of a busy account never takes one of these places.
	syncsInFlight := atMost(maxSyncsInFlight, errSyncBusy)
	signedIn.POST("/sync", syncLimit, oneSyncPerUser, syncsInFlight, h.sync)

	return r
}
